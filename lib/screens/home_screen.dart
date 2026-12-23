import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/date_formatters.dart';
import '../core/utils/responsive.dart';
import '../models/api_response.dart';
import '../models/heartbeat_models.dart';
import '../models/playback_log_models.dart';
import '../state/app_controller.dart';
import '../widgets/auto_launch_setup_dialog.dart';
import '../widgets/dr_publish_logo.dart';
import 'login_screen.dart';
import 'player_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    this.autoOpenPlayerOnPair = true,
  });

  final AppController controller;
  final bool autoOpenPlayerOnPair;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late final TextEditingController _deviceCodeController;
  late final TabController _tabController;
  bool _autoNavigatedToPlayer = false;
  bool _syncInFlight = false;
  bool _autoRegisterInFlight = false;
  String? _lastAutoRegisteredCode;
  DateTime? _lastAutoSyncAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _deviceCodeController =
        TextEditingController(text: widget.controller.deviceCode);
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(_onTabChanged);
    widget.controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!widget.controller.isInitialized) {
        await widget.controller.initialize();
      }
      if (!mounted) return;
      await _autoSyncDeviceScreen(force: true);
      if (!mounted) return;
      if (widget.controller.isAuthenticated &&
          widget.controller.deviceCode.isNotEmpty &&
          MediaQuery.of(context).size.width >= 900) {
        await widget.controller.fetchPlaybackLogs();
      }
      if (!mounted) return;
      _checkAutoOpenPlayer();
      if (mounted && !_autoNavigatedToPlayer) {
        await AutoLaunchSetupDialog.showIfNeeded(context, widget.controller);
      }
    });
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    if (_tabController.index == 0) {
      _autoSyncDeviceScreen();
    } else if (_tabController.index == 2) {
      widget.controller.fetchPlaybackLogs();
    }
  }

  Future<void> _autoSyncDeviceScreen({bool force = false}) async {
    if (!mounted || _syncInFlight) return;
    final now = DateTime.now();
    if (!force &&
        _lastAutoSyncAt != null &&
        now.difference(_lastAutoSyncAt!) < const Duration(seconds: 3)) {
      return;
    }
    _syncInFlight = true;
    _lastAutoSyncAt = now;
    try {
      await widget.controller.refreshDeviceInfo();
      if (!mounted) return;
      if (_deviceCodeController.text.trim().isEmpty &&
          widget.controller.deviceCode.isNotEmpty) {
        _deviceCodeController.text = widget.controller.deviceCode;
      }
      if (widget.controller.isAuthenticated &&
          widget.controller.deviceCode.isNotEmpty) {
        await _autoRegisterIfNeeded();
        if (!mounted) return;
        if (widget.controller.autoStartHeartbeat) {
          await widget.controller.ensureHeartbeatRunning(sendImmediately: false);
        }
        await widget.controller.sendHeartbeatNow(silent: true);
      }
    } finally {
      _syncInFlight = false;
    }
  }

  Future<void> _autoRegisterIfNeeded({bool force = false}) async {
    final ctrl = widget.controller;
    if (_autoRegisterInFlight || !ctrl.isAuthenticated || ctrl.isDevicePaired) {
      return;
    }
    final code = ctrl.deviceCode.trim().toUpperCase();
    if (code.isEmpty) return;

    final alreadyPending = ctrl.pairingStatus.toLowerCase().trim() == 'pending';
    final sameCodeAttempted = _lastAutoRegisteredCode == code;
    if (!force && (alreadyPending || sameCodeAttempted)) {
      return;
    }

    _autoRegisterInFlight = true;
    _lastAutoRegisteredCode = code;
    try {
      await ctrl.registerDevice(code);
    } finally {
      _autoRegisterInFlight = false;
    }
  }

  void _onControllerChanged() {
    _checkAutoOpenPlayer();
  }

  void _checkAutoOpenPlayer() {
    if (!mounted || _autoNavigatedToPlayer || !widget.autoOpenPlayerOnPair) {
      return;
    }
    if (widget.controller.isDevicePaired) {
      _autoNavigatedToPlayer = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PlayerScreen(controller: widget.controller),
          ),
        ).then((_) {
          if (mounted) {
            _autoSyncDeviceScreen(force: true);
          }
        });
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _autoSyncDeviceScreen();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    widget.controller.removeListener(_onControllerChanged);
    _deviceCodeController.dispose();
    super.dispose();
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(
            color: isError ? AppColors.error : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Future<void> _registerDevice() async {
    final code = _deviceCodeController.text.trim().toUpperCase();
    if (code.isEmpty) {
      _showSnack('Please enter a device code.', isError: true);
      return;
    }
    _deviceCodeController.text = code;
    final res = await widget.controller.registerDevice(code);
    _showSnack(
      res.message.isNotEmpty
          ? res.message
          : (res.isSuccess ? 'Device registered' : 'Registration failed'),
      isError: !res.isSuccess,
    );
  }

  Future<void> _sendHeartbeatNow() async {
    final code = _deviceCodeController.text.trim().toUpperCase();
    if (code.isNotEmpty && code != widget.controller.deviceCode) {
      await widget.controller.setLocalDeviceCode(code);
    }
    if (widget.controller.autoStartHeartbeat) {
      await widget.controller.ensureHeartbeatRunning(sendImmediately: false);
    }
    final res = await widget.controller.sendHeartbeatNow();
    final snackMsg = res.message
        .replaceAll(RegExp(r'player heartbeat', caseSensitive: false), 'Live sync')
        .replaceAll(RegExp(r'heartbeat', caseSensitive: false), 'auto-sync');
    _showSnack(
      snackMsg.isNotEmpty
          ? snackMsg
          : (res.isSuccess ? 'Sync complete' : 'Sync failed'),
      isError: !res.isSuccess,
    );
  }

  Future<void> _refreshAll() async {
    await widget.controller.refreshDeviceInfo();
    if (_deviceCodeController.text.trim().isEmpty &&
        widget.controller.deviceCode.isNotEmpty) {
      _deviceCodeController.text = widget.controller.deviceCode;
    }
    if (widget.controller.deviceCode.isNotEmpty) {
      await _autoRegisterIfNeeded(force: true);
      await _sendHeartbeatNow();
      await widget.controller.fetchPlaybackLogs();
    } else {
      _showSnack('Device info refreshed.');
    }
  }

  Future<void> _launchPlayer() async {
    final code = _deviceCodeController.text.trim().toUpperCase();
    if (code.isEmpty) {
      _showSnack('Enter or register a device code first.', isError: true);
      return;
    }
    if (code != widget.controller.deviceCode) {
      await widget.controller.setLocalDeviceCode(code);
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(controller: widget.controller),
      ),
    );
    if (mounted) {
      await _autoSyncDeviceScreen(force: true);
    }
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Sign Out'),
        content: const SingleChildScrollView(
          child: Text(
            'Sign out of this account, stop background auto-sync, and clear stored session tokens?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.logout();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => LoginScreen(controller: widget.controller),
        ),
        (_) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final padding = Responsive.pagePadding(context);

        final deviceCard = _DeviceRegistrationCard(
          controller: ctrl,
          deviceCodeController: _deviceCodeController,
          onDetectHardwareCode: () async {
            final detected = await ctrl.detectHardwareDeviceCode();
            if (detected.isNotEmpty) {
              _deviceCodeController.text = detected;
              _showSnack('Detected device code: $detected');
              await _autoRegisterIfNeeded(force: true);
            } else {
              _showSnack(
                'Hardware device ID unavailable on this platform.',
                isError: true,
              );
            }
          },
          onRegister: _registerDevice,
        );

        final heartbeatCard = _SyncStatusCard(
          controller: ctrl,
          onSendNow: _sendHeartbeatNow,
        );

        final contentSection = _PlayerSyncSection(
          controller: ctrl,
          onSyncNow: _sendHeartbeatNow,
          onLaunchPlayer: _launchPlayer,
        );

        final logSection = _ApiLogSection(
          controller: ctrl,
          onRefreshLogs: () => ctrl.fetchPlaybackLogs(force: true),
          onLoadMoreLogs: ctrl.loadMorePlaybackLogs,
        );

        return PopScope(
          canPop: !ctrl.isDefaultLauncher || Navigator.of(context).canPop(),
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && ctrl.isDefaultLauncher) {
              _showSnack(
                'dr_publish is your Default Home App. Use Settings to switch.',
              );
            }
          },
          child: Scaffold(
            appBar: AppBar(
              titleSpacing: 16,
              title: const Row(
                children: [
                  DrPublishLogo(size: 36, borderRadius: 10),
                  SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'dr_publish',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Screen Controller',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Settings',
                  onPressed: () =>
                      AutoLaunchSetupDialog.showSettings(context, ctrl),
                  icon: const Icon(Icons.settings_rounded),
                ),
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: ctrl.isBusy ? null : _refreshAll,
                  icon: const Icon(Icons.refresh_rounded),
                ),
                IconButton(
                  tooltip: 'Sign Out',
                  onPressed: _confirmLogout,
                  icon: const Icon(Icons.logout_rounded),
                ),
                const SizedBox(width: 4),
              ],
            ),
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 900;
                  if (isWide) {
                    return RefreshIndicator(
                      onRefresh: _refreshAll,
                      child: SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: padding,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1180),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _AccountSummaryCard(controller: ctrl),
                                const SizedBox(height: 16),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      flex: 5,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          deviceCard,
                                          const SizedBox(height: 16),
                                          heartbeatCard,
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      flex: 5,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          contentSection,
                                          const SizedBox(height: 16),
                                          logSection,
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 24),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }

                  return Column(
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          padding.left,
                          8,
                          padding.right,
                          8,
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.cardBorder),
                          ),
                          padding: const EdgeInsets.all(4),
                          child: TabBar(
                            controller: _tabController,
                            indicatorSize: TabBarIndicatorSize.tab,
                            dividerColor: Colors.transparent,
                            indicator: BoxDecoration(
                              color: AppColors.primaryDark,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            labelColor: Colors.white,
                            unselectedLabelColor: AppColors.textSecondary,
                            labelStyle: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                            tabs: const [
                              Tab(text: 'Device'),
                              Tab(text: 'Content'),
                              Tab(text: 'Logs'),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: TabBarView(
                          controller: _tabController,
                          children: [
                            // Tab 1: Device & Heartbeat
                            RefreshIndicator(
                              onRefresh: _refreshAll,
                              child: SingleChildScrollView(
                                physics:
                                    const AlwaysScrollableScrollPhysics(),
                                padding: padding,
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 640),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        _AccountSummaryCard(controller: ctrl),
                                        const SizedBox(height: 16),
                                        deviceCard,
                                        const SizedBox(height: 16),
                                        heartbeatCard,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Tab 2: Player Sync & Content
                            RefreshIndicator(
                              onRefresh: _refreshAll,
                              child: SingleChildScrollView(
                                physics:
                                    const AlwaysScrollableScrollPhysics(),
                                padding: padding,
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 640),
                                    child: contentSection,
                                  ),
                                ),
                              ),
                            ),
                            // Tab 3: API Response Logs
                            RefreshIndicator(
                              onRefresh: _refreshAll,
                              child: SingleChildScrollView(
                                physics:
                                    const AlwaysScrollableScrollPhysics(),
                                padding: padding,
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 640),
                                    child: logSection,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AccountSummaryCard extends StatelessWidget {
  const _AccountSummaryCard({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 300;
            final avatar = Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.primaryDark,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Center(
                child: Text(
                  controller.username.isNotEmpty
                      ? controller.username[0].toUpperCase()
                      : 'U',
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            );

            final info = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (controller.username.isNotEmpty)
                  Text(
                    controller.username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                // Commented out Account & Token details below name per request
              ],
            );

            const pill = StatusPill(
              label: 'Online',
              color: AppColors.success,
              icon: Icons.verified_user_outlined,
            );

            if (narrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      avatar,
                      const SizedBox(width: 12),
                      Expanded(child: info),
                    ],
                  ),
                  const SizedBox(height: 10),
                  pill,
                ],
              );
            }

            return Row(
              children: [
                avatar,
                const SizedBox(width: 14),
                Expanded(child: info),
                const SizedBox(width: 10),
                pill,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DeviceRegistrationCard extends StatelessWidget {
  const _DeviceRegistrationCard({
    required this.controller,
    required this.deviceCodeController,
    required this.onDetectHardwareCode,
    required this.onRegister,
  });

  final AppController controller;
  final TextEditingController deviceCodeController;
  final VoidCallback onDetectHardwareCode;
  final VoidCallback onRegister;

  @override
  Widget build(BuildContext context) {
    final pairing = controller.pairingStatus.toLowerCase();
    final Color pairingColor;
    if (pairing == 'paired') {
      pairingColor = AppColors.success;
    } else if (pairing == 'pending') {
      pairingColor = AppColors.warning;
    } else {
      pairingColor = AppColors.textMuted;
    }

    final media = MediaQuery.of(context);
    final pxW = (media.size.width * media.devicePixelRatio).round();
    final pxH = (media.size.height * media.devicePixelRatio).round();
    final info = controller.deviceInfo;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.tv_rounded, color: AppColors.accent, size: 22),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Device Registration & Pairing',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                StatusPill(
                  label: controller.pairingStatus.isNotEmpty
                      ? controller.pairingStatus.toUpperCase()
                      : 'UNREGISTERED',
                  color: pairingColor,
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: deviceCodeController,
              readOnly: controller.isDevicePaired,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (!controller.isDevicePaired && !controller.isBusy) {
                  onRegister();
                }
              },
              decoration: InputDecoration(
                labelText: 'Device Code',
                hintText: 'Enter or detect device code',
                prefixIcon: const Icon(Icons.qr_code_rounded),
                suffixIcon: controller.isDevicePaired
                    ? null
                    : IconButton(
                        tooltip: 'Detect Device ID',
                        onPressed:
                            controller.isBusy ? null : onDetectHardwareCode,
                        icon: const Icon(Icons.perm_device_info_rounded),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                if (info != null && info.displayModel.isNotEmpty)
                  _MetricChip(label: 'Device', value: info.displayModel),
                if (info != null && info.displayOs.isNotEmpty)
                  _MetricChip(label: 'OS', value: info.displayOs),
                _MetricChip(label: 'Display', value: '${pxW}x$pxH px'),
              ],
            ),
            if (!controller.isDevicePaired) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  if (controller.isBusy) ...[
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ] else ...[
                    Icon(
                      pairing == 'pending'
                          ? Icons.hourglass_top_rounded
                          : Icons.autorenew_rounded,
                      size: 16,
                      color: pairing == 'pending'
                          ? AppColors.warning
                          : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      controller.isBusy
                          ? 'Registering device automatically...'
                          : (pairing == 'pending'
                              ? 'Registered automatically — waiting for CMS pairing.'
                              : (controller.lastRegisterMessage.isNotEmpty
                                  ? controller.lastRegisterMessage
                                  : 'Device registers automatically when online.')),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SyncStatusCard extends StatelessWidget {
  const _SyncStatusCard({
    required this.controller,
    required this.onSendNow,
  });

  final AppController controller;
  final VoidCallback onSendNow;

  @override
  Widget build(BuildContext context) {
    final hb = controller.heartbeatData;
    final deviceStatus = hb?.device?.deviceStatus ?? '';
    final lastSeen = hb?.device?.lastSeen ??
        controller.nativeHeartbeatStats['lastAt'] ??
        '';
    final nativeCount = controller.nativeHeartbeatStats['count'] ?? '0';
    final active = controller.isHeartbeatActive;
    final rawStatusMsg = controller.lastHeartbeatMessage.trim();
    final statusMsg = rawStatusMsg
        .replaceAll(RegExp(r'player heartbeat', caseSensitive: false), 'Live sync')
        .replaceAll(RegExp(r'heartbeat', caseSensitive: false), 'auto-sync');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.sync_rounded,
                  color: AppColors.accent,
                  size: 22,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Auto Sync Status',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Sync Now',
                  onPressed: controller.isBusy ? null : onSendNow,
                  icon: const Icon(Icons.refresh_rounded),
                ),
                StatusPill(
                  label: active ? 'ACTIVE (1M)' : 'IDLE',
                  color: active ? AppColors.success : AppColors.textMuted,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                if (deviceStatus.isNotEmpty)
                  _MetricChip(
                    label: 'Device Status',
                    value: deviceStatus.toUpperCase(),
                  ),
                if (lastSeen.isNotEmpty)
                  _MetricChip(
                    label: 'Last Seen',
                    value: AppDateFormat.formatDateTimeString(lastSeen),
                  ),
                _MetricChip(label: 'Sync Count', value: nativeCount),
              ],
            ),
            if (statusMsg.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                statusMsg,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PlayerSyncSection extends StatelessWidget {
  const _PlayerSyncSection({
    required this.controller,
    required this.onSyncNow,
    required this.onLaunchPlayer,
  });

  final AppController controller;
  final VoidCallback onSyncNow;
  final VoidCallback onLaunchPlayer;

  @override
  Widget build(BuildContext context) {
    final sync = controller.heartbeatData?.playerSync;
    final items = sync?.content ?? const <HeartbeatCreativeItem>[];
    final isOff = sync?.isScreenOff ?? false;
    final statusColor = sync == null
        ? AppColors.textMuted
        : (isOff ? AppColors.error : AppColors.success);
    final statusLabel = sync == null
        ? 'NOT SYNCED'
        : (sync.screenStatus.isNotEmpty
            ? 'SCREEN ${sync.screenStatus.toUpperCase()}'
            : (isOff ? 'SCREEN OFF' : 'READY'));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.monitor_heart_outlined,
                      color: AppColors.accent,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Player Sync & Schedule',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Sync Now',
                      onPressed: controller.isBusy ? null : onSyncNow,
                      icon: const Icon(Icons.sync_rounded),
                    ),
                    StatusPill(label: statusLabel, color: statusColor),
                  ],
                ),
                const SizedBox(height: 12),
                if (sync != null) ...[
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      if (sync.screenName.isNotEmpty || sync.screenId != null)
                        _MetricChip(
                          label: 'Screen',
                          value: sync.screenName.isNotEmpty
                              ? '${sync.screenName} (#${sync.screenId ?? ''})'
                              : '#${sync.screenId}',
                        ),
                      if (sync.orientation.isNotEmpty)
                        _MetricChip(
                          label: 'Orientation',
                          value: sync.orientation.toUpperCase(),
                        ),
                      if (sync.mode.isNotEmpty)
                        _MetricChip(
                          label: 'Mode',
                          value: sync.mode.toUpperCase(),
                        ),
                      _MetricChip(
                        label: 'Creatives',
                        value: '${items.length}',
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ] else ...[
                  const Text(
                    'Tap sync above or pull down to sync and fetch assigned screen schedule.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                GradientActionButton(
                  label: 'Start Player',
                  icon: Icons.play_arrow_rounded,
                  onPressed: onLaunchPlayer,
                ),
              ],
            ),
          ),
        ),
        if (sync != null) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.queue_play_next_rounded,
                        color: AppColors.accent,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Scheduled Creatives (${items.length})',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (items.isEmpty)
                    Text(
                      isOff
                          ? 'Screen is currently turned off from CMS.'
                          : 'No creatives scheduled.',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    )
                  else
                    ...items.map(
                      (item) => Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: AppColors.background,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                item.isPdf
                                    ? Icons.picture_as_pdf_rounded
                                    : (item.isDocument
                                        ? Icons.description_rounded
                                        : (item.isVideo
                                            ? Icons.videocam_outlined
                                            : Icons.image_outlined)),
                                color: AppColors.accent,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    [
                                      if (item.playlistName.isNotEmpty)
                                        'Playlist ${item.playlistName}',
                                      if (item.playMode.isNotEmpty)
                                        item.playMode,
                                      if (item.duration > 0) '${item.duration}s',
                                      item.displayLoop,
                                    ].join(' • '),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            StatusPill(
                              label: item.type.toUpperCase(),
                              color: AppColors.info,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ApiLogSection extends StatelessWidget {
  const _ApiLogSection({
    required this.controller,
    required this.onRefreshLogs,
    required this.onLoadMoreLogs,
  });

  final AppController controller;
  final Future<void> Function() onRefreshLogs;
  final Future<void> Function() onLoadMoreLogs;

  _ParsedApiSummary? _parseSummary(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      final map = JsonParse.asMap(decoded);
      if (map == null) return null;
      final message = JsonParse.asString(map['message']);
      final hb = HeartbeatResponseData.tryFromDynamic(map['data']);
      return _ParsedApiSummary(message: message, heartbeat: hb);
    } catch (_) {
      return null;
    }
  }

  String _cleanMessage(String raw) {
    return raw
        .replaceAll(RegExp(r'player heartbeat', caseSensitive: false), 'Live sync')
        .replaceAll(RegExp(r'heartbeat', caseSensitive: false), 'auto-sync')
        .trim();
  }

  Color _playbackStatusColor(String status) {
    switch (status.toLowerCase().trim()) {
      case 'completed':
        return AppColors.success;
      case 'failed':
      case 'error':
        return AppColors.error;
      case 'started':
        return AppColors.info;
      default:
        return AppColors.warning;
    }
  }

  Future<void> _pickPlaybackLogDate(
    BuildContext context,
    AppController controller,
  ) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: controller.selectedPlaybackLogDate ?? now,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 2, 12, 31),
    );
    if (picked != null) {
      await controller.setPlaybackLogDate(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final nativeStats = controller.nativeHeartbeatStats;
    final nativeBody = nativeStats['body'] ?? '';
    final nativeAt = nativeStats['lastAt'] ?? '';
    final nativeParsed = _parseSummary(nativeBody);
    final nativeHb = nativeParsed?.heartbeat;
    final nativeOk = nativeStats['status'] == 'ok';
    final nativeEnabled = nativeStats['enabled'] == 'true';
    final statusLabel = nativeBody.isNotEmpty
        ? (nativeOk ? 'Synced' : 'Failed')
        : (nativeEnabled ? 'Active' : 'Waiting');
    final statusColor = nativeBody.isNotEmpty
        ? (nativeOk ? AppColors.success : AppColors.error)
        : (nativeEnabled ? AppColors.success : AppColors.textMuted);
    final cleanMsg = nativeParsed != null && nativeParsed.message.isNotEmpty
        ? _cleanMessage(nativeParsed.message)
        : '';

    final logsData = controller.playbackLogsData;
    final logs = controller.playbackLogs;
    final selectedDate = controller.selectedPlaybackLogDate;
    final selectedDateDisplay = selectedDate == null
        ? null
        : AppDateFormat.formatDate(selectedDate);
    final hasDateFilter = controller.hasPlaybackLogDateFilter;
    final isLoading = controller.isLoadingPlaybackLogs;
    final isLoadingMore = controller.isLoadingMorePlaybackLogs;
    final hasMore = controller.hasMorePlaybackLogs;
    final error = controller.playbackLogsError;
    final fetchedAt = controller.lastPlaybackLogsFetchedAt;
    final formattedFetchedAt =
        fetchedAt == null ? '' : AppDateFormat.formatTime(fetchedAt);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.sync_lock_rounded,
                      color: AppColors.accent,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Background Sync',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      label: statusLabel,
                      color: statusColor,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (nativeBody.isEmpty) ...[
                  const Text(
                    'Background auto-sync runs automatically every 1 minute to keep this screen connected.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                ] else ...[
                  if (cleanMsg.isNotEmpty) ...[
                    Text(
                      cleanMsg,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (nativeHb != null) ...[
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        if (nativeHb.device?.deviceStatus.isNotEmpty == true)
                          _MetricChip(
                            label: 'Device',
                            value: nativeHb.device!.deviceStatus.toUpperCase(),
                          ),
                        if (nativeHb.playerSync?.screenName.isNotEmpty == true)
                          _MetricChip(
                            label: 'Screen',
                            value: nativeHb.playerSync!.screenName,
                          ),
                        if (nativeHb.playerSync?.orientation.isNotEmpty == true)
                          _MetricChip(
                            label: 'Orientation',
                            value:
                                nativeHb.playerSync!.orientation.toUpperCase(),
                          ),
                        if (nativeHb.playerSync != null)
                          _MetricChip(
                            label: 'Media',
                            value: nativeHb.playerSync!.content.isNotEmpty
                                ? nativeHb.playerSync!.content.first.displayName
                                : 'None',
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
                Text(
                  nativeAt.isNotEmpty
                      ? 'Last run: ${AppDateFormat.formatDateTimeString(nativeAt)} • Total runs: ${nativeStats['count'] ?? '0'}'
                      : 'Total runs: ${nativeStats['count'] ?? '0'}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.history_rounded,
                      color: AppColors.accent,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Playback Logs',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh Playback Logs',
                      onPressed: isLoading ? null : onRefreshLogs,
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: isLoading
                          ? null
                          : () => _pickPlaybackLogDate(context, controller),
                      icon: const Icon(
                        Icons.calendar_today_rounded,
                        size: 16,
                      ),
                      label: Text(selectedDateDisplay ?? 'All Dates'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.cardBorder),
                        backgroundColor: AppColors.surfaceElevated,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                    ),
                    if (hasDateFilter)
                      TextButton(
                        onPressed: isLoading
                            ? null
                            : () => controller.setPlaybackLogDate(null),
                        child: const Text('Clear'),
                      ),
                  ],
                ),
                if (isLoading && logs.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const ClipRRect(
                    borderRadius: BorderRadius.all(Radius.circular(999)),
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      backgroundColor: AppColors.surfaceElevated,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        AppColors.primary,
                      ),
                    ),
                  ),
                ],
                if (logsData != null) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      if (logsData.deviceCode.isNotEmpty)
                        _MetricChip(
                          label: 'Device Code',
                          value: logsData.deviceCode,
                        ),
                      if (logsData.deviceId != null)
                        _MetricChip(
                          label: 'Device ID',
                          value: '${logsData.deviceId}',
                        ),
                    ],
                  ),
                  if (formattedFetchedAt.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Fetched from server at $formattedFetchedAt',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ],
                if (error != null && error.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.error.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          color: AppColors.error,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            error,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: isLoading ? null : onRefreshLogs,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                if (isLoading && logs.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: AppColors.primary,
                            ),
                          ),
                          SizedBox(height: 10),
                          Text(
                            'Loading playback logs...',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (logs.isEmpty)
                  Text(
                    selectedDateDisplay != null
                        ? 'No playback logs found for $selectedDateDisplay.'
                        : 'No playback logs returned by server for this device.',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  )
                else ...[
                  ...logs.map(
                    (log) => _PlaybackLogTile(
                      log: log,
                      statusColor: _playbackStatusColor(log.status),
                    ),
                  ),
                  if (!hasDateFilter && (hasMore || isLoadingMore)) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: isLoadingMore ? null : onLoadMoreLogs,
                        icon: isLoadingMore
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.primary,
                                ),
                              )
                            : const Icon(Icons.expand_more_rounded, size: 18),
                        label: Text(
                          isLoadingMore ? 'Loading more...' : 'Load More',
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          side: const BorderSide(color: AppColors.cardBorder),
                          backgroundColor: AppColors.surfaceElevated,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PlaybackLogTile extends StatelessWidget {
  const _PlaybackLogTile({
    required this.log,
    required this.statusColor,
  });

  final PlaybackLogRecord log;
  final Color statusColor;

  @override
  Widget build(BuildContext context) {
    final statusText =
        log.status.isNotEmpty ? log.status.toUpperCase() : 'UNKNOWN';
    final title = log.playbackLogId != null
        ? 'Log ${log.playbackLogId}'
        : 'Playback Log';
    final metaParts = <String>[
      if (log.creativeId != null) 'Creative ${log.creativeId}',
      if (log.screenId != null) 'Screen ${log.screenId}',
      if (log.schedulerId != null) 'Scheduler ${log.schedulerId}',
      '${log.playedSeconds}s',
    ];
    final completed = log.completedOn?.trim() ?? '';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(label: statusText, color: statusColor),
            ],
          ),
          if (metaParts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              metaParts.join(' • '),
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (log.startedOn.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Started: ${AppDateFormat.formatDateTimeString(log.startedOn)}',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textMuted,
              ),
            ),
          ],
          if (completed.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Completed: ${AppDateFormat.formatDateTimeString(completed)}',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ParsedApiSummary {
  const _ParsedApiSummary({
    required this.message,
    this.heartbeat,
  });

  final String message;
  final HeartbeatResponseData? heartbeat;
}
