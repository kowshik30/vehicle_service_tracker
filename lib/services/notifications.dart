import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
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
  void Function(String?)? openOdometer;
  void Function(String, bool)? openVehicle;
  String? requestedReportAction;
  bool available = false, _running = false, _again = false;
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
    final previous = DateTime(DateTime.now().year, DateTime.now().month - 1);
    return '${previous.year}-${previous.month.toString().padLeft(2, '0')}';
  }

  bool monthlyDone([DateTime? month]) {
    final m = month ?? DateTime(DateTime.now().year, DateTime.now().month - 1);
    final key = '${m.year}-${m.month.toString().padLeft(2, '0')}';
    if ((store.settings['skippedMonths'] as List? ?? []).contains(key)) {
      return true;
    }
    final preferred = '${store.settings['preferredFormat'] ?? 'PDF'}';
    bool has(String format) => format == 'ZIP'
        ? store
              .list('history')
              .any(
                (h) =>
                    h.text('format') == 'ZIP' &&
                    h.date.compareTo(dateOnly(DateTime(m.year, m.month + 1))) >=
                        0,
              )
        : store.monthlyExported(m, format: format);
    return preferred == 'All'
        ? has('PDF') && has('XLSX') && has('ZIP')
        : has(preferred);
  }

  bool scheduledMonth(DateTime month) {
    final index = month.year * 12 + month.month - 1;
    return (index - number(store.settings['frequencyAnchor'] ?? index)) %
            max(1, number(store.settings['frequency'] ?? 1)) ==
        0;
  }

  bool get monthlyPending =>
      store.settings['monthlyEnabled'] != false &&
      !monthlyDone() &&
      store.reminders.any(
        (r) =>
            r.data['monthly'] == true &&
            r.data['completed'] != true &&
            !(DateTime.tryParse(r.text('dueAt')) ?? dayNow()).isAfter(
              DateTime.now(),
            ) &&
            (!r.data.containsKey('rescheduled') ||
                r.date.compareTo(today()) <= 0),
      );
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

  Future<void> handle(NotificationResponse response) async {
    try {
      final payload = Map<String, dynamic>.from(
        jsonDecode(response.payload ?? '{}') as Map,
      );
      final action = response.actionId ?? '';
      if (payload['monthly'] == true) {
        if (action == 'tomorrow') {
          await snoozeMonthly();
        } else if (action == 'dismiss') {
          await skipMonth();
        } else {
          requestedReportAction = {
            'pdf': 'PDF',
            'excel': 'XLSX',
            'backup': 'ZIP',
            'all': 'All',
          }[action];
          openMonthly?.call();
        }
      } else if (payload['reminder'] is Map) {
        final reminder = Entry(
          'reminders',
          Map<String, dynamic>.from(payload['reminder'] as Map),
        );
        if (action == 'tomorrow' || action == 'later') {
          await store.reminderState(
            reminder,
            date: dateOnly(dayNow().add(const Duration(days: 1))),
          );
          await reschedule();
        } else if (action == 'skip') {
          await store.reminderState(reminder, complete: true);
          await reschedule();
        } else if (reminder.data['weekly'] == true) {
          openOdometer?.call(reminder.vehicleId);
        } else {
          openVehicle?.call(reminder.vehicleId, action == 'plan');
        }
      }
    } catch (e) {
      error = 'Could not open reminder: $e';
    }
  }

  int _id(String key) {
    final bytes = sha256.convert(utf8.encode(key)).bytes;
    return ((bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3]) &
        0x7fffffff;
  }

  NotificationDetails details({
    bool weekly = false,
    bool monthly = false,
    bool maintenance = false,
  }) => NotificationDetails(
    android: AndroidNotificationDetails(
      'mygarage_maintenance_v2',
      'MyGarage maintenance',
      channelDescription: 'Service, odometer, renewal and export reminders',
      importance: Importance.high,
      priority: Priority.high,
      actions: monthly
          ? const [
              AndroidNotificationAction(
                'pdf',
                'Export PDF',
                showsUserInterface: true,
              ),

              AndroidNotificationAction(
                'all',
                'Export All',
                showsUserInterface: true,
              ),
              AndroidNotificationAction(
                'tomorrow',
                'Remind Me Tomorrow',
                showsUserInterface: true,
              ),
            ]
          : weekly
          ? const [
              AndroidNotificationAction(
                'update',
                'Update Now',
                showsUserInterface: true,
              ),
              AndroidNotificationAction(
                'tomorrow',
                'Remind Me Tomorrow',
                showsUserInterface: true,
              ),
              AndroidNotificationAction(
                'skip',
                'Skip This Week',
                showsUserInterface: true,
              ),
            ]
          : maintenance
          ? const [
              AndroidNotificationAction(
                'view',
                'View Vehicle',
                showsUserInterface: true,
              ),
              AndroidNotificationAction(
                'plan',
                'Plan Service',
                showsUserInterface: true,
              ),
              AndroidNotificationAction(
                'later',
                'Remind Me Later',
                showsUserInterface: true,
              ),
            ]
          : null,
    ),
  );
  Future<void> reschedule() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await _schedule();
      } while (_again);
    } finally {
      _running = false;
    }
  }

  Future<void> _schedule() async {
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
      if (!available || store.settings['notificationsEnabled'] == false) return;
      final now = DateTime.now();
      Future<void> at(
        String key,
        String title,
        String body,
        DateTime date,
        Map<String, dynamic> payload, {
        bool weekly = false,
        bool monthly = false,
        bool maintenance = false,
      }) async {
        if (!date.isAfter(now)) return;
        await plugin.zonedSchedule(
          id: _id(key),
          title: title,
          body: body,
          scheduledDate: tz.TZDateTime.from(date, tz.local),
          notificationDetails: details(
            weekly: weekly,
            monthly: monthly,
            maintenance: maintenance,
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: jsonEncode(payload),
        );
      }

      final reminders = store.dueReminders;
      final currentCycles = {
        for (final s in store.maintenanceSchedules) s.id: s.cycle,
      };
      for (final old in store.list('notificationHistory')) {
        if (old.text('cycle') != currentCycles[old.text('scheduleId')]) {
          await plugin.cancel(id: _id(old.id));
        }
      }

      for (final reminder in reminders.where(
        (r) => r.data['schedule'] == true,
      )) {
        if (reminder.data['rescheduled'] == true &&
            reminder.date.compareTo(today()) > 0) {
          continue;
        }
        final schedule = store.maintenanceSchedules
            .where((s) => s.id == reminder.id)
            .firstOrNull;
        if (schedule == null || schedule.distanceStage == null) continue;
        final stage = schedule.distanceStage!;
        final ledgerId = 'notification-${schedule.id}-${schedule.cycle}-$stage';
        if (store.get(ledgerId) != null) continue;
        await plugin.show(
          id: _id(ledgerId),
          title:
              '${store.get(schedule.vehicleId)?.title} ${schedule.action == 'Service' ? 'Service' : schedule.name} ${stage == 'overdue'
                  ? 'Overdue'
                  : stage == 'due'
                  ? 'Due'
                  : 'Approaching'}',
          body:
              'Scheduled at ${schedule.nextKm} km; latest recorded ${schedule.latestKm} km. ${schedule.remainingKm! < 0 ? '${-schedule.remainingKm!} km overdue' : '${schedule.remainingKm} km remaining'}.',
          notificationDetails: details(maintenance: true),
          payload: jsonEncode({'reminder': reminder.data}),
        );
        await store.save(
          Entry('notificationHistory', {
            'id': ledgerId,
            'vehicleId': schedule.vehicleId,
            'name': schedule.name,
            'date': today(),
            'scheduleId': schedule.id,
            'cycle': schedule.cycle,
            'stage': stage,
            'status': 'Delivered',
          }),
        );
      }
      for (final r
          in reminders
              .where(
                (r) =>
                    r.data['weekly'] != true &&
                    r.data['monthly'] != true &&
                    r.data['backup'] != true,
              )
              .take(200)) {
        if (r.date.isEmpty) continue;
        if (r.data['expiry'] == true &&
            store.settings['documentRemindersEnabled'] == false) {
          continue;
        }
        final date = DateTime.tryParse(r.date);
        if (date == null) continue;
        final leads = r.data['rescheduled'] == true
            ? [0]
            : r.data['expiry'] == true
            ? List<int>.from(
                store.settings['documentLeadDays'] as List? ?? [30, 15, 7, 1],
              )
            : r.data['schedule'] == true
            ? List<int>.from(
                store.settings['serviceLeadDays'] as List? ?? [15, 7, 1, 0],
              )
            : [7, 1, 0];
        for (final lead in leads) {
          await at(
            '${r.id}-${r.text('cycle')}-$lead',
            r.title,
            '${store.vehicleName(r.vehicleId)} · Due ${displayDate(r.date)}',
            DateTime(
              date.year,
              date.month,
              date.day,
              9,
            ).subtract(Duration(days: lead)),
            {'reminder': r.data},
            maintenance: r.data['schedule'] == true,
          );
        }
      }
      for (final vehicle in store.activeVehicles) {
        if (vehicle.data['weeklyEnabled'] == false ||
            store.settings['weeklyEnabled'] == false) {
          continue;
        }
        final current = store.weeklyDate(vehicle, now);
        for (var week = -1; week < 16; week++) {
          final due = current.add(Duration(days: 7 * week));
          final generated = store.weeklyReminder(vehicle, due);
          final state =
              (store.settings['reminderStates'] as Map?)?[generated.id]
                  as Map? ??
              {};
          if (generated.data['completed'] == true ||
              state['completed'] == true) {
            continue;
          }
          final snooze = DateTime.tryParse('${state['date']}');
          final atDate = snooze == null
              ? due
              : DateTime(snooze.year, snooze.month, snooze.day, 18);
          await at(
            generated.id,
            'Time to update your vehicle kilometres',
            'Enter the latest odometer reading for ${vehicle.title} to keep service and maintenance reminders accurate.',
            atDate,
            {'reminder': generated.data},
            weekly: true,
          );
        }
      }
      if (store.settings['monthlyEnabled'] != false) {
        final snooze = DateTime.tryParse('${store.settings['monthlySnooze']}');
        if (snooze != null && !monthlyDone()) {
          await at(
            'monthly-snooze',
            'Monthly Vehicle Maintenance Report',
            'Export the previous month and keep your vehicle history backed up.',
            snooze,
            {'monthly': true},
            monthly: true,
          );
        }
        for (var i = 0; i < 24; i++) {
          final month = DateTime(now.year, now.month + i);
          if (!scheduledMonth(month) ||
              monthlyDone(DateTime(month.year, month.month - 1))) {
            continue;
          }
          final day = min(
            max(1, number(store.settings['monthlyDay'] ?? 1)),
            DateTime(month.year, month.month + 1, 0).day,
          );
          final state =
              (store.settings['reminderStates']
                      as Map?)?['monthly-${dateOnly(DateTime(month.year, month.month - 1))}']
                  as Map? ??
              {};
          if (state['completed'] == true) continue;
          final override = DateTime.tryParse('${state['date']}');
          await at(
            'monthly-${month.year}-${month.month}',
            'Monthly Vehicle Maintenance Report',
            "Your previous month's vehicle maintenance records are available. Export your monthly PDF report and keep your vehicle history backed up.",
            override == null
                ? DateTime(
                    month.year,
                    month.month,
                    day,
                    number(store.settings['hour'] ?? 9),
                    number(store.settings['minute'] ?? 0),
                  )
                : DateTime(override.year, override.month, override.day, 9),
            {'monthly': true},
            monthly: true,
          );
        }
      }
      error = null;
    } catch (e) {
      error = 'Could not schedule reminders: $e';
    }
  }
}
