import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'schema.dart';

class GarageStore extends ChangeNotifier {
  late Database db;
  late Directory root;
  List<Entry> records = [];
  Map<String, dynamic> settings = {};
  Future<void> initialize() async {
    root = await getApplicationSupportDirectory();
    await Directory(p.join(root.path, 'attachments')).create(recursive: true);
    await Directory(p.join(root.path, 'exports')).create(recursive: true);
    db = await openDatabase(
      p.join(root.path, 'mygarage.db'),
      version: 1,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE records (id TEXT PRIMARY KEY, kind TEXT NOT NULL, vehicle_id TEXT, data TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE INDEX records_vehicle ON records(vehicle_id, kind)',
        );
        await db.execute(
          'CREATE TABLE settings (id INTEGER PRIMARY KEY CHECK(id=1), data TEXT NOT NULL)',
        );
      },
    );
    await reload();
    if (settings['frequencyAnchor'] == null) {
      final now = DateTime.now();
      await updateSettings({'frequencyAnchor': now.year * 12 + now.month - 1});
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
        ..sort((a, b) => b.date.compareTo(a.date));
  Entry? get(String id) {
    for (final r in records) {
      if (r.id == id) return r;
    }
    return null;
  }

  String vehicleName(String id) {
    final v = get(id);
    return v == null
        ? (id.isEmpty ? 'All vehicles' : 'Deleted vehicle')
        : '${v.title} · ${v.text('registration')}';
  }

  Future<void> save(Entry entry) async {
    entry.data['id'] ??= newId();
    if (entry.kind == 'services') {
      entry.data['total'] = serviceTotal(entry.data);
    }
    if (entry.kind == 'parts') entry.data['total'] = partTotal(entry.data);
    await db.transaction((txn) async {
      Future<void> insert(Entry value) => txn
          .insert('records', {
            'id': value.id,
            'kind': value.kind,
            'vehicle_id': value.vehicleId,
            'data': jsonEncode(value.data),
          }, conflictAlgorithm: ConflictAlgorithm.replace)
          .then((_) {});
      await insert(entry);
      if (entry.kind == 'services' && entry.text('centre').trim().isNotEmpty) {
        final matches = list('centres', entry.vehicleId).where(
          (c) =>
              c.title.toLowerCase().trim() ==
              entry.text('centre').toLowerCase().trim(),
        );
        final existing = matches.isEmpty ? null : matches.first;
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
    });
    await reload();
  }

  Future<void> delete(Entry entry) async {
    await db.transaction((txn) async {
      if (entry.kind == 'vehicles') {
        await txn.delete(
          'records',
          where: "vehicle_id = ? AND kind != 'history'",
          whereArgs: [entry.id],
        );
      }
      await txn.delete('records', where: 'id = ?', whereArgs: [entry.id]);
    });
    await reload();
    await cleanAttachments();
  }

  Future<void> updateSettings(Map<String, dynamic> values) async {
    final updated = {...settings, ...values};
    await db.insert('settings', {
      'id': 1,
      'data': jsonEncode(updated),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    settings = updated;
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

  List<Entry> get allParts => [
    ...list('parts'),
    for (final s in list('services'))
      for (final raw in (s.data['parts'] as List? ?? []))
        Entry('parts', {
          ...Map<String, dynamic>.from(raw as Map),
          'vehicleId': s.vehicleId,
          'serviceId': s.id,
          'date': s.date,
          'km': s.data['km'] ?? raw['km'],
          'total': partTotal(Map<String, dynamic>.from(raw)),
        }),
  ]..sort((a, b) => b.date.compareTo(a.date));
  List<Entry> get expenses => [
    ...list('expenses'),
    for (final s in list('services'))
      Entry('expenses', {
        ...s.data,
        'category': 'Service',
        'source': 'services',
        'name': s.title,
      }),
    for (final part in list('parts'))
      Entry('expenses', {
        ...part.data,
        'category': 'Spare parts',
        'source': 'parts',
      }),
    for (final policy in list('insurance'))
      Entry('expenses', {
        ...policy.data,
        'date': policy.text('startDate'),
        'total': policy.amount('premium'),
        'category': 'Insurance',
        'source': 'insurance',
        'name': policy.title,
      }),
  ]..sort((a, b) => b.date.compareTo(a.date));
  List<Entry> get dueReminders {
    final result = [
      ...list('reminders').where((r) => r.data['completed'] != true),
    ];
    for (final r in records) {
      final fields = switch (r.kind) {
        'vehicles' => {
          'warrantyExpiry': 'Vehicle warranty',
          'registrationExpiry': 'RC expiry',
        },
        'services' => {'nextDate': 'General service'},
        'parts' => {
          'nextDate': 'Spare part replacement',
          'warrantyExpiry': 'Part warranty',
        },
        'insurance' => {
          'expiryDate': 'Insurance expiry',
          'thirdPartyExpiry': 'Third-party expiry',
          'ownDamageExpiry': 'Own-damage expiry',
        },
        'documents' => {'expiryDate': '${r.text('documentType')} expiry'},
        _ => <String, String>{},
      };
      for (final f in fields.entries) {
        final date = r.text(f.key);
        if (date.isEmpty) continue;
        // A newer policy/service supersedes automatic reminders for the old one.
        if (r.kind == 'insurance' &&
            list('insurance', r.vehicleId).any(
              (x) =>
                  x.id != r.id &&
                  x.text('startDate').compareTo(r.text('startDate')) > 0,
            )) {
          continue;
        }
        if (r.kind == 'services' &&
            list('services', r.vehicleId).first.id != r.id) {
          continue;
        }
        final id = '${r.id}-${f.key}';
        final state = Map<String, dynamic>.from(
          (settings['reminderStates'] as Map?)?[id] as Map? ?? {},
        );
        if (state['completed'] == true) continue;
        result.add(
          Entry('reminders', {
            'id': id,
            'vehicleId': r.kind == 'vehicles' ? r.id : r.vehicleId,
            'name': '${f.value}: ${r.title}',
            'date': state['date'] ?? date,
            'automatic': true,
          }),
        );
      }
      if (r.kind == 'services') {
        for (final part in (r.data['parts'] as List? ?? [])) {
          for (final key in ['nextDate', 'warrantyExpiry']) {
            if ((part[key] ?? '').toString().isEmpty) continue;
            final id = '${r.id}-${part['id']}-$key';
            final state = Map<String, dynamic>.from(
              (settings['reminderStates'] as Map?)?[id] as Map? ?? {},
            );
            if (state['completed'] == true) continue;
            result.add(
              Entry('reminders', {
                'id': id,
                'vehicleId': r.vehicleId,
                'name':
                    '${part['name']}: ${key == 'nextDate' ? 'replacement' : 'warranty'}',
                'date': state['date'] ?? part[key],
                'automatic': true,
              }),
            );
          }
        }
      }
    }
    return result..sort((a, b) => a.date.compareTo(b.date));
  }

  Future<void> reminderState(
    Entry r, {
    bool complete = false,
    String? date,
  }) async {
    if (r.data['automatic'] == true) {
      final states = Map<String, dynamic>.from(
        settings['reminderStates'] as Map? ?? {},
      );
      states[r.id] = {'completed': complete, 'date': ?date};
      await updateSettings({'reminderStates': states});
    } else {
      await save(
        Entry('reminders', {...r.data, 'completed': complete, 'date': ?date}),
      );
    }
  }

  Map<String, dynamic> snapshot() => {
    'version': 1,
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
}
