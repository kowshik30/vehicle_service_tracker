import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/schema.dart';
import '../data/store.dart';
import '../data/maintenance.dart';
import 'app_theme.dart';
import 'common.dart';
import 'editor.dart';

Future<void> editRecord(
  BuildContext context,
  GarageStore store,
  String kind, {
  Entry? entry,
  String? vehicleId,
  Map<String, dynamic>? initialData,
}) async {
  if (kind != 'vehicles' && store.activeVehicles.isEmpty && entry == null) {
    message(context, 'Add an active vehicle before adding records.');
    return;
  }
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => RecordEditor(
        store: store,
        kind: kind,
        entry: entry,
        vehicleId: vehicleId,
        initialData: initialData,
      ),
    ),
  );
}

Color maintenanceColor(BuildContext context, MaintenanceStatus status) =>
    switch (status) {
      MaintenanceStatus.upToDate => Theme.of(
        context,
      ).extension<GarageStatus>()!.success,
      MaintenanceStatus.dueSoon => Theme.of(
        context,
      ).extension<GarageStatus>()!.warning,
      MaintenanceStatus.due ||
      MaintenanceStatus.overdue => Theme.of(context).colorScheme.error,
      MaintenanceStatus.unconfigured => Theme.of(
        context,
      ).colorScheme.onSurfaceVariant,
    };

class ScheduleCard extends StatelessWidget {
  const ScheduleCard({
    super.key,
    required this.schedule,
    this.showProgress = true,
  });
  final MaintenanceSchedule schedule;
  final bool showProgress;
  @override
  Widget build(BuildContext context) {
    final s = schedule;
    final color = maintenanceColor(context, s.status);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.action == 'Service'
                        ? 'Next service'
                        : '${s.name} · ${s.action}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                Icon(Icons.build_circle_outlined, color: color),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              s.label,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'Due date: ${displayDate(s.nextDate)}${s.remainingDays == null ? '' : ' · ${s.remainingDays! < 0 ? '${-s.remainingDays!} days overdue' : '${s.remainingDays} days remaining'}'}',
            ),
            Text(
              'Due kilometres: ${s.nextKm == null ? '—' : '${s.nextKm} km'}',
            ),
            if (s.remainingKm != null)
              Text(
                s.remainingKm! < 0
                    ? '${-s.remainingKm!} km overdue'
                    : '${s.remainingKm} km remaining',
              ),
            if (s.latestKm == null && s.nextKm != null)
              const Text(
                'Record an odometer reading to calculate remaining distance.',
              ),
            if (showProgress && s.configured)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Semantics(
                  label: 'Maintenance interval used',
                  value: '${(s.progress * 100).round()}%',
                  child: LinearProgressIndicator(
                    value: s.progress,
                    color: color,
                    backgroundColor: color.withValues(alpha: .12),
                    minHeight: 7,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class RecordsScreen extends StatefulWidget {
  const RecordsScreen({
    super.key,
    required this.store,
    required this.kind,
    this.vehicleId,
  });
  final GarageStore store;
  final String kind;
  final String? vehicleId;
  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  String search = '', type = 'All';
  String? vehicle;
  DateTimeRange? range;
  @override
  void initState() {
    super.initState();
    vehicle = widget.vehicleId;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.store,
    builder: (_, _) {
      final store = widget.store;
      final all = widget.kind == 'parts'
          ? store.allParts
          : widget.kind == 'activity'
          ? store.activity()
          : store.list(widget.kind);
      final items =
          all
              .where(
                (e) =>
                    (vehicle == null || e.vehicleId == vehicle) &&
                    (search.isEmpty ||
                        e.data.toString().toLowerCase().contains(
                          search.toLowerCase(),
                        )) &&
                    (type == 'All' || e.text('activityType') == type) &&
                    (range == null ||
                        (DateTime.tryParse(e.date) != null &&
                            !DateTime.parse(e.date).isBefore(range!.start) &&
                            DateTime.parse(e.date).isBefore(
                              range!.end.add(const Duration(days: 1)),
                            ))),
              )
              .toList()
            ..sort((a, b) => b.date.compareTo(a.date));
      String? month;
      return Scaffold(
        appBar: AppBar(
          title: Text(
            widget.kind == 'activity'
                ? 'Activity timeline'
                : '${labels[widget.kind]} history',
          ),
          actions: [
            IconButton(
              tooltip: 'Filter dates',
              onPressed: () async {
                final r = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(1900),
                  lastDate: DateTime(2200),
                  initialDateRange: range,
                );
                if (r != null && mounted) setState(() => range = r);
              },
              icon: const Icon(Icons.date_range),
            ),
            if (range != null)
              IconButton(
                onPressed: () => setState(() => range = null),
                icon: const Icon(Icons.filter_alt_off),
              ),
          ],
        ),
        floatingActionButton: widget.kind == 'activity'
            ? null
            : FloatingActionButton(
                onPressed: () =>
                    editRecord(context, store, widget.kind, vehicleId: vehicle),
                child: const Icon(Icons.add),
              ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          children: [
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search records',
              ),
              onChanged: (v) => setState(() => search = v),
            ),
            if (widget.vehicleId == null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: DropdownButtonFormField<String>(
                  initialValue: vehicle ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Vehicle'),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('All vehicles'),
                    ),
                    ...store
                        .list('vehicles')
                        .map(
                          (v) => DropdownMenuItem(
                            value: v.id,
                            child: Text(store.vehicleName(v.id)),
                          ),
                        ),
                  ],
                  onChanged: (v) =>
                      setState(() => vehicle = v == '' ? null : v),
                ),
              ),
            if (widget.kind == 'activity')
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Activity type'),
                  items: {'All', ...all.map((e) => e.text('activityType'))}
                      .map(
                        (v) => DropdownMenuItem(
                          value: v,
                          child: Text(v == 'All' ? v : labels[v] ?? v),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => type = v!),
                ),
              ),
            for (final e in items) ...[
              if (widget.kind == 'activity' &&
                  month !=
                      (DateTime.tryParse(e.date) == null
                          ? 'Date not recorded'
                          : DateFormat('MMMM yyyy')
                                .format(DateTime.parse(e.date))))
                Padding(
                  padding: const EdgeInsets.only(top: 24, bottom: 8),
                  child: Text(
                    month = DateTime.tryParse(e.date) == null
                        ? 'Date not recorded'
                        : DateFormat('MMMM yyyy')
                              .format(DateTime.parse(e.date)),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              Card(child: recordTile(context, store, e)),
            ],
            if (items.isEmpty)
              EmptyState(
                'No ${labels[widget.kind]!.toLowerCase()} records',
                'Your saved records will appear here.',
              ),
          ],
        ),
      );
    },
  );
}

