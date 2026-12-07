import 'package:intl/intl.dart';

String newId() => '${DateTime.now().microsecondsSinceEpoch}-${_counter++}';
int _counter = 0;
String today() => dateOnly(DateTime.now());
String dateOnly(DateTime date) => DateFormat('yyyy-MM-dd').format(date);
DateTime dayNow() => DateTime.parse(today());
String displayDate(Object? value) {
  final d = DateTime.tryParse('$value');
  return d == null ? '—' : DateFormat('dd/MM/yyyy').format(d);
}

int number(Object? value) => int.tryParse('$value') ?? 0;
double decimal(Object? value) {
  final n = double.tryParse('$value');
  return n != null && n.isFinite ? n : 0;
}

DateTime addMonths(DateTime date, int months) {
  final start = DateTime(date.year, date.month + months);
  final last = DateTime(start.year, start.month + 1, 0).day;
  return DateTime(start.year, start.month, date.day > last ? last : date.day);
}

String partKey(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

class Entry {
  Entry(this.kind, this.data);
  final String kind;
  final Map<String, dynamic> data;
  String get id => data['id'] as String;
  String get vehicleId => data['vehicleId'] as String? ?? '';
  String text(String key) => '${data[key] ?? ''}';
  int amount(String key) => number(data[key]);
  String get date => text(
    kind == 'vehicles'
        ? 'purchaseDate'
        : kind == 'insurance'
        ? 'startDate'
        : kind == 'documents'
        ? 'issueDate'
        : 'date',
  );
  String get title => text(
    kind == 'services'
        ? 'serviceType'
        : kind == 'insurance'
        ? 'provider'
        : 'name',
  );
  Map<String, dynamic> toJson() => {'kind': kind, 'data': data};
}

class FieldSpec {
  const FieldSpec(
    this.key,
    this.label, {
    this.type = 'text',
    this.required = false,
    this.options = const [],
  });
  final String key, label, type;
  final bool required;
  final List<String> options;
}

const serviceStatuses = [
  'Planned',
  'Given for service',
  'Collected',
  'Completed',
  'Cancelled',
];
const taskActions = [
  'Replaced',
  'Cleaned',
  'Inspected',
  'Repaired',
  'Adjusted',
  'Lubricated',
  'Not changed',
];
const weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const documentTypes = [
  'RC book',
  'Insurance policy',
  'PUC certificate',
  'Purchase invoice',
  'Service invoice',
  'Spare parts warranty',
  'Vehicle warranty',
  'Road tax document',
  'Driving licence',
  'Other',
];
const bikeParts = [
  'Engine oil',
  'Oil filter',
  'Air filter',
  'Spark plug',
  'Front brake pads',
  'Rear brake pads',
  'Brake shoes',
  'Brake fluid',
  'Clutch cable',
  'Clutch plate',
  'Accelerator cable',
  'Chain and sprocket',
  'Chain lubrication',
  'Front tyre',
  'Rear tyre',
  'Battery',
  'Wheel bearings',
  'Fork oil',
  'Suspension',
  'Coolant',
  'CVT belt',
  'Headlight',
  'Indicators',
];
const carParts = [
  'Engine oil',
  'Oil filter',
  'Air filter',
  'Cabin AC filter',
  'Fuel filter',
  'Brake pads',
  'Brake discs',
  'Brake fluid',
  'Coolant',
  'Spark plugs',
  'Battery',
  'Tyres',
  'Clutch assembly',
  'Transmission oil',
  'Timing belt',
  'Drive belt',
  'Wiper blades',
  'Suspension',
  'Wheel alignment',
  'Wheel balancing',
  'AC service',
];
const labels = {
  'vehicles': 'Vehicle',
  'services': 'Service',
  'parts': 'Part maintenance',
  'schedules': 'Part schedule',
  'fuel': 'Fuel / charging record',
  'odometer': 'Odometer reading',
  'issues': 'Vehicle issue',
  'insurance': 'Insurance policy',
  'documents': 'Document',
  'reminders': 'Reminder',
  'centres': 'Service centre',
  'activity': 'Activity',
  'notificationHistory': 'Notification history',
  'history': 'Export / backup history',
};
const Map<String, List<FieldSpec>> schemas = {
  'vehicles': [
    FieldSpec(
      'type',
      'Vehicle type',
      type: 'choice',
      required: true,
      options: ['Bike / Scooter', 'Car'],
    ),
    FieldSpec('name', 'Vehicle nickname', required: true),
    FieldSpec('registration', 'Registration number', required: true),
    FieldSpec('manufacturer', 'Manufacturer'),
    FieldSpec('model', 'Model'),
    FieldSpec('variant', 'Variant'),
    FieldSpec('year', 'Manufacturing year', type: 'number'),
    FieldSpec('purchaseDate', 'Purchase date', type: 'date'),
    FieldSpec(
      'fuel',
      'Fuel type',
      type: 'choice',
      options: [
        'Petrol',
        'Diesel',
        'Electric',
        'CNG',
        'LPG',
        'Hybrid',
        'Other',
      ],
    ),
    FieldSpec('initialKm', 'Initial odometer reading (km)', type: 'number'),
    FieldSpec('initialDate', 'Initial reading date', type: 'date'),
    FieldSpec(
      'serviceIntervalKm',
      'Regular service interval (km)',
      type: 'number',
    ),
    FieldSpec(
      'serviceIntervalMonths',
      'Regular service interval (months)',
      type: 'number',
    ),
    FieldSpec('weeklyEnabled', 'Weekly odometer reminders', type: 'bool'),
    FieldSpec(
      'weeklyDay',
      'Weekly reminder day',
      type: 'choice',
      options: weekdays,
    ),
    FieldSpec('weeklyTime', 'Weekly reminder time', type: 'time'),
    FieldSpec('engine', 'Engine number'),
    FieldSpec('chassis', 'Chassis number'),
    FieldSpec('warrantyExpiry', 'Warranty expiry', type: 'date'),
    FieldSpec('registrationExpiry', 'RC validity', type: 'date'),
    FieldSpec('notes', 'Notes', type: 'multiline'),
  ],
  'services': [
    FieldSpec('date', 'Service date', type: 'date', required: true),
    FieldSpec(
      'status',
      'Service status',
      type: 'choice',
      required: true,
      options: serviceStatuses,
    ),
    FieldSpec('givenDate', 'Vehicle given date', type: 'date'),
    FieldSpec('collectedDate', 'Vehicle collected date', type: 'date'),
    FieldSpec('km', 'Odometer at service (km)', type: 'number'),
    FieldSpec('centre', 'Service centre name'),
    FieldSpec('contact', 'Mechanic contact number'),
    FieldSpec(
      'serviceType',
      'Service type',
      type: 'choice',
      required: true,
      options: [
        'General service',
        'Periodic service',
        'Free service',
        'Repair',
        'Breakdown',
        'Inspection',
        'Other',
      ],
    ),
    FieldSpec('reason', 'Reason for service', type: 'multiline'),
    FieldSpec('problems', 'Problems reported', type: 'multiline'),
    FieldSpec('work', 'Work performed', type: 'multiline'),
    FieldSpec('inspected', 'Parts inspected', type: 'multiline'),
    FieldSpec('recommendations', 'Mechanic recommendations', type: 'multiline'),
    FieldSpec('nextDate', 'Next recommended service date', type: 'date'),
    FieldSpec('nextKm', 'Next recommended service kilometres', type: 'number'),
    FieldSpec('attachment', 'Service invoice', type: 'file'),
    FieldSpec('notes', 'Additional notes', type: 'multiline'),
  ],
  'parts': [
    FieldSpec('name', 'Part or maintenance task', required: true),
    FieldSpec(
      'action',
      'Action performed',
      type: 'choice',
      required: true,
      options: taskActions,
    ),
    FieldSpec('brand', 'Brand'),
    FieldSpec('partNumber', 'Part number'),
    FieldSpec('date', 'Maintenance date', type: 'date', required: true),
    FieldSpec('km', 'Recorded kilometres', type: 'number'),
    FieldSpec('intervalKm', 'Recommended interval (km)', type: 'number'),
    FieldSpec(
      'intervalMonths',
      'Recommended interval (months)',
      type: 'number',
    ),
    FieldSpec('nextKm', 'Explicit next maintenance kilometres', type: 'number'),
    FieldSpec('nextDate', 'Explicit next maintenance date', type: 'date'),
    FieldSpec('warrantyExpiry', 'Warranty expiry', type: 'date'),
    FieldSpec('attachment', 'Warranty / bill attachment', type: 'file'),
    FieldSpec('notes', 'Notes', type: 'multiline'),
  ],
  'schedules': [
    FieldSpec('name', 'Part or task name', required: true),
    FieldSpec(
      'action',
      'Scheduled action',
      type: 'choice',
      required: true,
      options: [
        'Replaced',
        'Cleaned',
        'Inspected',
        'Repaired',
        'Adjusted',
        'Lubricated',
      ],
    ),
    FieldSpec(
      'date',
      'Baseline maintenance date',
      type: 'date',
      required: true,
    ),
    FieldSpec('km', 'Baseline kilometres', type: 'number'),
    FieldSpec('intervalKm', 'Interval (km)', type: 'number'),
    FieldSpec('intervalMonths', 'Interval (months)', type: 'number'),
    FieldSpec('nextKm', 'Explicit next maintenance kilometres', type: 'number'),
    FieldSpec('nextDate', 'Explicit next maintenance date', type: 'date'),
    FieldSpec('notes', 'Notes', type: 'multiline'),
  ],
  'fuel': [
    FieldSpec('date', 'Refill / charging date', type: 'date', required: true),
    FieldSpec('quantity', 'Fuel quantity (litres)', type: 'decimal'),
    FieldSpec('energy', 'Charging energy (kWh)', type: 'decimal'),
    FieldSpec('km', 'Odometer reading (km)', type: 'number'),
    FieldSpec(
      'tank',
      'Tank / charge level',
      type: 'choice',
      options: ['Full', 'Partial'],
    ),
    FieldSpec('station', 'Station / charging location'),
    FieldSpec('notes', 'Notes', type: 'multiline'),
  ],
  'odometer': [
    FieldSpec('date', 'Reading date', type: 'date', required: true),
    FieldSpec(
      'km',
      'Latest odometer reading (km)',
      type: 'number',
      required: true,
    ),
    FieldSpec('correctionReason', 'Correction reason', type: 'multiline'),
    FieldSpec('notes', 'Notes', type: 'multiline'),
  ],
  'issues': [
    FieldSpec('name', 'Issue title', required: true),
    FieldSpec('date', 'Date noticed', type: 'date', required: true),
    FieldSpec('km', 'Odometer reading (km)', type: 'number'),
    FieldSpec('description', 'Description', type: 'multiline'),
    FieldSpec(
      'status',
      'Status',
      type: 'choice',
      required: true,
      options: ['Open', 'Monitoring', 'Resolved'],
    ),
    FieldSpec('resolution', 'Resolution notes', type: 'multiline'),
  ],
  'insurance': [
    FieldSpec('provider', 'Insurance company', required: true),
    FieldSpec('policyNumber', 'Policy number'),
    FieldSpec(
      'policyType',
      'Policy type',
      type: 'choice',
      options: ['Comprehensive', 'Third-party', 'Own damage', 'Other'],
    ),
    FieldSpec('startDate', 'Policy start date', type: 'date', required: true),
    FieldSpec('expiryDate', 'Policy expiry date', type: 'date', required: true),
    FieldSpec('thirdPartyExpiry', 'Third-party coverage expiry', type: 'date'),
    FieldSpec('ownDamageExpiry', 'Own-damage coverage expiry', type: 'date'),
    FieldSpec('agent', 'Agent contact number'),
    FieldSpec('attachment', 'Policy document', type: 'file'),
    FieldSpec('notes', 'Notes', type: 'multiline'),
  ],
  'documents': [
    FieldSpec('name', 'Document name', required: true),
    FieldSpec(
      'documentType',
      'Document type',
      type: 'choice',
      required: true,
      options: documentTypes,
    ),
    FieldSpec('documentNumber', 'Document number'),
    FieldSpec('issueDate', 'Issue date', type: 'date'),
    FieldSpec('expiryDate', 'Expiry date', type: 'date'),
    FieldSpec(
      'attachment',
      'PDF or image attachment',
      type: 'file',
      required: true,
    ),
    FieldSpec('notes', 'Notes', type: 'multiline'),
  ],
  'reminders': [
    FieldSpec('name', 'Reminder title', required: true),
    FieldSpec(
      'reminderType',
      'Reminder type',
      type: 'choice',
      options: [
        'General service',
        'Part maintenance',
        'Insurance',
        'PUC',
        'RC',
        'Warranty',
        'Monthly PDF',
        'Data backup',
        'Other',
      ],
    ),
    FieldSpec('date', 'Reminder date', type: 'date', required: true),
    FieldSpec('notes', 'Notes', type: 'multiline'),
  ],
  'centres': [
    FieldSpec('name', 'Service centre name', required: true),
    FieldSpec('contact', 'Contact number'),
    FieldSpec('address', 'Address', type: 'multiline'),
    FieldSpec('mechanic', 'Mechanic name'),
    FieldSpec('notes', 'Personal notes', type: 'multiline'),
  ],
  'activity': [
    FieldSpec('name', 'Activity'),
    FieldSpec('date', 'Activity date', type: 'date'),
    FieldSpec('activityType', 'Activity type'),
    FieldSpec('km', 'Recorded kilometres', type: 'number'),
    FieldSpec('notes', 'Details', type: 'multiline'),
  ],
};
const editableKinds = [
  'vehicles',
  'services',
  'parts',
  'fuel',
  'odometer',
  'issues',
  'insurance',
  'documents',
  'schedules',
  'reminders',
  'centres',
];
const legacyKinds = {
  'expenses',
}; // Retained only in local storage and complete backups.
const internalKinds = {'history', 'notificationHistory', 'activity'};

Entry upgradeEntry(Entry entry) {
  final data = Map<String, dynamic>.from(entry.data);
  if (entry.kind == 'services') {
    data['status'] ??= 'Completed';
    if (data['serviceType'] == 'Scheduled service') {
      data['serviceType'] = 'Periodic service';
    }
    data['resetSchedule'] ??= [
      'General service',
      'Periodic service',
      'Free service',
    ].contains(data['serviceType']);
    data['parts'] = [
      for (final raw in data['parts'] as List? ?? [])
        upgradeEntry(Entry('parts', Map<String, dynamic>.from(raw as Map)))
            .data,
    ];
  }
  if (entry.kind == 'parts') data['action'] ??= 'Replaced';
  if (entry.kind == 'vehicles') {
    data['weeklyEnabled'] ??= true;
  }
  if (entry.kind == 'documents' &&
      !documentTypes.contains(data['documentType'])) {
    data['legacyDocumentType'] = data['documentType'];
    data['documentType'] = 'Other';
  }
  if (entry.kind == 'reminders' &&
      !(schemas['reminders']!
              .firstWhere((f) => f.key == 'reminderType')
              .options)
          .contains(data['reminderType'])) {
    data['reminderType'] = 'Other';
  }
  return Entry(entry.kind, data);
}
