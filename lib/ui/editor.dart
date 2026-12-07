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
  });
  final GarageStore store;
  final String kind;
  final Entry? entry;
  final String? vehicleId;
  final bool inline;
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
    data = {...?widget.entry?.data};
    data['parts'] = [
      for (final part in (data['parts'] as List? ?? []))
        Map<String, dynamic>.from(part as Map),
    ];
    vehicle = widget.entry?.vehicleId ?? widget.vehicleId;
    if (vehicle == null && widget.store.list('vehicles').length == 1) {
      vehicle = widget.store.list('vehicles').first.id;
    }
    if (widget.entry == null) {
      for (final f in schemas[widget.kind]!) {
        if (f.required && f.type == 'date') data[f.key] = today();
      }
      if (widget.kind == 'parts') data['quantity'] = '1';
    }
    controllers = {
      for (final f in schemas[widget.kind]!)
        f.key: TextEditingController(
          text: f.type == 'money' && data[f.key] != null
              ? (number(data[f.key]) / 100).toStringAsFixed(2)
              : '${data[f.key] ?? ''}',
        ),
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
      result[f.key] = f.type == 'money' ? paise(value) : value;
    }
    return result;
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final result = collect();
      if (widget.kind == 'services' && serviceTotal(result) < 0) {
        throw const FormatException(
          'Discount cannot exceed the service charges.',
        );
      }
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
      if (widget.kind == 'parts') result['total'] = partTotal(result);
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
    if (f.type == 'choice') {
      return DropdownButtonFormField<String>(
        initialValue: c.text.isEmpty ? null : c.text,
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
    final numeric = ['money', 'number', 'decimal'].contains(f.type);
    return TextFormField(
      controller: c,
      decoration: InputDecoration(
        labelText: label,
        prefixText: f.type == 'money' ? '₹ ' : null,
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
    final vehicles = widget.store.list('vehicles');
    final partNames = widget.store.get(vehicle ?? '')?.text('type') == 'Car'
        ? carParts
        : bikeParts;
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
                    onChanged: (id) => setState(() => vehicle = id),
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
                    items: partNames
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
                (s) => !widget.inline || !['date', 'km'].contains(s.key),
              ))
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: field(spec),
                ),
              if (widget.kind == 'services') ...[
                Row(
                  children: [
                    const Expanded(child: Text('Itemised spare parts')),
                    TextButton.icon(
                      onPressed: saving ? null : () => addPart(),
                      icon: const Icon(Icons.add),
                      label: const Text('Add part'),
                    ),
                  ],
                ),
                for (var i = 0; i < (data['parts'] as List).length; i++)
                  Card(
                    child: ListTile(
                      title: Text('${data['parts'][i]['name']}'),
                      subtitle: Text(
                        money(
                          partTotal(
                            Map<String, dynamic>.from(data['parts'][i] as Map),
                          ),
                        ),
                      ),
                      onTap: () => addPart(i),
                      trailing: IconButton(
                        onPressed: () =>
                            setState(() => (data['parts'] as List).removeAt(i)),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ),
                  ),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text(
                      'Total: ${money(serviceTotal(collect()))}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
              ],
              if (widget.kind == 'parts')
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: Text(
                    'Total: ${money(partTotal(collect()))}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              if (widget.kind == 'expenses')
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                    'Services, standalone parts and insurance already appear in expenses automatically. Add only additional expenses here.',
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
