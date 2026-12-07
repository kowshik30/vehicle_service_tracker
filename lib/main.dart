import 'dart:async';

import 'package:flutter/material.dart';

import 'data/schema.dart';
import 'data/store.dart';
import 'services/notifications.dart';
import 'services/security.dart';
import 'ui/common.dart';
import 'ui/records.dart';
import 'ui/reports_screen.dart';
import 'ui/settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = GarageStore();
  final security = AppSecurity();
  try {
    await store.initialize();
    await security.initialize();
    final notifications = GarageNotifications(store);
    await notifications.initialize();
    runApp(
      MyGarage(store: store, security: security, notifications: notifications),
    );
  } catch (e) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: SelectableText(
                'MyGarage could not open your local data. Existing files have not been removed.\n\n$e',
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MyGarage extends StatefulWidget {
  const MyGarage({
    super.key,
    required this.store,
    required this.security,
    required this.notifications,
  });
  final GarageStore store;
  final AppSecurity security;
  final GarageNotifications notifications;
  @override
  State<MyGarage> createState() => _MyGarageState();
}

class _MyGarageState extends State<MyGarage> with WidgetsBindingObserver {
  final nav = GlobalKey<NavigatorState>();
  int selected = 0;
  int reportsVersion = 0;
  bool locked = false;
  DateTime? hiddenAt;
  Timer? scheduleDebounce;
  @override
  void initState() {
    super.initState();
    locked = widget.security.enabled;
    WidgetsBinding.instance.addObserver(this);
    widget.store.addListener(changed);
    widget.notifications.openMonthly = () {
      if (mounted) {
        nav.currentState?.popUntil((r) => r.isFirst);
        setState(() {
          selected = 3;
          reportsVersion++;
        });
      }
    };
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await widget.notifications.reschedule();
      final response = widget.notifications.initial;
      widget.notifications.initial = null;
      if (response != null) await widget.notifications.handle(response);
      if (mounted) setState(() {});
    });
  }

  void changed() {
    if (mounted) setState(() {});
    scheduleDebounce?.cancel();
    scheduleDebounce = Timer(
      const Duration(milliseconds: 700),
      () => widget.notifications.reschedule(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      hiddenAt = DateTime.now();
    }
    if (state == AppLifecycleState.resumed) {
      if (widget.security.enabled &&
          hiddenAt != null &&
          DateTime.now().difference(hiddenAt!).inSeconds >= 30) {
        setState(() => locked = true);
      }
      hiddenAt = null;
      widget.notifications.reschedule();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.store.removeListener(changed);
    scheduleDebounce?.cancel();
    super.dispose();
  }

  ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final colors = ColorScheme.fromSeed(
      seedColor: const Color(0xff087eff),
      brightness: brightness,
      primary: dark ? const Color(0xff73acff) : const Color(0xff0765df),
      surface: dark ? const Color(0xff111b2a) : const Color(0xfff5f7fb),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: colors.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surface,
        foregroundColor: dark ? Colors.white : const Color(0xff10213b),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: dark ? const Color(0xff1b293c) : Colors.white,
        margin: const EdgeInsets.symmetric(vertical: 6),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0xff1b293c) : Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'MyGarage',
    debugShowCheckedModeBanner: false,
    navigatorKey: nav,
    theme: theme(Brightness.light),
    darkTheme: theme(Brightness.dark),
    themeMode: widget.store.settings['theme'] == 'Light'
        ? ThemeMode.light
        : widget.store.settings['theme'] == 'Dark'
        ? ThemeMode.dark
        : ThemeMode.system,
    builder: (context, child) => Stack(
      children: [
        child!,
        if (locked)
          Positioned.fill(
            child: Material(
              child: LockScreen(
                security: widget.security,
                onUnlocked: () => setState(() => locked = false),
              ),
            ),
          ),
      ],
    ),
    home: Builder(
      builder: (context) => Scaffold(
        appBar: AppBar(
          title: const Row(
            children: [
              Icon(Icons.garage_outlined),
              SizedBox(width: 10),
              Text('MyGarage', style: TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Reminders',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) =>
                      RecordsScreen(store: widget.store, kind: 'reminders'),
                ),
              ),
              icon: Badge(
                isLabelVisible: widget.store.dueReminders.any(
                  (r) => r.date.compareTo(today()) <= 0,
                ),
                child: const Icon(Icons.notifications_outlined),
              ),
            ),
          ],
        ),
        body: switch (selected) {
          1 => GarageScreen(store: widget.store),
          3 => ReportsScreen(
            key: ValueKey(reportsVersion),
            store: widget.store,
            notifications: widget.notifications,
          ),
          4 => SettingsScreen(
            store: widget.store,
            security: widget.security,
            notifications: widget.notifications,
            onLock: () => setState(() => locked = true),
          ),
          _ => Dashboard(
            store: widget.store,
            notifications: widget.notifications,
            reports: () => setState(() => selected = 3),
          ),
        },
        bottomNavigationBar: NavigationBar(
          selectedIndex: selected,
          onDestinationSelected: (i) {
            if (i == 2) {
              showAdd(context, widget.store);
            } else {
              setState(() => selected = i);
            }
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.garage_outlined),
              selectedIcon: Icon(Icons.garage),
              label: 'My Garage',
            ),
            NavigationDestination(
              icon: Icon(Icons.add_circle_outline),
              label: 'Add',
            ),
            NavigationDestination(
              icon: Icon(Icons.assessment_outlined),
              selectedIcon: Icon(Icons.assessment),
              label: 'Reports',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Settings',
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> showAdd(BuildContext context, GarageStore store) async {
  final kind = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final kind in schemas.keys)
              ListTile(
                leading: Icon(
                  kind == 'vehicles'
                      ? Icons.directions_car
                      : kind == 'documents'
                      ? Icons.description_outlined
                      : Icons.add_circle_outline,
                ),
                title: Text('Add ${labels[kind]}'),
                onTap: () => Navigator.pop(c, kind),
              ),
          ],
        ),
      ),
    ),
  );
  if (kind != null && context.mounted) await editRecord(context, store, kind);
}

