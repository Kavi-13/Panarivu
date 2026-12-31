import 'package:material_ui/material_ui.dart';

/// Brand palette from techinsight-ai.com (its CSS custom properties):
/// --brand-navy #1c498d, --brand-blue #298ed2, --brand-cyan #1badd6, --brand-charcoal #3d3d3d,
/// light: --p-bg #fff, --p-surface #f4f8fb, --p-ink #14181d, --p-muted #5b6672, --p-line #e1e8ee, --p-link #1a64a8;
/// dark ("inverse" sections): --p-inv-bg #14181d, --p-inv-surface #1d2329, --p-inv-muted #a3adb8, --p-inv-accent #1badd6.
class Brand {
  Brand._();
  static const navy = Color(0xFF1C498D);
  static const blue = Color(0xFF298ED2);
  static const cyan = Color(0xFF1BADD6);
  static const charcoal = Color(0xFF3D3D3D);
  static const link = Color(0xFF1A64A8);
  static const font = 'Geist';
}

/// Every colour the app uses, for one brightness. Text colours pass 4.5:1 on [surface].
class AppPalette {
  final Brightness brightness;
  final Color bg, surface, surfaceHigh, field, outline, hairline, navBar;
  final Color text, textSoft, muted, faint;
  final Color primary, onPrimary, accent, selected, highlightBorder, avatarBg, avatarText;
  final Color income, expense, invest, warn, receivable;
  final Color chartIncome, chartExpense, bar;

  const AppPalette({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surfaceHigh,
    required this.field,
    required this.outline,
    required this.hairline,
    required this.navBar,
    required this.text,
    required this.textSoft,
    required this.muted,
    required this.faint,
    required this.primary,
    required this.onPrimary,
    required this.accent,
    required this.selected,
    required this.highlightBorder,
    required this.avatarBg,
    required this.avatarText,
    required this.income,
    required this.expense,
    required this.invest,
    required this.warn,
    required this.receivable,
    required this.chartIncome,
    required this.chartExpense,
    required this.bar,
  });

  /// The website's main look: white page, pale blue-grey surfaces, navy accent.
  static const light = AppPalette(
    brightness: Brightness.light,
    bg: Color(0xFFF4F8FB), // site --p-surface as page, cards white for lift
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFE1E8EE), // --p-line, also bar tracks
    field: Color(0xFFFFFFFF),
    outline: Color(0xFFC3CDD6),
    hairline: Color(0xFFE1E8EE),
    navBar: Color(0xFFFFFFFF),
    text: Color(0xFF14181D),
    textSoft: Color(0xFF3D4650),
    muted: Color(0xFF5B6672),
    faint: Color(0xFF7A8591),
    primary: Brand.navy,
    onPrimary: Color(0xFFFFFFFF),
    accent: Brand.link,
    selected: Color(0x241C498D),
    highlightBorder: Color(0x66298ED2),
    avatarBg: Color(0xFFDCEBF8),
    avatarText: Brand.navy,
    income: Color(0xFF15803D),
    expense: Color(0xFFB91C1C),
    invest: Brand.navy,
    warn: Color(0xFFB45309),
    receivable: Color(0xFF4D7C0F),
    chartIncome: Brand.blue, // pair validated with the dataviz checker (light + dark)
    chartExpense: Color(0xFFEA580C),
    bar: Brand.blue,
  );

  /// The website's dark "inverse" sections: ink background, cyan accent.
  static const dark = AppPalette(
    brightness: Brightness.dark,
    bg: Color(0xFF14181D),
    surface: Color(0xFF1D2329),
    surfaceHigh: Color(0xFF2A323A),
    field: Color(0xFF181D22),
    outline: Color(0xFF3A444E),
    hairline: Color(0x14FFFFFF),
    navBar: Color(0xFF181D22),
    text: Color(0xFFFFFFFF),
    textSoft: Color(0xFFD3DAE1),
    muted: Color(0xFFA3ADB8),
    faint: Color(0xFF7D8894),
    primary: Brand.link,
    onPrimary: Color(0xFFFFFFFF),
    accent: Brand.cyan,
    selected: Color(0x331BADD6),
    highlightBorder: Color(0x661BADD6),
    avatarBg: Color(0xFF1C498D),
    avatarText: Color(0xFFDCEBF8),
    income: Color(0xFF34D399),
    expense: Color(0xFFF87171),
    invest: Brand.cyan,
    warn: Color(0xFFFBBF24),
    receivable: Color(0xFFA3E635),
    chartIncome: Brand.blue,
    chartExpense: Color(0xFFEA580C),
    bar: Brand.blue,
  );
}

/// Single source of truth for colours. Follows the phone's light/dark setting:
/// [BudgetApp] calls [AppColors.use] before building, so every getter returns the
/// right palette. (Getters, not consts, so widgets using them can't be `const`.)
class AppColors {
  AppColors._();
  static AppPalette _p = AppPalette.light;
  static AppPalette get palette => _p;
  static void use(Brightness b) => _p = b == Brightness.dark ? AppPalette.dark : AppPalette.light;

