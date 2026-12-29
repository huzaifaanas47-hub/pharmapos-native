import 'package:flutter/material.dart';

class AppColors {
  static const bg = Color(0xFF0B1120);
  static const surface = Color(0xFF111A2E);
  static const card = Color(0xFF17223B);
  static const field = Color(0xFF1E2A47);
  static const border = Color(0xFF2B3A5C);
  static const teal = Color(0xFF0F766E);
  static const accent = Color(0xFF38BDF8);
  static const indigo = Color(0xFF818CF8);
  static const ok = Color(0xFF34D399);
  static const warn = Color(0xFFFBBF24);
  static const bad = Color(0xFFF87171);
  static const purple = Color(0xFFA78BFA);

  // Global reactive theme notifier (Dark by default, Light toggleable)
  static final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.dark);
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
