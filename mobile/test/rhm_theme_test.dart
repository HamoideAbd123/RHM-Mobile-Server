import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhm_mobile/rhm_theme.dart';

double _contrastRatio(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  final lighter = a > b ? a : b;
  final darker = a > b ? b : a;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  test('dark theme matches the approved RHM web palette', () {
    final theme = RhmTheme.dark;
    final tokens = theme.extension<RhmUiTokens>()!;

    expect(theme.brightness, Brightness.dark);
    expect(theme.scaffoldBackgroundColor, const Color(0xff111312));
    expect(theme.colorScheme.surface, const Color(0xff181a19));
    expect(theme.colorScheme.primary, const Color(0xffc3f36b));
    expect(theme.colorScheme.onSurface, const Color(0xfff2f4f1));
    expect(tokens.sidebar, const Color(0xff151716));
    expect(tokens.border, const Color(0xff2a2e2b));
    expect(tokens.danger, const Color(0xffff8a80));
    expect(
      _contrastRatio(theme.colorScheme.onSurface, theme.colorScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(tokens.muted, theme.colorScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(theme.colorScheme.error, theme.colorScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    _expectConsistentComponents(theme);
  });

  test('light theme matches the approved RHM web palette', () {
    final theme = RhmTheme.light;
    final tokens = theme.extension<RhmUiTokens>()!;

    expect(theme.brightness, Brightness.light);
    expect(theme.scaffoldBackgroundColor, const Color(0xfff7f8f5));
    expect(theme.colorScheme.surface, const Color(0xffffffff));
    expect(theme.colorScheme.primary, const Color(0xff345f40));
    expect(theme.colorScheme.onSurface, const Color(0xff202521));
    expect(tokens.sidebar, const Color(0xfff0f2ee));
    expect(tokens.border, const Color(0xffe1e6df));
    expect(tokens.muted, const Color(0xff667266));
    expect(
      _contrastRatio(theme.colorScheme.onSurface, theme.colorScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(tokens.muted, theme.colorScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(theme.colorScheme.error, theme.colorScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    _expectConsistentComponents(theme);
    expect(RhmDesignTokens.minimumTouchTarget, 48);
    expect(RhmDesignTokens.spacing16, 16);
    expect(RhmDesignTokens.radiusCard, 12);
    expect(RhmDesignTokens.tabletBreakpoint, 720);
  });
}

void _expectConsistentComponents(ThemeData theme) {
  expect(theme.cardTheme.color, theme.colorScheme.surface);
  expect(theme.cardTheme.surfaceTintColor, Colors.transparent);
  expect(theme.cardTheme.shape, isA<RoundedRectangleBorder>());
  expect(theme.dialogTheme.surfaceTintColor, Colors.transparent);
  expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
  expect(theme.popupMenuTheme.surfaceTintColor, Colors.transparent);
}
