import 'package:flutter/material.dart';

class AppColors {
  static const bg = Color(0xFF0D1513);
  static const surface = Color(0xFF13201D);
  static const card = Color(0xFF192925);
  static const field = Color(0xFF20332E);
  static const border = Color(0xFF2F4A43);
  static const teal = Color(0xFF0F766E);
  static const accent = Color(0xFF3DD6A5);
  static const indigo = Color(0xFF818CF8);
  static const ok = Color(0xFF34D399);
  static const warn = Color(0xFFFBBF24);
  static const bad = Color(0xFFF87171);
  static const purple = Color(0xFFA78BFA);

  // Global reactive theme notifier (Dark by default, Light toggleable)
  static final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.dark);
}

/// One theme for dark and light. Phones get large touch targets; mouse-driven PCs a slightly tighter layout.
ThemeData appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.teal, brightness: brightness).copyWith(
    primary: dark ? AppColors.accent : AppColors.teal,
    onPrimary: dark ? const Color(0xFF04211A) : Colors.white,
    secondary: AppColors.indigo,
    surface: dark ? AppColors.surface : Colors.white,
    error: dark ? AppColors.bad : const Color(0xFFDC2626),
  );
  final border = dark ? AppColors.border : const Color(0xFFD5E0DD);
  final radius = BorderRadius.circular(12);
  final shape = RoundedRectangleBorder(borderRadius: radius);
  OutlineInputBorder input(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: c, width: w));
  const size = Size(64, 48);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Plex',
    scaffoldBackgroundColor: dark ? AppColors.bg : const Color(0xFFF4F7F6),
    visualDensity: VisualDensity.adaptivePlatformDensity,
    appBarTheme: AppBarTheme(backgroundColor: dark ? AppColors.surface : Colors.white, surfaceTintColor: Colors.transparent, scrolledUnderElevation: 1),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: size, shape: shape, textStyle: const TextStyle(fontFamily: 'Plex', fontWeight: FontWeight.w600))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: size, shape: shape, side: BorderSide(color: border))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: size, shape: shape)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? AppColors.field : Colors.white,
      border: input(border),
      enabledBorder: input(border),
      focusedBorder: input(scheme.primary, 2),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    cardTheme: CardThemeData(color: dark ? AppColors.card : Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: border))),
    dialogTheme: DialogThemeData(backgroundColor: dark ? AppColors.surface : Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: border))),
    listTileTheme: ListTileThemeData(shape: shape),
    chipTheme: ChipThemeData(shape: shape, side: BorderSide(color: border)),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: dark ? AppColors.surface : Colors.white, indicatorColor: scheme.primary.withOpacity(0.2), height: 68),
    navigationRailTheme: NavigationRailThemeData(indicatorShape: shape, indicatorColor: scheme.primary.withOpacity(0.18)),
    tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 400)),
  );
}

class AppLogo extends StatelessWidget {
  final double size;
  final double radius;
  const AppLogo({super.key, this.size = 40, this.radius = 11});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.asset(
        'assets/logo.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: const LinearGradient(colors: [AppColors.teal, AppColors.accent]),
          ),
          child: Center(
            child: Icon(Icons.local_pharmacy, color: Colors.white, size: size * 0.58),
          ),
        ),
      ),
    );
  }
}

void showAppToast(BuildContext context, String msg, {bool isError = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg, style: const TextStyle(color: Colors.white)),
      backgroundColor: isError ? const Color(0xFF7F1D1D) : AppColors.surface,
      behavior: SnackBarBehavior.floating,
      duration: Duration(seconds: isError ? 4 : 3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: isError ? AppColors.bad : AppColors.border),
      ),
    ),
  );
}
