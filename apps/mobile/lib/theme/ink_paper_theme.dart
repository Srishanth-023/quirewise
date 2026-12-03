import 'package:flutter/material.dart';

/// Design tokens and Material 3 theme implementing Quirewise's "Ink & Paper" editorial visual language.
class InkPaperColors extends ThemeExtension<InkPaperColors> {
  const InkPaperColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.border,
    required this.controlBorder,
    required this.text,
    required this.textMuted,
    required this.accent,
    required this.accentSurface,
    required this.onAccent,
    required this.selection,
    required this.success,
    required this.warning,
    required this.danger,
    required this.paper,
    required this.ink,
  });

  final Color bg;
  final Color surface;
  final Color surface2;
  final Color border;
  final Color controlBorder;
  final Color text;
  final Color textMuted;
  final Color accent;
  final Color accentSurface;
  final Color onAccent;
  final Color selection;
  final Color success;
  final Color warning;
  final Color danger;
  final Color paper;
  final Color ink;

  static const light = InkPaperColors(
    bg: Color(0xFFF7F8FA),
    surface: Color(0xFFFEFEFE),
    surface2: Color(0xFFEFF1F4),
    border: Color(0xFFDFE2E8),
    controlBorder: Color(0xFF818795),
    text: Color(0xFF20232C),
    textMuted: Color(0xFF555D6B),
    accent: Color(0xFFB71F37),
    accentSurface: Color(0xFFFFF6F7),
    onAccent: Color(0xFFFEFEFE),
    selection: Color(0xFFFAE7EA),
    success: Color(0xFF2E6B3F),
    warning: Color(0xFF8A5A00),
    danger: Color(0xFFA82135),
    paper: Color(0xFFFDFDFC),
    ink: Color(0xFF111827),
  );

  static const dark = InkPaperColors(
    bg: Color(0xFF16191C),
    surface: Color(0xFF1D2125),
    surface2: Color(0xFF252A2F),
    border: Color(0xFF363C43),
    controlBorder: Color(0xFF6F7882),
    text: Color(0xFFE6E3DD),
    textMuted: Color(0xFFA3A7AD),
    accent: Color(0xFFFF8999),
    accentSurface: Color(0xFF2A1C22),
    onAccent: Color(0xFF271116),
    selection: Color(0xFF3D242C),
    success: Color(0xFF7BBF8E),
    warning: Color(0xFFE0B160),
    danger: Color(0xFFE58A80),
    paper: Color(0xFFFDFDFC),
    ink: Color(0xFF111827),
  );

  @override
  InkPaperColors copyWith({
    Color? bg,
    Color? surface,
    Color? surface2,
    Color? border,
    Color? controlBorder,
    Color? text,
    Color? textMuted,
    Color? accent,
    Color? accentSurface,
    Color? onAccent,
    Color? selection,
    Color? success,
    Color? warning,
    Color? danger,
    Color? paper,
    Color? ink,
  }) {
    return InkPaperColors(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surface2: surface2 ?? this.surface2,
      border: border ?? this.border,
      controlBorder: controlBorder ?? this.controlBorder,
      text: text ?? this.text,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      accentSurface: accentSurface ?? this.accentSurface,
      onAccent: onAccent ?? this.onAccent,
      selection: selection ?? this.selection,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      paper: paper ?? this.paper,
      ink: ink ?? this.ink,
    );
  }

  @override
  InkPaperColors lerp(covariant ThemeExtension<InkPaperColors>? other, double t) {
    if (other is! InkPaperColors) return this;
    return InkPaperColors(
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surface2: Color.lerp(surface2, other.surface2, t)!,
      border: Color.lerp(border, other.border, t)!,
      controlBorder: Color.lerp(controlBorder, other.controlBorder, t)!,
      text: Color.lerp(text, other.text, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSurface: Color.lerp(accentSurface, other.accentSurface, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      selection: Color.lerp(selection, other.selection, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      paper: Color.lerp(paper, other.paper, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
    );
  }
}

class InkPaperTheme {
  static const double controlRadius = 4.0;
  static const double cardRadius = 6.0;
  static const Duration fastMotion = Duration(milliseconds: 120);
  static const Duration panelMotion = Duration(milliseconds: 160);

  static ThemeData build(Brightness brightness) {
    final c = brightness == Brightness.dark ? InkPaperColors.dark : InkPaperColors.light;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.accent,
      onPrimary: c.onAccent,
      primaryContainer: c.accentSurface,
      onPrimaryContainer: c.accent,
      secondary: c.textMuted,
      onSecondary: c.surface,
      secondaryContainer: c.surface2,
      onSecondaryContainer: c.text,
      error: c.danger,
      onError: c.onAccent,
      surface: c.surface,
      onSurface: c.text,
      surfaceContainerHighest: c.surface2,
      onSurfaceVariant: c.textMuted,
      outline: c.border,
      outlineVariant: c.controlBorder,
    );

    final baseText = ThemeData(brightness: brightness).textTheme.apply(
          bodyColor: c.text,
          displayColor: c.text,
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.bg,
      extensions: [c],
      textTheme: baseText.copyWith(
        headlineMedium: baseText.headlineMedium?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        headlineSmall: baseText.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.35,
        ),
        titleMedium: baseText.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.surface,
        foregroundColor: c.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: Border(bottom: BorderSide(color: c.border, width: 1)),
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: BorderSide(color: c.border, width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        elevation: 0,
        indicatorColor: c.selection,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(color: selected ? c.accent : c.textMuted);
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: c.surface,
        elevation: 0,
        indicatorColor: c.selection,
        selectedIconTheme: IconThemeData(color: c.accent),
        unselectedIconTheme: IconThemeData(color: c.textMuted),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          elevation: 0,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.text,
          side: BorderSide(color: c.controlBorder, width: 1),
          elevation: 0,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surface2,
        selectedColor: c.selection,
        labelStyle: TextStyle(color: c.text, fontSize: 13),
        side: BorderSide(color: c.border, width: 1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(controlRadius),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(color: c.controlBorder, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(color: c.border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(color: c.accent, width: 1.5),
        ),
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    );
  }
}

extension InkPaperContextX on BuildContext {
  InkPaperColors get inkColors =>
      Theme.of(this).extension<InkPaperColors>() ?? InkPaperColors.light;
}
