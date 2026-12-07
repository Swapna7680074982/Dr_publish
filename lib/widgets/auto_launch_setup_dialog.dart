import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../state/app_controller.dart';

class AutoLaunchSetupDialog extends StatefulWidget {
  const AutoLaunchSetupDialog({
    super.key,
    required this.controller,
    this.autoCloseOnComplete = false,
  });

  final AppController controller;
  final bool autoCloseOnComplete;

  static Future<void> showIfNeeded(
    BuildContext context,
    AppController controller,
  ) async {
    await controller.refreshNativeHeartbeatStats();
    if (!context.mounted) return;
    if (controller.hasDismissedSettings || !controller.needsAutoLaunchSetup) {
      return;
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AutoLaunchSetupDialog(
        controller: controller,
        autoCloseOnComplete: true,
      ),
    );
  }

  static Future<void> showSettings(
    BuildContext context,
    AppController controller,
  ) async {
    await controller.refreshNativeHeartbeatStats();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => AutoLaunchSetupDialog(
        controller: controller,
        autoCloseOnComplete: false,
      ),
    );
  }

  @override
  State<AutoLaunchSetupDialog> createState() => _AutoLaunchSetupDialogState();
}

class _AutoLaunchSetupDialogState extends State<AutoLaunchSetupDialog>
    with WidgetsBindingObserver {
  bool _autoClosing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.controller.refreshNativeHeartbeatStats();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final allGranted = !ctrl.needsAutoLaunchSetup;
        if (widget.autoCloseOnComplete && allGranted && !_autoClosing) {
          _autoClosing = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          });
        }

        return AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.settings_rounded, color: AppColors.accent),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Player & Auto-Open Settings',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Enable or disable auto-launch, background auto-sync, and system kiosk permissions.',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Auto-Launch on Boot / Unlock',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Open dr_publish automatically when device turns on',
                    style:
                        TextStyle(fontSize: 11, color: AppColors.textSecondary),
                  ),
                  value: ctrl.autoLaunchEnabled,
                  onChanged: ctrl.setAutoLaunchEnabled,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Background Auto-Sync (Every 1 Min)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Keep device status synced every minute even when closed',
                    style:
                        TextStyle(fontSize: 11, color: AppColors.textSecondary),
                  ),
                  value: ctrl.isHeartbeatActive,
                  onChanged: ctrl.isAuthenticated && ctrl.deviceCode.isNotEmpty
                      ? ctrl.setBackgroundHeartbeatEnabled
                      : null,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Prompt Setup on Startup',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  value: !ctrl.hasDismissedSettings,
                  onChanged: (show) => ctrl.setDismissedSettings(!show),
                ),
                const SizedBox(height: 8),
                _PermissionTile(
                  title: 'Default Home App',
                  subtitle: 'Opens dr_publish directly on boot & home press',
                  granted: ctrl.isDefaultLauncher,
                  onEnable: ctrl.openHomeSettings,
                  onDisable: ctrl.openHomeSettings,
                ),
                const SizedBox(height: 10),
                _PermissionTile(
                  title: 'Display Over Other Apps',
                  subtitle: 'Allows background auto-launch on Android 10+',
                  granted: ctrl.canDrawOverlays,
                  onEnable: ctrl.openOverlaySettings,
                  onDisable: ctrl.openOverlaySettings,
                ),
                const SizedBox(height: 10),
                _PermissionTile(
                  title: 'Unrestricted Battery',
                  subtitle: 'Prevents OS from stopping 1-minute auto-sync',
                  granted: ctrl.batteryOptimizationIgnored,
                  onEnable: ctrl.requestIgnoreBatteryOptimization,
                  onDisable: ctrl.openBatteryAppSettings,
                ),
              ],
            ),
          ),
          actions: [
            if (!ctrl.hasDismissedSettings)
              TextButton(
                onPressed: () async {
                  await ctrl.setDismissedSettings(true);
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text('Not Now'),
              ),
            FilledButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: Text(allGranted ? 'Done' : 'Close'),
            ),
          ],
        );
      },
    );
  }
}

class _PermissionTile extends StatelessWidget {
  const _PermissionTile({
    required this.title,
    required this.subtitle,
    required this.granted,
    required this.onEnable,
    required this.onDisable,
  });

  final String title;
  final String subtitle;
  final bool granted;
  final VoidCallback onEnable;
  final VoidCallback onDisable;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: granted
              ? AppColors.success.withValues(alpha: 0.45)
              : AppColors.cardBorder,
        ),
      ),
      child: Row(
        children: [
          Icon(
            granted ? Icons.check_circle_rounded : Icons.pending_outlined,
            color: granted ? AppColors.success : AppColors.warning,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: granted ? onDisable : onEnable,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              foregroundColor: granted ? AppColors.error : AppColors.textPrimary,
              side: BorderSide(
                color: granted
                    ? AppColors.error.withValues(alpha: 0.5)
                    : AppColors.cardBorder,
              ),
            ),
            child: Text(
              granted ? 'Disable' : 'Allow',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
