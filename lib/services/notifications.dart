import 'dart:convert';
import 'dart:math';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/schema.dart';
import '../data/store.dart';

class GarageNotifications {
  GarageNotifications(this.store);
  final GarageStore store;
  final plugin = FlutterLocalNotificationsPlugin();
  void Function()? openMonthly;
  bool available = false;
  String? error;
  NotificationResponse? initial;
  Future<void> initialize() async {
    try {
      tzdata.initializeTimeZones();
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
      await plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
        ),
        onDidReceiveNotificationResponse: (response) {
          handle(response);
        },
      );
      initial = (await plugin.getNotificationAppLaunchDetails())
          ?.notificationResponse;
      available =
          await plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.areNotificationsEnabled() ??
          false;
    } catch (e) {
      error = 'Notifications unavailable: $e';
    }
  }

  Future<void> requestPermission() async {
    available =
        await plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission() ??
        false;
    await reschedule();
  }

  String get monthKey {
    final n = DateTime.now();
    return '${DateTime(n.year, n.month - 1).year}-${DateTime(n.year, n.month - 1).month.toString().padLeft(2, '0')}';
  }

  bool monthlyDone([DateTime? month]) {
    final m = month ?? DateTime(DateTime.now().year, DateTime.now().month - 1);
    final key = '${m.year}-${m.month.toString().padLeft(2, '0')}';
    if ((store.settings['skippedMonths'] as List? ?? []).contains(key)) {
      return true;
    }
    final desired = '${store.settings['preferredFormat'] ?? 'PDF'}';
    bool has(String fmt) => store.list('history').any((e) {
      if (e.text('format') != fmt || e.text('status') != 'Success') {
        return false;
      }
      if (fmt == 'ZIP') {
        final date = DateTime.tryParse(e.date);
        return date != null && !date.isBefore(DateTime(m.year, m.month + 1));
      }
      final filter = e.data['filter'] as Map?;
      return filter != null &&
          filter['vehicleId'] == null &&
          filter['resolvedStart'] ==
              DateTime(m.year, m.month).toIso8601String() &&
          filter['resolvedEnd'] ==
              DateTime(m.year, m.month + 1).toIso8601String();
    });
    return desired == 'All'
        ? has('PDF') && has('XLSX') && has('ZIP')
        : has(desired);
  }

  bool scheduledMonth(DateTime month) {
    final index = month.year * 12 + month.month - 1;
    final anchor = store.settings['frequencyAnchor'] as int? ?? index;
    final frequency = number(store.settings['frequency'] ?? 1);
    return (index - anchor) % max(1, frequency) == 0;
  }

  bool get monthlyPending {
    if (store.settings['monthlyEnabled'] == false || monthlyDone()) {
      return false;
    }
    final now = DateTime.now();
    if (!scheduledMonth(now)) return false;
    final day = min(
      number(store.settings['monthlyDay'] ?? 1),
      DateTime(now.year, now.month + 1, 0).day,
    );
    final due = DateTime(
      now.year,
      now.month,
      day,
      number(store.settings['hour'] ?? 9),
      number(store.settings['minute'] ?? 0),
    );
    final snooze = DateTime.tryParse('${store.settings['monthlySnooze']}');
    return !now.isBefore(due) && (snooze == null || !now.isBefore(snooze));
  }

  Future<void> handle(NotificationResponse response) async {
    try {
      final payload = jsonDecode(response.payload ?? '{}') as Map;
      if (payload['monthly'] == true) {
        if (response.actionId == 'tomorrow') {
          await store.updateSettings({
            'monthlySnooze': DateTime.now()
                .add(const Duration(days: 1))
                .toIso8601String(),
          });
          await reschedule();
        } else if (response.actionId == 'dismiss') {
          await skipMonth();
        } else {
          openMonthly?.call();
        }
      }
    } catch (e) {
      error = '$e';
    }
  }

  Future<void> skipMonth() async {
    await store.updateSettings({
      'skippedMonths': [
        ...(store.settings['skippedMonths'] as List? ?? []),
        monthKey,
      ],
    });
    await reschedule();
  }

  Future<void> snoozeMonthly() async {
    await store.updateSettings({
      'monthlySnooze': DateTime.now()
          .add(Duration(days: number(store.settings['snoozeDays'] ?? 1)))
          .toIso8601String(),
    });
    await reschedule();
  }

  Future<void> reschedule() async {
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
      await plugin.cancelAllPendingNotifications();
      available =
          await plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.areNotificationsEnabled() ??
          false;
      if (!available) return;
      var id = 1;
      final now = tz.TZDateTime.now(tz.local);
      Future<void> schedule(
        String title,
        String body,
        DateTime date,
        String payload, {
        bool monthly = false,
      }) async {
        final when = tz.TZDateTime.from(date, tz.local);
        if (!when.isAfter(now)) return;
        await plugin.zonedSchedule(
          id: id++,
          title: title,
          body: body,
          scheduledDate: when,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              'mygarage_reminders',
              'MyGarage reminders',
              channelDescription:
                  'Local maintenance, expiry and export reminders',
              importance: Importance.high,
              priority: Priority.high,
              actions: monthly
                  ? const [
                      AndroidNotificationAction(
                        'export',
                        'Export Now',
                        showsUserInterface: true,
                      ),
                      AndroidNotificationAction(
                        'tomorrow',
                        'Remind Me Tomorrow',
                        showsUserInterface: true,
                      ),
                      AndroidNotificationAction(
                        'dismiss',
                        'Dismiss',
                        showsUserInterface: true,
                      ),
                    ]
                  : null,
            ),
          ),
          payload: payload,
        );
      }

      for (final reminder in store.dueReminders.take(200)) {
        final d = DateTime.tryParse(reminder.date);
        if (d == null) continue;
        for (final lead in [7, 1, 0]) {
          await schedule(
            reminder.title,
            '${store.vehicleName(reminder.vehicleId)} • Due ${displayDate(reminder.date)}',
            DateTime(d.year, d.month, d.day, 9).subtract(Duration(days: lead)),
            jsonEncode({'id': reminder.id}),
          );
        }
      }
      if (store.settings['monthlyEnabled'] == false) return;
      final snooze = DateTime.tryParse('${store.settings['monthlySnooze']}');
      if (snooze != null && snooze.isAfter(now) && !monthlyDone()) {
        await schedule(
          'Your Monthly Vehicle Report Is Ready to Export',
          'Export last month’s records as PDF or Excel. Remember to back up your vehicle records.',
          snooze,
          jsonEncode({'monthly': true}),
          monthly: true,
        );
      }
      for (var i = 0; i < 24; i++) {
        final month = DateTime(now.year, now.month + i);
        if (!scheduledMonth(month)) continue;
        if (monthlyDone(DateTime(month.year, month.month - 1))) continue;
        final day = min(
          max(1, number(store.settings['monthlyDay'] ?? 1)),
          DateTime(month.year, month.month + 1, 0).day,
        );
        await schedule(
          'Your Monthly Vehicle Report Is Ready to Export',
          'Export last month’s service history, parts and expenses as PDF or Excel. Remember to back up your records.',
          DateTime(
            month.year,
            month.month,
            day,
            number(store.settings['hour'] ?? 9),
            number(store.settings['minute'] ?? 0),
          ),
          jsonEncode({'monthly': true}),
          monthly: true,
        );
      }
      error = null;
    } catch (e) {
      error = 'Could not schedule reminders: $e';
    }
  }
}
