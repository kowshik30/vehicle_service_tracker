import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'schema.dart';
import 'maintenance.dart';

class GarageStore extends ChangeNotifier {
  late Database db;
  late Directory root;
  List<Entry> records = [];
  Map<String, dynamic> settings = {};
  MaintenanceEngine get engine => MaintenanceEngine(records, settings);
  List<Entry> get activeVehicles =>
      list('vehicles').where((v) => v.data['archived'] != true).toList();
  Future<void> initialize() async {
    root = await getApplicationSupportDirectory();
    await Directory(p.join(root.path, 'attachments')).create(recursive: true);
    await Directory(p.join(root.path, 'exports')).create(recursive: true);
    db = await openDatabase(
      p.join(root.path, 'mygarage.db'),
      version: 2,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE records (id TEXT PRIMARY KEY, kind TEXT NOT NULL, vehicle_id TEXT, data TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE INDEX records_vehicle ON records(vehicle_id,kind)',
        );
        await db.execute(
          'CREATE TABLE settings (id INTEGER PRIMARY KEY CHECK(id=1), data TEXT NOT NULL)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        // The JSON record envelope remains compatible; normalize v1 data below.
      },
    );
    await reload();
    if (settings['modelVersion'] != 2) {
      final upgraded = records.map(upgradeEntry).toList();
      final logs = <Entry>[];
      for (final e in upgraded.where(
        (e) =>
            e.kind == 'services' &&
            e.text('status') == 'Completed' &&
            e.text('km').isNotEmpty,
      )) {
        logs.add(
          Entry('odometer', {
            'id': 'reading-${e.id}',
            'vehicleId': e.vehicleId,
            'date': e.date,
            'km': e.text('km'),
            'sourceId': e.id,
            'sourceKind': e.kind,
            'name': 'Service odometer',
            'recordedAt': e.date,
          }),
        );
      }
      await replaceAll(
        [...upgraded, ...logs.where((l) => !upgraded.any((e) => e.id == l.id))],
        {...settings, 'modelVersion': 2, 'preferredFormat': 'PDF'},
      );
    }
    if (settings['frequencyAnchor'] == null) {
      await updateSettings({
        'frequencyAnchor': DateTime.now().year * 12 + DateTime.now().month - 1,
      });
    }
  }

