import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../feel/feel.dart';
import 'palette.dart';

export '../feel/feel.dart';
export 'palette.dart';

/// The colours in use now. Set by [AppTheme.use] when the user or the phone
/// changes the look, which then rebuilds everything on screen.
class AppColors {
  AppColors._();

  static Palette now = Palette.of(Rang.mor, Brightness.light);

  static Color get background => now.background;
  static Color get surface => now.surface;
  static Color get surface2 => now.surface2;
  static Color get border => now.border;
  static Color get textPrimary => now.ink;
  static Color get textSecondary => now.quiet;
  static Color get accent => now.accent;
  static Color get onAccent => now.onAccent;
  static Color get field => now.field;
  static Color get drained => now.drained;
  static const onField = Color(0xFFFFFFFF);
  static Color get green => now.green;
  static Color get red => now.red;
  static Color get faint => now.faint;

  /// Magnitude ramp for charts: more colour is more money.
  static Color heat(double t) =>
      Color.lerp(now.drained, now.field, t.clamp(0.0, 1.0))!;

  /// Text on [heat]. The ramp's middle suits neither ink well, so charts step
  /// over it.
  static Color onHeat(double t) => t > 0.55 ? onField : textPrimary;
}

/// Corners. The leaf, three round and one square, is the page of the mark: it
/// belongs to things the app says or holds, never to controls.
class AppShape {
  AppShape._();

  static const control = 16.0;
  static const surface = 22.0;
  static const sheet = 30.0;

  static BorderRadius get controlRadius => BorderRadius.circular(control);
  static BorderRadius get surfaceRadius => BorderRadius.circular(surface);
  static const sheetRadius = BorderRadius.vertical(top: Radius.circular(sheet));

  static BorderRadius leaf(double r) => BorderRadius.only(
    topLeft: Radius.circular(r),
    topRight: Radius.circular(r),
    bottomRight: Radius.circular(r),
    bottomLeft: Radius.circular(r * 0.18),
  );

  static BorderRadius leafRight(double r) => BorderRadius.only(
    topLeft: Radius.circular(r),
    topRight: Radius.circular(r),
    bottomLeft: Radius.circular(r),
    bottomRight: Radius.circular(r * 0.18),
  );
}

/// Anek, drawn in Mumbai for Latin and Devanagari together, so a Hindi name and
/// an English one sit on a line as equals. Its wide cut carries the figures.
class AppType {
  AppType._();

  static const _tabular = [FontFeature.tabularFigures()];
  static const _deva = ['AnekDevanagari'];

  static TextStyle _anek(
    double size,
    FontWeight weight,
    double height, {
    double spacing = 0,
    Color? color,
  }) => TextStyle(
    fontFamily: 'Anek',
    fontFamilyFallback: _deva,
    fontSize: size,
    fontWeight: weight,
    height: height,
    letterSpacing: spacing,
    leadingDistribution: TextLeadingDistribution.even,
    color: color ?? AppColors.textPrimary,
  );

  /// Amounts. Tabular, so they line up in a column and hold still as they roll.
  static TextStyle figure(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w600,
  }) => TextStyle(
    fontFamily: 'AnekWide',
    fontFamilyFallback: _deva,
    fontSize: size,
    fontWeight: size >= 34 && weight == FontWeight.w600
        ? FontWeight.w700
        : weight,
    color: color ?? AppColors.textPrimary,
    height: 1.12,
    leadingDistribution: TextLeadingDistribution.even,
    letterSpacing: size >= 34 ? -size * 0.032 : -size * 0.012,
    fontFeatures: _tabular,
  );

  static TextStyle get display =>
      _anek(38, FontWeight.w700, 1.06, spacing: -0.9);
  static TextStyle get headline =>
      _anek(30, FontWeight.w700, 1.12, spacing: -0.5);
  static TextStyle get title => _anek(20, FontWeight.w600, 1.25, spacing: -0.2);
  static TextStyle get body => _anek(16.5, FontWeight.w400, 1.42);
  static TextStyle get bodyStrong => _anek(16.5, FontWeight.w600, 1.35);
  static TextStyle get note =>
      _anek(14.5, FontWeight.w400, 1.38, color: AppColors.textSecondary);
  static TextStyle get button => _anek(17, FontWeight.w600, 1.2);
}

/// Buttons that give under the finger. Material animates only colour, so the
/// fill is drawn here instead, where it can shrink with the label.
class _Give {
  static Widget fill(
    Set<WidgetState> states,
    Widget? child, {
    required Color color,
    Color? side,
  }) => _scaled(
    states,
    DecoratedBox(
      decoration: ShapeDecoration(
        color: color,
        shape: StadiumBorder(
          side: side == null
              ? BorderSide.none
              : BorderSide(color: side, width: 1.4),
        ),
      ),
      child: child,
    ),
  );

  static Widget _scaled(Set<WidgetState> states, Widget? child) {
    final down = states.contains(WidgetState.pressed);
    return AnimatedScale(
      scale: down ? 0.955 : 1,
      duration: Duration(milliseconds: down ? 80 : 340),
      curve: down ? Curves.easeOut : Motion.spring,
      child: child,
    );
  }

  static Widget label(BuildContext _, Set<WidgetState> states, Widget? child) =>
      _scaled(states, child);
}

/// No ripple: the button itself moves, and the phone answers with a tap.
class _TapFeel extends InteractiveInkFeatureFactory {
  const _TapFeel();

