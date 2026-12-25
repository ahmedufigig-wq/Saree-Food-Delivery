import 'package:flutter/material.dart';
import '../theme/saree_design_system.dart';

/// Compact reusable Saree brand mark for app bars and account surfaces.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.08),
      decoration: BoxDecoration(
        color: SareeDesignSystem.cream,
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: SareeDesignSystem.border, width: 1.2),
      ),
      alignment: Alignment.center,
      child: Image.asset(
        'assets/brand/saree_logo.png',
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
      ),
    );
  }
}
