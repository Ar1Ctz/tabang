import 'package:flutter/material.dart';

/// The plain page background used behind every shell and pushed page.
///
/// It paints the theme's scaffold colour as a single flat sheet. The earlier
/// drifting gradient wash was removed: its bright top-left corner washed out
/// white cards, and the moving colour read as visual noise rather than a
/// backdrop. Cards, the map and forms now sit on one calm surface colour that
/// matches `ThemeData.scaffoldBackgroundColor`.
///
/// The class keeps its historical name and parameters so existing call sites
/// (`intensity`, `animate`) stay valid; both are ignored.
class TabangAnimatedBackground extends StatelessWidget {
  const TabangAnimatedBackground({
    super.key,
    this.child,
    this.intensity = 1,
    this.animate = true,
  });

  /// Content painted above the background.
  final Widget? child;

  /// Retained for call-site compatibility. No effect.
  final double intensity;

  /// Retained for call-site compatibility. No effect.
  final bool animate;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: child ?? const SizedBox.expand(),
    );
  }
}
