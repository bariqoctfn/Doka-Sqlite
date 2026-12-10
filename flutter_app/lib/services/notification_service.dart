import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  static const int _savingsReminderId = 1001;
  static const int _budgetReminderId = 1002;

  Future<void> init() async {
    if (_ready || kIsWeb) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: android);
    await _plugin.initialize(settings: settings);

    // timezone for scheduled notifications
    tz.initializeTimeZones();
    try {
      final tzInfo = await FlutterTimezone.getLocalTimezone();
      final localName = tzInfo.identifier;
      tz.setLocalLocation(tz.getLocation(localName));
    } catch (_) {
      try {
        tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
      } catch (_) {}
    }

    await _requestPermission();
    _ready = true;
  }

  Future<void> _requestPermission() async {
    if (kIsWeb) return;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
    }
  }

  NotificationDetails _details({String channelId = 'doka_general', String channelName = 'DOKA'}) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: 'Notifikasi DOKA',
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
      ),
    );
  }

  Future<void> showNow({required int id, required String title, required String body, String channelId = 'doka_general', String channelName = 'DOKA'}) async {
    if (!_ready || kIsWeb) return;
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: _details(channelId: channelId, channelName: channelName),
    );
  }

  Future<void> showTransactionSaved({required String kind, required int amount, required String walletName}) async {
    final isIncome = kind == 'income';
    final title = isIncome ? 'Pemasukan dicatat' : 'Pengeluaran dicatat';
    final sign = isIncome ? '+' : '-';
    final body = '$sign Rp ${_fmt(amount)} ($walletName)';
    await showNow(id: DateTime.now().millisecondsSinceEpoch % 100000, title: title, body: body, channelId: 'doka_txn', channelName: 'Transaksi');
  }

  Future<void> showBudgetWarning({required int percent, required int remaining}) async {
    final title = percent >= 100 ? 'Anggaran terlampaui' : 'Anggaran hampir habis';
    final body = percent >= 100
        ? 'Pengeluaran sudah melebihi anggaran bulan ini.'
        : 'Anggaran sudah terpakai $percent%. Sisa Rp ${_fmt(remaining)}.';
    await showNow(id: 2001, title: title, body: body, channelId: 'doka_budget', channelName: 'Anggaran');
  }

  Future<void> scheduleDailySavingsReminder({required bool enabled, String? message}) async {
    if (kIsWeb) return;
    if (!_ready) await init();
    if (!_ready) return;
    if (!enabled) {
      await _plugin.cancel(id: _savingsReminderId);
      return;
    }
    await _plugin.zonedSchedule(
      id: _savingsReminderId,
      title: 'Pengingat tabungan',
      body: message ?? 'Yuk sisihkan uang untuk tabungan hari ini.',
      scheduledDate: _nextInstanceOf(hour: 20, minute: 0),
      notificationDetails: _details(channelId: 'doka_reminder', channelName: 'Pengingat'),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time, // daily
    );
  }

  Future<void> scheduleDailyBudgetReminder({required bool enabled}) async {
    if (kIsWeb) return;
    if (!_ready) await init();
    if (!_ready) return;
    if (!enabled) {
      await _plugin.cancel(id: _budgetReminderId);
      return;
    }
    await _plugin.zonedSchedule(
      id: _budgetReminderId,
      title: 'Cek anggaran harian',
      body: 'Jangan lupa cek pengeluaran dan anggaranmu hari ini.',
      scheduledDate: _nextInstanceOf(hour: 18, minute: 0),
      notificationDetails: _details(channelId: 'doka_reminder', channelName: 'Pengingat'),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  Future<void> cancelAllReminders() async {
    if (kIsWeb) return;
    if (!_ready) return;
    await _plugin.cancel(id: _savingsReminderId);
    await _plugin.cancel(id: _budgetReminderId);
  }

  tz.TZDateTime _nextInstanceOf({required int hour, required int minute}) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (scheduled.isBefore(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  String _fmt(int amount) {
    final s = amount.abs().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final posFromEnd = s.length - i;
      buf.write(s[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
    }
    return buf.toString();
  }
}
