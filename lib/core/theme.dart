import 'package:flutter/material.dart';

/// Every colour the app paints with. A `ThemeExtension` so widgets read the
/// active palette from the theme instead of a hardcoded dark constant.
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.stroke,
    required this.accent,
    required this.accentWarm,
    required this.mint,
    required this.amber,
    required this.danger,
    required this.text,
    required this.muted,
    required this.faint,
  });

  static const dark = AppPalette(
    background: Color(0xFF07090D),
    surface: Color(0xFF10141B),
    surfaceAlt: Color(0xFF161C26),
    stroke: Color(0xFF222B39),
    accent: Color(0xFFFF4759),
    accentWarm: Color(0xFFFF8A3D),
    mint: Color(0xFF37D9A0),
    amber: Color(0xFFFFC85C),
    danger: Color(0xFFFF5C5C),
    text: Color(0xFFF3F6FB),
    muted: Color(0xFF8A96AA),
    faint: Color(0xFF5A6577),
  );

  static const light = AppPalette(
    background: Color(0xFFF5F6FA),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEEF1F7),
    stroke: Color(0xFFE1E6EF),
    accent: Color(0xFFF1334A),
    accentWarm: Color(0xFFF97A0C),
    mint: Color(0xFF0E9F6E),
    amber: Color(0xFFB77900),
    danger: Color(0xFFD93A3A),
    text: Color(0xFF11151C),
    muted: Color(0xFF5A6577),
    faint: Color(0xFF8A93A3),
  );

  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color stroke;
  final Color accent;
  final Color accentWarm;
  final Color mint;
  final Color amber;
  final Color danger;
  final Color text;
  final Color muted;
  final Color faint;

  static AppPalette of(BuildContext context) =>
      Theme.of(context).extension<AppPalette>() ?? dark;

  bool get isDark => background.computeLuminance() < 0.4;

  @override
  AppPalette copyWith({
    Color? background,
    Color? surface,
    Color? surfaceAlt,
    Color? stroke,
    Color? accent,
    Color? accentWarm,
    Color? mint,
    Color? amber,
    Color? danger,
    Color? text,
    Color? muted,
    Color? faint,
  }) {
    return AppPalette(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      stroke: stroke ?? this.stroke,
      accent: accent ?? this.accent,
      accentWarm: accentWarm ?? this.accentWarm,
      mint: mint ?? this.mint,
      amber: amber ?? this.amber,
      danger: danger ?? this.danger,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      faint: faint ?? this.faint,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return AppPalette(
      background: mix(background, other.background),
      surface: mix(surface, other.surface),
      surfaceAlt: mix(surfaceAlt, other.surfaceAlt),
      stroke: mix(stroke, other.stroke),
      accent: mix(accent, other.accent),
      accentWarm: mix(accentWarm, other.accentWarm),
      mint: mix(mint, other.mint),
      amber: mix(amber, other.amber),
      danger: mix(danger, other.danger),
      text: mix(text, other.text),
      muted: mix(muted, other.muted),
      faint: mix(faint, other.faint),
    );
  }
}

ThemeData buildAppTheme({Brightness brightness = Brightness.dark}) {
  final dark = brightness == Brightness.dark;
  final palette = dark ? AppPalette.dark : AppPalette.light;

  final scheme = ColorScheme(
    brightness: brightness,
    primary: palette.accent,
    onPrimary: Colors.white,
    secondary: palette.mint,
    onSecondary: dark ? const Color(0xFF04140D) : Colors.white,
    surface: palette.surface,
    onSurface: palette.text,
    error: palette.danger,
    onError: Colors.white,
  );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    extensions: [palette],
  );

  final textTheme = base.textTheme
      .apply(bodyColor: palette.text, displayColor: palette.text)
      .copyWith(
        headlineSmall: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.6,
          height: 1.2,
          color: palette.text,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: palette.text,
        ),
        titleSmall: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: palette.text,
        ),
        bodyMedium: TextStyle(fontSize: 13.5, height: 1.4, color: palette.text),
        bodySmall: TextStyle(fontSize: 12, height: 1.35, color: palette.muted),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: palette.text),
        labelSmall: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.1,
          color: palette.muted,
        ),
      );

  return base.copyWith(
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: palette.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      foregroundColor: palette.text,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        backgroundColor: palette.accent,
        foregroundColor: Colors.white,
        disabledBackgroundColor: palette.surfaceAlt,
        disabledForegroundColor: palette.faint,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: -0.2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: palette.accent,
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.text,
        side: BorderSide(color: palette.stroke),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.transparent,
      isDense: true,
      hintStyle: TextStyle(color: palette.faint, fontSize: 13.5),
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.surfaceAlt,
      contentTextStyle: TextStyle(color: palette.text, fontSize: 13),
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.stroke),
      ),
    ),
    dialogTheme: DialogThemeData(backgroundColor: palette.surface),
    dividerTheme: DividerThemeData(color: palette.stroke, thickness: 1, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: palette.accent,
      linearTrackColor: palette.stroke,
      circularTrackColor: Colors.transparent,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: palette.surfaceAlt,
      surfaceTintColor: Colors.transparent,
      textStyle: TextStyle(color: palette.text, fontSize: 13.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.stroke),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: palette.accent.withValues(alpha: 0.14),
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: states.contains(WidgetState.selected) ? palette.accent : palette.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected) ? palette.accent : palette.muted,
        ),
      ),
    ),
  );
}

/// Rounded surface used by the cards across the app.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.borderColor,
    this.radius = 20,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? palette.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? palette.stroke),
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: content,
      ),
    );
  }
}
