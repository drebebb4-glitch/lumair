import 'package:flutter/material.dart';

import '../domain/models/home_preferences.dart';
import '../presentation/screens/home_preferences_screen.dart';

/// Nama route terpusat — hindari typo string yang tersebar di banyak file.
class AppRoutes {
  static const homePreferences = '/preferensi-beranda';
}

/// Router sederhana berbasis named route.
///
/// MaterialApp akan memanggil fungsi ini saat ada `Navigator.pushNamed`.
/// Argument route dipakai untuk membawa preferensi yang sedang aktif,
/// sehingga halaman pengaturan bisa langsung menampilkan nilai terbaru.
Route<dynamic>? onGenerateAppRoute(RouteSettings settings) {
  if (settings.name == AppRoutes.homePreferences) {
    final argument = settings.arguments;
    final initial =
        argument is HomePreferences ? argument : HomePreferences.defaults;
    return MaterialPageRoute<HomePreferences>(
      settings: settings,
      builder: (_) => HomePreferencesScreen(initialPreferences: initial),
    );
  }
  return null;
}
