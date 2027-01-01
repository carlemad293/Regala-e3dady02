import 'dart:ui';

import 'package:flutter/material.dart';

/// A reusable translucent surface inspired by Apple's Liquid Glass language.
/// Keep content readable by using a subtle tint over the blurred background.
class GlassSurface extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double blur;
  final Color? tintColor;
  final Color? borderColor;

  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding,
    this.margin,
    this.blur = 18,
    this.tintColor,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tint = tintColor ??
        (isDark
            ? const Color(0xCC1B2636)
            : const Color(0xCCFFFFFF));
    final edge = borderColor ??
        (isDark
            ? Colors.white.withOpacity(0.19)
            : const Color(0xFF8292A8).withOpacity(0.25));

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.22 : 0.08),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              color: tint,
              border: Border.all(color: edge, width: 0.9),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? [
                        Colors.white.withOpacity(0.075),
                        Colors.white.withOpacity(0.015),
                      ]
                    : [
                        Colors.white.withOpacity(0.68),
                        Colors.white.withOpacity(0.18),
                      ],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
