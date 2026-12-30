import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/responsive.dart';
import '../models/heartbeat_models.dart';
import '../state/app_controller.dart';
import '../widgets/auto_launch_setup_dialog.dart';
import '../widgets/dr_publish_logo.dart';
import 'home_screen.dart';

enum PlayerFitMode {
  contain('Fit', BoxFit.contain),
  cover('Crop', BoxFit.cover),
  fill('Stretch', BoxFit.fill);

  const PlayerFitMode(this.label, this.boxFit);
  final String label;
  final BoxFit boxFit;
}

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with WidgetsBindingObserver {
  Timer? _tickTimer;
  Timer? _hudHideTimer;

  int _currentIndex = 0;
  int _currentLoop = 1;
  int _elapsedSeconds = 0;
  int? _activePlaybackLogId;
  // bool _paused = false;
  bool _showHud = false;
  PlayerFitMode _fitMode = PlayerFitMode.contain;

  String _lastSyncSignature = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    widget.controller.addListener(_onControllerUpdated);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) {
        await _syncAndPlay();
        if (mounted) {
          await AutoLaunchSetupDialog.showIfNeeded(context, widget.controller);
        }
      }
    });
  }

  void _onControllerUpdated() {
    if (!mounted) return;
    final sync = widget.controller.heartbeatData?.playerSync;
    final sig = AppController.buildSyncSignature(sync);
    if (sig != _lastSyncSignature) {
      _lastSyncSignature = sig;
      _applyOrientationIfSpecified();
      _restartTickerIfNeeded();
    }
  }

  void _exitToHome() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => HomeScreen(
            controller: widget.controller,
            autoOpenPlayerOnPair: false,
          ),
        ),
      );
    }
  }

  Future<void> _syncAndPlay() async {
    // Start immediately from locally cached DB data if available (no wait when offline).
    final initialSig =
        AppController.buildSyncSignature(widget.controller.heartbeatData?.playerSync);
    if (initialSig.isNotEmpty && initialSig != _lastSyncSignature) {
      _lastSyncSignature = initialSig;
      _applyOrientationIfSpecified();
      _restartTickerIfNeeded();
    }

    if (widget.controller.autoStartHeartbeat) {
      await widget.controller.ensureHeartbeatRunning(sendImmediately: false);
    }
    final item = _currentCreative;
    final payload = (item != null && item.canReportPlayback)
        ? HeartbeatPlaybackPayload(
            creativeId: item.creativeId!,
            schedulerId: item.schedulerId!,
            event: 'started',
          )
        : null;
    final res = await widget.controller.sendHeartbeatNow(
      silent: true,
      playback: payload,
    );
    if (!mounted) return;
    _activePlaybackLogId = res.data?.playback?.data?.playbackLogId;

    final updatedSig =
        AppController.buildSyncSignature(widget.controller.heartbeatData?.playerSync);
    if (updatedSig != _lastSyncSignature) {
      _lastSyncSignature = updatedSig;
      _applyOrientationIfSpecified();
      _restartTickerIfNeeded();
    }
  }

  Future<void> _reportPlaybackEvent(
    HeartbeatCreativeItem item,
    String event, {
    int? playedSeconds,
  }) async {
    if (!item.canReportPlayback) return;
    final res = await widget.controller.sendHeartbeatNow(
      silent: true,
      playback: HeartbeatPlaybackPayload(
        creativeId: item.creativeId!,
        schedulerId: item.schedulerId!,
        event: event,
        playbackLogId: event == 'started' ? null : _activePlaybackLogId,
        playedSeconds: event == 'started' ? null : playedSeconds,
      ),
    );
    if (event == 'started' && res.isSuccess) {
      _activePlaybackLogId = res.data?.playback?.data?.playbackLogId;
    }
  }

  void _applyOrientationIfSpecified() {
    final orientation =
        widget.controller.heartbeatData?.playerSync?.orientation.toLowerCase() ??
            '';
    if (orientation == 'portrait') {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    } else if (orientation == 'landscape') {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
  }

  HeartbeatCreativeItem? get _currentCreative {
    final items = widget.controller.heartbeatData?.playerSync?.content;
    if (items == null || items.isEmpty) return null;
    return items[_currentIndex % items.length];
  }

  void _restartTickerIfNeeded() {
    _tickTimer?.cancel();
    _tickTimer = null;

    final sync = widget.controller.heartbeatData?.playerSync;
    if (sync == null || sync.isScreenOff || sync.content.isEmpty) {
      return;
    }

    if (_currentIndex >= sync.content.length) {
      _currentIndex = 0;
    }
    _currentLoop = 1;
    _elapsedSeconds = 0;
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final item = _currentCreative;
      if (item == null) return;

      setState(() {
        _elapsedSeconds++;
      });

      final totalItems = sync.content.length;
      if (item.duration > 0 && _elapsedSeconds >= item.duration) {
        final completedSeconds = _elapsedSeconds;
        _reportPlaybackEvent(item, 'completed', playedSeconds: completedSeconds);

        final shouldRepeatSameItem = totalItems == 1 ||
            (!item.playsInLoop && _currentLoop < item.loopCount);
        if (shouldRepeatSameItem) {
          setState(() {
            _currentLoop++;
            _elapsedSeconds = 0;
          });
        } else {
          setState(() {
            _currentIndex = (_currentIndex + 1) % totalItems;
            _currentLoop = 1;
            _elapsedSeconds = 0;
          });
        }

        final next = _currentCreative;
        if (next != null) {
          _reportPlaybackEvent(next, 'started');
        }
      }
    });
  }

  void _toggleHud() {
    setState(() {
      _showHud = !_showHud;
    });
    if (_showHud) {
      _scheduleHudAutoHide();
    } else {
      _hudHideTimer?.cancel();
    }
  }

  void _cycleFitMode() {
    _scheduleHudAutoHide();
    const modes = PlayerFitMode.values;
    setState(() {
      _fitMode = modes[(_fitMode.index + 1) % modes.length];
    });
  }

  void _scheduleHudAutoHide() {
    _hudHideTimer?.cancel();
    _hudHideTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && _showHud) {
        setState(() => _showHud = false);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      widget.controller.refreshNativeHeartbeatStats();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerUpdated);
    _tickTimer?.cancel();
    _hudHideTimer?.cancel();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final sync = widget.controller.heartbeatData?.playerSync;
        final item = _currentCreative;

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) {
              _exitToHome();
            }
          },
          child: CallbackShortcuts(
            bindings: <ShortcutActivator, VoidCallback>{
              const SingleActivator(LogicalKeyboardKey.escape): _exitToHome,
              const SingleActivator(LogicalKeyboardKey.select): _toggleHud,
              const SingleActivator(LogicalKeyboardKey.enter): _toggleHud,
              // Play/pause and next controls disabled per request
              // const SingleActivator(LogicalKeyboardKey.space): () {
              //   _scheduleHudAutoHide();
              //   setState(() => _paused = !_paused);
              // },
              // const SingleActivator(LogicalKeyboardKey.arrowRight): () {
              //   final items = sync?.content;
              //   if (items != null && items.length > 1) {
              //     setState(() {
              //       _currentIndex = (_currentIndex + 1) % items.length;
              //       _elapsedSeconds = 0;
              //     });
              //   }
              // },
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                backgroundColor: Colors.black,
                body: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: _toggleHud,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (sync != null && sync.isScreenOff)
                        _ScreenOffStage(
                          sync: sync,
                          deviceCode: widget.controller.deviceCode,
                          onRefresh: _syncAndPlay,
                        )
                      else if (sync == null || sync.content.isEmpty || item == null)
                        _StandbyStage(
                          deviceCode: widget.controller.deviceCode,
                          screenName: sync?.screenName ?? '',
                          statusMessage: widget.controller.lastHeartbeatMessage
                              .replaceAll(
                                RegExp(
                                  r'player heartbeat',
                                  caseSensitive: false,
                                ),
                                'Live sync',
                              )
                              .replaceAll(
                                RegExp(r'heartbeat', caseSensitive: false),
                                'auto-sync',
                              ),
                          onRefresh: _syncAndPlay,
                        )
                      else
                        _CreativeStage(
                          item: item,
                          contentIndex: _currentIndex,
                          fitMode: _fitMode,
                          localImagePath:
                              widget.controller.cachedMediaPath(item.url),
                          loopSingle: item.playsInLoop ||
                              sync.content.length == 1 ||
                              item.loopCount > 1,
                          onRefresh: _syncAndPlay,
                        ),
                      // Settings and all actions appear only on double tap
                      // if (!_showHud)
                      //   Positioned(
                      //     top: 12,
                      //     right: 12,
                      //     child: SafeArea(
                      //       child: Material(
                      //         color: Colors.black.withValues(alpha: 0.48),
                      //         borderRadius: BorderRadius.circular(999),
                      //         child: IconButton(
                      //           tooltip: 'Settings & Controls',
                      //           icon: const Icon(
                      //             Icons.settings_rounded,
                      //             color: Colors.white70,
                      //             size: 20,
                      //           ),
                      //           onPressed: () {
                      //             _toggleHud();
                      //             _hudHideTimer?.cancel();
                      //             AutoLaunchSetupDialog.showSettings(
                      //               context,
                      //               widget.controller,
                      //             ).then((_) {
                      //               if (mounted) _scheduleHudAutoHide();
                      //             });
                      //           },
                      //         ),
                      //       ),
                      //     ),
                      //   ),
                      if (_showHud)
                        _PlayerHudOverlay(
                          controller: widget.controller,
                          creative: item,
                          elapsedSeconds: _elapsedSeconds,
                          currentLoop: _currentLoop,
                          totalItems: sync?.content.length ?? 0,
                          // paused: _paused,
                          fitMode: _fitMode,
                          onBack: _exitToHome,
                          onSync: () {
                            _scheduleHudAutoHide();
                            _syncAndPlay();
                          },
                          onOpenSettings: () async {
                            _hudHideTimer?.cancel();
                            await AutoLaunchSetupDialog.showSettings(
                              context,
                              widget.controller,
                            );
                            if (mounted) _scheduleHudAutoHide();
                          },
                          onCycleFit: _cycleFitMode,
                          // onTogglePause: () {
                          //   _scheduleHudAutoHide();
                          //   setState(() => _paused = !_paused);
                          // },
                          // onSkip: () {
                          //   _scheduleHudAutoHide();
                          //   final items = sync?.content;
                          //   if (items != null && items.isNotEmpty) {
                          //     setState(() {
                          //       _currentIndex =
                          //           (_currentIndex + 1) % items.length;
                          //       _currentLoop = 1;
                          //       _elapsedSeconds = 0;
                          //     });
                          //     final next = _currentCreative;
                          //     if (next != null) {
                          //       _reportPlaybackEvent(next, 'started');
                          //     }
                          //   }
                          // },
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ScreenOffStage extends StatelessWidget {
  const _ScreenOffStage({
    required this.sync,
    required this.deviceCode,
    required this.onRefresh,
  });

  final HeartbeatPlayerSync sync;
  final String deviceCode;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final isShort = Responsive.isShortViewport(context);
    return Container(
      color: const Color(0xFF0A0A0D),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => RefreshIndicator(
            onRefresh: onRefresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      (constraints.maxHeight - 48).clamp(0, double.infinity),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.power_settings_new_rounded,
                        size: isShort ? 36 : 44,
                        color: AppColors.error,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        sync.screenName.isNotEmpty
                            ? sync.screenName
                            : 'Screen Turned Off',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Device $deviceCode • Status: ${sync.screenStatus.toUpperCase()}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StandbyStage extends StatelessWidget {
  const _StandbyStage({
    required this.deviceCode,
    required this.screenName,
    required this.statusMessage,
    required this.onRefresh,
  });

  final String deviceCode;
  final String screenName;
  final String statusMessage;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final logoSize = Responsive.clampedScale(
      context,
      min: 64,
      max: 112,
      factor: 0.22,
    );

    return Container(
      color: const Color(0xFF0E0E13),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => RefreshIndicator(
            onRefresh: onRefresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      (constraints.maxHeight - 48).clamp(0, double.infinity),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DrPublishLogo(
                        size: logoSize,
                        borderRadius: logoSize * 0.25,
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'dr_publish',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        screenName.isNotEmpty
                            ? '$screenName • $deviceCode'
                            : deviceCode,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (statusMessage.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        StatusPill(label: statusMessage, color: AppColors.info),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CreativeStage extends StatelessWidget {
  const _CreativeStage({
    required this.item,
    required this.contentIndex,
    required this.fitMode,
    required this.loopSingle,
    required this.onRefresh,
    this.localImagePath,
  });

  final HeartbeatCreativeItem item;
  final int contentIndex;
  final PlayerFitMode fitMode;
  final bool loopSingle;
  final String? localImagePath;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    if (item.isPdf &&
        item.url.isNotEmpty &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      return SizedBox.expand(
        key: ValueKey(
          'pdf_${contentIndex}_${item.creativeId}_${item.url}_${fitMode.name}',
        ),
        child: IgnorePointer(
          child: AndroidView(
            viewType: 'com.azista.dr_publish/pdf_view',
            creationParams: <String, dynamic>{
              'url': item.url,
              'durationSeconds': item.duration,
              'loop': loopSingle,
              'fitMode': fitMode.name,
            },
            creationParamsCodec: const StandardMessageCodec(),
          ),
        ),
      );
    }

    if (item.isDocument &&
        item.url.isNotEmpty &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      return SizedBox.expand(
        key: ValueKey(
          'doc_${contentIndex}_${item.creativeId}_${item.url}',
        ),
        child: IgnorePointer(
          child: AndroidView(
            viewType: 'com.azista.dr_publish/document_view',
            creationParams: <String, dynamic>{
              'url': item.url,
              'name': item.name,
              'durationSeconds': item.duration,
            },
            creationParamsCodec: const StandardMessageCodec(),
          ),
        ),
      );
    }

    if (item.isVideo &&
        item.url.isNotEmpty &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      return SizedBox.expand(
        key: ValueKey(
          'video_${contentIndex}_${item.creativeId}_${item.url}_${fitMode.name}',
        ),
        child: IgnorePointer(
          child: AndroidView(
            viewType: 'com.azista.dr_publish/video_view',
            creationParams: <String, dynamic>{
              'url': item.url,
              'loop': loopSingle,
              'fitMode': fitMode.name,
            },
            creationParamsCodec: const StandardMessageCodec(),
          ),
        ),
      );
    }

    if (item.isImage && item.url.isNotEmpty) {
      final hasLocalFile = !kIsWeb &&
          localImagePath != null &&
          localImagePath!.isNotEmpty &&
          File(localImagePath!).existsSync();
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        child: SizedBox.expand(
          key: ValueKey(
            'img_${contentIndex}_${item.creativeId}_${item.url}_${fitMode.name}_$hasLocalFile',
          ),
          child: hasLocalFile
              ? Image.file(
                  File(localImagePath!),
                  fit: fitMode.boxFit,
                  width: double.infinity,
                  height: double.infinity,
                  errorBuilder: (_, _, _) => Image.network(
                    item.url,
                    fit: fitMode.boxFit,
                    width: double.infinity,
                    height: double.infinity,
                    errorBuilder: (_, _, _) => Center(
                      child: Text(
                        'Failed to load ${item.displayName}',
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  ),
                )
              : Image.network(
                  item.url,
                  fit: fitMode.boxFit,
                  width: double.infinity,
                  height: double.infinity,
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return const Center(
                      child: CircularProgressIndicator(color: AppColors.primary),
                    );
                  },
                  errorBuilder: (_, _, _) => Center(
                    child: Text(
                      'Failed to load ${item.displayName}',
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                ),
        ),
      );
    }

    return Container(
      color: const Color(0xFF121218),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => RefreshIndicator(
            onRefresh: onRefresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      (constraints.maxHeight - 56).clamp(0, double.infinity),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const DrPublishLogo(size: 76),
                      const SizedBox(height: 18),
                      Text(
                        item.displayName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${item.type} • ${item.playMode}',
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerHudOverlay extends StatelessWidget {
  const _PlayerHudOverlay({
    required this.controller,
    required this.creative,
    required this.elapsedSeconds,
    required this.currentLoop,
    required this.totalItems,
    // required this.paused,
    required this.fitMode,
    required this.onBack,
    required this.onSync,
    required this.onOpenSettings,
    required this.onCycleFit,
    // required this.onTogglePause,
    // required this.onSkip,
  });

  final AppController controller;
  final HeartbeatCreativeItem? creative;
  final int elapsedSeconds;
  final int currentLoop;
  final int totalItems;
  // final bool paused;
  final PlayerFitMode fitMode;
  final VoidCallback onBack;
  final VoidCallback onSync;
  final VoidCallback onOpenSettings;
  final VoidCallback onCycleFit;
  // final VoidCallback onTogglePause;
  // final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final sync = controller.heartbeatData?.playerSync;
    final total = creative?.duration ?? 0;
    final progress = total > 0 ? (elapsedSeconds / total).clamp(0.0, 1.0) : 0.0;
    final compact = Responsive.isCompact(context);
    final margin = compact ? 10.0 : 16.0;

    return SafeArea(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Container(
                margin: EdgeInsets.all(margin),
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 8 : 14,
                  vertical: compact ? 6 : 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.74),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: onBack,
                      icon: const Icon(Icons.arrow_back_rounded),
                      tooltip: 'Exit Player',
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sync?.screenName.isNotEmpty == true
                                ? sync!.screenName
                                : 'Device ${controller.deviceCode}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            controller.lastHeartbeatMessage.isNotEmpty
                                ? controller.lastHeartbeatMessage
                                    .replaceAll(
                                      RegExp(
                                        r'player heartbeat',
                                        caseSensitive: false,
                                      ),
                                      'Live sync',
                                    )
                                    .replaceAll(
                                      RegExp(
                                        r'heartbeat',
                                        caseSensitive: false,
                                      ),
                                      'auto-sync',
                                    )
                                : 'Auto-sync active',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: onCycleFit,
                      icon: const Icon(Icons.aspect_ratio_rounded, size: 18),
                      label: Text(fitMode.label),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                    ),
                    IconButton(
                      onPressed: onSync,
                      icon: const Icon(Icons.sync_rounded),
                      tooltip: 'Sync Now',
                    ),
                    IconButton(
                      onPressed: onOpenSettings,
                      icon: const Icon(Icons.settings_rounded),
                      tooltip: 'Settings',
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (creative != null)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Container(
                  margin: EdgeInsets.all(margin),
                  padding: EdgeInsets.all(compact ? 10 : 14),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  creative!.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  [
                                    if (creative!.playMode.isNotEmpty)
                                      creative!.playMode,
                                    if (totalItems > 1 && !creative!.playsInLoop)
                                      'Loop $currentLoop/${creative!.loopCount}'
                                    else
                                      creative!.displayLoop,
                                    total > 0
                                        ? '${elapsedSeconds}s / ${total}s'
                                        : '${elapsedSeconds}s',
                                  ].join(' • '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Play/pause and next buttons disabled per request
                          // IconButton(
                          //   onPressed: onTogglePause,
                          //   icon: Icon(
                          //     paused
                          //         ? Icons.play_arrow_rounded
                          //         : Icons.pause_rounded,
                          //   ),
                          //   tooltip: paused ? 'Resume' : 'Pause',
                          // ),
                          // IconButton(
                          //   onPressed: onSkip,
                          //   icon: const Icon(Icons.skip_next_rounded),
                          //   tooltip: 'Next Creative',
                          // ),
                        ],
                      ),
                      if (total > 0) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 4,
                            backgroundColor: AppColors.surfaceElevated,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