  Future<void> reload() async {
    records = (await db.query('records'))
        .map(
          (r) => Entry(
            r['kind'] as String,
            Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map),
          ),
        )
        .toList();
    final saved = await db.query('settings');
    settings = saved.isEmpty
        ? {}
        : Map<String, dynamic>.from(
            jsonDecode(saved.first['data'] as String) as Map,
          );
    notifyListeners();
  }

  List<Entry> list(String kind, [String? vehicle]) =>
      records
          .where(
            (r) =>
                r.kind == kind && (vehicle == null || r.vehicleId == vehicle),
          )
          .toList()
        ..sort((a, b) {
          final date = b.date.compareTo(a.date);
          return date != 0
              ? date
              : b.text('recordedAt').compareTo(a.text('recordedAt'));
        });
  Entry? get(String id) {
    for (final r in records) {
      if (r.id == id) return r;
    }
    return null;
  }

  String vehicleName(String id) {
    final v = get(id);
    return v == null
        ? id.isEmpty
              ? 'All vehicles'
              : 'Deleted vehicle'
        : '${v.title} · ${v.text('registration')}';
  }

  Entry? latestReading(String vehicle) => engine.latestReading(vehicle);
  List<Entry> get allParts => [
    for (final v in list('vehicles')) ...engine.parts(v.id),
  ];
  List<MaintenanceSchedule> get maintenanceSchedules => [
    for (final v in activeVehicles) engine.service(v),
    for (final v in activeVehicles) ...engine.partSchedules(v),
  ];
  String? odometerConflict(Entry entry) {
    if (entry.text('km').isEmpty ||
        !['odometer', 'services', 'fuel', 'parts'].contains(entry.kind) ||
        (entry.kind == 'services' && entry.text('status') != 'Completed')) {
      return null;
    }
    final old = get(entry.id);
    if (old != null &&
        old.vehicleId == entry.vehicleId &&
        old.text('km') == entry.text('km') &&
        old.date == entry.date &&
        !(entry.kind == 'services' && old.text('status') != 'Completed')) {
      return null;
    }
    final reading = entry.amount('km');
    final logs = list(
      'odometer',
      entry.vehicleId,
    ).where((r) => r.id != entry.id && r.text('sourceId') != entry.id).toList();
    final previous = logs
        .where((r) => r.date.compareTo(entry.date) <= 0)
        .toList();
    final later = logs.where((r) => r.date.compareTo(entry.date) > 0).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    if (previous.isNotEmpty && reading < previous.first.amount('km')) {
      return 'This reading is below the previous ${previous.first.text('km')} km recorded on ${displayDate(previous.first.date)}.';
    }
    if (later.isNotEmpty && reading > later.first.amount('km')) {
      return 'This reading is above the later ${later.first.text('km')} km recorded on ${displayDate(later.first.date)}.';
    }
    return null;
  }

  Future<void> save(Entry entry) async {
    entry.data['id'] ??= newId();
    if (entry.kind != 'vehicles' &&
        !internalKinds.contains(entry.kind) &&
        !legacyKinds.contains(entry.kind) &&
        get(entry.vehicleId)?.kind != 'vehicles') {
      throw const FormatException('Choose an existing vehicle.');
    }
    final old = get(entry.id);
    final now = DateTime.now().toIso8601String();
    entry.data['recordedAt'] ??= now;
    if (entry.kind == 'odometer' &&
        (old == null ||
            old.text('km') != entry.text('km') ||
            old.date != entry.date)) {
      entry.data['recordedAt'] = now;
    }
    entry.data['updatedAt'] = now;
    entry.data['createdAt'] ??= now;
    if (odometerConflict(entry) != null &&
        entry.text('correctionReason').trim().isEmpty) {
      throw const FormatException(
        'Confirm the odometer correction with a reason.',
      );
    }
    final previous = get(entry.id);
    await db.transaction((txn) async {
      Future<void> insert(Entry e) => txn
          .insert('records', {
            'id': e.id,
            'kind': e.kind,
            'vehicle_id': e.vehicleId,
            'data': jsonEncode(e.data),
          }, conflictAlgorithm: ConflictAlgorithm.replace)
          .then((_) {});
      await insert(entry);
      if ([
        'services',
        'parts',
        'fuel',
        'odometer',
        'issues',
        'insurance',
        'documents',
      ].contains(entry.kind)) {
        final title = entry.kind == 'services'
            ? '${entry.title} · ${entry.text('status')}'
            : entry.kind == 'parts'
            ? '${entry.title} · ${entry.text('action')}'
            : entry.kind == 'odometer'
            ? 'Odometer recorded: ${entry.text('km')} km'
            : entry.kind == 'issues'
            ? 'Issue reported: ${entry.title}'
            : entry.kind == 'insurance'
            ? 'Insurance policy: ${entry.title}'
            : entry.kind == 'documents'
            ? 'Document saved: ${entry.title}'
            : 'Fuel / charging recorded';
        await insert(
          Entry('activity', {
            'id': 'activity-${entry.kind}-${entry.id}',
            'vehicleId': entry.vehicleId,
            'sourceId': entry.id,
            'sourceKind': entry.kind,
            'activityType': entry.kind,
            'name': title,
            'date': entry.date.isEmpty ? today() : entry.date,
            'km': entry.text('km'),
            'notes': entry.text('notes'),
            'recordedAt': entry.text('recordedAt'),
          }),
        );
        if (entry.kind == 'issues' &&
            entry.text('status') == 'Resolved' &&
            previous?.text('status') != 'Resolved') {
          await insert(
            Entry('activity', {
              'id': 'resolved-${entry.id}-${newId()}',
              'vehicleId': entry.vehicleId,
              'sourceId': entry.id,
              'sourceKind': 'issues',
              'activityType': 'issue resolution',
              'name': 'Issue resolved: ${entry.title}',
              'date': entry.text('resolvedDate').isEmpty
                  ? today()
                  : entry.text('resolvedDate'),
              'recordedAt': entry.text('recordedAt'),
            }),
          );
        }
      }

      if (['services', 'fuel', 'parts', 'vehicles'].contains(entry.kind)) {
        final sourceKm = entry.kind == 'vehicles'
            ? entry.text('initialKm')
            : entry.text('km');
        final canRecord =
            entry.kind != 'services' || entry.text('status') == 'Completed';
        final existingReading = get('reading-${entry.id}');
        final effectiveDate = entry.kind == 'vehicles'
            ? (entry.text('initialDate').isEmpty
                  ? today()
                  : entry.text('initialDate'))
            : entry.date;
        final readingTime =
            existingReading != null &&
                existingReading.text('km') == sourceKm &&
                existingReading.date == effectiveDate
            ? existingReading.text('recordedAt')
            : now;
        await txn.delete(
          'records',
          where: "kind='odometer' AND id=?",
          whereArgs: ['reading-${entry.id}'],
        );
        if (sourceKm.isNotEmpty && canRecord) {
          await insert(
            Entry('odometer', {
              'id': 'reading-${entry.id}',
              'vehicleId': entry.kind == 'vehicles'
                  ? entry.id
                  : entry.vehicleId,
              'date': entry.kind == 'vehicles'
                  ? entry.text('initialDate').isEmpty
                        ? today()
                        : entry.text('initialDate')
                  : entry.date,
              'km': sourceKm,
              'sourceId': entry.id,
              'sourceKind': entry.kind,
              'name': '${labels[entry.kind]} reading',
              'correctionReason': entry.text('correctionReason'),
              'recordedAt': readingTime,
            }),
          );
        }
      }
      if (entry.kind == 'services') {
        if (entry.text('centre').trim().isNotEmpty) {
          final existing = list('centres', entry.vehicleId)
              .where((c) => partKey(c.title) == partKey(entry.text('centre')))
              .firstOrNull;
          await insert(
            Entry('centres', {
              ...?existing?.data,
              'id': existing?.id ?? newId(),
              'vehicleId': entry.vehicleId,
              'name': entry.text('centre'),
              'contact': entry.text('contact').isEmpty
                  ? existing?.text('contact') ?? ''
                  : entry.text('contact'),
            }),
          );
        }
        // Links belong to the service; removing a selection unlinks it safely.
        final selected = (entry.data['issueIds'] as List? ?? []).cast<String>();
        for (final issue in list('issues', entry.vehicleId)) {
          final links = List<String>.from(
            issue.data['serviceIds'] as List? ?? [],
          )..remove(entry.id);
          if (selected.contains(issue.id)) links.add(entry.id);
          final resolve =
              selected.contains(issue.id) &&
              entry.text('status') == 'Completed' &&
              entry.data['resolveIssues'] == true;
          if (resolve && issue.text('status') != 'Resolved') {
            await insert(
              Entry('activity', {
                'id': 'resolved-${issue.id}-${entry.id}',
                'vehicleId': issue.vehicleId,
                'sourceId': issue.id,
                'sourceKind': 'issues',
                'activityType': 'issue resolution',
                'name': 'Issue resolved: ${issue.title}',
                'date': entry.date,
                'recordedAt': now,
              }),
            );
          }
          if (resolve ||
              jsonEncode(links) != jsonEncode(issue.data['serviceIds'] ?? [])) {
            await insert(
              Entry('issues', {
                ...issue.data,
                'serviceIds': links,
                if (resolve) 'status': 'Resolved',
                if (resolve) 'resolvedDate': entry.date,
              }),
            );
          }
        }
      }
    });
    await reload();
  }

  Future<void> delete(Entry entry) async {
    await db.transaction((txn) async {
      final dependent = records
          .where((e) => e.text('sourceId') == entry.id)
          .map((e) => e.id)
          .toList();
      for (final id in dependent) {
        await txn.delete('records', where: 'id=?', whereArgs: [id]);
      }
      if (entry.kind == 'vehicles') {
        await txn.delete(
          'records',
          where: "vehicle_id=? AND kind!='history'",
          whereArgs: [entry.id],
        );
      }
      await txn.delete('records', where: 'id=?', whereArgs: [entry.id]);
      if (entry.kind == 'issues') {
        for (final service in list('services', entry.vehicleId)) {
          final ids = List<String>.from(service.data['issueIds'] as List? ?? [])
            ..remove(entry.id);
          await txn.update(
            'records',
            {
              'data': jsonEncode({...service.data, 'issueIds': ids}),
            },
            where: 'id=?',
            whereArgs: [service.id],
          );
        }
      }
      if (entry.kind == 'services') {
        for (final issue in list('issues', entry.vehicleId)) {
          final links = List<String>.from(
            issue.data['serviceIds'] as List? ?? [],
          )..remove(entry.id);
          await txn.update(
            'records',
            {
              'data': jsonEncode({...issue.data, 'serviceIds': links}),
            },
            where: 'id=?',
            whereArgs: [issue.id],
          );
        }
      }
    });
    await reload();
    await cleanAttachments();
  }

  Future<void> updateSettings(Map<String, dynamic> values) async {
    settings = {...settings, ...values};
    await db.insert('settings', {
      'id': 1,
      'data': jsonEncode(settings),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    notifyListeners();
  }

  Set<String> get attachmentIds {
    final result = <String>{};
    void visit(dynamic value) {
      if (value is Map) {
        for (final item in value.entries) {
          if (item.key == 'attachment' &&
              item.value is String &&
              (item.value as String).isNotEmpty) {
            result.add(item.value as String);
          } else {
            visit(item.value);
          }
        }
      }
      if (value is List) {
        for (final item in value) {
          visit(item);
        }
      }
    }

    for (final r in records) {
      visit(r.data);
    }
    return result;
  }

  Future<void> cleanAttachments() async {
    final used = attachmentIds;
    await for (final f in Directory(p.join(root.path, 'attachments')).list()) {
      if (f is File && !used.contains(p.basename(f.path))) await f.delete();
    }
  }

  String attachmentPath(String name) {
    if (name != p.basename(name)) {
      throw const FormatException('Invalid attachment path');
    }
    return p.join(root.path, 'attachments', name);
  }

  Future<String> importAttachment(String source) async {
    final name = '${newId()}${p.extension(source).toLowerCase()}';
    await File(source).copy(attachmentPath(name));
    return name;
  }

  DateTime weeklyDate(Entry vehicle, DateTime reference) {
    final configured = vehicle.text('weeklyDay').isEmpty
        ? '${settings['weeklyDay'] ?? 'Sunday'}'
        : vehicle.text('weeklyDay');
    final weekday = weekdays.indexOf(configured) + 1;
    final day = DateTime(
      reference.year,
      reference.month,
      reference.day,
    ).add(Duration(days: weekday - reference.weekday));
    final time =
        (vehicle.text('weeklyTime').isEmpty
                ? '${settings['weeklyTime'] ?? '18:00'}'
                : vehicle.text('weeklyTime'))
            .split(':');
    return DateTime(
      day.year,
      day.month,
      day.day,
      number(time.first),
      number(time.last),
    );
  }

  bool weeklyUpdated(Entry vehicle, DateTime due) {
    final start = DateTime(
      due.year,
      due.month,
      due.day,
    ).subtract(const Duration(days: 6));
    final end =
        (due.isBefore(DateTime.now())
                ? dayNow()
                : DateTime(due.year, due.month, due.day))
            .add(const Duration(days: 1));
    return list('odometer', vehicle.id).any((e) {
      final d = DateTime.tryParse(e.date);
      return d != null &&
          !d.isBefore(start) &&
          !d.isAfter(dayNow()) &&
          d.isBefore(end);
    });
  }

  Entry weeklyReminder(Entry v, DateTime due) => Entry('reminders', {
    'id': 'weekly-${v.id}-${dateOnly(due)}',
    'vehicleId': v.id,
    'name': 'Update odometer',
    'date': dateOnly(due),
    'dueAt': due.toIso8601String(),
    'automatic': true,
    'weekly': true,
    'period': dateOnly(due),
    'completed': weeklyUpdated(v, due),
    'reminderType': 'Weekly odometer',
  });
  bool monthlyExported(DateTime month, {String format = 'PDF'}) =>
      list('history').any(
        (e) =>
            e.text('format') == format &&
            e.text('status') == 'Success' &&
            e.vehicleId.isEmpty &&
            (e.data['filter'] as Map?)?['resolvedStart'] ==
                DateTime(month.year, month.month).toIso8601String() &&
            (e.data['filter'] as Map?)?['resolvedEnd'] ==
                DateTime(month.year, month.month + 1).toIso8601String(),
      );
  List<Entry> get reminders {
    final result = <Entry>[
      ...list('reminders')
          .where((r) => activeVehicles.any((v) => v.id == r.vehicleId)),
    ];
    result.addAll(
      maintenanceSchedules
          .where((s) => s.configured)
          .map((s) => s.asReminder()),
    );
    for (final v in activeVehicles) {
      if (v.data['weeklyEnabled'] != false &&
          settings['weeklyEnabled'] != false) {
        final current = weeklyDate(v, DateTime.now());
        final previous = current.subtract(const Duration(days: 7));
        final created = DateTime.tryParse(v.text('createdAt'));
        if (created != null &&
            !created.isAfter(previous) &&
            !weeklyUpdated(v, previous)) {
          result.add(weeklyReminder(v, previous));
        }
        result.add(weeklyReminder(v, current));
      }
      final sources = [
        v,
        ...[
          (list(
                'insurance',
                v.id,
              ).where((p) => p.date.compareTo(today()) <= 0).firstOrNull ??
              list('insurance', v.id).firstOrNull),
        ].whereType<Entry>(),
        ...list('documents', v.id),
        ...engine.parts(v.id).where((p) => p.text('action') == 'Replaced'),
      ];
      final seen = <String>{};
      for (final r in sources) {
        final fields = r.kind == 'vehicles'
            ? {
                'warrantyExpiry': 'Vehicle warranty',
                'registrationExpiry': 'RC renewal',
              }
            : r.kind == 'insurance'
            ? {
                'expiryDate': 'Insurance renewal',
                'thirdPartyExpiry': 'Third-party renewal',
                'ownDamageExpiry': 'Own-damage renewal',
              }
            : r.kind == 'documents'
            ? {'expiryDate': '${r.text('documentType')} renewal'}
            : {'warrantyExpiry': '${r.title} warranty'};
        for (final f in fields.entries) {
          if (r.text(f.key).isEmpty) continue;
          // Older documents/part warranties remain in history; latest item drives alerts.
          final key =
              '${r.kind}:${r.kind == 'documents'
                  ? ['RC book', 'PUC certificate', 'Insurance policy'].contains(r.text('documentType'))
                        ? r.text('documentType')
                        : '${r.text('documentType')}:${partKey(r.title)}'
                  : partKey(r.title)}:${f.key}';
          if (!seen.add(key)) continue;
          result.add(
            Entry('reminders', {
              'id': 'expiry-${r.id}-${f.key}',
              'vehicleId': v.id,
              'name': f.value,
              'date': r.text(f.key),
              'automatic': true,
              'expiry': true,
              'sourceId': r.text('serviceId').isEmpty
                  ? r.id
                  : r.text('serviceId'),
              'reminderType': f.value,
            }),
          );
        }
      }
    }
    final now = DateTime.now();
    final previous = DateTime(now.year, now.month - 1);
    final requestedDay = number(settings['monthlyDay'] ?? 1);
    final lastDay = DateTime(now.year, now.month + 1, 0).day;
    final monthlyDate = DateTime(
      now.year,
      now.month,
      requestedDay > lastDay ? lastDay : requestedDay,
      number(settings['hour'] ?? 9),
      number(settings['minute'] ?? 0),
    );
    if (settings['monthlyEnabled'] != false) {
      final done =
          monthlyExported(previous) ||
          (settings['skippedMonths'] as List? ?? []).contains(
            '${previous.year}-${previous.month.toString().padLeft(2, '0')}',
          );
      result.add(
        Entry('reminders', {
          'id': 'monthly-${dateOnly(previous)}',
          'vehicleId': '',
          'name': 'Monthly maintenance report',
          'date': dateOnly(monthlyDate),
          'dueAt': monthlyDate.toIso8601String(),
          'automatic': true,
          'monthly': true,
          'completed': done,
          'reminderType': 'Monthly PDF',
        }),
      );
      final backedUp = list('history').any(
        (e) =>
            e.text('format') == 'ZIP' &&
            e.date.compareTo(dateOnly(DateTime(now.year, now.month))) >= 0,
      );
      result.add(
        Entry('reminders', {
          'id': 'backup-${now.year}-${now.month}',
          'vehicleId': '',
          'name': 'Create complete backup',
          'date': dateOnly(monthlyDate),
          'automatic': true,
          'backup': true,
          'completed': backedUp,
          'reminderType': 'Data backup',
        }),
      );
    }
    final states = settings['reminderStates'] as Map? ?? {};
    return result.map((r) {
      final state = Map<String, dynamic>.from(states[r.id] as Map? ?? {});
      if (r.data['schedule'] == true && state['cycle'] != r.data['cycle']) {
        state.clear();
      }
      return Entry('reminders', {
        ...r.data,
        ...state,
        if (state['date'] != null) 'rescheduled': true,
      });
    }).toList()..sort((a, b) => a.date.compareTo(b.date));
  }

  List<Entry> get dueReminders =>
      reminders.where((r) => r.data['completed'] != true).toList();
  Future<void> reminderState(
    Entry r, {
    bool complete = false,
    String? date,
  }) async {
    if (r.data['automatic'] == true) {
      final states = Map<String, dynamic>.from(
        settings['reminderStates'] as Map? ?? {},
      );
      states[r.id] = {
        'completed': complete,
        'date': ?date,
        if (r.data['cycle'] != null) 'cycle': r.data['cycle'],
      };
      await updateSettings({'reminderStates': states});
    } else {
      await save(
        Entry('reminders', {...r.data, 'completed': complete, 'date': ?date}),
      );
    }
  }

  List<Entry> activity([String? vehicle]) {
    final events = <Entry>[];
    void add(
      Entry source,
      String name, {
      String? date,
      String? id,
      String? type,
    }) {
      events.add(
        Entry('activity', {
          'id': id ?? 'activity-${source.kind}-${source.id}',
          'sourceId': source.text('serviceId').isEmpty
              ? source.id
              : source.text('serviceId'),
          'sourceKind': source.text('serviceId').isEmpty
              ? source.kind
              : 'services',
          'vehicleId': source.vehicleId,
          'name': name,
          'date': date ?? source.date,
          'activityType': type ?? source.kind,
          'km': source.text('km'),
          'notes': source.text('notes'),
          'recordedAt': source.text('recordedAt'),
        }),
      );
    }

    for (final r in records.where(
      (r) => vehicle == null || r.vehicleId == vehicle,
    )) {
      switch (r.kind) {
        case 'services':
          add(r, '${r.title} · ${r.text('status')}');
        case 'parts':
          add(r, '${r.title} · ${r.text('action')}');
        case 'fuel':
          add(
            r,
            '${get(r.vehicleId)?.text('fuel') == 'Electric' ? 'Charging' : 'Fuel refill'} recorded',
          );
        case 'odometer':
          add(r, 'Odometer recorded: ${r.text('km')} km');
        case 'insurance':
          add(r, 'Insurance policy: ${r.title}');
        case 'documents':
          add(
            r,
            'Document saved: ${r.title}',
            date: r.date.isEmpty
                ? r.text('createdAt').split('T').first
                : r.date,
          );
        case 'issues':
          add(r, 'Issue reported: ${r.title}');
          if (r.text('status') == 'Resolved') {
            add(
              r,
              'Issue resolved: ${r.title}',
              date: r.text('resolvedDate').isEmpty
                  ? r.text('recordedAt').split('T').first
                  : r.text('resolvedDate'),
              id: 'resolved-${r.id}',
              type: 'issue resolution',
            );
          }
      }
    }
    for (final part in allParts.where(
      (r) =>
          r.data['serviceId'] != null &&
          (vehicle == null || r.vehicleId == vehicle),
    )) {
      add(part, '${part.title} · ${part.text('action')}');
    }
    final merged = {for (final e in events) e.id: e};
    for (final e in list('activity', vehicle)) {
      merged[e.id] = e;
    }
    final persistedResolutions = list('activity', vehicle)
        .where((e) => e.text('activityType') == 'issue resolution')
        .map((e) => e.text('sourceId'))
        .toSet();
    merged.removeWhere(
      (key, value) =>
          key == 'resolved-${value.text('sourceId')}' &&
          persistedResolutions.contains(value.text('sourceId')),
    );
    return merged.values.toList()..sort((a, b) => b.date.compareTo(a.date));
  }

  Map<String, dynamic> snapshot() => {
    'version': 2,
    'records': records.map((r) => r.toJson()).toList(),
    'settings': settings,
  };
  Future<void> replaceAll(
    List<Entry> entries,
    Map<String, dynamic> config, {
    void Function()? onCommitted,
  }) async {
    await db.transaction((txn) async {
      await txn.delete('records');
      for (final e in entries) {
        await txn.insert('records', {
          'id': e.id,
          'kind': e.kind,
          'vehicle_id': e.vehicleId,
          'data': jsonEncode(e.data),
        });
      }
      await txn.insert('settings', {
        'id': 1,
        'data': jsonEncode(config),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    onCommitted?.call();
    await reload();
  }

  Future<void> reset() async {
    await replaceAll([], {'modelVersion': 2});
    await cleanAttachments();
    await for (final file in Directory(p.join(root.path, 'exports')).list()) {
      if (file is File) await file.delete();
    }
  }
}
