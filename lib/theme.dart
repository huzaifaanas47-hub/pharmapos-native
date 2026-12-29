import 'package:flutter/material.dart';

class AppColors {
  static const bg = Color(0xFF0B1120);
  static const surface = Color(0xFF111A2E);
  static const card = Color(0xFF17223B);
  static const field = Color(0xFF1E2A47);
  static const border = Color(0xFF2B3A5C);
  static const accent = Color(0xFF38BDF8);
  static const indigo = Color(0xFF818CF8);
  static const ok = Color(0xFF34D399);
  static const warn = Color(0xFFFBBF24);
  static const bad = Color(0xFFF87171);
  static const purple = Color(0xFFA78BFA);

  // Global reactive theme notifier (Dark by default, Light toggleable)
  static final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.dark);
}

void showAppToast(BuildContext context, String msg, {bool isError = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg, style: const TextStyle(color: Colors.white)),
      backgroundColor: isError ? const Color(0xFF7F1D1D) : AppColors.surface,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: isError ? AppColors.bad : AppColors.border),
      ),
    ),
  );
}
