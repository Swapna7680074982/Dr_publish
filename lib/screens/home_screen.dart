import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/responsive.dart';
import '../models/api_response.dart';
import '../state/app_controller.dart';
import '../widgets/dr_publish_logo.dart';
import 'login_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final TextEditingController _deviceCodeController;

  @override
  void initState() {
    super.initState();
    _deviceCodeController =
        TextEditingController(text: widget.controller.deviceCode);
    if (!widget.controller.isInitialized) {
      widget.controller.initialize().then((_) {
        if (mounted &&
            _deviceCodeController.text.isEmpty &&
            widget.controller.deviceCode.isNotEmpty) {
          _deviceCodeController.text = widget.controller.deviceCode;
        }
      });
    }
  }

  @override
  void dispose() {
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

  Future<void> _refreshAll() async {
    await widget.controller.refreshDeviceInfo();
    if (_deviceCodeController.text.trim().isEmpty &&
        widget.controller.deviceCode.isNotEmpty) {
      _deviceCodeController.text = widget.controller.deviceCode;
    }
    final code = _deviceCodeController.text.trim().toUpperCase();
    if (widget.controller.deviceId != null && code.isNotEmpty) {
      await _registerDevice();
    } else {
      _showSnack('Device info refreshed.');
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
            'Sign out of this account and clear stored session & device tokens?',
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
            } else {
              _showSnack(
                'Hardware device ID unavailable on this platform.',
                isError: true,
              );
            }
          },
          onRegister: _registerDevice,
        );

        final logSection = _ApiLogSection(
          apiLogs: ctrl.apiLogs,
          onClear: ctrl.clearLogs,
          onCopied: () => _showSnack('API response copied'),
        );

        return DefaultTabController(
          length: 2,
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
                  tooltip: 'Refresh',
                  onPressed: ctrl.isBusy ? null : _refreshAll,
                  icon: const Icon(Icons.refresh_rounded),
                ),
                // Commented out API Settings button per request
                // IconButton(
                //   tooltip: 'API Settings',
                //   onPressed: _openEndpointSettings,
                //   icon: const Icon(Icons.tune_rounded),
                // ),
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
                                      child: deviceCard,
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      flex: 5,
                                      child: logSection,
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
                            indicatorSize: TabBarIndicatorSize.tab,
                            dividerColor: Colors.transparent,
                            indicator: BoxDecoration(
                              gradient: AppColors.buttonGradient,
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
                              Tab(text: 'Logs'),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: TabBarView(
                          children: [
                            // Tab 1: Device & Account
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
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Tab 2: API Response Logs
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
                gradient: AppColors.buttonGradient,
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
                // const SizedBox(height: 3),
                // Text(
                //   'Account #${controller.accountId}',
                //   style: const TextStyle(
                //     fontSize: 12,
                //     color: AppColors.textSecondary,
                //   ),
                // ),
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
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Device Code',
                hintText: 'Enter or detect device code',
                prefixIcon: const Icon(Icons.qr_code_rounded),
                suffixIcon: IconButton(
                  tooltip: 'Detect Device ID',
                  onPressed: controller.isBusy ? null : onDetectHardwareCode,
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
                if (info != null && info.displayAppVersion.isNotEmpty)
                  _MetricChip(label: 'App', value: 'v${info.displayAppVersion}'),
              ],
            ),
            if (controller.deviceId != null) ...[
              const SizedBox(height: 12),
              Text(
                'Registered Device ID: ${controller.deviceId} • Code: ${controller.deviceCode}'
                '${controller.lastRegisterMessage.isNotEmpty ? ' • ${controller.lastRegisterMessage}' : ''}',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 14),
            GradientActionButton(
              label: 'Register Device',
              icon: Icons.link_rounded,
              isLoading: controller.isBusy,
              onPressed: onRegister,
            ),
          ],
        ),
      ),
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
    required this.apiLogs,
    required this.onClear,
    required this.onCopied,
  });

  final List<ApiLogEntry> apiLogs;
  final VoidCallback onClear;
  final VoidCallback onCopied;

  String _formatJson(String raw) {
    if (raw.trim().isEmpty) return '';
    try {
      final decoded = jsonDecode(raw);
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return raw;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.http_rounded,
                  color: AppColors.accent,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'API Responses (${apiLogs.length})',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (apiLogs.isNotEmpty)
                  TextButton(
                    onPressed: onClear,
                    child: const Text('Clear'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (apiLogs.isEmpty)
              const Text(
                'No API calls logged yet. Login or register a device to inspect API responses.',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              )
            else
              ...apiLogs.take(20).map((entry) {
                final color = entry.success ? AppColors.success : AppColors.error;
                final hh = entry.timestamp.hour.toString().padLeft(2, '0');
                final mm = entry.timestamp.minute.toString().padLeft(2, '0');
                final ss = entry.timestamp.second.toString().padLeft(2, '0');
                final formattedResp = _formatJson(entry.rawResponse);
                final displayBody =
                    formattedResp.isNotEmpty ? formattedResp : entry.message;

                return Container(
                  margin: const EdgeInsets.only(top: 10),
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
                          StatusPill(
                            label: entry.httpStatusCode != null
                                ? 'HTTP ${entry.httpStatusCode}'
                                : (entry.success ? 'OK' : 'ERR'),
                            color: color,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              entry.endpointPath,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            '${entry.durationMs}ms',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textMuted,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy response',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.copy_rounded, size: 16),
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: displayBody),
                              );
                              onCopied();
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '[$hh:$mm:$ss] Req: ${jsonEncode(entry.requestBody)}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: SelectableText(
                          displayBody,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
