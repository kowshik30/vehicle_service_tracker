import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'package:excel/excel.dart' as x;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/schema.dart';
import '../data/store.dart';

const reportTypes = [
  'Monthly maintenance report',
  'Yearly maintenance report',
  'Complete service history',
  'Individual parts history',
  'Fuel refill history',
  'Odometer reading history',
  'Document and insurance summary',
  'Upcoming maintenance schedule',
  'Complete vehicle history',
];
const periods = [
  'Current month',
  'Previous month',
  'Current year',
  'Previous year',
  'Custom date range',
  'All time',
];

class ReportFilter {
  ReportFilter({
    this.vehicleId,
    this.period = 'Previous month',
    this.type = 'Monthly maintenance report',
    this.start,
    this.end,
    this.sensitive = false,
  });
  String? vehicleId;
  String period, type;
  DateTime? start, end;
  bool sensitive;
  (DateTime?, DateTime?) get range {
    final now = DateTime.now();
    return switch (period) {
      'Current month' => (
        DateTime(now.year, now.month),
        DateTime(now.year, now.month + 1),
      ),
      'Previous month' => (
        DateTime(now.year, now.month - 1),
        DateTime(now.year, now.month),
      ),
      'Current year' => (DateTime(now.year), DateTime(now.year + 1)),
      'Previous year' => (DateTime(now.year - 1), DateTime(now.year)),
      'Custom date range' => (start, end?.add(const Duration(days: 1))),
      _ => (null, null),
    };
  }

  String get description {
    final (a, b) = range;
    return a == null
        ? 'All time'
        : '${displayDate(a.toIso8601String())} – ${displayDate(b?.subtract(const Duration(days: 1)).toIso8601String())}';
  }

  bool includes(Entry e) {
    if (vehicleId != null &&
        e.vehicleId != vehicleId &&
        !(e.kind == 'vehicles' && e.id == vehicleId)) {
      return false;
    }
    final (a, b) = range;
    if (a == null && b == null) return true;
    final d = DateTime.tryParse(e.date);
    return d != null &&
        (a == null || !d.isBefore(a)) &&
        (b == null || d.isBefore(b));
  }

  Map<String, dynamic> toJson() => {
    'vehicleId': vehicleId,
    'period': period,
    'type': type,
    'start': start?.toIso8601String(),
    'end': end?.toIso8601String(),
    'sensitive': sensitive,
    'resolvedStart': range.$1?.toIso8601String(),
    'resolvedEnd': range.$2?.toIso8601String(),
  };
  factory ReportFilter.fromJson(Map<String, dynamic> data) => ReportFilter(
    vehicleId: data['vehicleId'] as String?,
    period: data['resolvedStart'] != null
        ? 'Custom date range'
        : data['period'] as String? ?? 'All time',
    type: reportTypes.contains(data['type'])
        ? data['type'] as String
        : 'Complete vehicle history',
    start: DateTime.tryParse('${data['resolvedStart'] ?? data['start']}'),
    end:
        DateTime.tryParse('${data['resolvedEnd']}')
            ?.subtract(const Duration(days: 1)) ??
        DateTime.tryParse('${data['end']}'),
    sensitive: data['sensitive'] == true,
  );
}

class ReportService {
  ReportService(this.store);
  final GarageStore store;
  static const sensitiveKeys = {
    'engine',
    'chassis',
    'owner',
    'policyNumber',
    'documentNumber',
    'invoice',
    'contact',
    'agent',
  };
  List<Entry> data(String kind, ReportFilter f) {
    final rows = kind == 'parts'
        ? store.allParts
        : kind == 'activity'
        ? store.activity()
        : kind == 'reminders'
        ? store.reminders
        : store.list(kind);
    return rows
        .where(
          (e) => ['vehicles', 'reminders'].contains(kind)
              ? f.vehicleId == null ||
                    e.vehicleId == f.vehicleId ||
                    e.id == f.vehicleId
              : f.includes(e),
        )
        .toList();
  }