  static Color get bg => _p.bg;
  static Color get surface => _p.surface;
  static Color get surfaceHigh => _p.surfaceHigh;
  static Color get field => _p.field;
  static Color get outline => _p.outline;
  static Color get hairline => _p.hairline;
  static Color get navBar => _p.navBar;
  static Color get text => _p.text;
  static Color get textSoft => _p.textSoft;
  static Color get muted => _p.muted;
  static Color get faint => _p.faint;
  static Color get primary => _p.primary;
  static Color get onPrimary => _p.onPrimary;
  static Color get accent => _p.accent;
  static Color get selected => _p.selected;
  static Color get highlightBorder => _p.highlightBorder;
  static Color get avatarBg => _p.avatarBg;
  static Color get avatarText => _p.avatarText;
  static Color get income => _p.income;
  static Color get expense => _p.expense;
  static Color get invest => _p.invest;
  static Color get warn => _p.warn;
  static Color get receivable => _p.receivable;
  static Color get chartIncome => _p.chartIncome;
  static Color get chartExpense => _p.chartExpense;
  static Color get bar => _p.bar;
}

class AppSpace {
  AppSpace._();
  static const xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 20.0;
  // site --radius-s/m/l = 6/10/16
  static const radiusS = 6.0;
  static const fieldRadius = 10.0;
  static const radius = 16.0;
  static const page = EdgeInsets.fromLTRB(16, 4, 16, 120);
}

ThemeData buildTheme(Brightness brightness) {
  AppColors.use(brightness);
  final p = AppColors.palette;
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.navy,
    brightness: brightness,
  ).copyWith(
    primary: p.primary,
    onPrimary: p.onPrimary,
    secondary: p.accent,
    surface: p.bg,
    onSurface: p.text,
    error: p.expense,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: Brand.font);
  TextStyle font(double size, FontWeight w, [Color? c]) =>
      TextStyle(fontFamily: Brand.font, fontSize: size, fontWeight: w, color: c);
  return base.copyWith(
    scaffoldBackgroundColor: p.bg,
    appBarTheme: AppBarTheme(
      backgroundColor: p.bg,
      foregroundColor: p.text,
      surfaceTintColor: Colors.transparent,
      centerTitle: true,
      // site headings: weight 500, tight tracking
      titleTextStyle: font(20, FontWeight.w500, p.text).copyWith(letterSpacing: -0.4),
    ),
    textTheme: base.textTheme.apply(bodyColor: p.text, displayColor: p.text, fontFamily: Brand.font),
    iconTheme: IconThemeData(color: p.textSoft),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.field,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      hintStyle: TextStyle(color: p.faint),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppSpace.fieldRadius),
        borderSide: BorderSide(color: p.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppSpace.fieldRadius),
        borderSide: BorderSide(color: p.accent, width: 2),
      ),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppSpace.fieldRadius)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.navBar,
      indicatorColor: p.selected,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => font(
            12,
            s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
            s.contains(WidgetState.selected) ? p.text : p.muted,
          )),
      iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? p.text : p.muted)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpace.fieldRadius)),
        textStyle: font(16, FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.accent,
        side: BorderSide(color: p.outline),
        minimumSize: const Size(44, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpace.fieldRadius)),
        textStyle: font(14, FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.accent,
        minimumSize: const Size(44, 44),
        textStyle: font(14, FontWeight.w600),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: p.primary,
      foregroundColor: p.onPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpace.radius)),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpace.radiusS * 3)),
      side: BorderSide(color: p.outline),
    ),
    dividerTheme: DividerThemeData(color: p.hairline),
    dialogTheme: DialogThemeData(backgroundColor: p.surface),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: p.field, surfaceTintColor: Colors.transparent),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.bar),
  );
}

/// Tabular figures so ₹ amounts line up.
const tabular = [FontFeature.tabularFigures()];

/// Shared text styles (DRY: no ad-hoc TextStyles in views). Getters, so they follow the palette.
/// A filled button that fits beside other content (a list row's trailing slot); the
/// theme's filled buttons are full width.
abstract final class AppButtons {
  static ButtonStyle get compactFilled => FilledButton.styleFrom(minimumSize: const Size(44, 44));
}

class AppText {
  AppText._();
  static TextStyle get cardTitle => TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.text, letterSpacing: -0.2);
  static const rowLabel = TextStyle(fontSize: 14, fontWeight: FontWeight.w500);
  static TextStyle get label => TextStyle(fontSize: 12, color: AppColors.muted);
  static const tag = TextStyle(fontSize: 12, fontWeight: FontWeight.w600);
  static TextStyle get body => TextStyle(fontSize: 14, color: AppColors.textSoft, height: 1.45);
  static TextStyle get small => TextStyle(fontSize: 13, color: AppColors.muted);
  static const value = TextStyle(fontSize: 20, fontWeight: FontWeight.w600, fontFeatures: tabular);
  // site display style: weight 500, tracking -0.035em
  static const hero = TextStyle(fontSize: 44, fontWeight: FontWeight.w500, letterSpacing: -1.5, fontFeatures: tabular);
  static const num = TextStyle(fontSize: 14, fontFeatures: tabular);
}
