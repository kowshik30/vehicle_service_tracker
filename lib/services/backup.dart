import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;

import '../data/schema.dart';
import '../data/store.dart';

class BackupPreview {
  BackupPreview(this.records, this.settings, this.files, this.metadata);
  final List<Entry> records;
  final Map<String, dynamic> settings, metadata;
  final Map<String, List<int>> files;
  int get vehicles => records.where((e) => e.kind == 'vehicles').length;
}

class BackupService {
  BackupService(this.store);
  final GarageStore store;
  Future<SecretKey> _key(String password, List<int> salt) => Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 210000,
    bits: 256,
  ).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
  Future<File> create({String password = ''}) async {
    final archive = Archive();
    final files = <String, List<int>>{};
    final snapshot = store.snapshot();
    final attachments = store.attachmentIds;
    final vehicleCount = store.list('vehicles').length;
    final recordCount = store.records.length;
    files['records.json'] = utf8.encode(jsonEncode(snapshot));
    for (final id in attachments) {
      files['attachments/$id'] = await File(store.attachmentPath(id))
          .readAsBytes();
    }
    final metadata = {
      'format': 'MyGarage',
      'version': 2,
      'createdAt': DateTime.now().toIso8601String(),
      'vehicles': vehicleCount,
      'records': recordCount,
      'documents': attachments.length,
      'checksums': files.map(
        (k, v) => MapEntry(k, sha256.convert(v).toString()),
      ),
    };
    files['metadata.json'] = utf8.encode(jsonEncode(metadata));
    for (final f in files.entries) {
      archive.addFile(ArchiveFile(f.key, f.value.length, f.value));
    }
    List<int> result = ZipEncoder().encode(archive)!;
    if (password.isNotEmpty) {
      if (password.length < 8) {
        throw const FormatException(
          'Use a backup password with at least 8 characters.',
        );
      }
      final algorithm = AesGcm.with256bits();
      final salt = algorithm.newNonce();
      final box = await algorithm.encrypt(
        result,
        secretKey: await _key(password, salt),
      );
      final envelope = utf8.encode(
        jsonEncode({
          'format': 'MyGarageEncrypted',
          'version': 1,
          'salt': base64Encode(salt),
          'nonce': base64Encode(box.nonce),
          'mac': base64Encode(box.mac.bytes),
          'data': base64Encode(box.cipherText),
        }),
      );
      final outer = Archive()
        ..addFile(ArchiveFile('encrypted.json', envelope.length, envelope));
      result = ZipEncoder().encode(outer)!;
    }
    final name =
        'MyGarage_Full_Backup_${today()}_${DateTime.now().millisecondsSinceEpoch}.zip';
    final file = File(p.join(store.root.path, 'exports', name));
    await file.writeAsBytes(result, flush: true);
    await store.save(
      Entry('history', {
        'id': newId(),
        'name': name,
        'format': 'ZIP',
        'date': DateTime.now().toIso8601String(),
        'period': 'All time',
        'vehicleId': '',
        'size': result.length,
        'exportType': 'Full backup',
        'status': 'Success',
        'vehicles': metadata['vehicles'],
        'records': metadata['records'],
        'documents': metadata['documents'],
      }),
    );
    return file;
  }

  Map<String, List<int>> _unzip(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    final result = <String, List<int>>{};
    var total = 0;
    for (final f in archive.files) {
      if (!f.isFile) continue;
      if (f.name.contains('..') ||
          f.name.startsWith('/') ||
          f.name.contains('\\') ||
          result.containsKey(f.name)) {
        throw const FormatException('Unsafe backup archive.');
      }
      total += f.size;
      if (total > 512 * 1024 * 1024 || archive.files.length > 20000) {
        throw const FormatException('Backup exceeds the 512 MB safety limit.');
      }
      result[f.name] = List<int>.from(f.content as List);
    }
    return result;
  }

  Future<BackupPreview> inspect(File file, {String password = ''}) async {
    if (await file.length() > 512 * 1024 * 1024) {
      throw const FormatException('Backup exceeds 512 MB.');
    }
    var files = _unzip(await file.readAsBytes());
    if (files.containsKey('encrypted.json')) {
      final e = jsonDecode(utf8.decode(files['encrypted.json']!)) as Map;
      if (e['format'] != 'MyGarageEncrypted' || e['version'] != 1) {
        throw const FormatException('Unsupported encrypted backup.');
      }
      try {
        final clear = await AesGcm.with256bits().decrypt(
          SecretBox(
            base64Decode(e['data'] as String),
            nonce: base64Decode(e['nonce'] as String),
            mac: Mac(base64Decode(e['mac'] as String)),
          ),
          secretKey: await _key(password, base64Decode(e['salt'] as String)),
        );
        files = _unzip(clear);
      } on SecretBoxAuthenticationError {
        throw const FormatException('Incorrect password or damaged backup.');
      }
    }
    if (!files.containsKey('metadata.json') ||
        !files.containsKey('records.json')) {
      throw const FormatException('This is not a MyGarage backup.');
    }
    final meta = Map<String, dynamic>.from(
      jsonDecode(utf8.decode(files['metadata.json']!)) as Map,
    );
    if (meta['format'] != 'MyGarage' || ![1, 2].contains(meta['version'])) {
      throw const FormatException('Unsupported backup version.');
    }
    final sums = Map<String, dynamic>.from(meta['checksums'] as Map);
    for (final f in sums.entries) {
      if (!files.containsKey(f.key) ||
          sha256.convert(files[f.key]!).toString() != f.value) {
        throw const FormatException('Backup checksum failed.');
      }
    }
    if (!sums.containsKey('records.json')) {
      throw const FormatException('Missing records checksum.');
    }
    final snapshot = jsonDecode(utf8.decode(files['records.json']!)) as Map;
    if (![1, 2].contains(snapshot['version'])) {
      throw const FormatException('Unsupported database version.');
    }
    for (final name in files.keys) {
      if (name == 'metadata.json' || name == 'records.json') continue;
      if (!name.startsWith('attachments/') ||
          name.substring(12) != p.basename(name) ||
          !sums.containsKey(name)) {
        throw const FormatException('Unexpected backup file.');
      }
    }
    final entries = <Entry>[];
    final ids = <String>{};
    for (final raw in snapshot['records'] as List) {
      if (!schemas.containsKey(raw['kind']) &&
          !internalKinds.contains(raw['kind']) &&
          !legacyKinds.contains(raw['kind'])) {
        throw const FormatException('Unknown record type.');
      }
      final entry = upgradeEntry(
        Entry(
          raw['kind'] as String,
          Map<String, dynamic>.from(raw['data'] as Map),
        ),
      );
      if (entry.id.isEmpty || !ids.add(entry.id)) {
        throw const FormatException('Duplicate or missing record ID.');
      }
      for (final field in (schemas[entry.kind] ?? <FieldSpec>[]).where(
        (f) => f.required,
      )) {
        if (entry.text(field.key).isEmpty) {
          throw FormatException('Missing ${field.label} in backup.');
        }
      }
      validateRecord(entry);
      entries.add(entry);
    }
    final registrations = <String>{};
    for (final v in entries.where((e) => e.kind == 'vehicles')) {
      if (!registrations.add(
        v.text('registration').replaceAll(' ', '').toUpperCase(),
      )) {
        throw const FormatException('Duplicate vehicle registration.');
      }
    }
    final vehicles = entries
        .where((r) => r.kind == 'vehicles')
        .map((e) => e.id)
        .toSet();
    for (final e in entries.where(
      (r) => r.kind != 'vehicles' && r.kind != 'history',
    )) {
      if (!vehicles.contains(e.vehicleId)) {
        throw const FormatException('Record references a missing vehicle.');
      }
    }
    final byId = {for (final e in entries) e.id: e};
    for (final e in entries) {
      if (e.kind == 'services') {
        for (final id in e.data['issueIds'] as List? ?? []) {
          final issue = byId[id];
          if (issue?.kind != 'issues' || issue?.vehicleId != e.vehicleId) {
            throw const FormatException('Invalid service issue link.');
          }
        }
      }
      if (e.kind == 'issues') {
        for (final id in e.data['serviceIds'] as List? ?? []) {
          final service = byId[id];
          if (service?.kind != 'services' ||
              service?.vehicleId != e.vehicleId) {
            throw const FormatException('Invalid issue service link.');
          }
        }
      }
      if (e.kind == 'odometer' && e.text('sourceId').isNotEmpty) {
        final source = byId[e.text('sourceId')];
        if (source == null ||
            (source.kind == 'vehicles' ? source.id : source.vehicleId) !=
                e.vehicleId) {
          throw const FormatException('Invalid odometer source link.');
        }
      }
    }
    void validateAttachments(dynamic data) {
      if (data is Map) {
        for (final e in data.entries) {
          if (e.key == 'attachment' &&
              e.value is String &&
              (e.value as String).isNotEmpty) {
            final id = e.value as String;
            if (p.basename(id) != id ||
                !files.containsKey('attachments/$id') ||
                !sums.containsKey('attachments/$id')) {
              throw const FormatException('Missing or invalid attachment.');
            }
          } else {
            validateAttachments(e.value);
          }
        }
      } else if (data is List) {
        for (final e in data) {
          validateAttachments(e);
        }
      }
    }

    for (final e in entries) {
      validateAttachments(e.data);
    }
    if (snapshot['version'] == 1) {
      for (final service
          in entries
              .where(
                (r) =>
                    r.kind == 'services' &&
                    r.text('status') == 'Completed' &&
                    r.text('km').isNotEmpty,
              )
              .toList()) {
        final id = 'reading-${service.id}';
        if (ids.add(id)) {
          entries.add(
            Entry('odometer', {
              'id': id,
              'vehicleId': service.vehicleId,
              'date': service.date,
              'km': service.text('km'),
              'sourceId': service.id,
              'sourceKind': 'services',
              'name': 'Service odometer',
              'recordedAt': service.date,
            }),
          );
        }
      }
    }
    final config = Map<String, dynamic>.from(snapshot['settings'] as Map)
      ..['modelVersion'] = 2;
    validateSettings(config);
    return BackupPreview(entries, config, files, meta);
  }

  void validateRecord(Entry entry) {
    for (final f in (schemas[entry.kind] ?? <FieldSpec>[]).where(
      (f) => f.required,
    )) {
      if (entry.text(f.key).isEmpty) {
        throw FormatException('Missing ${f.label}.');
      }
    }
    for (final f in schemas[entry.kind] ?? <FieldSpec>[]) {
      final raw = entry.data[f.key];
      if (raw == null || '$raw'.isEmpty) continue;
      if (f.type == 'money' &&
          (raw is! int || raw < 0 || raw > 900000000000000)) {
        throw FormatException('Invalid ${f.label}.');
      }
      if (f.type == 'date' &&
          (raw is! String ||
              !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw) ||
              DateTime.tryParse(raw) == null ||
              DateTime.parse(raw).toIso8601String().split('T').first != raw)) {
        throw FormatException('Invalid ${f.label}.');
      }
      if (f.key.toLowerCase().contains('months') && number(raw) > 1200) {
        throw const FormatException('Maintenance interval is too large.');
      }
      if (f.type == 'choice' && !f.options.contains(raw)) {
        throw FormatException('Invalid ${f.label}.');
      }
      if (['number', 'decimal'].contains(f.type)) {
        final n = double.tryParse('$raw');
        if (n == null ||
            !n.isFinite ||
            n < 0 ||
            n > 9000000000000 ||
            (f.key == 'quantity' && n <= 0) ||
            (f.type == 'number' && n != n.roundToDouble())) {
          throw FormatException('Invalid ${f.label}.');
        }
      }
      if (f.type == 'bool' && raw is! bool) {
        throw FormatException('Invalid ${f.label}.');
      }
      if (f.type == 'time' &&
          (raw is! String ||
              !RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(raw))) {
        throw FormatException('Invalid ${f.label}.');
      }
      if (!['bool', 'money', 'number', 'decimal'].contains(f.type) &&
          raw is! String) {
        throw FormatException('Invalid ${f.label}.');
      }
    }
    if (entry.kind == 'services') {
      final ids = <String>{};
      for (final raw in entry.data['parts'] as List? ?? []) {
        final part = Entry('parts', Map<String, dynamic>.from(raw as Map));
        if (part.id.isEmpty || !ids.add(part.id) || part.title.isEmpty) {
          throw const FormatException('Invalid service part.');
        }
        validateRecord(part);
      }
    }
    if (entry.kind == 'insurance' &&
        entry.text('expiryDate').compareTo(entry.text('startDate')) < 0) {
      throw const FormatException('Invalid policy dates.');
    }
    if (entry.kind == 'history') {
      if (entry.title != p.basename(entry.title) ||
          !['PDF', 'XLSX', 'ZIP'].contains(entry.text('format')) ||
          DateTime.tryParse(entry.date) == null) {
        throw const FormatException('Invalid export history.');
      }
      if (entry.text('format') != 'ZIP' && entry.data['filter'] is! Map) {
        throw const FormatException('Missing report filter.');
      }
    }
  }

  void validateSettings(Map<String, dynamic> config) {
    const ranges = {
      'monthlyDay': (1, 31),
      'hour': (0, 23),
      'minute': (0, 59),
      'frequency': (1, 12),
      'snoozeDays': (1, 31),
    };
    for (final item in ranges.entries) {
      final value = config[item.key];
      if (value != null &&
          (value is! int || value < item.value.$1 || value > item.value.$2)) {
        throw const FormatException('Invalid reminder settings.');
      }
    }
    if (config['frequency'] != null &&
        ![1, 3, 6, 12].contains(config['frequency'])) {
      throw const FormatException('Unsupported frequency.');
    }
    if (config['snoozeDays'] != null &&
        ![1, 3, 7].contains(config['snoozeDays'])) {
      throw const FormatException('Unsupported snooze duration.');
    }
    for (final key in [
      'upcomingKm',
      'approachingKm',
      'defaultServiceKm',
      'defaultServiceMonths',
      'staleDays',
    ]) {
      final value = config[key];
      if (value != null && (value is! int || value < 0 || value > 10000000)) {
        throw const FormatException('Invalid maintenance setting.');
      }
    }
    for (final key in [
      'weeklyEnabled',
      'documentRemindersEnabled',
      'notificationsEnabled',
    ]) {
      if (config[key] != null && config[key] is! bool) {
        throw const FormatException('Invalid notification preference.');
      }
    }
    if (config['weeklyDay'] != null &&
        !weekdays.contains(config['weeklyDay'])) {
      throw const FormatException('Invalid weekly day.');
    }
    if (config['weeklyTime'] != null &&
        !RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$')
            .hasMatch('${config['weeklyTime']}')) {
      throw const FormatException('Invalid weekly time.');
    }
    for (final key in ['serviceLeadDays', 'documentLeadDays']) {
      final value = config[key];
      if (value != null &&
          (value is! List || value.any((d) => d is! int || d < 0 || d > 365))) {
        throw const FormatException('Invalid reminder lead times.');
      }
    }
    if (config['customParts'] != null &&
        (config['customParts'] is! List ||
            (config['customParts'] as List).any((s) => s is! String))) {
      throw const FormatException('Invalid custom parts.');
    }
    if (config['theme'] != null &&
        !['System', 'Light', 'Dark'].contains(config['theme'])) {
      throw const FormatException('Invalid theme setting.');
    }
    if (config['preferredFormat'] != null &&
        !['PDF', 'XLSX', 'ZIP', 'All'].contains(config['preferredFormat'])) {
      throw const FormatException('Invalid export setting.');
    }
    if (config['frequencyAnchor'] != null &&
        config['frequencyAnchor'] is! int) {
      throw const FormatException('Invalid frequency anchor.');
    }
    if (config['monthlyEnabled'] != null && config['monthlyEnabled'] is! bool) {
      throw const FormatException('Invalid notification setting.');
    }
    if (config['monthlySnooze'] != null &&
        DateTime.tryParse('${config['monthlySnooze']}') == null) {
      throw const FormatException('Invalid snooze time.');
    }
    if (config['reminderStates'] is Map) {
      for (final value in (config['reminderStates'] as Map).values) {
        if (value is! Map ||
            (value['completed'] != null && value['completed'] is! bool) ||
            (value['date'] != null &&
                DateTime.tryParse('${value['date']}') == null)) {
          throw const FormatException('Invalid reminder state.');
        }
      }
    }
    if (config['reminderStates'] != null && config['reminderStates'] is! Map) {
      throw const FormatException('Invalid reminder states.');
    }
    if (config['skippedMonths'] != null && config['skippedMonths'] is! List) {
      throw const FormatException('Invalid skipped months.');
    }
  }

  Future<void> restore(BackupPreview preview) async {
    // Write new uniquely named attachments first. Existing files remain intact
    // until the replacement transaction has committed successfully.
    final mapping = <String, String>{};
    final staged = <File>[];
    var committed = false;
    try {
      for (final f in preview.files.entries.where(
        (e) => e.key.startsWith('attachments/'),
      )) {
        final old = p.basename(f.key);
        final name = '${newId()}${p.extension(old)}';
        final file = File(store.attachmentPath(name));
        staged.add(file);
        await file.writeAsBytes(Uint8List.fromList(f.value), flush: true);
        mapping[old] = name;
      }
      dynamic remap(dynamic data) {
        if (data is Map) {
          return data.map(
            (k, v) => MapEntry(
              '$k',
              k == 'attachment' && v is String && v.isNotEmpty
                  ? mapping[v]
                  : remap(v),
            ),
          );
        }
        if (data is List) return data.map(remap).toList();
        return data;
      }

      final records = preview.records
          .map(
            (r) =>
                Entry(r.kind, Map<String, dynamic>.from(remap(r.data) as Map)),
          )
          .toList();
      await store.replaceAll(
        records,
        preview.settings,
        onCommitted: () => committed = true,
      );
    } finally {
      if (!committed) {
        for (final f in staged) {
          if (await f.exists()) await f.delete();
        }
      }
    }
    await store.cleanAttachments();
  }
}
