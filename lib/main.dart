import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/app_router.dart';
import 'core/app_theme.dart';
import 'data/services/alert_worker.dart';
import 'data/services/notification_service.dart';
import 'data/services/supabase_service.dart';
import 'presentation/root_navigation.dart';
import 'presentation/screens/alert_detail_screen.dart';

/// Dipakai untuk membuka halaman dari luar widget tree (ketukan notifikasi).
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseService.init();
  // Peringatan dini: gagal init tidak boleh mencegah aplikasi terbuka.
  try {
    await NotificationService.instance.init();
    await AlertScheduler.init();
  } catch (_) {}
  runApp(const ProviderScope(child: LumairApp()));
  _listenNotificationTaps();
}

/// Ketukan notifikasi → halaman detail peringatan, baik saat aplikasi
/// sedang berjalan maupun saat aplikasi dibuka dari kondisi tertutup.
void _listenNotificationTaps() {
  try {
    NotificationService.instance.taps.listen(
      (payload) => AlertDetailScreen.openFromPayload(appNavigatorKey, payload),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final payload = await NotificationService.instance.takeLaunchPayload();
      if (payload != null) {
        AlertDetailScreen.openFromPayload(appNavigatorKey, payload);
      }
    });
  } catch (_) {}
}

class LumairApp extends StatelessWidget {
  const LumairApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LUMAIR',
      navigatorKey: appNavigatorKey,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      onGenerateRoute: onGenerateAppRoute,
      home: const RootGate(),
    );
  }
}