class GarageScreen extends StatelessWidget {
  const GarageScreen({super.key, required this.store});
  final GarageStore store;
  @override
  Widget build(BuildContext context) {
    final vehicles = store.list('vehicles');
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'My Garage',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            IconButton(
              onPressed: () => editRecord(context, store, 'vehicles'),
              icon: const Icon(Icons.add_circle_outline),
            ),
          ],
        ),
        if (vehicles.isEmpty)
          EmptyState(
            'Your garage starts here',
            'Add a bike, scooter or car to begin your private service diary.',
            action: FilledButton(
              onPressed: () => editRecord(context, store, 'vehicles'),
              child: const Text('Add vehicle'),
            ),
          ),
        for (final v in vehicles) vehicleCard(context, store, v),
      ],
    );
  }
}

Widget vehicleCard(BuildContext context, GarageStore store, Entry v) {
  final services = store.list('services', v.id);
  final last = services.isEmpty ? null : services.first;
  return Card(
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => VehicleProfile(store: store, vehicle: v),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  v.text('type') == 'Car'
                      ? Icons.directions_car
                      : Icons.two_wheeler,
                  size: 36,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        v.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text('${v.text('manufacturer')} ${v.text('model')}'),
                      Text(
                        v.text('registration'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
            const Divider(height: 28),
            Text(
              'Last service: ${displayDate(last?.date)}${last == null || last.text('km').isEmpty ? '' : ' · ${last.text('km')} km'}',
            ),
            const SizedBox(height: 6),
            Text(
              'Next service: ${displayDate(last?.text('nextDate'))}${last == null || last.text('nextKm').isEmpty ? '' : ' · ${last.text('nextKm')} km (recommended)'}',
            ),
          ],
        ),
      ),
    ),
  );
}

