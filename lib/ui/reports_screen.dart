import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../data/schema.dart';
import '../data/store.dart';
import '../services/backup.dart';
import '../services/notifications.dart';
import '../services/reports.dart';
import 'common.dart';
import 'app_theme.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({
    super.key,
    required this.store,
    required this.notifications,
  });
  final GarageStore store;
  final GarageNotifications notifications;
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final filter = ReportFilter();
  @override
  void initState() {
    super.initState();
    final action = widget.notifications.requestedReportAction;
    widget.notifications.requestedReportAction = null;
    if (action != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (action == 'ZIP') {
          backup();
        } else if (action == 'All') {
          backup(all: true);
        } else {
          export(action);
        }
      });
    }
  }

  bool busy = false;
  String? error;
  final generated = <File>[];
  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await task();
      await widget.notifications.reschedule();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> export(String format) => run(() async {
    final file = await ReportService(widget.store).generate(format, filter);
    generated.insert(0, file);
  });
  Future<String?> backupPassword() async {
    final encrypted = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Protect your backup'),
        content: const Text(
          'Encrypt the backup with a password? Keep it safe: forgotten backup passwords cannot be recovered.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Unencrypted'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Encrypt'),
          ),
        ],
      ),
    );
    if (encrypted == null || !mounted) return null;
    if (!encrypted) return '';
    final password = await askText(
      context,
      'Backup password',
      password: true,
      hint: 'At least 8 characters',
    );
    if (password == null || !mounted) return null;
    if (password.length < 8) {
      throw const FormatException('Use at least 8 characters.');
    }
    final again = await askText(
      context,
      'Confirm backup password',
      password: true,
    );
    if (again == null) return null;
    if (again != password) {
      throw const FormatException('Passwords do not match.');
    }
    return password;
  }

  Future<void> backup({bool all = false}) => run(() async {
    final password = await backupPassword();
    if (password == null) return;
    if (all) {
      generated.insert(
        0,
        await ReportService(widget.store).generate('PDF', filter),
      );
      generated.insert(
        0,
        await ReportService(widget.store).generate('XLSX', filter),
      );
    }
    generated.insert(
      0,
      await BackupService(widget.store).create(password: password),
    );
  });
  Future<void> restore() => run(() async {
    final selected = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    final path = selected?.path;
    if (path == null) return;
    final service = BackupService(widget.store);
    BackupPreview preview;
    try {
      preview = await service.inspect(File(path));
    } on FormatException catch (e) {
      if (!e.message.contains('password')) rethrow;
      if (!mounted) return;
      final password = await askText(
        context,
        'Enter backup password',
        password: true,
      );
      if (password == null) return;
      preview = await service.inspect(File(path), password: password);
    }
    if (!mounted) return;
    if (!await confirm(
      context,
      'Replace your garage data?',
      'Backup created: ${displayDate(preview.metadata['createdAt'])}\n${preview.vehicles} vehicles\n${preview.records.length} records\n${preview.metadata['documents']} attachments\n\nThis replaces all existing records and settings. Your app lock remains unchanged. Create a backup of your current data first if needed.',
    )) {
      return;
    }
    await service.restore(preview);
    if (mounted) message(context, 'Backup restored successfully.');
  });
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.store,
    builder: (_, _) {
      final store = widget.store;
      final histories = store.list('history');
      final backups = histories
          .where((e) => e.text('format') == 'ZIP')
          .toList();
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
        children: [
          Text(
            'Maintenance reports & backups',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'Your service, parts, fuel and odometer diary. Complete ZIP backups for recovery.',
          ),
          const SizedBox(height: 20),
          if (widget.notifications.monthlyDone())
            Card(
              child: ListTile(
                leading: Icon(
                  Icons.check_circle,
                  color: Theme.of(context).extension<GarageStatus>()!.success,
                ),
                title: const Text('Previous month export completed'),
              ),
            ),
          if (!widget.notifications.monthlyDone()) ...[
            if (ReportService(store).data('activity', ReportFilter()).isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No activity was recorded last month. Export an empty maintenance report or skip this month.',
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () => run(() => widget.notifications.snoozeMonthly()),
                  child: const Text('Remind me tomorrow'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => run(() => widget.notifications.skipMonth()),
                  child: const Text('Skip previous month'),
                ),
              ],
            ),
          ],
          DropdownButtonFormField<String>(
            initialValue: filter.type,
            decoration: const InputDecoration(labelText: 'Report type'),
            isExpanded: true,
            items: reportTypes
                .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                .toList(),
            onChanged: busy
                ? null
                : (v) => setState(() {
                    filter.type = v!;
                    filter.period = v == 'Monthly maintenance report'
                        ? 'Previous month'
                        : v == 'Yearly maintenance report'
                        ? 'Current year'
                        : 'All time';
                  }),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: filter.vehicleId ?? '',
            decoration: const InputDecoration(labelText: 'Vehicle'),
            isExpanded: true,
            items: [
              const DropdownMenuItem(value: '', child: Text('All vehicles')),
              ...store
                  .list('vehicles')
                  .map(
                    (v) => DropdownMenuItem(
                      value: v.id,
                      child: Text(store.vehicleName(v.id)),
                    ),
                  ),
            ],
            onChanged: busy
                ? null
                : (v) => setState(() => filter.vehicleId = v == '' ? null : v),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: ValueKey(filter.period),
            initialValue: filter.period,
            decoration: const InputDecoration(labelText: 'Reporting period'),
            items: periods
                .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                .toList(),
            onChanged: busy ? null : (v) => setState(() => filter.period = v!),
          ),
          if (filter.period == 'Custom date range')
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      final r = await showDateRangePicker(
                        context: context,
                        firstDate: DateTime(1900),
                        lastDate: DateTime(2200),
                      );
                      if (r != null) {
                        setState(() {
                          filter.start = r.start;
                          filter.end = r.end;
                        });
                      }
                    },
              icon: const Icon(Icons.date_range),
              label: Text(
                filter.start == null ? 'Select dates' : filter.description,
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Include sensitive document numbers'),
            subtitle: const Text(
              'Also includes owner, chassis, engine and contact details.',
            ),
            value: filter.sensitive,
            onChanged: busy
                ? null
                : (v) => setState(() => filter.sensitive = v),
          ),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: busy ? null : () => export('PDF'),
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text('Export PDF'),
              ),
              FilledButton.tonalIcon(
                onPressed: busy ? null : () => export('XLSX'),
                icon: const Icon(Icons.table_chart),
                label: const Text('Export Excel'),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => backup(all: true),
                icon: const Icon(Icons.download),
                label: const Text('Export All'),
              ),
            ],
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.all(20),
              child: LinearProgressIndicator(),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: SelectableText(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (generated.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Generated files',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (final file in generated.take(3))
              Card(
                child: ListTile(
                  title: Text(p.basename(file.path)),
                  subtitle: const Text('File generated successfully'),
                  trailing: PopupMenuButton<String>(
                    onSelected: (a) => run(() async {
                      if (a == 'open') await openFile(context, file);
                      if (a == 'save') await saveFile(file);
                      if (a == 'share') await shareFile(file);
                    }),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'open',
                        child: Text('Open / preview'),
                      ),
                      const PopupMenuItem(
                        value: 'save',
                        child: Text('Save file'),
                      ),
                      const PopupMenuItem(
                        value: 'share',
                        child: Text('Share file'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          const SizedBox(height: 28),
          Text(
            'Backup and restore',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          const Text(
            'Backups include records, attachments, reminders and settings. Encrypted backups use a MyGarage password-protected payload inside a ZIP file; restore them here.',
          ),
          if (backups.isNotEmpty)
            Card(
              child: ListTile(
                leading: const Icon(Icons.verified_user_outlined),
                title: Text(
                  'Last backup: ${displayDate(backups.first.date)} ${backups.first.date.length >= 16 ? backups.first.date.substring(11, 16) : ''}',
                ),
                subtitle: Text(
                  '${backups.first.data['vehicles']} vehicles · ${backups.first.data['records']} records · ${backups.first.data['documents']} attachments\n${(backups.first.amount('size') / 1024).toStringAsFixed(1)} KB',
                ),
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: busy ? null : () => backup(),
                icon: const Icon(Icons.backup_outlined),
                label: const Text('Create full backup'),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : restore,
                icon: const Icon(Icons.restore),
                label: const Text('Restore from backup'),
              ),
            ],
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Export and backup history',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Clear history',
                onPressed: busy || histories.isEmpty
                    ? null
                    : () => run(() async {
                        if (!await confirm(
                          context,
                          'Clear export history?',
                          'Generated files will remain on the device. Export completion statuses will be cleared.',
                        )) {
                          return;
                        }
                        for (final e in histories) {
                          await store.delete(e);
                        }
                      }),
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
            ],
          ),
          if (histories.isEmpty)
            const EmptyState(
              'No exports yet',
              'Successful reports and backups will appear here.',
            ),
          for (final history in histories)
            Card(
              child: ListTile(
                title: Text(history.title),
                subtitle: Text(
                  '${history.text('format')} · ${history.text('exportType')} · ${history.text('status')}\n${displayDate(history.date)} ${history.date.length >= 16 ? history.date.substring(11, 16) : ''} · ${(history.amount('size') / 1024).toStringAsFixed(1)} KB\n${history.text('period')} · ${store.vehicleName(history.vehicleId)}',
                ),
                trailing: PopupMenuButton<String>(
                  enabled: !busy,
                  onSelected: (action) => run(() async {
                    final file = File(
                      p.join(store.root.path, 'exports', history.title),
                    );
                    if (action == 'open') {
                      if (!context.mounted) return;
                      await openFile(context, file);
                    }
                    if (action == 'save') await saveFile(file);
                    if (action == 'share') await shareFile(file);
                    if (action == 'regenerate') {
                      if (history.text('format') == 'ZIP') {
                        final password = await backupPassword();
                        if (password != null) {
                          generated.insert(
                            0,
                            await BackupService(store)
                                .create(password: password),
                          );
                        }
                      } else {
                        generated.insert(
                          0,
                          await ReportService(store).generate(
                            history.text('format'),
                            ReportFilter.fromJson(
                              Map<String, dynamic>.from(
                                history.data['filter'] as Map,
                              ),
                            ),
                          ),
                        );
                      }
                    }
                    if (action == 'delete') {
                      if (!context.mounted) return;
                      if (await confirm(
                        context,
                        'Delete history entry?',
                        'The generated file will remain on the device.',
                      )) {
                        await store.delete(history);
                      }
                    }
                  }),
                  itemBuilder: (_) => [
                    for (final a in {
                      'open': 'Open / preview',
                      'save': 'Save file',
                      'share': 'Share file',
                      'regenerate': 'Regenerate',
                      'delete': 'Delete history',
                    }.entries)
                      PopupMenuItem(value: a.key, child: Text(a.value)),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