Widget recordTile(BuildContext context, GarageStore store, Entry e) {
  final expiry = DateTime.tryParse(e.text('expiryDate'));
  final days = expiry?.difference(dayNow()).inDays;
  final description = e.kind == 'fuel'
      ? '${store.get(e.vehicleId)?.text('fuel') == 'Electric' ? 'Charging' : 'Fuel refill'}${e.text('quantity').isEmpty ? '' : ' · ${e.text('quantity')} L'}${e.text('energy').isEmpty ? '' : ' · ${e.text('energy')} kWh'}'
      : e.kind == 'odometer'
      ? '${e.text('km')} km'
      : e.kind == 'parts'
      ? '${e.title} · ${e.text('action')}'
      : e.title.isEmpty
      ? labels[e.kind] ?? 'Record'
      : e.title;
  return ListTile(
    leading: Icon(
      switch (e.kind) {
        'fuel' => Icons.local_gas_station_outlined,
        'odometer' => Icons.speed,
        'issues' => Icons.report_problem_outlined,
        'documents' => Icons.description_outlined,
        'insurance' => Icons.shield_outlined,
        _ => Icons.build_outlined,
      },
      color: days != null && days < 0
          ? Theme.of(context).colorScheme.error
          : null,
    ),
    title: Text(description),
    subtitle: Text(
      '${displayDate(e.date)} · ${store.vehicleName(e.vehicleId)}${e.kind != 'odometer' && e.text('km').isNotEmpty ? '\n${e.text('km')} km' : ''}${e.text('status').isNotEmpty ? '\n${e.text('status')}' : ''}${days == null ? '' : '\n${days < 0 ? 'Expired ${-days} days ago' : '$days days remaining'}'}',
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => openEntry(context, store, e),
  );
}

void openEntry(BuildContext context, GarageStore store, Entry entry) {
  var target = entry;
  if (entry.kind == 'activity' ||
      entry.data['serviceId'] != null ||
      (entry.kind == 'odometer' && entry.text('sourceId').isNotEmpty)) {
    target =
        store.get(
          entry.text('serviceId').isNotEmpty
              ? entry.text('serviceId')
              : entry.text('sourceId'),
        ) ??
        entry;
  }
  if (target.kind == 'vehicles') {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RecordDetail(store: store, entry: target),
      ),
    );
  } else if (schemas.containsKey(target.kind)) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RecordDetail(store: store, entry: target),
      ),
    );
  }
}