  List<FieldSpec> fields(String kind, ReportFilter f) => [
    ...schemas[kind]!.where(
      (s) =>
          s.type != 'file' && (f.sensitive || !sensitiveKeys.contains(s.key)),
    ),
    if (kind == 'services')
      const FieldSpec('resetSchedule', 'Resets regular service', type: 'bool'),
    if (kind == 'parts') const FieldSpec('serviceId', 'Associated service ID'),
    if (kind == 'reminders') ...[
      const FieldSpec('nextKm', 'Due kilometres', type: 'number'),
      const FieldSpec('remainingKm', 'Remaining kilometres', type: 'number'),
      const FieldSpec('statusLabel', 'Maintenance status'),
      const FieldSpec('completed', 'Completed', type: 'bool'),
    ],
  ];
  String value(Entry e, FieldSpec f) {
    final v = e.data[f.key];
    if (v == null || '$v'.isEmpty) return '—';
    return f.type == 'date'
        ? displayDate(v)
        : f.type == 'bool'
        ? (v == true ? 'Yes' : 'No')
        : '$v';
  }

  Future<File> generate(String format, ReportFilter f) async {
    if (f.vehicleId != null && store.get(f.vehicleId!) == null) {
      throw const FormatException(
        'The selected vehicle has been deleted. Choose another vehicle.',
      );
    }
    if (f.period == 'Custom date range' &&
        (f.start == null || f.end == null || f.end!.isBefore(f.start!))) {
      throw const FormatException('Select a valid custom date range.');
    }
    final bytes = format == 'PDF' ? await _pdf(f) : _excel(f);
    final vehicle = f.vehicleId == null
        ? 'All_Vehicles'
        : store.get(f.vehicleId!)?.title ?? 'Vehicle';
    final safe = vehicle.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final start = f.range.$1;
    final period = start == null
        ? 'All_Time'
        : DateFormat('MMMM_yyyy').format(start);
    final name =
        'MyGarage_${safe}_${f.type.replaceAll(' ', '_')}_${period}_${DateTime.now().microsecondsSinceEpoch}.${format.toLowerCase()}';
    final file = File(p.join(store.root.path, 'exports', name));
    await file.writeAsBytes(bytes, flush: true);
    await store.save(
      Entry('history', {
        'id': newId(),
        'name': name,
        'format': format,
        'date': DateTime.now().toIso8601String(),
        'period': f.description,
        'vehicleId': f.vehicleId ?? '',
        'size': bytes.length,
        'exportType': f.type,
        'status': 'Success',
        'filter': f.toJson(),
      }),
    );
    return file;
  }

