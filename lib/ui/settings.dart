import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/store.dart';
import '../services/notifications.dart';
import '../services/security.dart';
import 'common.dart';
import 'records.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.store,
    required this.security,
    required this.notifications,
    required this.onLock,
  });
  final GarageStore store;
  final AppSecurity security;
  final GarageNotifications notifications;
  final VoidCallback onLock;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool busy = false;
  Future<void> protect() async {
    try {
      final pin = await askText(
        context,
        'Set app PIN',
        password: true,
        hint: '6–12 digits. Your PIN is not included in backups.',
      );
      if (pin == null || !mounted) return;
      final again = await askText(context, 'Confirm app PIN', password: true);
      if (again == null || !mounted) return;
      if (pin != again) throw const FormatException('PINs do not match.');
      final biometrics = await widget.security.auth.canCheckBiometrics;
      bool enable = false;
      if (biometrics && mounted) {
        enable = await confirm(
          context,
          'Enable biometric unlock?',
          'Use your enrolled fingerprint or face to unlock MyGarage. Your PIN remains available.',
        );
      }
      await widget.security.setPin(pin, enable);
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  Future<void> update(String key, dynamic value) async {
    try {
      await widget.store.updateSettings({key: value});
      await widget.notifications.reschedule();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  Widget choice(
    String key,
    String label,
    Map<String, String> values,
    String fallback,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: DropdownButtonFormField<String>(
      initialValue: '${widget.store.settings[key] ?? fallback}',
      decoration: InputDecoration(labelText: label),
      items: values.entries
          .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
          .toList(),
      onChanged: (v) => update(key, int.tryParse(v!) ?? v),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final config = widget.store.settings;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Settings', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 20),
        choice('theme', 'Appearance', {
          'System': 'Follow system',
          'Light': 'Light',
          'Dark': 'Dark',
        }, 'System'),
        const SizedBox(height: 20),
        Text(
          'Monthly export reminders',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Enable monthly reminder'),
          subtitle: const Text(
            'The reporting period is the previous completed calendar month.',
          ),
          value: config['monthlyEnabled'] != false,
          onChanged: (v) => update('monthlyEnabled', v),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.notifications_outlined),
          title: Text(
            widget.notifications.available
                ? 'Notifications enabled'
                : 'Enable Android notifications',
          ),
          subtitle: const Text('Pending export reminders also appear on Home.'),
          onTap: () async {
            try {
              await widget.notifications.requestPermission();
              if (context.mounted) setState(() {});
            } catch (e) {
              if (context.mounted) message(context, e);
            }
          },
        ),
        if (widget.notifications.error != null)
          Text(widget.notifications.error!),
        choice('monthlyDay', 'Day of month', {
          for (var d = 1; d <= 31; d++)
            '$d': '$d${d > 28 ? ' (last day in shorter months)' : ''}',
        }, '1'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.schedule),
          title: const Text('Notification time'),
          trailing: Text(
            '${config['hour'] ?? 9}:${'${config['minute'] ?? 0}'.padLeft(2, '0')}',
          ),
          onTap: () async {
            final time = await showTimePicker(
              context: context,
              initialTime: TimeOfDay(
                hour: config['hour'] as int? ?? 9,
                minute: config['minute'] as int? ?? 0,
              ),
            );
            if (time != null) {
              await widget.store.updateSettings({
                'hour': time.hour,
                'minute': time.minute,
              });
              await widget.notifications.reschedule();
              if (context.mounted) setState(() {});
            }
          },
        ),
        choice('preferredFormat', 'Preferred export format', {
          'PDF': 'PDF',
          'XLSX': 'Excel',
          'ZIP': 'Full backup',
          'All': 'PDF, Excel and full backup',
        }, 'PDF'),
        choice('frequency', 'Reminder frequency', {
          '1': 'Every month',
          '3': 'Every 3 months',
          '6': 'Every 6 months',
          '12': 'Every year',
        }, '1'),
        choice('snoozeDays', 'Snooze duration', {
          '1': '1 day',
          '3': '3 days',
          '7': '7 days',
        }, '1'),
        const SizedBox(height: 20),
        Text(
          'Privacy & protection',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.lock_outline),
          title: Text(
            widget.security.enabled ? 'Change PIN' : 'Enable PIN lock',
          ),
          subtitle: const Text(
            'Lock after 30 seconds in the background. Keep a recoverable backup.',
          ),
          onTap: protect,
        ),
        if (widget.security.enabled) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lock now'),
            leading: const Icon(Icons.lock),
            onTap: widget.onLock,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Biometric unlock'),
            value: widget.security.biometric,
            onChanged: (value) async {
              try {
                if (value && !await widget.security.auth.canCheckBiometrics) {
                  throw const FormatException(
                    'No enrolled biometrics are available.',
                  );
                }
                await widget.security.storage.write(
                  key: 'biometric',
                  value: '$value',
                );
                widget.security.biometric = value;
                if (context.mounted) setState(() {});
              } catch (e) {
                if (context.mounted) message(context, e);
              }
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.lock_open),
            title: const Text('Disable app lock'),
            onTap: () async {
              final pin = await askText(
                context,
                'Enter current PIN',
                password: true,
              );
              if (pin == null) return;
              try {
                if (!await widget.security.verify(pin)) {
                  throw const FormatException('Incorrect PIN.');
                }
                await widget.security.disable();
                if (context.mounted) setState(() {});
              } catch (e) {
                if (context.mounted) message(context, e);
              }
            },
          ),
        ],
        const SizedBox(height: 20),
        Text('Manage records', style: Theme.of(context).textTheme.titleLarge),
        for (final kind in [
          'services',
          'parts',
          'insurance',
          'documents',
          'expenses',
          'reminders',
          'centres',
        ])
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              {
                'services': 'Service history',
                'parts': 'Spare parts history',
                'insurance': 'Insurance history',
                'documents': 'Document vault',
                'expenses': 'All expenses',
                'reminders': 'All reminders',
                'centres': 'Service centres',
              }[kind]!,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => RecordsScreen(store: widget.store, kind: kind),
              ),
            ),
          ),
        const Divider(),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.privacy_tip_outlined),
          title: Text('MyGarage · Private by design'),
          subtitle: Text(
            'Records stay on this device. Save backups somewhere safe to protect against device loss or app removal. Reports and shared files may contain personal information.',
          ),
        ),
      ],
    );
  }
}

class LockScreen extends StatefulWidget {
  const LockScreen({
    super.key,
    required this.security,
    required this.onUnlocked,
  });
  final AppSecurity security;
  final VoidCallback onUnlocked;
  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final pin = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    pin.dispose();
    super.dispose();
  }

  Future<void> unlock({bool biometric = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final ok = biometric
          ? await widget.security.unlockBiometric()
          : await widget.security.verify(pin.text);
      if (ok) {
        pin.clear();
        widget.onUnlocked();
      } else if (context.mounted) {
        setState(() => error = 'Could not unlock. Try your PIN.');
      }
    } catch (e) {
      if (context.mounted) setState(() => error = '$e');
    }
    if (context.mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.garage_outlined,
                    size: 64,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Unlock MyGarage',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: pin,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 12,
                    decoration: const InputDecoration(labelText: 'PIN'),
                    onSubmitted: (_) => busy ? null : unlock(),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(error!),
                    ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: busy ? null : () => unlock(),
                    child: Text(busy ? 'Unlocking…' : 'Unlock'),
                  ),
                  if (widget.security.biometric)
                    TextButton.icon(
                      onPressed: busy ? null : () => unlock(biometric: true),
                      icon: const Icon(Icons.fingerprint),
                      label: const Text('Use biometrics'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
