import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'backstage.dart';

/// Local notifications, rescheduled on every sync. They only fire if you
/// stay away: any new sync pushes them out again. Local (not push) because
/// a self-hosted Backstage has no Firebase or APNs keys to send from.
class Reminders {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static const _key = 'reminders';

  // Days since you were last active → what the tree is doing by then.
  static const _steps = [
    (2, 'Your tree is thirsty 💧', 'The grass is drying. Ship one task or tick a habit to water it.'),
    (5, 'Your leaves are turning 🍂', 'Autumn is setting in. One shipped task brings the green back.'),
    (12, 'Winter is coming ❄️', 'Your tree is going bare. It never dies, and one task brings spring back.'),
  ];

  static Future<void> _init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier));
    } catch (_) {} // unknown zone: stays UTC, reminders drift a few hours at worst
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _ready = true;
  }

  static Future<bool> enabled() async => (await SharedPreferences.getInstance()).getBool(_key) ?? false;

  /// Asks the OS on the way in; returns whether reminders are now on.
  static Future<bool> setEnabled(bool on) async {
    await _init();
    var granted = on;
    if (on) {
      granted = await _plugin
                  .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
                  ?.requestPermissions(alert: true, sound: true) ??
              await _plugin
                  .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
                  ?.requestNotificationsPermission() ??
              false;
    }
    await (await SharedPreferences.getInstance()).setBool(_key, granted);
    if (!granted) await _plugin.cancelAll();
    return granted;
  }

  static Future<void> schedule(Json state) async {
    if (!await enabled()) return;
    await _init();
    await _plugin.cancelAll();
    final away = state['daysAway'] as int;
    final now = tz.TZDateTime.now(tz.local);
    // 6pm local, counted from the last active day.
    final lastActive = tz.TZDateTime(tz.local, now.year, now.month, now.day, 18).subtract(Duration(days: away));
    for (final (i, (days, title, body)) in _steps.indexed) {
      final at = lastActive.add(Duration(days: days));
      if (at.isBefore(now)) continue;
      await _plugin.zonedSchedule(
        id: i,
        scheduledDate: at,
        title: title,
        body: body,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('tree', 'Tree reminders', importance: Importance.defaultImportance),
          iOS: DarwinNotificationDetails(),
        ),
      );
    }
  }

  static Future<void> clear() async {
    if (!_ready) return;
    await _plugin.cancelAll();
  }
}