  List<String> pdfKinds(String type) => switch (type) {
    'Complete service history' => ['services', 'parts', 'issues'],
    'Individual parts history' => ['parts'],
    'Fuel refill history' => ['fuel'],
    'Odometer reading history' => ['odometer'],
    'Document and insurance summary' => ['insurance', 'documents'],
    'Upcoming maintenance schedule' => ['reminders'],
    _ => [
      'services',
      'parts',
      'fuel',
      'odometer',
      'issues',
      'insurance',
      'documents',
      'reminders',
    ],
  };
  Future<List<int>> _pdf(ReportFilter f) async {
    final regular = pw.Font.ttf(
      await rootBundle.load('assets/fonts/DejaVuSans.ttf'),
    );
    final bold = pw.Font.ttf(
      await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf'),
    );
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
    );
    final content = <pw.Widget>[
      pw.Text(
        'MyGarage',
        style: pw.TextStyle(
          fontSize: 25,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.blue800,
        ),
      ),
      pw.Text(
        reportTypes.contains(f.type)
            ? f.type
            : 'Complete vehicle maintenance history',
        style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
      ),
      pw.Text(
        'Generated ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}',
      ),
      pw.Text('Reporting period: ${f.description}'),
      pw.SizedBox(height: 14),
      pw.Text(
        'Kilometre estimates use the latest manually recorded reading. Intervals are maintenance recommendations, not a guarantee of mechanical condition or safety.',
        style: const pw.TextStyle(fontSize: 9),
      ),
    ];
    for (final v in data('vehicles', f)) {
      content.add(
        pw.Header(level: 1, text: '${v.title} · ${v.text('registration')}'),
      );
      for (final field in fields('vehicles', f)) {
        if (v.text(field.key).isNotEmpty) {
          content.add(
            pw.Text(
              '${field.label}: ${value(v, field)}',
              style: const pw.TextStyle(fontSize: 9),
            ),
          );
        }
      }
      final service = store.engine.service(v);
      final latest = store.latestReading(v.id);
      content.add(
        pw.Text(
          'Next service: ${displayDate(service.nextDate)} · ${service.nextKm == null ? 'Kilometres not configured' : '${service.nextKm} km'} · ${service.label}',
        ),
      );
      content.add(
        pw.Text(
          'Latest recorded reading: ${latest == null ? 'Not recorded' : '${latest.text('km')} km on ${displayDate(latest.date)}'}',
        ),
      );
    }
    final activity = data('activity', f);
    if (activity.isEmpty) {
      content.add(
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 16),
          child: pw.Text(
            'No maintenance activity recorded in this reporting period.',
          ),
        ),
      );
    }
    for (final kind in pdfKinds(f.type)) {
      final rows = data(kind, f);
      content.add(
        pw.Header(level: 1, text: '${labels[kind]} records (${rows.length})'),
      );
      if (rows.isEmpty) {
        content.add(pw.Text('No records in this reporting period.'));
      }
      for (final e in rows) {
        content.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 10, bottom: 4),
            child: pw.Text(
              '${e.title.isEmpty ? labels[e.kind] : e.title} · ${store.vehicleName(e.vehicleId)}',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
            ),
          ),
        );
        final cells = <List<String>>[];
        void append(String label, String text) {
          if (text.isEmpty) return;
          for (var offset = 0; offset < text.length; offset += 350) {
            cells.add([
              offset == 0 ? label : '$label (continued)',
              text.substring(offset, (offset + 350).clamp(0, text.length)),
            ]);
          }
        }

        for (final field in fields(kind, f)) {
          if (e.text(field.key).isNotEmpty) {
            append(field.label, value(e, field));
          }
        }
        if (kind == 'services') {
          for (final raw in e.data['parts'] as List? ?? []) {
            append(
              'Checklist task',
              '${raw['name']} · ${raw['action'] ?? 'Replaced'}',
            );
          }
          for (final id in e.data['issueIds'] as List? ?? []) {
            final issue = store.get('$id');
            if (issue != null) append('Discussed issue', issue.title);
          }
        }
        if (cells.isNotEmpty) {
          content.add(
            pw.TableHelper.fromTextArray(
              headers: ['Detail', 'Value'],
              data: cells,
              cellStyle: const pw.TextStyle(fontSize: 8),
              headerStyle: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
              ),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.blue50),
              columnWidths: {
                0: const pw.FlexColumnWidth(2),
                1: const pw.FlexColumnWidth(3),
              },
            ),
          );
        }
      }
    }
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        maxPages: 10000,
        footer: (c) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'MyGarage · ${c.pageNumber} / ${c.pagesCount}',
            style: const pw.TextStyle(fontSize: 8),
          ),
        ),
        build: (_) => content,
      ),
    );
    return doc.save();
  }

  List<int> _excel(ReportFilter f) {
    final workbook = x.Excel.createExcel();
    workbook.rename('Sheet1', 'Vehicles');
    const names = {
      'vehicles': 'Vehicles',
      'services': 'Service History',
      'parts': 'Parts Replacement History',
      'fuel': 'Fuel Refill History',
      'odometer': 'Odometer History',
      'insurance': 'Insurance',
      'documents': 'Documents',
      'reminders': 'Maintenance Reminders',
      'issues': 'Vehicle Issues',
      'activity': 'Activity Timeline',
    };
    for (final section in names.entries) {
      final sheet = workbook[section.value];
      final specs = fields(section.key, f);
      sheet.appendRow([
        x.TextCellValue('Vehicle name'),
        x.TextCellValue('Registration number'),
        ...specs.map((s) => x.TextCellValue(s.label)),
      ]);
      final entries = data(section.key, f);
      for (final e in entries) {
        final vehicle = section.key == 'vehicles' ? e : store.get(e.vehicleId);
        final cells = <x.CellValue?>[
          x.TextCellValue(vehicle?.title ?? 'All vehicles'),
          x.TextCellValue(vehicle?.text('registration') ?? ''),
        ];
        for (final spec in specs) {
          final raw = e.text(spec.key);
          final date = DateTime.tryParse(raw);
          cells.add(
            raw.isEmpty
                ? null
                : spec.type == 'date' && date != null
                ? x.DateCellValue(
                    year: date.year,
                    month: date.month,
                    day: date.day,
                  )
                : ['number', 'decimal'].contains(spec.type)
                ? x.DoubleCellValue(decimal(raw))
                : x.TextCellValue(value(e, spec)),
          );
        }
        sheet.appendRow(cells);
      }
      for (var col = 0; col < sheet.maxColumns; col++) {
        sheet.setColumnWidth(col, col < 2 ? 24 : 30);
        sheet
            .cell(x.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 0))
            .cellStyle = x.CellStyle(
          bold: true,
          backgroundColorHex: x.ExcelColor.fromHexString('#14243B'),
          fontColorHex: x.ExcelColor.white,
        );
      }
      for (var i = 0; i < specs.length; i++) {
        if (specs[i].type == 'date') {
          for (var r = 1; r <= entries.length; r++) {
            sheet
                .cell(
                  x.CellIndex.indexByColumnRow(columnIndex: i + 2, rowIndex: r),
                )
                .cellStyle = x.CellStyle(
              numberFormat: x.NumFormat.custom(formatCode: 'dd/mm/yyyy'),
            );
          }
        }
      }
    }
    // Add standard OOXML panes, filters, and recalculation settings.
    final archive = ZipDecoder().decodeBytes(workbook.encode()!);
    String xmlText(String name) =>
        utf8.decode(List<int>.from(archive.findFile(name)!.content as List));
    final book = XmlDocument.parse(xmlText('xl/workbook.xml'));
    final relationships = XmlDocument.parse(
      xmlText('xl/_rels/workbook.xml.rels'),
    );
    final targets = {
      for (final r in relationships.findAllElements('Relationship'))
        r.getAttribute('Id'): r.getAttribute('Target')!,
    };
    final sheetNames = <String, String>{};
    for (final sheet in book.findAllElements('sheet')) {
      final target = targets[sheet.getAttribute('r:id')];
      if (target != null) {
        sheetNames[p.posix.normalize(
          target.startsWith('/')
              ? target.substring(1)
              : p.posix.join('xl', target),
        )] = sheet.getAttribute(
          'name',
        )!;
      }
    }
    book.rootElement
        .findElements('calcPr')
        .toList()
        .forEach((e) => e.parent!.children.remove(e));
    book.rootElement.children.add(
      XmlElement(XmlName('calcPr'), [
        XmlAttribute(XmlName('fullCalcOnLoad'), '1'),
        XmlAttribute(XmlName('forceFullCalc'), '1'),
      ]),
    );
    final patched = Archive();
    for (final file in archive.files) {
      var bytes = List<int>.from(file.content as List);
      final name = sheetNames[file.name];
      if (name != null) {
        final xml = XmlDocument.parse(utf8.decode(bytes));
        final root = xml.rootElement;
        final sheet = workbook[name];
        final last = x.CellIndex.indexByColumnRow(
          columnIndex: sheet.maxColumns - 1,
          rowIndex: sheet.maxRows - 1,
        ).cellId;
        root
            .findElements('dimension')
            .toList()
            .forEach((e) => root.children.remove(e));
        root.children.insert(
          0,
          XmlElement(XmlName('dimension'), [
            XmlAttribute(XmlName('ref'), 'A1:$last'),
          ]),
        );
        root
            .findElements('sheetViews')
            .toList()
            .forEach((e) => root.children.remove(e));
        root.children.insert(
          1,
          XmlDocument.parse(
            '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>',
          ).rootElement.copy(),
        );
        if (name != 'Summary') {
          final kind = names.entries.firstWhere((e) => e.value == name).key;
          final lastData = x.CellIndex.indexByColumnRow(
            columnIndex: sheet.maxColumns - 1,
            rowIndex: data(kind, f).length,
          ).cellId;
          final position = root.children.indexOf(
            root.findElements('sheetData').first,
          );
          root.children.insert(
            position + 1,
            XmlElement(XmlName('autoFilter'), [
              XmlAttribute(XmlName('ref'), 'A1:$lastData'),
            ]),
          );
        }
        bytes = utf8.encode(xml.toXmlString());
      } else if (file.name == 'xl/workbook.xml') {
        bytes = utf8.encode(book.toXmlString());
      }
      patched.addFile(ArchiveFile(file.name, bytes.length, bytes));
    }
    return ZipEncoder().encode(patched)!;
  }
}
