import 'package:flutter/material.dart';

class Neon {
  static const bg = Color(0xFF05030F);
  static const panel = Color(0xFF0D0A24);
  static const cyan = Color(0xFF00F0FF);
  static const purple = Color(0xFFA24BFF);
  static const blue = Color(0xFF2D6BFF);
  static const magenta = Color(0xFFFF2BD6);
  static const gold = Color(0xFFFFD34D);
  static const danger = Color(0xFFFF3B5C);

  static ThemeData theme() => ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: const ColorScheme.dark(primary: cyan, secondary: magenta),
        useMaterial3: true,
      );

  static TextStyle title(double size, {Color color = cyan}) => TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w900,
        letterSpacing: size * 0.18,
        color: color,
        shadows: [Shadow(color: color.withAlpha(200), blurRadius: 18)],
      );
}

/// Glowing outlined button used across all screens.
class NeonButton extends StatelessWidget {
  const NeonButton(this.label, {super.key, required this.onTap, this.color = Neon.cyan, this.width = 240});
  final String label;
  final VoidCallback onTap;
  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(vertical: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withAlpha(30),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color, width: 2),
          boxShadow: [BoxShadow(color: color.withAlpha(120), blurRadius: 16)],
        ),
        child: Text(label,
            style: TextStyle(color: color, fontWeight: FontWeight.w800, letterSpacing: 3, fontSize: 16)),
      ),
    );
  }
}
