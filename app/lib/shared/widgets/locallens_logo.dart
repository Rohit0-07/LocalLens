import 'package:flutter/material.dart';

class LocalLensLogo extends StatelessWidget {
  const LocalLensLogo({
    super.key,
    required this.width,
    this.semanticLabel = 'LocalLens',
  });

  final double width;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.asset(
        'assets/branding/locallens-logo.png',
        width: width,
        height: width / 3,
        cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
        fit: BoxFit.contain,
        semanticLabel: semanticLabel,
      ),
    );
  }
}
