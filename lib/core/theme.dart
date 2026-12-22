import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

  /// Charcoal + signal coral, mint and amber: a warm studio palette instead of
  /// the usual blue-purple "tech" gradient.
  static const dark = AppPalette(
    background: Color(0xFF0D0F12),
    surface: Color(0xFF17191D),
    surfaceAlt: Color(0xFF202328),
    stroke: Color(0xFF2D2F36),
    accent: Color(0xFFFF5F4D),
    accentWarm: Color(0xFFFF9B54),
    mint: Color(0xFF3DDCAB),
    amber: Color(0xFFF6B93F),
    danger: Color(0xFFFF6F6F),
    text: Color(0xFFEDEDF2),
    muted: Color(0xFFA6A3AC),
    faint: Color(0xFF6F6C76),
  );

  /// Warm paper light theme with ink text and the same signal colours.
  static const light = AppPalette(
    background: Color(0xFFF4F1EC),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFECE8E1),
    stroke: Color(0xFFDCD6CC),
    accent: Color(0xFFD24430),
    accentWarm: Color(0xFFC46A12),
    mint: Color(0xFF0E8F6C),
    amber: Color(0xFF9A6B00),
    danger: Color(0xFFC0392B),
    text: Color(0xFF1A1917),
    muted: Color(0xFF615D57),
    faint: Color(0xFF8B857D),
  );

  final Color background;

  /// Card / navigation surface.
  final Color surface;

  /// Slightly raised surface: chips, secondary buttons, snacks.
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

  /// Deepest inset, used for inputs and thumbnails on cards.
  Color get surfaceLowest => isDark ? const Color(0xFF090B0D) : const Color(0xFFE6E2DB);

  /// Text/icon colour that sits on [accent].
  Color get onAccent => isDark ? const Color(0xFF1F0603) : Colors.white;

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

/// Font families bundled in `assets/fonts` (see pubspec.yaml).
class AppFonts {
  static const body = 'PlusJakartaSans';
  static const display = 'Sora';
  static const mono = 'JetBrainsMono';
}

ThemeData buildAppTheme({Brightness brightness = Brightness.dark}) {
  final dark = brightness == Brightness.dark;
  final palette = dark ? AppPalette.dark : AppPalette.light;
  final onAccent = palette.onAccent;

  final scheme = ColorScheme(
    brightness: brightness,
    primary: palette.accent,
    onPrimary: onAccent,
    secondary: palette.mint,
    onSecondary: dark ? const Color(0xFF04140D) : Colors.white,
    surface: palette.surface,
    onSurface: palette.text,
    error: palette.danger,
    onError: dark ? const Color(0xFF200404) : Colors.white,
  );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    fontFamily: AppFonts.body,
    extensions: [palette],
  );

  final textTheme = base.textTheme
      .apply(
        fontFamily: AppFonts.body,
        bodyColor: palette.text,
        displayColor: palette.text,
      )
      .copyWith(
        headlineLarge: TextStyle(
          fontFamily: AppFonts.display,
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.7,
          height: 1.2,
          color: palette.text,
        ),
        headlineSmall: TextStyle(
          fontFamily: AppFonts.display,
          fontSize: 21,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
          height: 1.2,
          color: palette.text,
        ),
        titleLarge: TextStyle(
          fontFamily: AppFonts.display,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
          height: 1.3,
          color: palette.text,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          height: 1.35,
          color: palette.text,
        ),
        titleSmall: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          height: 1.35,
          color: palette.text,
        ),
        bodyLarge: TextStyle(fontSize: 15, height: 1.45, color: palette.text),
        bodyMedium: TextStyle(fontSize: 13.5, height: 1.45, color: palette.text),
        bodySmall: TextStyle(fontSize: 12, height: 1.4, color: palette.muted),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: palette.text),
        labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.text),
        labelSmall: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
          color: palette.muted,
        ),
      );

  return base.copyWith(
    textTheme: textTheme,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: palette.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      foregroundColor: palette.text,
      systemOverlayStyle: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      titleTextStyle: TextStyle(
        fontFamily: AppFonts.body,
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: palette.text,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        backgroundColor: palette.accent,
        foregroundColor: onAccent,
        disabledBackgroundColor: palette.surfaceAlt,
        disabledForegroundColor: palette.faint,
        textStyle: const TextStyle(
          fontFamily: AppFonts.body,
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.1,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: palette.accent,
        textStyle: const TextStyle(
          fontFamily: AppFonts.body,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.text,
        side: BorderSide(color: palette.stroke),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: palette.muted),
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
      backgroundColor: dark ? const Color(0xFF2A2D33) : const Color(0xFF232323),
      contentTextStyle: const TextStyle(
        fontFamily: AppFonts.body,
        color: Color(0xFFF2F2F5),
        fontSize: 13,
        height: 1.35,
      ),
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: palette.stroke),
      ),
      titleTextStyle: TextStyle(
        fontFamily: AppFonts.display,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: palette.text,
      ),
    ),
    dividerTheme: DividerThemeData(color: palette.stroke, thickness: 1, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: palette.accent,
      linearTrackColor: palette.surfaceAlt,
      circularTrackColor: Colors.transparent,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: palette.surfaceAlt,
      surfaceTintColor: Colors.transparent,
      textStyle: TextStyle(
        fontFamily: AppFonts.body,
        color: palette.text,
        fontSize: 13.5,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.stroke),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: palette.stroke,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: palette.accent.withValues(alpha: 0.14),
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: AppFonts.body,
          fontSize: 11,
          fontWeight: FontWeight.w700,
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
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(palette.stroke),
      radius: const Radius.circular(4),
    ),
  );
}

/// Rounded surface used by the cards across the app: flat fill, hairline
/// border, no shadow or glass blur.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.borderColor,
    this.radius = 16,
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
    final decoration = BoxDecoration(
      color: color ?? palette.surface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor ?? palette.stroke),
    );
    if (onTap == null) {
      return Container(padding: padding, decoration: decoration, child: child);
    }
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: Ink(
          padding: padding,
          decoration: decoration,
          child: child,
        ),
      ),
    );
  }
}
