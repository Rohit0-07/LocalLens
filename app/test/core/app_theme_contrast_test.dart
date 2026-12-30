import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_lens/core/theme/app_theme.dart';

double _contrast(Color a, Color b) {
  final values = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (values.last + .05) / (values.first + .05);
}

void main() {
  for (final brightness in Brightness.values) {
    test('normal text colors meet 4.5:1 in ${brightness.name} mode', () {
      final theme = buildAppTheme(brightness);
      final scheme = theme.colorScheme;
      final fill = theme.inputDecorationTheme.fillColor!;
      final pairs = {
        'primary button': (scheme.onPrimary, scheme.primary),
        'primary text': (scheme.primary, scheme.surfaceContainerLow),
        'selected filter': (scheme.onPrimaryContainer, scheme.primaryContainer),
        'secondary button': (scheme.onSecondary, scheme.secondary),
        'tonal button': (
          scheme.onSecondaryContainer,
          scheme.secondaryContainer,
        ),
        'body text': (scheme.onSurface, theme.scaffoldBackgroundColor),
        'field text': (scheme.onSurface, fill),
        'field label': (scheme.onSurfaceVariant, fill),
        'focused field label': (scheme.primary, fill),
      };
      for (final entry in pairs.entries) {
        expect(
          _contrast(entry.value.$1, entry.value.$2),
          greaterThanOrEqualTo(4.5),
          reason: entry.key,
        );
      }
    });
  }
}
