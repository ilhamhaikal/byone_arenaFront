import 'package:flutter/material.dart';

/// Helper responsif untuk tampilan admin di desktop, tablet, dan HP.
class Responsive {
  Responsive._();

  static double width(BuildContext context) => MediaQuery.sizeOf(context).width;

  static bool isMobile(BuildContext context) => width(context) < 700;

  static bool isNarrow(BuildContext context) => width(context) < 420;

  /// Lebar konten dialog. Default AlertDialog memakai inset 40 kiri+kanan,
  /// jadi sisakan margin agar konten tidak overflow di HP.
  static double dialogWidth(
    BuildContext context, {
    required double max,
    double min = 220,
    double inset = 88,
  }) {
    final available = width(context) - inset;
    if (available < min) return min;
    return available.clamp(min, max);
  }

  /// Padding halaman yang lebih rapat di HP.
  static EdgeInsets pagePadding(BuildContext context) {
    final w = width(context);
    if (w < 420) return const EdgeInsets.fromLTRB(12, 12, 12, 24);
    if (w < 700) return const EdgeInsets.fromLTRB(14, 14, 14, 28);
    return const EdgeInsets.fromLTRB(18, 16, 18, 32);
  }

  static int gridColumns(
    BuildContext context, {
    int mobile = 1,
    int tablet = 2,
    int desktop = 3,
    double desktopBreak = 1100,
    double tabletBreak = 700,
  }) {
    final w = width(context);
    if (w >= desktopBreak) return desktop;
    if (w >= tabletBreak) return tablet;
    return mobile;
  }
}
