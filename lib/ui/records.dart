import 'dart:io';

import 'package:flutter/material.dart';

import '../data/schema.dart';
import '../data/store.dart';
import 'common.dart';
import 'app_theme.dart';
import 'editor.dart';

Future<void> editRecord(
  BuildContext context,
  GarageStore store,
  String kind, {
  Entry? entry,
  String? vehicleId,
}) async {
  if (kind != 'vehicles' && store.list('vehicles').isEmpty) {
    message(context, 'Add your first vehicle before adding records.');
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
      ),
    ),
  );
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
  String search = '', category = 'All';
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
      var items = widget.kind == 'parts'
          ? store.allParts
          : widget.kind == 'expenses'
          ? store.expenses
          : widget.kind == 'reminders'
          ? [
              ...store.dueReminders,
              ...store
                  .list('reminders')
                  .where((r) => r.data['completed'] == true),
            ]
          : store.list(widget.kind);
      items = items
          .where(
            (e) =>
                (vehicle == null || e.vehicleId == vehicle) &&
                (search.isEmpty ||
                    e.data.toString().toLowerCase().contains(
                      search.toLowerCase(),
                    )) &&
                (category == 'All' || e.text('category') == category) &&
                (range == null ||
                    (DateTime.tryParse(e.date) != null &&
                        !DateTime.parse(e.date).isBefore(range!.start) &&
                        DateTime.parse(
                          e.date,
                        ).isBefore(range!.end.add(const Duration(days: 1))))),
          )
          .toList();
      final total = items.fold<int>(0, (s, e) => s + e.amount('total'));
      return Scaffold(
        appBar: AppBar(
          title: Text('${labels[widget.kind]} history'),
          actions: [
            IconButton(
              onPressed: () async {
                final r = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(1900),
                  lastDate: DateTime(2200),
                  initialDateRange: range,
                );
                if (r != null) setState(() => range = r);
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
        floatingActionButton: FloatingActionButton(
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
                  decoration: const InputDecoration(labelText: 'Vehicle'),
                  isExpanded: true,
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
            if (widget.kind == 'expenses')
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: ['All', ...categories]
                      .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                      .toList(),
                  onChanged: (v) => setState(() => category = v!),
                ),
              ),
            if (['expenses', 'services', 'parts'].contains(widget.kind))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  '${items.length} records · ${money(total)}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            if (widget.kind == 'parts' && items.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text('Replacement history by part'),
              ),
              for (final name
                  in items.map((p) => p.title.toLowerCase()).toSet())
                Card(
                  child: ExpansionTile(
                    title: Text(
                      items
                          .firstWhere((p) => p.title.toLowerCase() == name)
                          .title,
                    ),
                    subtitle: Text(
                      '${items.where((p) => p.title.toLowerCase() == name).length} replacements · ${money(items.where((p) => p.title.toLowerCase() == name).fold<int>(0, (s, p) => s + p.amount('total')))}',
                    ),
                    children: [
                      for (final e in items.where(
                        (p) => p.title.toLowerCase() == name,
                      ))
                        recordTile(context, store, e),
                    ],
                  ),
                ),
            ] else ...[
              for (final e in items) Card(child: recordTile(context, store, e)),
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
  final days = expiry
      ?.difference(
        DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day),
      )
      .inDays;
  final automatic = e.data['automatic'] == true;
  final theme = Theme.of(context);
  final dueDate = e.kind == 'reminders' ? DateTime.tryParse(e.date) : expiry;
  final dueDays = dueDate
      ?.difference(
        DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day),
      )
      .inDays;
  final statusColor = e.data['completed'] == true
      ? theme.extension<GarageStatus>()!.success
      : dueDays == null
      ? theme.colorScheme.onSurfaceVariant
      : dueDays < 0
      ? theme.colorScheme.error
      : dueDays <= 30
      ? theme.extension<GarageStatus>()!.warning
      : theme.colorScheme.primary;
  return ListTile(
    isThreeLine: e.kind == 'insurance' || e.kind == 'parts',
    leading: Icon(
      e.kind == 'reminders'
          ? Icons.notifications_outlined
          : e.kind == 'documents'
          ? Icons.description_outlined
          : Icons.receipt_long_outlined,
      color: statusColor,
    ),
    title: Text(e.title.isEmpty ? labels[e.kind] ?? 'Record' : e.title),
    subtitle: Text(
      '${displayDate(e.date)} · ${store.vehicleName(e.vehicleId)}${e.text('km').isNotEmpty ? '\n${e.text('km')} km' : ''}${e.kind == 'parts' ? '\n${e.data['serviceId'] == null ? 'Standalone purchase' : 'Included in service invoice'}' : ''}${days != null ? '\n${days < 0 ? 'Expired ${-days} days ago' : '$days days remaining'}' : ''}${e.data['completed'] == true ? '\nCompleted' : ''}',
    ),
    trailing: ['services', 'parts', 'expenses'].contains(e.kind)
        ? Text(money(e.amount('total')))
        : const Icon(Icons.chevron_right),
    onTap: () {
      if (automatic) {
        reminderActions(context, store, e);
      } else if (e.data['serviceId'] != null) {
        final service = store.get(e.text('serviceId'));
        if (service != null) {
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => RecordDetail(store: store, entry: service),
            ),
          );
        }
      } else {
        final source = e.text('source');
        final original = source.isEmpty ? e : store.get(e.id)!;
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => RecordDetail(store: store, entry: original),
          ),
        );
      }
    },
  );
}