  @override
  InteractiveInkFeature create({
    required MaterialInkController controller,
    required RenderBox referenceBox,
    required Offset position,
    required Color color,
    required TextDirection textDirection,
    bool containedInkWell = false,
    RectCallback? rectCallback,
    BorderRadius? borderRadius,
    ShapeBorder? customBorder,
    double? radius,
    VoidCallback? onRemoved,
  }) {
    Feel.press();
    return NoSplash.splashFactory.create(
      controller: controller,
      referenceBox: referenceBox,
      position: position,
      color: color,
      textDirection: textDirection,
      containedInkWell: containedInkWell,
      rectCallback: rectCallback,
      borderRadius: borderRadius,
      customBorder: customBorder,
      radius: radius,
      onRemoved: onRemoved,
    );
  }
}

class AppTheme {
  AppTheme._();

  static SystemUiOverlayStyle get overlay {
    final icons = AppColors.now.isDark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: AppColors.now.isDark
          ? Brightness.dark
          : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      // Three-button navigation needs a scrim over scrolling text.
      systemNavigationBarContrastEnforced: true,
      systemNavigationBarIconBrightness: icons,
    );
  }

  /// Makes [palette] current and returns the theme built from it.
  static ThemeData use(Palette palette) {
    AppColors.now = palette;
    return _build();
  }

  static ThemeData _build() {
    OutlineInputBorder field(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: AppShape.controlRadius,
          borderSide: BorderSide(color: color, width: width),
        );
    final c = AppColors.now;
    const size = Size(0, 56);
    const clear = WidgetStatePropertyAll(Colors.transparent);

    ButtonStyle button({
      required Color ink,
      required Color Function(bool disabled) fill,
      Color? side,
    }) => ButtonStyle(
      backgroundColor: clear,
      shadowColor: clear,
      overlayColor: clear,
      elevation: const WidgetStatePropertyAll(0),
      foregroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled) ? c.quiet : ink,
      ),
      iconColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled) ? c.quiet : ink,
      ),
      side: const WidgetStatePropertyAll(BorderSide.none),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      minimumSize: const WidgetStatePropertyAll(size),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 24),
      ),
      textStyle: WidgetStatePropertyAll(AppType.button),
      splashFactory: const _TapFeel(),
      backgroundBuilder: (_, states, child) => _Give.fill(
        states,
        child,
        color: fill(states.contains(WidgetState.disabled)),
        side: states.contains(WidgetState.focused) ? c.ink : side,
      ),
      foregroundBuilder: _Give.label,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: c.isDark ? Brightness.dark : Brightness.light,
      fontFamily: 'Anek',
      fontFamilyFallback: const ['AnekDevanagari'],
      scaffoldBackgroundColor: c.background,
      splashFactory: InkSparkle.splashFactory,
      iconTheme: IconThemeData(color: c.ink),
      colorScheme: ColorScheme(
        brightness: c.isDark ? Brightness.dark : Brightness.light,
        primary: c.accent,
        onPrimary: c.onAccent,
        secondary: c.accent,
        onSecondary: c.onAccent,
        surface: c.surface,
        onSurface: c.ink,
        onSurfaceVariant: c.quiet,
        surfaceContainerHigh: c.surface,
        surfaceContainerHighest: c.surface2,
        secondaryContainer: c.drained,
        onSecondaryContainer: c.ink,
        outline: c.border,
        outlineVariant: c.border,
        error: c.red,
        onError: c.isDark ? c.background : c.surface,
      ),
      textTheme: ThemeData(
        brightness: c.isDark ? Brightness.dark : Brightness.light,
        fontFamily: 'Anek',
      ).textTheme.apply(bodyColor: c.ink, displayColor: c.ink),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.accent,
        selectionColor: c.accent.withValues(alpha: 0.28),
        selectionHandleColor: c.accent,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        surfaceTintColor: Colors.transparent,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppType.title,
        systemOverlayStyle: overlay,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: button(
          ink: c.onAccent,
          fill: (disabled) => disabled ? c.surface2 : c.accent,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: button(ink: c.ink, fill: (_) => c.surface2),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(c.accent),
          overlayColor: WidgetStatePropertyAll(c.accent.withValues(alpha: 0.1)),
          minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
          shape: const WidgetStatePropertyAll(StadiumBorder()),
          textStyle: WidgetStatePropertyAll(
            AppType.button.copyWith(fontSize: 16),
          ),
          splashFactory: const _TapFeel(),
          foregroundBuilder: _Give.label,
        ),
      ),
      iconButtonTheme: const IconButtonThemeData(
        style: ButtonStyle(
          splashFactory: _TapFeel(),
          foregroundBuilder: _Give.label,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        border: field(c.border),
        enabledBorder: field(c.border),
        focusedBorder: field(c.accent, 2),
        errorBorder: field(c.red),
        focusedErrorBorder: field(c.red, 2),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 17,
        ),
        hintStyle: AppType.body.copyWith(color: c.quiet),
        labelStyle: AppType.body.copyWith(color: c.quiet),
        errorStyle: AppType.note.copyWith(color: c.red),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppShape.leaf(AppShape.sheet),
        ),
        titleTextStyle: AppType.title,
        contentTextStyle: AppType.note.copyWith(fontSize: 16),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: AppShape.sheetRadius),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.isDark ? c.surface2 : c.ink,
        contentTextStyle: AppType.body.copyWith(
          color: c.isDark ? c.ink : c.background,
        ),
        actionTextColor: c.rang.bright,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: AppShape.leaf(20)),
        behavior: SnackBarBehavior.floating,
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
      sliderTheme: SliderThemeData(
        trackHeight: 14,
        activeTrackColor: c.field,
        inactiveTrackColor: c.surface2,
        thumbColor: c.accent,
        overlayColor: c.accent.withValues(alpha: 0.12),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.onAccent : c.quiet,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.accent : c.surface2,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent),
    );
  }
}