class Dashboard extends StatelessWidget {
  const Dashboard({
    super.key,
    required this.store,
    required this.notifications,
    required this.reports,
  });
  final GarageStore store;
  final GarageNotifications notifications;
  final VoidCallback reports;
  @override
  Widget build(BuildContext context) {
    final vehicles = store.list('vehicles');
    final now = DateTime.now();
    final month = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final expenses = store.expenses;
    int sum(Iterable<Entry> rows) =>
        rows.fold<int>(0, (s, e) => s + e.amount('total'));
    final backups = store
        .list('history')
        .where((e) => e.text('format') == 'ZIP')
        .toList();
    final pdfs = store
        .list('history')
        .where((e) => e.text('format') == 'PDF')
        .toList();
    final due = store.dueReminders
        .where(
          (e) =>
              e.date.compareTo(
                now.add(const Duration(days: 60)).toIso8601String(),
              ) <=
              0,
        )
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
      children: [
        Text(
          'Your vehicles,\nwell looked after.',
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        const Text('A private diary for every service and every journey.'),
        const SizedBox(height: 20),
        if (notifications.monthlyPending)
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your monthly report is ready to export',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Export the previous month as PDF or Excel, and keep a full backup.',
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: reports,
                        child: const Text('Export now'),
                      ),
                      TextButton(
                        onPressed: () => notifications.snoozeMonthly(),
                        child: const Text('Snooze'),
                      ),
                      TextButton(
                        onPressed: () => notifications.skipMonth(),
                        child: const Text('Skip month'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        LayoutBuilder(
          builder: (c, constraints) => Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final stat in [
                ('Vehicles', '${vehicles.length}', Icons.garage_outlined),
                (
                  'This month',
                  money(sum(expenses.where((e) => e.date.startsWith(month)))),
                  Icons.calendar_month,
                ),
                (
                  'Service expenses',
                  money(
                    sum(expenses.where((e) => e.text('source') == 'services')),
                  ),
                  Icons.build_outlined,
                ),
                (
                  'Lifetime expenses',
                  money(sum(expenses)),
                  Icons.account_balance_wallet_outlined,
                ),
              ])
                SizedBox(
                  width: (constraints.maxWidth - 12) / 2,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            stat.$3,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            stat.$2,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(stat.$1),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final kind in [
              'vehicles',
              'services',
              'parts',
              'documents',
              'expenses',
            ])
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text('Add ${labels[kind]}'),
                onPressed: () => editRecord(context, store, kind),
              ),
            ActionChip(
              avatar: const Icon(Icons.assessment, size: 18),
              label: const Text('Export report'),
              onPressed: reports,
            ),
            ActionChip(
              avatar: const Icon(Icons.backup_outlined, size: 18),
              label: const Text('Backup data'),
              onPressed: reports,
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text('My vehicles', style: Theme.of(context).textTheme.titleLarge),
        if (vehicles.isEmpty)
          EmptyState(
            'No vehicles yet',
            'Add your first vehicle to get started.',
            action: FilledButton(
              onPressed: () => editRecord(context, store, 'vehicles'),
              child: const Text('Add vehicle'),
            ),
          ),
        for (final v in vehicles) vehicleCard(context, store, v),
        const SizedBox(height: 20),
        Text(
          'Upcoming & overdue',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (due.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('No renewals or maintenance due in the next 60 days.'),
          ),
        for (final e in due.take(8)) Card(child: recordTile(context, store, e)),
        TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => RecordsScreen(store: store, kind: 'reminders'),
            ),
          ),
          child: const Text('View all reminders'),
        ),
        const SizedBox(height: 20),
        Text(
          'Recent service activities',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (store.list('services').isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('Your service timeline will appear here.'),
          ),
        for (final e in store.list('services').take(5))
          Card(child: recordTile(context, store, e)),
        const SizedBox(height: 20),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.backup_outlined),
                title: const Text('Last successful backup'),
                subtitle: Text(
                  backups.isEmpty
                      ? 'No backup yet'
                      : '${displayDate(backups.first.date)} ${backups.first.date.substring(11, 16)}',
                ),
                onTap: reports,
              ),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf_outlined),
                title: const Text('Last PDF export'),
                subtitle: Text(
                  pdfs.isEmpty
                      ? 'No PDF exported yet'
                      : '${displayDate(pdfs.first.date)} ${pdfs.first.date.substring(11, 16)}',
                ),
                onTap: reports,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