Future<void> reminderActions(
  BuildContext context,
  GarageStore store,
  Entry e,
) async {
  final action = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(e.title),
            subtitle: Text('Due ${displayDate(e.date)}'),
          ),
          ListTile(
            leading: const Icon(Icons.done),
            title: const Text('Mark complete'),
            onTap: () => Navigator.pop(c, 'complete'),
          ),
          ListTile(
            leading: const Icon(Icons.snooze),
            title: const Text('Remind me tomorrow'),
            onTap: () => Navigator.pop(c, 'snooze'),
          ),
          ListTile(
            leading: const Icon(Icons.calendar_month),
            title: const Text('Reschedule'),
            onTap: () => Navigator.pop(c, 'date'),
          ),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  try {
    if (action == 'complete') await store.reminderState(e, complete: true);
    if (action == 'snooze') {
      await store.reminderState(
        e,
        date: DateTime.now()
            .add(const Duration(days: 1))
            .toIso8601String()
            .split('T')
            .first,
      );
    }
    if (action == 'date') {
      if (!context.mounted) return;
      final date = await showDatePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(2200),
        initialDate: DateTime.tryParse(e.date) ?? DateTime.now(),
      );
      if (date != null) {
        await store.reminderState(
          e,
          date: date.toIso8601String().split('T').first,
        );
      }
    }
  } catch (error) {
    if (context.mounted) message(context, error);
  }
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
          title: Text(e.title),
          actions: [
            IconButton(
              onPressed: () => editRecord(context, store, e.kind, entry: e),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              onPressed: () async {
                if (!await confirm(
                  context,
                  'Delete ${labels[e.kind]}?',
                  'This permanently deletes this record${e.kind == 'vehicles' ? ' and all records belonging to this vehicle' : ''}. Create a backup first if needed.',
                )) {
                  return;
                }
                try {
                  await store.delete(e);
                  if (context.mounted) {
                    if (e.kind == 'vehicles') {
                      Navigator.popUntil(context, (route) => route.isFirst);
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
              store.vehicleName(e.vehicleId),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (['services', 'parts', 'expenses'].contains(e.kind))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  money(e.amount('total')),
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
            for (final f in schemas[e.kind]!)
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
                            : f.type == 'money'
                            ? money(e.amount(f.key))
                            : e.text(f.key),
                      ),
                    ],
                  ),
                ),
            if (e.kind == 'services') ...[
              const Divider(),
              Text(
                'Parts replaced',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              for (final raw in (e.data['parts'] as List? ?? []))
                ExpansionTile(
                  title: Text(
                    '${raw['name']} · ${money(partTotal(Map<String, dynamic>.from(raw as Map)))}',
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
                                : f.type == 'money'
                                ? money(number(raw[f.key]))
                                : '${raw[f.key]}',
                          ),
                        ),
                    if ('${raw['attachment'] ?? ''}'.isNotEmpty)
                      fileActions(context, store, '${raw['attachment']}'),
                  ],
                ),
            ],
            for (final f in schemas[e.kind]!.where(
              (f) => f.type == 'file' && e.text(f.key).isNotEmpty,
            ))
              fileActions(context, store, e.text(f.key)),
            if (e.kind == 'reminders')
              FilledButton.icon(
                onPressed: () => reminderActions(context, store, e),
                icon: const Icon(Icons.notifications),
                label: const Text('Complete / snooze / reschedule'),
              ),
          ],
        ),
      );
    },
  );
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

