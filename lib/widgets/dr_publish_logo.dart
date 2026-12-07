import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

class DrPublishLogo extends StatelessWidget {
  const DrPublishLogo({
    super.key,
    this.size = 84,
    this.showBadge = true,
    this.borderRadius = 22,
  });

  final double size;
  final bool showBadge;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final inner = Padding(
      padding: EdgeInsets.all(showBadge ? size * 0.14 : 0),
      child: Image.asset(
        'assets/images/dr_publish_logo.png',
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => CustomPaint(
          size: Size.square(showBadge ? size * 0.72 : size),
          painter: _DrPublishLogoPainter(),
        ),
      ),
    );

    if (!showBadge) {
      return SizedBox.square(dimension: size, child: inner);
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF262628),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.25),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.logoBottom.withValues(alpha: 0.28),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: inner,
    );
  }
}

class _DrPublishLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = AppColors.brandGradient.createShader(
        Rect.fromLTWH(0, 0, size.width, size.height),
      );

    final w = size.width;
    final h = size.height;
    final rLobe = w * 0.175;

    final topLeft = Offset(w * 0.24, h * 0.24);
    final topRight = Offset(w * 0.74, h * 0.24);
    final bottomLeft = Offset(w * 0.24, h * 0.74);
    final hubCenter = Offset(w * 0.42, h * 0.42);

    final bridgePaint = Paint()
      ..shader = paint.shader
      ..strokeWidth = w * 0.22
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(topLeft, hubCenter, bridgePaint);
    canvas.drawLine(topRight, hubCenter, bridgePaint);
    canvas.drawLine(bottomLeft, hubCenter, bridgePaint);

    canvas.drawCircle(topLeft, rLobe, paint);
    canvas.drawCircle(topRight, rLobe, paint);
    canvas.drawCircle(bottomLeft, rLobe, paint);
    canvas.drawCircle(Offset(w * 0.67, h * 0.67), w * 0.23, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class GradientActionButton extends StatelessWidget {
  const GradientActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !isLoading;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: enabled
            ? AppColors.buttonGradient
            : LinearGradient(
                colors: [
                  AppColors.surfaceElevated,
                  AppColors.surfaceElevated.withValues(alpha: 0.8),
                ],
              ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: enabled
            ? [
                BoxShadow(
                  color: AppColors.primaryDark.withValues(alpha: 0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 52,
            width: double.infinity,
            child: Center(
              child: isLoading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (icon != null) ...[
                            Icon(icon, color: Colors.white, size: 20),
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