Widget fileActions(BuildContext context, GarageStore store, String id) {
  final file = File(store.attachmentPath(id));
  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (context.mounted) message(context, e);
    }
  }

  return Wrap(
    spacing: 8,
    children: [
      OutlinedButton.icon(
        onPressed: () => run(() => openFile(context, file)),
        icon: const Icon(Icons.visibility),
        label: const Text('Preview'),
      ),
      OutlinedButton.icon(
        onPressed: () => run(() => saveFile(file)),
        icon: const Icon(Icons.download),
        label: const Text('Save'),
      ),
      OutlinedButton.icon(
        onPressed: () => run(() => shareFile(file)),
        icon: const Icon(Icons.share),
        label: const Text('Share'),
      ),
    ],
  );
}

class RecordDetail extends StatelessWidget {
  const RecordDetail({super.key, required this.store, required this.entry});
  final GarageStore store;
  final Entry entry;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (_, _) {
      final e = store.get(entry.id) ?? entry;
      return Scaffold(
        appBar: AppBar(
          title: Text(e.title.isEmpty ? labels[e.kind]! : e.title),
          actions: [
            if (editableKinds.contains(e.kind))
              IconButton(
                onPressed: () => editRecord(context, store, e.kind, entry: e),
                icon: const Icon(Icons.edit_outlined),
              ),
            IconButton(
              onPressed: () async {
                if (!await confirm(
                  context,
                  'Delete ${labels[e.kind]}?',
                  'This permanently deletes this record${e.kind == 'vehicles' ? ' and all its vehicle records' : ''}. Create a backup first if needed.',
                )) {
                  return;
                }
                try {
                  await store.delete(e);
                  if (context.mounted) {
                    if (e.kind == 'vehicles') {
                      Navigator.popUntil(context, (r) => r.isFirst);
                    } else {
                      Navigator.pop(context);
                    }
                  }
                } catch (error) {
                  if (context.mounted) message(context, error);
                }
              },
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              e.kind == 'vehicles'
                  ? e.text('registration')
                  : store.vehicleName(e.vehicleId),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (e.kind == 'vehicles')
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Archived vehicle'),
                subtitle: const Text(
                  'Archived vehicles keep their history and do not send maintenance reminders.',
                ),
                value: e.data['archived'] == true,
                onChanged: (value) async {
                  try {
                    if (await confirm(
                      context,
                      value ? 'Archive vehicle?' : 'Restore vehicle?',
                      'Your saved records and attachments are preserved.',
                    )) {
                      await store.save(
                        Entry('vehicles', {...e.data, 'archived': value}),
                      );
                    }
                  } catch (error) {
                    if (context.mounted) message(context, error);
                  }
                },
              ),
            for (final f in schemas[e.kind] ?? <FieldSpec>[])
              if (e.text(f.key).isNotEmpty && f.type != 'file')
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.label,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        f.type == 'date'
                            ? displayDate(e.data[f.key])
                            : f.type == 'bool'
                            ? (e.data[f.key] == true ? 'Enabled' : 'Disabled')
                            : e.text(f.key),
                      ),
                    ],
                  ),
                ),
            if (e.kind == 'services') ...[
              Text(
                e.data['resetSchedule'] == true
                    ? 'Resets regular maintenance schedule'
                    : 'Does not reset the regular service schedule',
              ),
              const Divider(),
              Text(
                'Service checklist',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              for (final raw in e.data['parts'] as List? ?? [])
                ExpansionTile(
                  title: Text(
                    '${raw['name']} · ${raw['action'] ?? 'Replaced'}',
                  ),
                  children: [
                    for (final f in schemas['parts']!.where(
                      (f) => f.type != 'file',
                    ))
                      if ('${raw[f.key] ?? ''}'.isNotEmpty)
                        ListTile(
                          title: Text(f.label),
                          subtitle: Text(
                            f.type == 'date'
                                ? displayDate(raw[f.key])
                                : '${raw[f.key]}',
                          ),
                        ),
                    if ('${raw['attachment'] ?? ''}'.isNotEmpty)
                      fileActions(context, store, '${raw['attachment']}'),
                  ],
                ),
              for (final id in e.data['issueIds'] as List? ?? [])
                if (store.get('$id') != null)
                  Card(child: recordTile(context, store, store.get('$id')!)),
            ],
            if (e.kind == 'issues')
              for (final id in e.data['serviceIds'] as List? ?? [])
                if (store.get('$id') != null)
                  Card(child: recordTile(context, store, store.get('$id')!)),
            if (e.kind == 'centres') ...[
              const Divider(),
              Text(
                'Previous visits',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              for (final visit
                  in store
                      .list('services', e.vehicleId)
                      .where(
                        (s) => partKey(s.text('centre')) == partKey(e.title),
                      ))
                Card(child: recordTile(context, store, visit)),
            ],
            for (final f in (schemas[e.kind] ?? <FieldSpec>[]).where(
              (f) => f.type == 'file' && e.text(f.key).isNotEmpty,
            ))
              fileActions(context, store, e.text(f.key)),
          ],
        ),
      );
    },
  );
}

