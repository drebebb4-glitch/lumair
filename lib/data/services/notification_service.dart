import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../core/aqi_helper.dart';
import '../../domain/alert_engine.dart';
import 'alert_store.dart';

// Web memakai Notification API browser; platform lain memakai stub kosong.
import 'web_notifier_stub.dart'
    if (dart.library.js_interop) 'web_notifier_web.dart' as web;

/// Status izin notifikasi pada perangkat ini.
enum NotifPermission { granted, denied, undecided, unsupported }

/// Handler tombol aksi notifikasi saat aplikasi tidak sedang terbuka.
/// WAJIB top-level + @pragma agar tidak di-tree-shake. Berjalan di isolate
/// terpisah, jadi hanya boleh memakai penyimpanan (SharedPreferences).
@pragma('vm:entry-point')
Future<void> notificationBackgroundHandler(NotificationResponse response) async {
  if (response.actionId == NotificationService.actionSnooze) {
    await AlertStore().snoozeFor(NotificationService.snoozeDuration);
  }
}

/// Pembungkus flutter_local_notifications. Semua pemanggilan plugin ada di
/// sini, jadi kalau API paket berubah cukup perbaiki satu file ini.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  // ---- Aksi & ikon ----
  static const actionSnooze = 'lumair_snooze';
  static const actionOpen = 'lumair_open';
  static const snoozeDuration = Duration(hours: 3);

  /// Ikon status bar: siluet satu warna (res/drawable/ic_stat_lumair.xml).
  /// Ikon launcher berwarna tampil sebagai kotak putih di status bar.
  static const _smallIcon = 'ic_stat_lumair';

  static const _groupKey = 'lumair_alerts';
  static const _summaryId = 9000;
  static const _testId = 9001;

  // ---- Channel Android ----
  // Dipisah per tingkat bahaya supaya pengguna bisa mengatur suara/getar tiap
  // jenis di pengaturan sistem. Pengaturan channel tidak bisa diubah lewat
  // kode setelah dibuat, karena itu id lama (lumair_aqi_alerts) tidak dipakai.
  static const _chWatch = AndroidNotificationChannel(
    'lumair_alert_watch',
    'Udara kurang sehat',
    description: 'Kualitas udara masuk kategori Sensitif (AQI 101–150).',
    importance: Importance.defaultImportance,
  );
  static const _chHigh = AndroidNotificationChannel(
    'lumair_alert_high',
    'Udara tidak sehat',
    description: 'Kualitas udara Tidak Sehat (AQI 151–200).',
    importance: Importance.high,
  );
  static const _chCritical = AndroidNotificationChannel(
    'lumair_alert_critical',
    'Udara sangat tidak sehat',
    description: 'Kualitas udara Sangat Tidak Sehat atau Berbahaya (AQI 201+). '
        'Tetap masuk saat jam tenang.',
    importance: Importance.max,
  );
  static const _chForecast = AndroidNotificationChannel(
    'lumair_alert_forecast',
    'Peringatan dini prakiraan',
    description: 'Pemberitahuan beberapa jam sebelum udara diprediksi memburuk.',
    importance: Importance.defaultImportance,
  );
  static const _channels = [_chWatch, _chHigh, _chCritical, _chForecast];

  AndroidNotificationChannel _channelFor(AqiAlert a) {
    if (a.severity >= 4) return _chCritical;
    if (a.kind == AlertKind.forecast) return _chForecast;
    return a.severity == 3 ? _chHigh : _chWatch;
  }

  Priority _priorityFor(Importance i) {
    if (i == Importance.max) return Priority.max;
    if (i == Importance.high) return Priority.high;
    return Priority.defaultPriority;
  }

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _inited = false;

  /// Payload notifikasi yang diketuk saat aplikasi sedang berjalan.
  final StreamController<String> _taps = StreamController<String>.broadcast();
  Stream<String> get taps => _taps.stream;

  /// True bila platform ini bisa menampilkan notifikasi (Android atau browser
  /// yang punya Notification API).
  bool get isSupported => kIsWeb ? web.webNotificationsSupported() : true;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<void> init() async {
    if (_inited) return;
    if (kIsWeb) {
      _inited = true; // web tidak memakai plugin
      return;
    }
    const android = AndroidInitializationSettings(_smallIcon);
    await _plugin.initialize(
      settings: const InitializationSettings(android: android),
      onDidReceiveNotificationResponse: _onResponse,
      onDidReceiveBackgroundNotificationResponse: notificationBackgroundHandler,
    );
    // Channel dibuat sejak awal agar langsung terlihat di pengaturan sistem.
    final impl = _android;
    if (impl != null) {
      for (final c in _channels) {
        await impl.createNotificationChannel(c);
      }
    }
    _inited = true;
  }

  void _onResponse(NotificationResponse r) {
    if (r.actionId == actionSnooze) {
      unawaited(AlertStore().snoozeFor(snoozeDuration));
      return;
    }
    final payload = r.payload;
    if (payload != null && payload.isNotEmpty) _taps.add(payload);
  }

  /// Payload notifikasi yang membuka aplikasi dari kondisi tertutup.
  /// Dipanggil sekali saat aplikasi mulai.
  Future<String?> takeLaunchPayload() async {
    if (kIsWeb) return null;
    try {
      await init();
      final d = await _plugin.getNotificationAppLaunchDetails();
      if (d == null || !d.didNotificationLaunchApp) return null;
      if (d.notificationResponse?.actionId == actionSnooze) return null;
      return d.notificationResponse?.payload;
    } catch (e) {
      debugPrint('takeLaunchPayload error: $e');
      return null;
    }
  }

  /// Status izin saat ini, tanpa memunculkan dialog.
  Future<NotifPermission> permissionState() async {
    if (kIsWeb) {
      switch (web.webNotificationPermission()) {
        case 'granted':
          return NotifPermission.granted;
        case 'denied':
          return NotifPermission.denied;
        case 'default':
          return NotifPermission.undecided;
        default:
          return NotifPermission.unsupported;
      }
    }
    await init();
    final impl = _android;
    if (impl == null) return NotifPermission.granted;
    final enabled = await impl.areNotificationsEnabled();
    return enabled == false ? NotifPermission.denied : NotifPermission.granted;
  }

  /// Android 13+ butuh izin runtime POST_NOTIFICATIONS.
  /// Mengembalikan true bila notifikasi boleh tampil.
  Future<bool> requestPermission() async {
    if (kIsWeb) return web.requestWebNotificationPermission();
    await init();
    final impl = _android;
    if (impl == null) return true;
    final granted = await impl.requestNotificationsPermission();
    return granted ?? true;
  }

  /// Menampilkan satu peringatan. Melempar error bila gagal tampil.
  Future<void> showAlert(AqiAlert alert) async {
    if (kIsWeb) {
      final ok = web.showWebNotification(
        title: alert.title,
        body: alert.body,
        tag: alert.placeKey,
      );
      if (!ok) {
        throw StateError(
            'Notifikasi browser tidak ditampilkan (izin belum diberikan atau browser tidak mendukung).');
      }
      return;
    }
    await init();
    final ch = _channelFor(alert);
    await _plugin.show(
      id: _idFor(alert.placeKey),
      title: alert.title,
      body: alert.body,
      payload: alert.toPayload(),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          ch.id,
          ch.name,
          channelDescription: ch.description,
          importance: ch.importance,
          priority: _priorityFor(ch.importance),
          icon: _smallIcon,
          color: AqiHelper.color(alert.aqi),
          category: AndroidNotificationCategory.status,
          visibility: NotificationVisibility.public,
          subText: alert.placeName,
          showWhen: true,
          when: DateTime.now().millisecondsSinceEpoch,
          autoCancel: true,
          groupKey: _groupKey,
          ticker: alert.title,
          styleInformation: BigTextStyleInformation(
            alert.body,
            contentTitle: alert.title,
            summaryText: alert.placeName,
          ),
          actions: const [
            AndroidNotificationAction(
              actionOpen,
              'Lihat detail',
              showsUserInterface: true,
            ),
            AndroidNotificationAction(
              actionSnooze,
              'Tunda 3 jam',
            ),
          ],
        ),
      ),
    );
  }

  /// Ringkasan bila beberapa lokasi diperingatkan sekaligus, agar bilah
  /// notifikasi tidak penuh. Tidak bersuara.
  Future<void> showSummary(List<String> lines) async {
    if (kIsWeb || lines.length < 2) return;
    await init();
    await _plugin.show(
      id: _summaryId,
      title: '${lines.length} peringatan kualitas udara',
      body: lines.join('\n'),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _chWatch.id,
          _chWatch.name,
          channelDescription: _chWatch.description,
          importance: Importance.low,
          priority: Priority.low,
          icon: _smallIcon,
          groupKey: _groupKey,
          setAsGroupSummary: true,
          autoCancel: true,
          styleInformation: InboxStyleInformation(
            lines,
            contentTitle: '${lines.length} peringatan kualitas udara',
            summaryText: 'LUMAIR',
          ),
        ),
      ),
    );
  }

  /// Notifikasi contoh untuk memastikan izin dan tampilan berfungsi,
  /// tanpa bergantung pada kualitas udara saat ini.
  Future<void> showTest() async {
    const title = 'Notifikasi uji LUMAIR';
    const body = 'Jika pesan ini muncul, peringatan dini sudah berfungsi di '
        'perangkat ini.';
    if (kIsWeb) {
      final ok = web.showWebNotification(title: title, body: body, tag: 'lumair_test');
      if (!ok) {
        throw StateError('Notifikasi browser tidak ditampilkan.');
      }
      return;
    }
    await init();
    await _plugin.show(
      id: _testId,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _chWatch.id,
          _chWatch.name,
          channelDescription: _chWatch.description,
          importance: _chWatch.importance,
          priority: Priority.defaultPriority,
          icon: _smallIcon,
          color: const Color(0xFF10B981),
          autoCancel: true,
          styleInformation: const BigTextStyleInformation(body),
        ),
      ),
    );
  }

  /// ID stabil per lokasi: peringatan baru menggantikan yang lama,
  /// bukan menumpuk. (hashCode String tidak dijamin stabil → hash manual.)
  int _idFor(String key) {
    var h = 17;
    for (final c in key.codeUnits) {
      h = (h * 31 + c) & 0x3fffffff;
    }
    return h;
  }
}