import 'dart:async';

import 'package:flutter/material.dart';

import 'data/schema.dart';
import 'data/store.dart';
import 'services/notifications.dart';
import 'services/security.dart';
import 'ui/common.dart';
import 'ui/app_theme.dart';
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
          selected = 2;
          reportsVersion++;
        });
      }
    };
    widget.notifications.openOdometer = (vehicle) {
      final context = nav.currentContext;
      if (context != null) {
        nav.currentState?.push(
          MaterialPageRoute<void>(
            builder: (_) =>
                OdometerUpdateScreen(store: widget.store, vehicleId: vehicle),
          ),
        );
      }
    };
    widget.notifications.openVehicle = (vehicle, plan) {
      final context = nav.currentContext;
      final entry = widget.store.get(vehicle);
      if (context == null || entry == null) return;
      if (plan) {
        editRecord(
          context,
          widget.store,
          'services',
          vehicleId: vehicle,
          initialData: {
            'status': 'Planned',
            'date': today(),
            'serviceType': 'General service',
          },
        );
      } else {
        nav.currentState?.push(
          MaterialPageRoute<void>(
            builder: (_) => VehicleProfile(store: widget.store, vehicle: entry),
          ),
        );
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

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'MyGarage',
    debugShowCheckedModeBanner: false,
    navigatorKey: nav,
    theme: GarageTheme.build(Brightness.light),
    darkTheme: GarageTheme.build(Brightness.dark),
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
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Reminders')),
                    body: RemindersScreen(
                      store: widget.store,
                      openReports: () {
                        nav.currentState?.popUntil((r) => r.isFirst);
                        setState(() => selected = 2);
                      },
                    ),
                  ),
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
          1 => RemindersScreen(
            store: widget.store,
            openReports: () => setState(() {
              selected = 2;
              reportsVersion++;
            }),
          ),
          2 => ReportsScreen(
            key: ValueKey(reportsVersion),
            store: widget.store,
            notifications: widget.notifications,
          ),
          3 => SettingsScreen(
            store: widget.store,
            security: widget.security,
            notifications: widget.notifications,
            onLock: () => setState(() => locked = true),
            onReports: () => setState(() => selected = 2),
          ),
          _ => GarageScreen(store: widget.store),
        },
        bottomNavigationBar: NavigationBar(
          selectedIndex: selected,
          onDestinationSelected: (i) => setState(() => selected = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.garage_outlined),
              selectedIcon: Icon(Icons.garage),
              label: 'My Garage',
            ),
            NavigationDestination(
              icon: Icon(Icons.notifications_outlined),
              selectedIcon: Icon(Icons.notifications),
              label: 'Reminders',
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

class GarageScreen extends StatefulWidget {
  const GarageScreen({super.key, required this.store});
  final GarageStore store;
  @override
  State<GarageScreen> createState() => _GarageScreenState();
}

class _GarageScreenState extends State<GarageScreen> {
  bool archived = false;
  @override
  Widget build(BuildContext context) {
    final vehicles = widget.store
        .list('vehicles')
        .where((v) => (v.data['archived'] == true) == archived)
        .toList();
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                archived ? 'Archived vehicles' : 'My Garage',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            PopupMenuButton<bool>(
              tooltip: 'Active or archived vehicles',
              onSelected: (v) => setState(() => archived = v),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: false,
                  child: Text('Active vehicles'),
                ),
                const PopupMenuItem(
                  value: true,
                  child: Text('Archived vehicles'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text('Choose a vehicle to view its maintenance diary.'),
        const SizedBox(height: 16),
        for (final v in vehicles) vehicleCard(context, widget.store, v),
        if (vehicles.isEmpty)
          EmptyState(
            archived ? 'No archived vehicles' : 'Your garage starts here',
            archived ? 'Archived vehicle history will remain available here.' : 'Add a bike, scooter or car. Your records stay private on this device.',
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => editRecord(context, widget.store, 'vehicles'),
          icon: const Icon(Icons.add),
          label: const Text('Add vehicle'),
        ),
      ],
    );
  }
}

Widget vehicleCard(BuildContext context, GarageStore store, Entry vehicle) {
  final schedule = store.engine.service(vehicle);
  final alerts = store.dueReminders
      .where(
        (r) =>
            r.vehicleId == vehicle.id &&
            r.data['expiry'] == true &&
            r.date.isNotEmpty &&
            DateTime.parse(r.date).difference(dayNow()).inDays <= 30,
      )
      .toList();
  return Card(
    child: InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => VehicleProfile(store: store, vehicle: vehicle),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    vehicle.text('type') == 'Car'
                        ? Icons.directions_car_outlined
                        : Icons.two_wheeler,
                    color: Theme.of(context).colorScheme.primary,
                    size: 32,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        vehicle.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        '${vehicle.text('manufacturer')} ${vehicle.text('model')}',
                      ),
                      Text(vehicle.text('registration')),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
            const Divider(height: 28),
            Text(
              vehicle.data['archived'] == true
                  ? 'Archived · reminders paused'
                  : 'Next service · ${schedule.label}',
              style: TextStyle(
                color: vehicle.data['archived'] == true
                    ? Theme.of(context).colorScheme.onSurfaceVariant
                    : maintenanceColor(context, schedule.status),
                fontWeight: FontWeight.w600,
              ),
            ),
            if (schedule.nextDate != null)
              Text('Scheduled ${displayDate(schedule.nextDate)}'),
            if (schedule.nextKm != null)
              Text('Recommended at ${schedule.nextKm} km'),
            if (alerts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  '${alerts.first.title} · ${displayDate(alerts.first.date)}',
                  style: TextStyle(
                    color: Theme.of(context).extension<GarageStatus>()!.warning,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