class PartsHistoryScreen extends StatelessWidget {
  const PartsHistoryScreen({
    super.key,
    required this.store,
    required this.vehicleId,
  });
  final GarageStore store;
  final String vehicleId;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (_, _) {
      final parts = store.engine.parts(vehicleId);
      final vehicle = store.get(vehicleId);
      if (vehicle == null) {
        return const Scaffold(
          body: EmptyState(
            'Vehicle deleted',
            'Return to My Garage to select another vehicle.',
          ),
        );
      }
      final latest = store.latestReading(vehicleId);
      final names = {
        ...parts.map((p) => partKey(p.title)),
        ...store.list('schedules', vehicleId).map((p) => partKey(p.title)),
      };
      return Scaffold(
        appBar: AppBar(
          title: const Text('Parts history'),
          actions: [
            IconButton(
              tooltip: 'Manage part schedules',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => RecordsScreen(
                    store: store,
                    kind: 'schedules',
                    vehicleId: vehicleId,
                  ),
                ),
              ),
              icon: const Icon(Icons.event_repeat),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: () =>
              editRecord(context, store, 'parts', vehicleId: vehicleId),
          child: const Icon(Icons.add),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          children: [
            const Text(
              'Intervals are maintenance recommendations, not a guarantee of mechanical condition or safety.',
            ),
            if (names.isEmpty)
              const EmptyState(
                'No parts tracked yet',
                'Record a replacement or service checklist to build your history.',
              ),
            for (final name in names)
              Builder(
                builder: (_) {
                  final history = parts
                      .where((p) => partKey(p.title) == name)
                      .toList();
                  final replaced = history
                      .where((p) => p.text('action') == 'Replaced')
                      .firstOrNull;
                  final title =
                      history.firstOrNull?.title ??
                      store
                          .list('schedules', vehicleId)
                          .firstWhere((p) => partKey(p.title) == name)
                          .title;
                  final schedules = store.engine
                      .partSchedules(vehicle)
                      .where((s) => partKey(s.name) == name)
                      .toList();
                  final km =
                      latest != null &&
                          replaced != null &&
                          replaced.text('km').isNotEmpty
                      ? latest.amount('km') - replaced.amount('km')
                      : null;
                  return Card(
                    child: ExpansionTile(
                      title: Text(title),
                      subtitle: Text(
                        replaced == null
                            ? 'No replacement recorded'
                            : 'Last replaced ${displayDate(replaced.date)}${replaced.text('km').isEmpty ? '' : ' · ${replaced.text('km')} km'}',
                      ),
                      children: [
                        if (replaced != null)
                          ListTile(
                            title: Text(
                              km == null
                                  ? 'Kilometres used: unknown'
                                  : km < 0
                                  ? 'Kilometres used: unavailable after odometer correction'
                                  : 'Kilometres used: $km km',
                            ),
                            subtitle: Text(
                              '${dayNow().difference(DateTime.parse(replaced.date)).inDays} days since replacement\nWarranty: ${displayDate(replaced.data['warrantyExpiry'])}${DateTime.tryParse(replaced.text('warrantyExpiry')) == null
                                  ? ''
                                  : DateTime.parse(replaced.text('warrantyExpiry')).isBefore(dayNow())
                                  ? ' (expired)'
                                  : ' (valid)'}',
                            ),
                          ),
                        if (schedules.isEmpty)
                          const ListTile(
                            title: Text('Maintenance interval not configured'),
                            subtitle: Text(
                              'History is preserved without estimating replacement dates.',
                            ),
                          ),
                        for (final s in schedules) ScheduleCard(schedule: s),
                        TextButton.icon(
                          onPressed: () => editRecord(
                            context,
                            store,
                            'schedules',
                            vehicleId: vehicleId,
                            initialData: {
                              'name': title,
                              'action': 'Replaced',
                              'date': replaced?.date ?? today(),
                              'km': replaced?.text('km') ?? '',
                            },
                          ),
                          icon: const Icon(Icons.tune),
                          label: const Text('Configure maintenance schedule'),
                        ),
                        for (final p in history) recordTile(context, store, p),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      );
    },
  );
}

class VehicleProfile extends StatelessWidget {
  const VehicleProfile({super.key, required this.store, required this.vehicle});
  final GarageStore store;
  final Entry vehicle;
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 8,
    child: Scaffold(
      appBar: AppBar(
        title: Text(vehicle.title),
        actions: [
          IconButton(
            tooltip: 'Vehicle details',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => RecordDetail(store: store, entry: vehicle),
              ),
            ),
            icon: const Icon(Icons.tune),
          ),
          IconButton(
            tooltip: 'Quick add',
            onPressed: () => showVehicleAdd(context, store, vehicle.id),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
        bottom: const TabBar(
          isScrollable: true,
          tabs: [
            Tab(text: 'Overview'),
            Tab(text: 'Service History'),
            Tab(text: 'Parts History'),
            Tab(text: 'Fuel History'),
            Tab(text: 'Documents'),
            Tab(text: 'Odometer History'),
            Tab(text: 'Issues'),
            Tab(text: 'Activity Timeline'),
          ],
        ),
      ),
      body: TabBarView(
        children: [
          VehicleOverview(store: store, vehicle: vehicle),
          RecordsScreen(store: store, kind: 'services', vehicleId: vehicle.id),
          PartsHistoryScreen(store: store, vehicleId: vehicle.id),
          RecordsScreen(store: store, kind: 'fuel', vehicleId: vehicle.id),
          DocumentVault(store: store, vehicleId: vehicle.id),
          RecordsScreen(store: store, kind: 'odometer', vehicleId: vehicle.id),
          RecordsScreen(store: store, kind: 'issues', vehicleId: vehicle.id),
          RecordsScreen(store: store, kind: 'activity', vehicleId: vehicle.id),
        ],
      ),
    ),
  );
}

Future<void> showVehicleAdd(
  BuildContext context,
  GarageStore store,
  String vehicle,
) async {
  final kind = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final k in editableKinds.where((k) => k != 'vehicles'))
              ListTile(
                title: Text('Add ${labels[k]}'),
                leading: const Icon(Icons.add),
                onTap: () => Navigator.pop(c, k),
              ),
          ],
        ),
      ),
    ),
  );
  if (kind != null && context.mounted) {
    await editRecord(context, store, kind, vehicleId: vehicle);
  }
}

