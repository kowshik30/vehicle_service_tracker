import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/schema.dart';
import '../data/store.dart';
import 'common.dart';

class RecordEditor extends StatefulWidget {
  const RecordEditor({
    super.key,
    required this.store,
    required this.kind,
    this.entry,
    this.vehicleId,
    this.inline = false,
    this.initialData,
  });
  final GarageStore store;
  final String kind;
  final Entry? entry;
  final String? vehicleId;
  final bool inline;
  final Map<String, dynamic>? initialData;
  @override
  State<RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<RecordEditor> {
  final form = GlobalKey<FormState>();
  late Map<String, TextEditingController> controllers;
  late Map<String, dynamic> data;
  String? vehicle;
  bool saving = false;
  final imported = <String>[];
  final Set<String> kept = {};
  @override
  void initState() {
    super.initState();
    data = {...?widget.initialData, ...?widget.entry?.data};
    data['parts'] = [
      for (final part in (data['parts'] as List? ?? []))
        Map<String, dynamic>.from(part as Map),
    ];
    vehicle = widget.entry?.vehicleId.isNotEmpty == true
        ? widget.entry!.vehicleId
        : widget.vehicleId;
    if (vehicle == null && widget.store.activeVehicles.length == 1) {
      vehicle = widget.store.activeVehicles.first.id;
    }
    if (widget.entry == null) {
      for (final f in schemas[widget.kind]!) {
        if (f.required && f.type == 'date') data[f.key] ??= today();
      }
      if (widget.kind == 'parts') data['action'] ??= 'Replaced';
      if (widget.kind == 'services') {
        data['status'] ??= 'Completed';
        data['serviceType'] ??= 'General service';
      }
      if (widget.kind == 'issues') data['status'] ??= 'Open';
      if (widget.kind == 'vehicles') {
        data['weeklyEnabled'] = widget.store.settings['weeklyEnabled'] != false;
        data['weeklyDay'] = widget.store.settings['weeklyDay'] ?? 'Sunday';
        data['weeklyTime'] = widget.store.settings['weeklyTime'] ?? '18:00';
        data['serviceIntervalKm'] =
            widget.store.settings['defaultServiceKm'] ?? '';
        data['serviceIntervalMonths'] =
            widget.store.settings['defaultServiceMonths'] ?? '';
      }
    }
    controllers = {
      for (final f in schemas[widget.kind]!)
        f.key: TextEditingController(text: '${data[f.key] ?? ''}'),
    };
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    // Only uncommitted attachments imported by this form are removed.
    for (final id in imported.where((id) => !kept.contains(id))) {
      final file = File(widget.store.attachmentPath(id));
      if (file.existsSync()) file.deleteSync();
    }
    super.dispose();
  }

  Map<String, dynamic> collect() {
    final result = {
      ...data,
      'id': data['id'] ?? newId(),
      if (widget.kind != 'vehicles') 'vehicleId': vehicle,
    };
    for (final f in schemas[widget.kind]!) {
      final value = controllers[f.key]!.text.trim();
      result[f.key] = f.type == 'bool' ? value == 'true' : value;
    }
    return result;
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final result = collect();
      if (widget.kind == 'insurance' &&
          result['expiryDate'].toString().compareTo(
                result['startDate'].toString(),
              ) <
              0) {
        throw const FormatException(
          'Policy expiry must be on or after its start date.',
        );
      }
      if (widget.kind == 'services' &&
          '${result['givenDate']}'.isNotEmpty &&
          '${result['collectedDate']}'.isNotEmpty &&
          '${result['collectedDate']}'.compareTo('${result['givenDate']}') <
              0) {
        throw const FormatException(
          'Collection cannot precede the given date.',
        );
      }
      if (widget.kind == 'vehicles' &&
          widget.store
              .list('vehicles')
              .any(
                (v) =>
                    v.id != result['id'] &&
                    v.text('registration').replaceAll(' ', '').toUpperCase() ==
                        '${result['registration']}'
                            .replaceAll(' ', '')
                            .toUpperCase(),
              )) {
        throw const FormatException(
          'This registration number is already in your garage.',
        );
      }
      if (widget.kind == 'vehicles') {
        result['registration'] = '${result['registration']}'.toUpperCase();
      }
      if (widget.kind == 'vehicles' &&
          '${result['initialKm']}'.isNotEmpty &&
          '${result['initialDate']}'.isEmpty) {
        result['initialDate'] = today();
      }
      if (['odometer', 'fuel'].contains(widget.kind) &&
          '${result['date']}'.compareTo(today()) > 0) {
        throw const FormatException(
          'A recorded reading or refill cannot be in the future.',
        );
      }
      if (widget.kind == 'services') {
        for (final p in result['parts'] as List? ?? []) {
          p['date'] = result['date'];
          if ('${result['km']}'.isNotEmpty) p['km'] = result['km'];
        }
      }
      if (widget.kind == 'services' && result['status'] == 'Completed') {
        if ('${result['date']}'.compareTo(today()) > 0) {
          throw const FormatException(
            'A completed service cannot be in the future.',
          );
        }
        final reset = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Reset regular service schedule?'),
            content: const Text(
              'Choose Reset for a qualifying regular service. A minor repair or inspection can keep the existing schedule.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Keep schedule'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Reset schedule'),
              ),
            ],
          ),
        );
        if (reset == null) {
          if (mounted) setState(() => saving = false);
          return;
        }
        result['resetSchedule'] = reset;
      }
      if (widget.kind == 'issues' && result['status'] == 'Resolved') {
        if (widget.entry?.text('status') != 'Resolved') {
          result['resolvedDate'] = today();
        }
      }
      if (widget.kind == 'parts' &&
          '${result['date']}'.compareTo(today()) > 0) {
        throw const FormatException(
          'Record completed maintenance using today or an earlier date. Use a part schedule for future maintenance.',
        );
      }
      if (widget.kind == 'vehicles' &&
          '${result['initialKm']}'.isNotEmpty &&
          '${result['initialDate']}'.compareTo(today()) > 0) {
        throw const FormatException(
          'The initial odometer reading cannot be in the future.',
        );
      }
      final conflict = widget.store.odometerConflict(
        Entry(widget.kind, result),
      );
      if (conflict != null &&
          (widget.entry?.text('km') != '${result['km']}' ||
              widget.entry?.date != '${result['date']}' ||
              '${result['correctionReason'] ?? ''}'.isEmpty)) {
        if (!mounted) return;
        final reason = await askText(
          context,
          'Confirm odometer correction',
          hint: '$conflict Enter a valid reason to save.',
        );
        if (reason == null || reason.trim().isEmpty) {
          if (mounted) {
            setState(() => saving = false);
            message(context, 'A correction reason is required.');
          }
          return;
        }
        result['correctionReason'] = reason.trim();
      }
      if (!widget.inline) await widget.store.save(Entry(widget.kind, result));
      kept.addAll(imported);
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) {
        setState(() => saving = false);
        message(context, e);
      }
    }
  }

  Future<void> addPart([int? index]) async {
    final parts = data['parts'] as List;
    final entry = index == null
        ? null
        : Entry('parts', Map<String, dynamic>.from(parts[index] as Map));
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => RecordEditor(
          store: widget.store,
          kind: 'parts',
          entry: entry,
          vehicleId: vehicle,
          inline: true,
        ),
      ),
    );
    if (result != null) {
      result['date'] = controllers['date']!.text;
      result['km'] = controllers['km']!.text;
      if (!mounted) {
        final id = result['attachment'] as String?;
        if (id != null && id.isNotEmpty && id != entry?.text('attachment')) {
          final file = File(widget.store.attachmentPath(id));
          if (await file.exists()) await file.delete();
        }
        return;
      }
      final id = result['attachment'] as String?;
      if (id != null && id.isNotEmpty && id != entry?.text('attachment')) {
        imported.add(id);
      }
      setState(() {
        if (index == null) {
          parts.add(result);
        } else {
          parts[index] = result;
        }
      });
    }
  }

  Widget field(FieldSpec f) {
    final c = controllers[f.key]!;
    final label = '${f.label}${f.required ? ' *' : ''}';
    if (f.type == 'bool') {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(f.label),
        value: c.text == 'true',
        onChanged: (value) => setState(() => c.text = '$value'),
      );
    }
    if (f.type == 'time') {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(f.label),
        subtitle: Text(c.text.isEmpty ? '18:00' : c.text),
        trailing: const Icon(Icons.schedule),
        onTap: () async {
          final pieces = (c.text.isEmpty ? '18:00' : c.text).split(':');
          final value = await showTimePicker(
            context: context,
            initialTime: TimeOfDay(
              hour: number(pieces.first),
              minute: number(pieces.last),
            ),
          );
          if (value != null && mounted) {
            setState(
              () => c.text =
                  '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}',
            );
          }
        },
      );
    }
    if (f.type == 'choice') {
      return DropdownButtonFormField<String>(
        initialValue: f.options.contains(c.text) ? c.text : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: f.options
            .map((v) => DropdownMenuItem(value: v, child: Text(v)))
            .toList(),
        onChanged: (v) => setState(() => c.text = v ?? ''),
        validator: (v) => f.required && (v == null || v.isEmpty)
            ? 'Choose ${f.label.toLowerCase()}'
            : null,
      );
    }
    if (f.type == 'file') {
      return FormField<String>(
        validator: (_) =>
            f.required && c.text.isEmpty ? 'Attach a PDF or image' : null,
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: saving
                      ? null
                      : () async {
                          try {
                            final result = await FilePicker.pickFile(
                              type: FileType.custom,
                              allowedExtensions: [
                                'pdf',
                                'png',
                                'jpg',
                                'jpeg',
                                'webp',
                              ],
                            );
                            if (result?.path == null) return;
                            final path = result!.path!;
                            if (await File(path).length() > 50 * 1024 * 1024) {
                              throw const FormatException(
                                'Choose an attachment smaller than 50 MB.',
                              );
                            }
                            final id = await widget.store.importAttachment(
                              path,
                            );
                            imported.add(id);
                            if (mounted) setState(() => c.text = id);
                          } catch (e) {
                            if (mounted) message(context, e);
                          }
                        },
                  icon: const Icon(Icons.attach_file),
                  label: Text(
                    c.text.isEmpty ? 'Choose file' : 'Replace attachment',
                  ),
                ),
                if (c.text.isNotEmpty)
                  IconButton(
                    onPressed: () async {
                      try {
                        await openFile(
                          context,
                          File(widget.store.attachmentPath(c.text)),
                        );
                      } catch (e) {
                        if (mounted) message(context, e);
                      }
                    },
                    icon: const Icon(Icons.visibility),
                  ),
                if (c.text.isNotEmpty)
                  IconButton(
                    onPressed: () => setState(() => c.clear()),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            if (state.hasError)
              Text(
                state.errorText!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      );
    }
    if (f.type == 'date') {
      return FormField<String>(
        validator: (_) => f.required && c.text.isEmpty ? 'Choose a date' : null,
        builder: (state) => InkWell(
          onTap: () async {
            final date = await showDatePicker(
              context: context,
              initialDate: DateTime.tryParse(c.text) ?? DateTime.now(),
              firstDate: DateTime(1900),
              lastDate: DateTime(2200),
            );
            if (date != null && mounted) {
              setState(() => c.text = date.toIso8601String().split('T').first);
            }
          },
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: label,
              errorText: state.errorText,
              suffixIcon: c.text.isEmpty
                  ? const Icon(Icons.calendar_month)
                  : IconButton(
                      onPressed: () => setState(() => c.clear()),
                      icon: const Icon(Icons.clear),
                    ),
            ),
            child: Text(c.text.isEmpty ? 'DD/MM/YYYY' : displayDate(c.text)),
          ),
        ),
      );
    }
    final numeric = ['number', 'decimal'].contains(f.type);
    return TextFormField(
      controller: c,
      decoration: InputDecoration(
        labelText: label,

        helperText: f.key == 'partsCharge'
            ? 'Only charges not already entered in itemised parts below'
            : null,
      ),
      keyboardType: numeric
          ? TextInputType.numberWithOptions(decimal: f.type != 'number')
          : TextInputType.text,
      minLines: f.type == 'multiline' ? 3 : 1,
      maxLines: f.type == 'multiline' ? 5 : 1,
      onChanged: (_) {
        if (numeric) setState(() {});
      },
      validator: (v) {
        if (f.required && (v == null || v.trim().isEmpty)) {
          return 'Enter ${f.label.toLowerCase()}';
        }
        if (numeric && v != null && v.isNotEmpty) {
          final n = double.tryParse(v);
          if (n == null ||
              !n.isFinite ||
              n < 0 ||
              n > 9000000000000 ||
              (f.key == 'quantity' && n <= 0)) {
            return 'Enter a valid ${f.key == 'quantity' ? 'positive' : 'non-negative'} number';
          }
          if (f.type == 'number' && n != n.roundToDouble()) {
            return 'Use a whole number';
          }
          if (f.key.toLowerCase().contains('months') && n > 1200) {
            return 'Use an interval up to 1200 months';
          }
          if (f.key == 'year' && (n < 1900 || n > 2200)) {
            return 'Enter a year from 1900 to 2200';
          }
          if (f.key == 'ncb' && n > 100) {
            return 'Use a percentage between 0 and 100';
          }
        }
        return null;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final specs = schemas[widget.kind]!;
    final vehicles = widget.store
        .list('vehicles')
        .where((v) => v.data['archived'] != true || v.id == vehicle)
        .toList();
    final partNames = widget.store.get(vehicle ?? '')?.text('type') == 'Car'
        ? carParts
        : bikeParts;
    final custom = List<String>.from(
      widget.store.settings['customParts'] as List? ?? [],
    );
    final commonParts = {...partNames, ...custom}.toList();
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            '${widget.entry == null ? 'Add' : 'Edit'} ${labels[widget.kind]}',
          ),
        ),
        body: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (widget.kind != 'vehicles' && !widget.inline)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: DropdownButtonFormField<String>(
                    initialValue: vehicle,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Vehicle *'),
                    items: vehicles
                        .map(
                          (v) => DropdownMenuItem(
                            value: v.id,
                            child: Text(
                              '${v.title} · ${v.text('registration')}',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: widget.entry == null
                        ? (id) => setState(() {
                            vehicle = id;
                            data['issueIds'] = <String>[];
                          })
                        : null,
                    validator: (v) => v == null ? 'Choose a vehicle' : null,
                  ),
                ),
              if (widget.kind == 'parts')
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: DropdownButtonFormField<String>(
                    decoration: const InputDecoration(
                      labelText:
                          'Choose a common part (or type a custom name below)',
                    ),
                    isExpanded: true,
                    items: commonParts
                        .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                        .toList(),
                    onChanged: (v) =>
                        setState(() => controllers['name']!.text = v ?? ''),
                  ),
                ),
              if (widget.kind == 'services' &&
                  widget.store.list('centres', vehicle).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: DropdownButtonFormField<String>(
                    decoration: const InputDecoration(
                      labelText: 'Use saved service centre',
                    ),
                    isExpanded: true,
                    items: widget.store
                        .list('centres', vehicle)
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(c.title),
                          ),
                        )
                        .toList(),
                    onChanged: (id) {
                      final centre = widget.store.get(id!);
                      setState(() {
                        controllers['centre']!.text = centre!.title;
                        controllers['contact']!.text = centre.text('contact');
                      });
                    },
                  ),
                ),
              for (final spec in specs.where(
                (s) =>
                    (!widget.inline || !['date', 'km'].contains(s.key)) &&
                    (widget.kind != 'fuel' ||
                        (widget.store.get(vehicle ?? '')?.text('fuel') ==
                                'Electric'
                            ? s.key != 'quantity'
                            : s.key != 'energy')),
              ))
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: field(spec),
                ),
              if (widget.kind == 'services') ...[
                ExpansionTile(
                  title: const Text('Maintenance checklist'),
                  subtitle: const Text(
                    'Choose tasks, then record what was done',
                  ),
                  children: [
                    for (final name in commonParts)
                      CheckboxListTile(
                        title: Text(name),
                        value: (data['parts'] as List).any(
                          (p) => partKey('${p['name']}') == partKey(name),
                        ),
                        onChanged: saving
                            ? null
                            : (checked) => setState(() {
                                if (checked == true) {
                                  (data['parts'] as List).add({
                                    'id': newId(),
                                    'name': name,
                                    'action': 'Inspected',
                                    'date': controllers['date']!.text,
                                    'km': controllers['km']!.text,
                                  });
                                } else {
                                  (data['parts'] as List).removeWhere(
                                    (p) =>
                                        partKey('${p['name']}') ==
                                        partKey(name),
                                  );
                                }
                              }),
                      ),
                  ],
                ),
                for (var i = 0; i < (data['parts'] as List).length; i++)
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          title: Text('${data['parts'][i]['name']}'),
                          subtitle: Text('${data['parts'][i]['brand'] ?? ''}'),
                          onTap: () => addPart(i),
                          trailing: IconButton(
                            onPressed: saving
                                ? null
                                : () => setState(
                                    () => (data['parts'] as List).removeAt(i),
                                  ),
                            icon: const Icon(Icons.close),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(
                              '${data['parts'][i]['id']}-${data['parts'][i]['action']}',
                            ),
                            initialValue:
                                '${data['parts'][i]['action'] ?? 'Replaced'}',
                            decoration: const InputDecoration(
                              labelText: 'Action',
                            ),
                            items: taskActions
                                .map(
                                  (a) => DropdownMenuItem(
                                    value: a,
                                    child: Text(a),
                                  ),
                                )
                                .toList(),
                            onChanged: saving
                                ? null
                                : (a) => setState(
                                    () => data['parts'][i]['action'] = a,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                TextButton.icon(
                  onPressed: saving ? null : () => addPart(),
                  icon: const Icon(Icons.add),
                  label: const Text('Custom part / maintenance task'),
                ),
                if (vehicle != null)
                  ExpansionTile(
                    title: const Text('Issues to discuss with the mechanic'),
                    children: [
                      for (final issue
                          in widget.store
                              .list('issues', vehicle)
                              .where(
                                (i) =>
                                    i.text('status') != 'Resolved' ||
                                    (data['issueIds'] as List? ?? []).contains(
                                      i.id,
                                    ),
                              ))
                        CheckboxListTile(
                          title: Text(issue.title),
                          subtitle: Text(issue.text('description')),
                          value: (data['issueIds'] as List? ?? []).contains(
                            issue.id,
                          ),
                          onChanged: (checked) => setState(() {
                            final selected = List<String>.from(
                              data['issueIds'] as List? ?? [],
                            );
                            if (checked == true) {
                              selected.add(issue.id);
                            } else {
                              selected.remove(issue.id);
                            }
                            data['issueIds'] = selected;
                          }),
                        ),
                      CheckboxListTile(
                        title: const Text(
                          'Mark selected issues resolved when this service is completed',
                        ),
                        value: data['resolveIssues'] == true,
                        onChanged: (v) =>
                            setState(() => data['resolveIssues'] = v),
                      ),
                    ],
                  ),
              ],
              if (widget.kind == 'odometer' && vehicle != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    'Previous reading: ${widget.store.latestReading(vehicle!)?.text('km') ?? '—'} km · ${displayDate(widget.store.latestReading(vehicle!)?.date)}',
                  ),
                ),
              if (widget.kind == 'parts' || widget.kind == 'schedules')
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                    'Intervals are owner or mechanic recommendations, not a guarantee of mechanical condition or safety. Leave intervals blank to keep history only.',
                  ),
                ),
              FilledButton.icon(
                onPressed: saving ? null : save,
                icon: const Icon(Icons.check),
                label: Text(saving ? 'Saving…' : 'Save ${labels[widget.kind]}'),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
