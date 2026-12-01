import 'package:flutter/material.dart';

import '../core/constants/api_constants.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/responsive.dart';
import '../state/app_controller.dart';
import '../widgets/dr_publish_logo.dart';
import 'login_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key, required this.controller});

  final AppController controller;

  Future<void> _onGetStarted(BuildContext context) async {
    await controller.markOnboarded();
    if (!context.mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => LoginScreen(controller: controller),
      ),
    );
  }

  Future<void> _refresh() async {
    await controller.refreshDeviceInfo();
  }

  @override
  Widget build(BuildContext context) {
    final padding = Responsive.pagePadding(context);

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return PopScope(
          canPop:
              !controller.isDefaultLauncher || Navigator.of(context).canPop(),
          child: Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.6, -0.7),
            radius: 1.25,
            colors: [
              Color(0xFF281A42),
              AppColors.background,
            ],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 700;
              final isCompactWidth = constraints.maxWidth < 360;
              final titleSize = isWide ? 40.0 : (isCompactWidth ? 28.0 : 34.0);
              final availableHeight =
                  (constraints.maxHeight - padding.vertical)
                      .clamp(0.0, double.infinity);

              final brandAndHero = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DrPublishLogo(size: 56, borderRadius: 15),
                      SizedBox(width: 14),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'dr_publish',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              'by Azista',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: isWide ? 32 : 26),
                  Text(
                    'Smart Screen\nPublishing,\nSimplified.',
                    style: TextStyle(
                      fontSize: titleSize,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Pair your display device, sync scheduled creatives from the WellvGO CMS portal, and stream real-time playback logs automatically.',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              );

              const features = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _FeatureTile(
                    icon: Icons.qr_code_2_rounded,
                    title: 'Instant Device Pairing',
                    subtitle:
                        'Register any screen with a unique device code and monitor pairing status.',
                  ),
                  SizedBox(height: 12),
                  _FeatureTile(
                    icon: Icons.playlist_play_rounded,
                    title: 'Automated Content Sync',
                    subtitle:
                        'Respects CMS screen on/off commands, timeslot playlists, durations, and loops.',
                  ),
                  SizedBox(height: 12),
                  _FeatureTile(
                    icon: Icons.analytics_outlined,
                    title: 'Proof-of-Play Telemetry',
                    subtitle:
                        'Reports started, completed, and failed creative events with played seconds.',
                  ),
                ],
              );

              final endpointUri = Uri.tryParse(ApiConstants.baseUrl);
              final endpointHost =
                  (endpointUri != null && endpointUri.host.isNotEmpty)
                      ? endpointUri.host
                      : ApiConstants.baseUrl;
              final deviceModel = controller.deviceInfo?.displayModel ?? '';

              final ctaSection = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GradientActionButton(
                    label: 'Get Started',
                    icon: Icons.arrow_forward_rounded,
                    onPressed: () => _onGetStarted(context),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    deviceModel.isNotEmpty
                        ? '$endpointHost • $deviceModel'
                        : endpointHost,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              );

              return RefreshIndicator(
                onRefresh: _refresh,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: padding,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: availableHeight),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isWide ? 1040 : 500,
                      ),
                      child: isWide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      brandAndHero,
                                      const SizedBox(height: 30),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 340,
                                        ),
                                        child: ctaSection,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 40),
                                const Expanded(
                                  flex: 5,
                                  child: features,
                                ),
                              ],
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    brandAndHero,
                                    const SizedBox(height: 24),
                                    features,
                                  ],
                                ),
                                const SizedBox(height: 28),
                                ctaSection,
                              ],
                            ),
                    ),
                  ),
                ),
              ),
              );
            },
          ),
        ),
      ),
        ),
        );
      },
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppColors.accent, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