class DocumentVault extends StatelessWidget {
  const DocumentVault({
    super.key,
    required this.store,
    required this.vehicleId,
  });
  final GarageStore store;
  final String vehicleId;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => RecordsScreen(
                    store: store,
                    kind: 'insurance',
                    vehicleId: vehicleId,
                  ),
                ),
              ),
              icon: const Icon(Icons.shield_outlined),
              label: const Text('Insurance history'),
            ),
            TextButton.icon(
              onPressed: () =>
                  editRecord(context, store, 'insurance', vehicleId: vehicleId),
              icon: const Icon(Icons.add),
              label: const Text('Add insurance'),
            ),
          ],
        ),
      ),
      Expanded(
        child: RecordsScreen(
          store: store,
          kind: 'documents',
          vehicleId: vehicleId,
        ),
      ),
    ],
  );
}

class VehicleOverview extends StatelessWidget {
  const VehicleOverview({
    super.key,
    required this.store,
    required this.vehicle,
  });
  final GarageStore store;
  final Entry vehicle;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (_, _) {
      final v = store.get(vehicle.id) ?? vehicle;
      final service = store.engine.lastService(v.id);
      final latest = store.latestReading(v.id);
      final refill = store.list('fuel', v.id).firstOrNull;
      final electric = v.text('fuel') == 'Electric';
      final fuelLabel = electric
          ? 'charging'
          : v.text('fuel') == 'Diesel'
          ? 'diesel refill'
          : v.text('fuel') == 'CNG'
          ? 'CNG refill'
          : v.text('fuel') == 'LPG'
          ? 'LPG refill'
          : 'petrol refill';
      final stale =
          latest == null ||
          dayNow().difference(DateTime.parse(latest.date)).inDays >
              number(store.settings['staleDays'] ?? 14);
      final alerts = store.dueReminders
          .where((r) => r.vehicleId == v.id && r.data['expiry'] == true)
          .toList();
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          Text(
            '${v.text('manufacturer')} ${v.text('model')} · ${v.text('registration')}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (v.data['archived'] == true)
            const Card(
              child: ListTile(
                leading: Icon(Icons.archive_outlined),
                title: Text('Archived vehicle'),
                subtitle: Text('History is preserved. Reminders are paused.'),
              ),
            ),
          ScheduleCard(schedule: store.engine.service(v)),
          if (stale)
            Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: const ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('Service estimate may be outdated'),
                subtitle: Text(
                  'Kilometre estimates use your latest manually recorded reading. Update it when convenient.',
                ),
              ),
            ),
          _section(context, 'Last service', [
            if (service == null)
              const Text('No completed service recorded.')
            else ...[
              Text(
                '${displayDate(service.date)} · ${dayNow().difference(DateTime.parse(service.date)).inDays} days ago',
              ),
              Text(
                'Recorded kilometres: ${service.text('km').isEmpty ? '—' : '${service.text('km')} km'}',
              ),
              Text(
                'Service centre: ${service.text('centre').isEmpty ? '—' : service.text('centre')}',
              ),
              if (service.text('work').isNotEmpty) Text(service.text('work')),
              TextButton(
                onPressed: () => openEntry(context, store, service),
                child: const Text('View complete service details'),
              ),
            ],
          ]),
          _section(context, 'Tasks during last completed service', [
            if (service == null ||
                (service.data['parts'] as List? ?? []).isEmpty)
              const Text('No checklist tasks recorded.')
            else
              for (final p in service.data['parts'] as List)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('${p['name']}'),
                  trailing: Text('${p['action'] ?? 'Replaced'}'),
                ),
          ]),
          _section(context, 'Last $fuelLabel', [
            if (refill == null)
              Text('No $fuelLabel recorded.')
            else ...[
              Text(
                '${displayDate(refill.date)} · ${dayNow().difference(DateTime.parse(refill.date)).inDays} days ago',
              ),
              if (refill.text('quantity').isNotEmpty)
                Text('${refill.text('quantity')} litres'),
              if (refill.text('energy').isNotEmpty)
                Text('${refill.text('energy')} kWh'),
              if (refill.text('km').isNotEmpty)
                Text(
                  '${refill.text('km')} km at ${electric ? 'charge' : 'refill'}',
                ),
            ],
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () =>
                      editRecord(context, store, 'fuel', vehicleId: v.id),
                  icon: Icon(
                    electric ? Icons.bolt : Icons.local_gas_station_outlined,
                  ),
                  label: Text('Add $fuelLabel'),
                ),
                FilledButton.tonal(
                  onPressed: () async {
                    try {
                      await store.save(
                        Entry('fuel', {
                          'id': newId(),
                          'vehicleId': v.id,
                          'date': today(),
                          'name': electric
                              ? 'Charged today'
                              : 'Filled ${v.text('fuel').isEmpty ? 'petrol' : v.text('fuel').toLowerCase()} today',
                        }),
                      );
                      if (context.mounted) {
                        message(
                          context,
                          electric ? 'Charging recorded.' : 'Refill recorded.',
                        );
                      }
                    } catch (e) {
                      if (context.mounted) message(context, e);
                    }
                  },
                  child: Text(
                    electric
                        ? 'Charged today'
                        : 'Filled ${v.text('fuel').isEmpty ? 'petrol' : v.text('fuel').toLowerCase()} today',
                  ),
                ),
              ],
            ),
          ]),
          _section(context, 'Odometer update', [
            Text(
              latest == null ? 'No reading yet' : '${latest.text('km')} km',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            Text('Last updated: ${displayDate(latest?.date)}'),
            Text(
              v.data['weeklyEnabled'] == false ||
                      store.settings['weeklyEnabled'] == false
                  ? 'Weekly reminder disabled'
                  : 'Weekly reminder: ${v.text('weeklyDay').isEmpty ? store.settings['weeklyDay'] ?? 'Sunday' : v.text('weeklyDay')} at ${v.text('weeklyTime').isEmpty ? store.settings['weeklyTime'] ?? '18:00' : v.text('weeklyTime')}',
            ),
            TextButton.icon(
              onPressed: () =>
                  editRecord(context, store, 'odometer', vehicleId: v.id),
              icon: const Icon(Icons.speed),
              label: const Text('Update odometer'),
            ),
          ]),
          _section(context, 'Documents and renewals', [
            if (alerts.isEmpty) const Text('No expiry dates recorded.'),
            for (final r in alerts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(r.title),
                subtitle: Text(
                  '${displayDate(r.date)} · ${DateTime.parse(r.date).difference(dayNow()).inDays} days remaining',
                ),
                onTap: () {
                  final source = store.get(r.text('sourceId'));
                  if (source != null) openEntry(context, store, source);
                },
              ),
          ]),
          if (store
              .list('issues', v.id)
              .any((i) => i.text('status') != 'Resolved'))
            _section(context, 'Open observations', [
              for (final issue
                  in store
                      .list('issues', v.id)
                      .where((i) => i.text('status') != 'Resolved'))
                recordTile(context, store, issue),
            ]),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final action in [
                ('services', 'Add service', Icons.build_outlined),
                ('parts', 'Replace part', Icons.settings_outlined),
                ('documents', 'Add document', Icons.description_outlined),
                ('issues', 'Report issue', Icons.report_problem_outlined),
              ])
                ActionChip(
                  avatar: Icon(action.$3, size: 18),
                  label: Text(action.$2),
                  onPressed: () =>
                      editRecord(context, store, action.$1, vehicleId: v.id),
                ),
            ],
          ),
          TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => RecordsScreen(
                  store: store,
                  kind: 'centres',
                  vehicleId: v.id,
                ),
              ),
            ),
            child: const Text('Personal service centre directory'),
          ),
        ],
      );
    },
  );
}

