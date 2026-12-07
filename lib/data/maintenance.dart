import 'schema.dart';

enum MaintenanceStatus { unconfigured, upToDate, dueSoon, due, overdue }

class MaintenanceSchedule {
  MaintenanceSchedule({
    required this.id,
    required this.vehicleId,
    required this.name,
    required this.action,
    required this.cycle,
    this.sourceId,
    this.baselineDate,
    this.baselineKm,
    this.nextDate,
    this.nextKm,
    this.latestKm,
    this.upcomingKm = 500,
    this.approachingKm = 200,
    this.soonDays = 15,
  });
  final String id, vehicleId, name, action, cycle;
  final String? sourceId;
  final DateTime? baselineDate, nextDate;
  final int? baselineKm, nextKm, latestKm;
  final int upcomingKm, approachingKm, soonDays;
  int? get remainingKm =>
      nextKm == null || latestKm == null ? null : nextKm! - latestKm!;
  int? get remainingDays => nextDate?.difference(dayNow()).inDays;
  bool get configured => nextDate != null || nextKm != null;
  MaintenanceStatus get status {
    if (!configured) return MaintenanceStatus.unconfigured;
    if ((remainingKm != null && remainingKm! < 0) ||
        (remainingDays != null && remainingDays! < 0)) {
      return MaintenanceStatus.overdue;
    }
    if (remainingKm == 0 || remainingDays == 0) return MaintenanceStatus.due;
    if ((remainingKm != null && remainingKm! <= upcomingKm) ||
        (remainingDays != null && remainingDays! <= soonDays)) {
      return MaintenanceStatus.dueSoon;
    }
    return MaintenanceStatus.upToDate;
  }

  String get label => switch (status) {
    MaintenanceStatus.unconfigured => 'Interval not configured',
    MaintenanceStatus.upToDate => 'Up to date',
    MaintenanceStatus.dueSoon => 'Due soon',
    MaintenanceStatus.due => 'Due now',
    MaintenanceStatus.overdue => 'Overdue',
  };
  String? get distanceStage => remainingKm == null
      ? null
      : remainingKm! < 0
      ? 'overdue'
      : remainingKm == 0
      ? 'due'
      : remainingKm! <= approachingKm
      ? 'approaching'
      : remainingKm! <= upcomingKm
      ? 'upcoming'
      : null;
  double get progress {
    var value = 0.0;
    if (nextKm != null &&
        baselineKm != null &&
        latestKm != null &&
        nextKm! > baselineKm!) {
      value = ((latestKm! - baselineKm!) / (nextKm! - baselineKm!)).clamp(
        0.0,
        1.0,
      );
    }
    if (nextDate != null &&
        baselineDate != null &&
        nextDate!.isAfter(baselineDate!)) {
      final time =
          (dayNow().difference(baselineDate!).inDays /
                  nextDate!.difference(baselineDate!).inDays)
              .clamp(0.0, 1.0);
      if (time > value) value = time;
    }
    return value;
  }

  Entry asReminder() => Entry('reminders', {
    'id': id,
    'vehicleId': vehicleId,
    'name': name,
    'date': nextDate == null ? '' : dateOnly(nextDate!),
    'automatic': true,
    'reminderType': action == 'Service'
        ? 'General service'
        : 'Part maintenance',
    'schedule': true,
    'action': action,
    'cycle': cycle,
    'sourceId': sourceId,
    'partName': name,
    'remainingKm': remainingKm,
    'nextKm': nextKm,
    'statusLabel': label,
    'urgency': status.name,
  });
}

class MaintenanceEngine {
  MaintenanceEngine(this.records, this.settings);
  final List<Entry> records;
  final Map<String, dynamic> settings;
  List<Entry> list(String kind, String vehicle) =>
      records.where((e) => e.kind == kind && e.vehicleId == vehicle).toList()
        ..sort((a, b) {
          final byDate = b.date.compareTo(a.date);
          return byDate != 0
              ? byDate
              : b.text('recordedAt').compareTo(a.text('recordedAt'));
        });
  Entry? latestReading(String vehicle) {
    final entries = list(
      'odometer',
      vehicle,
    ).where((e) => e.date.compareTo(today()) <= 0).toList();
    return entries.isEmpty ? null : entries.first;
  }

  Entry? lastService(String vehicle, {bool qualifying = false}) {
    final entries = list('services', vehicle)
        .where(
          (e) =>
              e.text('status') == 'Completed' &&
              (!qualifying || e.data['resetSchedule'] == true),
        )
        .toList();
    return entries.isEmpty ? null : entries.first;
  }

