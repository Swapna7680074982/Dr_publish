import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/responsive.dart';
import '../state/app_controller.dart';
import '../widgets/dr_publish_logo.dart';
import 'home_screen.dart';
import 'login_screen.dart';
import 'player_screen.dart';
import 'welcome_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.controller,
    this.splashDelay = const Duration(milliseconds: 1400),
  });

  final AppController controller;
  final Duration splashDelay;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _scaleAnim = Tween<double>(begin: 0.82, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutBack),
    );
    _fadeAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeIn),
    );
    _animController.forward();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    try {
      await Future.wait([
        widget.controller
            .initialize()
            .timeout(const Duration(seconds: 3), onTimeout: () {}),
        Future<void>.delayed(widget.splashDelay),
      ]);
    } catch (_) {
      // Ensure splash screen never stalls on startup errors.
    }
    if (!mounted) return;

    final Widget nextScreen;
    if (widget.controller.isAuthenticated) {
      nextScreen = widget.controller.isDevicePaired
          ? PlayerScreen(controller: widget.controller)
          : HomeScreen(controller: widget.controller);
    } else if (widget.controller.isOnboarded) {
      nextScreen = LoginScreen(controller: widget.controller);
    } else {
      nextScreen = WelcomeScreen(controller: widget.controller);
    }

    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => nextScreen,
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 350),
      ),
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logoSize = Responsive.clampedScale(
      context,
      min: 72,
      max: 124,
      factor: 0.24,
    );
    final isShort = Responsive.isShortViewport(context);

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.2),
            radius: 1.1,
            colors: [
              Color(0xFF281C3E),
              AppColors.background,
            ],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: Responsive.pagePadding(context),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight -
                            Responsive.pagePadding(context).vertical)
                        .clamp(0, double.infinity),
                  ),
                  child: Center(
                    child: FadeTransition(
                      opacity: _fadeAnim,
                      child: ScaleTransition(
                        scale: _scaleAnim,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DrPublishLogo(
                              size: logoSize,
                              borderRadius: logoSize * 0.25,
                            ),
                            SizedBox(height: isShort ? 16 : 24),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'dr_publish',
                                style: TextStyle(
                                  fontSize: isShort ? 26 : 32,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.6,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Digital Signage & CMS Player',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                                letterSpacing: 0.3,
                              ),
                            ),
                            SizedBox(height: isShort ? 24 : 40),
                            SizedBox(
                              width: 140,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: const LinearProgressIndicator(
                                  minHeight: 3,
                                  backgroundColor: AppColors.surfaceElevated,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    AppColors.primary,
                                  ),
                                ),
                              ),
                            ),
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
    );
  }
}