Widget _section(BuildContext context, String title, List<Widget> children) =>
    Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );

class OdometerUpdateScreen extends StatelessWidget {
  const OdometerUpdateScreen({super.key, required this.store, this.vehicleId});
  final GarageStore store;
  final String? vehicleId;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (_, _) => Scaffold(
      appBar: AppBar(title: const Text('Update vehicle kilometres')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Update all your vehicles here. Readings are recorded manually; daily updates are not required.',
          ),
          for (final v in store.activeVehicles.where(
            (v) => vehicleId == null || v.id == vehicleId,
          ))
            Card(
              child: ListTile(
                title: Text(v.title),
                subtitle: Text(
                  'Previous: ${store.latestReading(v.id)?.text('km') ?? '—'} km\n${displayDate(store.latestReading(v.id)?.date)}',
                ),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () =>
                    editRecord(context, store, 'odometer', vehicleId: v.id),
              ),
            ),
        ],
      ),
    ),
  );
}

class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key, required this.store, this.openReports});
  final GarageStore store;
  final VoidCallback? openReports;
  String group(Entry r) {
    if (r.data['completed'] == true) return 'Completed';
    if (r.data['rescheduled'] == true && r.date.compareTo(today()) > 0) {
      return 'Upcoming';
    }
    if (r.text('urgency') == 'overdue' ||
        (r.date.isNotEmpty && r.date.compareTo(today()) < 0)) {
      return 'Overdue';
    }
    if (['due', 'dueSoon'].contains(r.text('urgency')) ||
        (r.date.isNotEmpty &&
            DateTime.parse(r.date).difference(dayNow()).inDays <= 15)) {
      return 'Due Soon';
    }
    return 'Upcoming';
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (_, _) {
      final reminders = store.reminders;
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Reminders',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              IconButton(
                tooltip: 'Add reminder',
                onPressed: () => editRecord(context, store, 'reminders'),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          TextButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => OdometerUpdateScreen(store: store),
              ),
            ),
            icon: const Icon(Icons.speed),
            label: const Text('Update all odometers'),
          ),
          if (reminders.isEmpty)
            const EmptyState(
              'No reminders yet',
              'Add a vehicle and configure maintenance intervals or document expiry dates.',
            ),
          for (final category in [
            'Overdue',
            'Due Soon',
            'Upcoming',
            'Completed',
          ])
            if (reminders.any((r) => group(r) == category)) ...[
              Padding(
                padding: const EdgeInsets.only(top: 18, bottom: 8),
                child: Text(
                  category,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              for (final r in reminders.where((r) => group(r) == category))
                Card(
                  child: ListTile(
                    leading: Icon(
                      category == 'Completed'
                          ? Icons.check_circle_outline
                          : Icons.notifications_outlined,
                      color: category == 'Overdue'
                          ? Theme.of(context).colorScheme.error
                          : category == 'Due Soon'
                          ? Theme.of(context).extension<GarageStatus>()!.warning
                          : category == 'Completed'
                          ? Theme.of(context).extension<GarageStatus>()!.success
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    title: Text(r.title),
                    subtitle: Text(
                      '${store.vehicleName(r.vehicleId)}\n${r.date.isEmpty ? 'Date not configured' : displayDate(r.date)}${r.data['remainingKm'] == null ? '' : ' · ${r.data['remainingKm']} km remaining'}${r.text('statusLabel').isEmpty ? '' : ' · ${r.text('statusLabel')}'}',
                    ),
                    trailing: const Icon(Icons.more_horiz),
                    onTap: () => reminderActions(
                      context,
                      store,
                      r,
                      openReports: openReports,
                    ),
                  ),
                ),
            ],
        ],
      );
    },
  );
}