class VehicleProfile extends StatelessWidget {
  const VehicleProfile({super.key, required this.store, required this.vehicle});
  final GarageStore store;
  final Entry vehicle;
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 7,
    child: Scaffold(
      appBar: AppBar(
        title: Text(vehicle.title),
        actions: [
          IconButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => RecordDetail(store: store, entry: vehicle),
              ),
            ),
            icon: const Icon(Icons.info_outline),
          ),
        ],
        bottom: const TabBar(
          isScrollable: true,
          tabs: [
            Tab(text: 'Overview'),
            Tab(text: 'Service History'),
            Tab(text: 'Spare Parts'),
            Tab(text: 'Insurance'),
            Tab(text: 'Documents'),
            Tab(text: 'Expenses'),
            Tab(text: 'Reminders'),
          ],
        ),
      ),
      body: TabBarView(
        children: [
          VehicleOverview(store: store, vehicle: vehicle),
          for (final kind in [
            'services',
            'parts',
            'insurance',
            'documents',
            'expenses',
            'reminders',
          ])
            RecordsScreen(store: store, kind: kind, vehicleId: vehicle.id),
        ],
      ),
    ),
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
      final services = store.list('services', v.id);
      final last = services.isEmpty ? null : services.first;
      final expense = store.expenses.where((e) => e.vehicleId == v.id);
      final now = DateTime.now();
      int total(Iterable<Entry> entries) =>
          entries.fold<int>(0, (s, e) => s + e.amount('total'));
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Icon(
            v.text('type') == 'Car' ? Icons.directions_car : Icons.two_wheeler,
            size: 64,
            color: Theme.of(context).colorScheme.primary,
          ),
          Text(
            v.title,
            style: Theme.of(context).textTheme.headlineMedium,
            textAlign: TextAlign.center,
          ),
          Text(
            '${v.text('manufacturer')} ${v.text('model')} · ${v.text('registration')}',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('Last service'),
                  trailing: Text(displayDate(last?.date)),
                ),
                ListTile(
                  title: const Text('Kilometres at last service'),
                  trailing: Text(
                    last == null || last.text('km').isEmpty
                        ? '—'
                        : '${last.text('km')} km',
                  ),
                ),
                ListTile(
                  title: const Text('Next recommended service'),
                  trailing: Text(displayDate(last?.text('nextDate'))),
                ),
                ListTile(
                  title: const Text('Recommended kilometres'),
                  trailing: Text(
                    last == null || last.text('nextKm').isEmpty
                        ? '—'
                        : '${last.text('nextKm')} km',
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('This month'),
                  trailing: Text(
                    money(
                      total(
                        expense.where(
                          (e) => e.date.startsWith(
                            '${now.year}-${now.month.toString().padLeft(2, '0')}',
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ListTile(
                  title: const Text('This year'),
                  trailing: Text(
                    money(
                      total(
                        expense.where((e) => e.date.startsWith('${now.year}-')),
                      ),
                    ),
                  ),
                ),
                ListTile(
                  title: const Text('Lifetime expenses'),
                  trailing: Text(money(total(expense))),
                ),
              ],
            ),
          ),
          FilledButton.icon(
            onPressed: () =>
                editRecord(context, store, 'services', vehicleId: v.id),
            icon: const Icon(Icons.add),
            label: const Text('Add service'),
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
            child: const Text('Service centre details'),
          ),
        ],
      );
    },
  );
}
