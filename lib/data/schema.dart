import 'package:intl/intl.dart';

String newId() => '${DateTime.now().microsecondsSinceEpoch}-${_counter++}';
int _counter = 0;
String today() => DateFormat('yyyy-MM-dd').format(DateTime.now());
String displayDate(Object? value) {
  final d = DateTime.tryParse('$value');
  return d == null ? '—' : DateFormat('dd/MM/yyyy').format(d);
}

String money(num paise) =>
    NumberFormat.currency(locale: 'en_IN', symbol: '₹').format(paise / 100);
int number(Object? value) => int.tryParse('$value') ?? 0;
double decimal(Object? value) {
  final n = double.tryParse('$value');
  return n != null && n.isFinite ? n : 0;
}

int paise(String value) => (decimal(value.replaceAll(',', '')) * 100).round();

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
    kind == 'vehicles'
        ? 'name'
        : kind == 'services'
        ? 'serviceType'
        : kind == 'insurance'
        ? 'provider'
        : kind == 'expenses'
        ? 'category'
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

const categories = [
  'Service',
  'Spare parts',
  'Repairs',
  'Fuel',
  'Insurance',
  'PUC',
  'Accessories',
  'Parking',
  'Toll',
  'Vehicle washing',
  'Road tax',
  'Other',
];
const documentTypes = [
  'RC book',
  'Insurance policy',
  'PUC certificate',
  'Driving licence',
  'Purchase invoice',
  'Service invoice',
  'Spare parts bill',
  'Warranty document',
  'Road tax receipt',
  'Loan document',
  'FASTag document',
  'Other',
];
const bikeParts = [
  'Engine oil',
  'Oil filter',
  'Air filter',
  'Spark plug',
  'Chain and sprocket',
  'Brake pads',
  'Brake fluid',
  'Tyre',
  'Battery',
  'Clutch cable',
  'Drive belt',
  'Coolant',
];
const carParts = [
  'Engine oil',
  'Oil filter',
  'Air filter',
  'Cabin filter',
  'Fuel filter',
  'Spark plug',
  'Brake pads',
  'Brake disc',
  'Brake fluid',
  'Tyre',
  'Battery',
  'Wiper blade',
  'Timing belt',
  'Coolant',
  'Transmission oil',
];
const labels = {
  'vehicles': 'Vehicle',
  'services': 'Service',
  'parts': 'Spare part',
  'insurance': 'Insurance policy',
  'documents': 'Document',
  'expenses': 'Expense',
  'reminders': 'Reminder',
  'centres': 'Service centre',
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
    FieldSpec('registrationDate', 'Registration date', type: 'date'),
    FieldSpec('purchaseDate', 'Purchase date', type: 'date'),
    FieldSpec('purchasePrice', 'Purchase price', type: 'money'),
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
    FieldSpec('engine', 'Engine number'),
    FieldSpec('chassis', 'Chassis number'),
    FieldSpec('owner', 'Owner name'),
    FieldSpec('warrantyExpiry', 'Warranty expiry date', type: 'date'),
    FieldSpec('registrationExpiry', 'Registration validity', type: 'date'),
    FieldSpec('notes', 'Additional notes', type: 'multiline'),
  ],
  'services': [
    FieldSpec('date', 'Service date', type: 'date', required: true),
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
        'Scheduled service',
        'Repair',
        'Inspection',
        'Other',
      ],
    ),
    FieldSpec('problems', 'Problems reported', type: 'multiline'),
    FieldSpec('work', 'Work performed', type: 'multiline'),
    FieldSpec('labour', 'Labour charges', type: 'money'),
    FieldSpec('partsCharge', 'Other spare parts charges', type: 'money'),
    FieldSpec('additional', 'Additional charges', type: 'money'),
    FieldSpec('discount', 'Discount', type: 'money'),
    FieldSpec('tax', 'Tax', type: 'money'),
    FieldSpec('invoice', 'Invoice number'),
    FieldSpec('attachment', 'Invoice attachment', type: 'file'),
    FieldSpec('nextDate', 'Next service date', type: 'date'),
    FieldSpec('nextKm', 'Next service kilometres (reference)', type: 'number'),
    FieldSpec('recommendations', 'Mechanic recommendations', type: 'multiline'),
    FieldSpec('notes', 'Personal notes', type: 'multiline'),
  ],
  'parts': [
    FieldSpec('name', 'Part name', required: true),
    FieldSpec('brand', 'Brand'),
    FieldSpec('partNumber', 'Part number'),
    FieldSpec('date', 'Replacement date', type: 'date', required: true),
    FieldSpec('km', 'Kilometres at replacement', type: 'number'),
    FieldSpec('quantity', 'Quantity', type: 'decimal', required: true),
    FieldSpec('unitPrice', 'Unit price', type: 'money', required: true),
    FieldSpec(
      'origin',
      'Part origin',
      type: 'choice',
      options: ['Original', 'Aftermarket'],
    ),
    FieldSpec('reason', 'Replacement reason', type: 'multiline'),
    FieldSpec('warrantyExpiry', 'Warranty expiry date', type: 'date'),
    FieldSpec('nextDate', 'Next replacement date', type: 'date'),
    FieldSpec(
      'nextKm',
      'Next replacement kilometres (reference)',
      type: 'number',
    ),
    FieldSpec('attachment', 'Bill attachment', type: 'file'),
    FieldSpec('notes', 'Notes', type: 'multiline'),
  ],
  'insurance': [
    FieldSpec('provider', 'Insurance provider', required: true),
    FieldSpec('policyNumber', 'Policy number'),
    FieldSpec(
      'policyType',
      'Policy type',
      type: 'choice',
      options: ['Comprehensive', 'Third-party', 'Own damage', 'Other'],
    ),
    FieldSpec('startDate', 'Policy start date', type: 'date', required: true),
    FieldSpec('expiryDate', 'Policy expiry date', type: 'date', required: true),
    FieldSpec('thirdPartyExpiry', 'Third-party expiry', type: 'date'),
    FieldSpec('ownDamageExpiry', 'Own-damage expiry', type: 'date'),
    FieldSpec('premium', 'Premium amount', type: 'money'),
    FieldSpec('idv', 'IDV value', type: 'money'),
    FieldSpec('ncb', 'No Claim Bonus (%)', type: 'decimal'),
    FieldSpec('agent', 'Agent contact details', type: 'multiline'),
    FieldSpec('attachment', 'Policy document', type: 'file'),
    FieldSpec('claims', 'Claim history', type: 'multiline'),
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
  'expenses': [
    FieldSpec(
      'category',
      'Category',
      type: 'choice',
      required: true,
      options: categories,
    ),
    FieldSpec('date', 'Expense date', type: 'date', required: true),
    FieldSpec('total', 'Amount', type: 'money', required: true),
    FieldSpec('name', 'Description'),
    FieldSpec('attachment', 'Receipt', type: 'file'),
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
        'Engine oil',
        'Spare part',
        'Insurance',
        'PUC',
        'RC',
        'Warranty',
        'Monthly PDF',
        'Monthly Excel',
        'Monthly backup',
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
    FieldSpec('notes', 'Notes', type: 'multiline'),
  ],
};
int serviceTotal(Map<String, dynamic> data) {
  final parts = (data['parts'] as List? ?? []).fold<int>(
    0,
    (sum, p) => sum + partTotal(Map<String, dynamic>.from(p as Map)),
  );
  return number(data['labour']) +
      number(data['partsCharge']) +
      parts +
      number(data['additional']) +
      number(data['tax']) -
      number(data['discount']);
}

int partTotal(Map<String, dynamic> data) =>
    (number(data['unitPrice']) *
            (data['quantity'] == null ? 1 : decimal(data['quantity'])))
        .round();