Future<void> reminderActions(
  BuildContext context,
  GarageStore store,
  Entry r, {
  VoidCallback? openReports,
}) async {
  final action = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(r.title),
            subtitle: Text(store.vehicleName(r.vehicleId)),
          ),
          ListTile(
            title: Text(
              r.data['weekly'] == true
                  ? 'Update now'
                  : r.data['monthly'] == true || r.data['backup'] == true
                  ? 'Open reports and backups'
                  : 'View / record maintenance',
            ),
            leading: const Icon(Icons.open_in_new),
            onTap: () => Navigator.pop(c, 'view'),
          ),
          ListTile(
            title: Text(
              r.data['weekly'] == true
                  ? 'Skip this week'
                  : r.data['completed'] == true
                  ? 'Reopen reminder'
                  : 'Mark complete',
            ),
            leading: const Icon(Icons.done),
            onTap: () => Navigator.pop(c, 'complete'),
          ),
          ListTile(
            title: const Text('Remind me tomorrow'),
            leading: const Icon(Icons.snooze),
            onTap: () => Navigator.pop(c, 'tomorrow'),
          ),
          ListTile(
            title: const Text('Reschedule'),
            leading: const Icon(Icons.calendar_month),
            onTap: () => Navigator.pop(c, 'date'),
          ),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  try {
    if (action == 'complete') {
      if (r.data['schedule'] == true && r.data['completed'] != true) {
        await editRecord(
          context,
          store,
          r.data['action'] == 'Service' ? 'services' : 'parts',
          vehicleId: r.vehicleId,
          initialData: {
            'date': today(),
            'name': r.text('partName'),
            'action': r.text('action'),
            'status': 'Completed',
            'serviceType': 'General service',
            'km': store.latestReading(r.vehicleId)?.text('km') ?? '',
          },
        );
      } else {
        await store.reminderState(r, complete: r.data['completed'] != true);
      }
    }
    if (action == 'tomorrow') {
      await store.reminderState(
        r,
        date: dateOnly(dayNow().add(const Duration(days: 1))),
      );
    }
    if (action == 'date') {
      if (!context.mounted) return;
      final date = await showDatePicker(
        context: context,
        initialDate: dayNow(),
        firstDate: DateTime(1900),
        lastDate: DateTime(2200),
      );
      if (date != null) await store.reminderState(r, date: dateOnly(date));
    }
    if (action == 'view') {
      if (!context.mounted) return;
      if (r.data['monthly'] == true || r.data['backup'] == true) {
        openReports?.call();
      } else if (r.data['weekly'] == true) {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) =>
                OdometerUpdateScreen(store: store, vehicleId: r.vehicleId),
          ),
        );
      } else {
        final source = store.get(r.text('sourceId'));
        final vehicle = store.get(r.vehicleId);
        if (source != null) {
          openEntry(context, store, source);
        } else if (vehicle != null) {
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => VehicleProfile(store: store, vehicle: vehicle),
            ),
          );
        }
      }
    }
  } catch (error) {
    if (context.mounted) message(context, error);
  }
}
