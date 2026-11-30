import 'dart:math' as math;

import 'package:flutter/widgets.dart';

class Responsive {
  Responsive._();

  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 600;

  static bool isTabletOrDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 840;

  static bool isShortViewport(BuildContext context) =>
      MediaQuery.sizeOf(context).height < 560;

  static EdgeInsets pagePadding(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (size.width >= 1024) {
      return const EdgeInsets.symmetric(horizontal: 32, vertical: 24);
    }
    if (size.width >= 600) {
      return const EdgeInsets.symmetric(horizontal: 24, vertical: 20);
    }
    if (size.width < 360) {
      return const EdgeInsets.symmetric(horizontal: 12, vertical: 14);
    }
    return const EdgeInsets.symmetric(horizontal: 18, vertical: 18);
  }

  static double clampedScale(
    BuildContext context, {
    required double min,
    required double max,
    double factor = 0.16,
  }) {
    final shortest = math.min(
      MediaQuery.sizeOf(context).width,
      MediaQuery.sizeOf(context).height,
    );
    return (shortest * factor).clamp(min, max);
  }
}