  List<Entry> parts(String vehicle) =>
      [
        ...list('parts', vehicle),
        for (final s in list(
          'services',
          vehicle,
        ).where((s) => s.text('status') == 'Completed'))
          for (final raw in (s.data['parts'] as List? ?? []))
            Entry('parts', {
              ...Map<String, dynamic>.from(raw as Map),
              'vehicleId': vehicle,
              'serviceId': s.id,
              'date': s.date,
              'km': s.text('km').isEmpty ? raw['km'] ?? '' : s.text('km'),
            }),
      ]..sort((a, b) {
        final d = b.date.compareTo(a.date);
        return d != 0
            ? d
            : b.text('recordedAt').compareTo(a.text('recordedAt'));
      });
  MaintenanceSchedule service(Entry vehicle) {
    final base = lastService(vehicle.id, qualifying: true);
    final date =
        DateTime.tryParse(base?.date ?? vehicle.text('initialDate')) ??
        DateTime.tryParse(vehicle.text('purchaseDate')) ??
        DateTime.tryParse(vehicle.text('createdAt'));
    final baseKm = base != null
        ? (base.text('km').isEmpty ? null : base.amount('km'))
        : vehicle.text('initialKm').isNotEmpty
        ? vehicle.amount('initialKm')
        : null;
    final intervalKm = vehicle.amount('serviceIntervalKm');
    final months = vehicle.amount('serviceIntervalMonths');
    final explicitKm = base?.text('nextKm') ?? '';
    final explicitDate = DateTime.tryParse(base?.text('nextDate') ?? '');
    final km = explicitKm.isNotEmpty
        ? number(explicitKm)
        : baseKm == null || intervalKm <= 0
        ? null
        : baseKm + intervalKm;
    return MaintenanceSchedule(
      id: 'service-${vehicle.id}',
      vehicleId: vehicle.id,
      name: 'Regular service',
      action: 'Service',
      cycle:
          '${base?.id ?? vehicle.id}:${base?.date ?? dateOnly(date ?? dayNow())}:${baseKm ?? ''}:${km ?? ''}:${explicitDate ?? ''}:$months',
      sourceId: base?.id,
      baselineDate: date,
      baselineKm: baseKm,
      nextDate:
          explicitDate ??
          (date == null || months <= 0 ? null : addMonths(date, months)),
      nextKm: km,
      latestKm: latestReading(vehicle.id)?.amount('km'),
      upcomingKm: number(settings['upcomingKm'] ?? 500),
      approachingKm: number(settings['approachingKm'] ?? 200),
    );
  }

  List<MaintenanceSchedule> partSchedules(Entry vehicle) {
    final history = parts(vehicle.id)
        .where((p) => p.text('action') != 'Not changed')
        .toList();
    final configs = <String, Entry>{};
    for (final p in history) {
      final key = '${partKey(p.title)}:${p.text('action')}';
      if ((p.amount('intervalKm') > 0 ||
              p.amount('intervalMonths') > 0 ||
              p.text('nextKm').isNotEmpty ||
              p.text('nextDate').isNotEmpty) &&
          !configs.containsKey(key)) {
        configs[key] = p;
      }
    }
    for (final p in list('schedules', vehicle.id).reversed) {
      configs['${partKey(p.title)}:${p.text('action')}'] = p;
    }
    return configs.entries.map((pair) {
      final config = pair.value;
      final matches = history
          .where(
            (p) =>
                partKey(p.title) == partKey(config.title) &&
                p.text('action') == config.text('action'),
          )
          .toList();
      final latest =
          matches.isEmpty || matches.first.date.compareTo(config.date) < 0
          ? config
          : matches.first;
      final baseDate = DateTime.tryParse(latest.date);
      final baseKm = latest.text('km').isEmpty ? null : latest.amount('km');
      final ownRecommendation = latest.data['id'] == config.id;
      final explicitDate = ownRecommendation
          ? DateTime.tryParse(config.text('nextDate'))
          : DateTime.tryParse(latest.text('nextDate'));
      final explicitKm = ownRecommendation
          ? config.text('nextKm')
          : latest.text('nextKm');
      final interval = latest.amount('intervalKm') > 0
          ? latest.amount('intervalKm')
          : config.amount('intervalKm');
      final months = latest.amount('intervalMonths') > 0
          ? latest.amount('intervalMonths')
          : config.amount('intervalMonths');
      final nextKm = explicitKm.isNotEmpty
          ? number(explicitKm)
          : baseKm != null && interval > 0
          ? baseKm + interval
          : null;
      final nextDate =
          explicitDate ??
          (baseDate != null && months > 0 ? addMonths(baseDate, months) : null);
      return MaintenanceSchedule(
        id: 'part-${vehicle.id}-${pair.key}',
        vehicleId: vehicle.id,
        name: config.title,
        action: config.text('action'),
        cycle: '${latest.id}:${latest.date}:$baseKm:$nextKm:$nextDate',
        sourceId: config.kind == 'schedules'
            ? config.id
            : latest.text('serviceId').isEmpty
            ? latest.id
            : latest.text('serviceId'),
        baselineDate: baseDate,
        baselineKm: baseKm,
        nextKm: nextKm,
        nextDate: nextDate,
        latestKm: latestReading(vehicle.id)?.amount('km'),
        upcomingKm: number(settings['upcomingKm'] ?? 500),
        approachingKm: number(settings['approachingKm'] ?? 200),
      );
    }).toList();
  }
}
