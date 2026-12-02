import 'package:flutter/material.dart';

/// An emoji (animals) or a Material icon (everything else), same size.
class HazardGlyph extends StatelessWidget {
  const HazardGlyph({
    super.key,
    required this.icon,
    this.emoji,
    required this.size,
    required this.color,
  });

  final IconData icon;
  final String? emoji;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final e = emoji;
    if (e == null) return Icon(icon, size: size, color: color);
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Text(
          e,
          textScaler: TextScaler.noScaling,
          style: TextStyle(fontSize: size * 0.86, height: 1),
        ),
      ),
    );
  }
}
