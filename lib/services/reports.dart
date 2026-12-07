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
  'Monthly vehicle report',
  'Yearly vehicle report',
  'Complete service history',
  'Spare parts replacement history',
  'Expense report',
  'Insurance history',
  'Vehicle document summary',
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
    this.type = 'Monthly vehicle report',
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
    type: data['type'] as String? ?? 'Complete vehicle history',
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
  List<Entry> data(String kind, ReportFilter f) =>
      (kind == 'parts'
              ? store.allParts
              : kind == 'expenses'
              ? store.expenses
              : kind == 'reminders'
              ? store.dueReminders
              : store.list(kind))
          .where(
            (e) =>
                kind == 'vehicles' || kind == 'centres' || kind == 'reminders'
                ? f.vehicleId == null ||
                      e.vehicleId == f.vehicleId ||
                      e.id == f.vehicleId
                : f.includes(e),
          )
          .toList();
  List<FieldSpec> fields(String kind, ReportFilter f) => schemas[kind]!
      .where(
        (field) =>
            field.type != 'file' &&
            (f.sensitive || !sensitiveKeys.contains(field.key)),
      )
      .toList();
  String value(Entry e, FieldSpec field) {
    final v = e.data[field.key];
    if (v == null || '$v'.isEmpty) return '—';
    return field.type == 'money'
        ? money(number(v))
        : field.type == 'date'
        ? displayDate(v)
        : '$v';
  }

  Future<File> generate(String format, ReportFilter f) async {
    if (f.period == 'Custom date range' &&
        (f.start == null || f.end == null || f.end!.isBefore(f.start!))) {
      throw const FormatException('Select a valid custom date range.');
    }
    final bytes = format == 'PDF' ? await _pdf(f) : _excel(f);
    final vehicle = f.vehicleId == null
        ? 'All_Vehicles'
        : store.get(f.vehicleId!)?.title ?? 'Vehicle';
    final safe = vehicle.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final (a, _) = f.range;
    final periodName = a == null
        ? 'All_Time'
        : DateFormat('MMMM_yyyy').format(a);
    final name =
        'MyGarage_${safe}_${f.type.replaceAll(' ', '_')}_${periodName}_${DateTime.now().millisecondsSinceEpoch}.${format.toLowerCase()}';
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
    'Complete service history' => ['services', 'parts'],
    'Spare parts replacement history' => ['parts'],
    'Expense report' => ['expenses'],
    'Insurance history' => ['insurance'],
    'Vehicle document summary' => ['documents'],
    _ => [
      'services',
      'parts',
      'expenses',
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
    final expenses = data('expenses', f);
    final total = expenses.fold<int>(0, (v, e) => v + e.amount('total'));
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
        f.type,
        style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
      ),
      pw.Text(
        'Generated ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}',
      ),
      pw.Text('Reporting period: ${f.description}'),
      pw.SizedBox(height: 16),
      pw.Text(
        'Overall expenditure: ${money(total)}',
        style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
      ),
      pw.Text(
        'Service expenses: ${money(expenses.where((e) => e.text('source') == 'services').fold<int>(0, (s, e) => s + e.amount('total')))}',
      ),
      pw.Text(
        'Part histories show item prices; service-linked parts are already included in service totals.',
      ),
      pw.SizedBox(height: 12),
    ];
    for (final v in data('vehicles', f)) {
      content.add(
        pw.Text(
          '${v.title} · ${v.text('registration')}',
          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
        ),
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
      content.add(pw.SizedBox(height: 10));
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
              '${e.title} · ${store.vehicleName(e.vehicleId)}',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
            ),
          ),
        );
        final cells = fields(kind, f)
            .where((field) => e.text(field.key).isNotEmpty)
            .expand((field) {
              final text = value(e, field);
              return [
                for (var offset = 0; offset < text.length; offset += 350)
                  [
                    offset == 0 ? field.label : '${field.label} (continued)',
                    text.substring(
                      offset,
                      (offset + 350).clamp(0, text.length),
                    ),
                  ],
              ];
            })
            .toList();
        if (kind == 'services' || kind == 'parts') {
          cells.add(['Total', money(e.amount('total'))]);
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
        if (e.data['serviceId'] != null) {
          content.add(
            pw.Text(
              'Included in service invoice',
              style: const pw.TextStyle(fontSize: 8),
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
            'MyGarage • ${c.pageNumber} / ${c.pagesCount}',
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
    workbook.rename('Sheet1', 'Summary');
    final summary = workbook['Summary'];
    void row(x.Sheet sheet, List<String> cells) => sheet.appendRow(
      cells.map<x.CellValue>((c) => x.TextCellValue(c)).toList(),
    );
    row(summary, ['MyGarage', f.type]);
    row(summary, ['Reporting period', f.description]);
    row(summary, [
      'Generated',
      DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now()),
    ]);
    row(summary, [
      'Vehicle',
      f.vehicleId == null ? 'All vehicles' : store.vehicleName(f.vehicleId!),
    ]);
    final expenses = data('expenses', f);
    summary.appendRow([
      x.TextCellValue('Overall expenditure'),
      x.DoubleCellValue(
        expenses.fold<int>(0, (s, e) => s + e.amount('total')) / 100,
      ),
    ]);
    summary.cell(x.CellIndex.indexByString('B5')).cellStyle = x.CellStyle(
      numberFormat: x.NumFormat.custom(formatCode: '"₹" #,##0.00'),
    );
    row(summary, [
      'Accounting',
      'Service-linked parts are included only in service expenses.',
    ]);
    const names = {
      'vehicles': 'Vehicle Details',
      'services': 'Service History',
      'parts': 'Spare Parts History',
      'expenses': 'Expenses',
      'insurance': 'Insurance History',
      'documents': 'Document Details',
      'reminders': 'Maintenance Reminders',
      'centres': 'Service Centre Details',
    };
    for (final section in names.entries) {
      final sheet = workbook[section.value];
      final specs = fields(section.key, f);
      final hasTotal = ['services', 'parts'].contains(section.key);
      row(sheet, [
        'Vehicle name',
        'Registration number',
        ...specs.map((s) => s.label),
        if (hasTotal) 'Total (₹)',
        if (section.key == 'parts') 'Accounting source',
      ]);
      final entries = data(section.key, f);
      for (final e in entries) {
        final v = section.key == 'vehicles' ? e : store.get(e.vehicleId);
        final cells = <x.CellValue?>[
          x.TextCellValue(v?.title ?? ''),
          x.TextCellValue(v?.text('registration') ?? ''),
        ];
        for (final spec in specs) {
          final raw = e.text(spec.key);
          final d = DateTime.tryParse(raw);
          cells.add(
            raw.isEmpty
                ? null
                : spec.type == 'money'
                ? x.DoubleCellValue(e.amount(spec.key) / 100)
                : spec.type == 'date' && d != null
                ? x.DateCellValue(year: d.year, month: d.month, day: d.day)
                : ['number', 'decimal'].contains(spec.type)
                ? x.DoubleCellValue(double.tryParse(raw) ?? 0)
                : x.TextCellValue(raw),
          );
        }
        if (hasTotal) cells.add(x.DoubleCellValue(e.amount('total') / 100));
        if (section.key == 'parts') {
          cells.add(
            x.TextCellValue(
              e.data['serviceId'] == null
                  ? 'Standalone'
                  : 'Included in service',
            ),
          );
        }
        sheet.appendRow(cells);
      }
      for (var col = 0; col < sheet.maxColumns; col++) {
        sheet.setColumnWidth(col, col < 2 ? 24 : 28);
        sheet
            .cell(x.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 0))
            .cellStyle = x.CellStyle(
          bold: true,
          backgroundColorHex: x.ExcelColor.fromHexString('#14243B'),
          fontColorHex: x.ExcelColor.white,
        );
      }
      for (var i = 0; i < specs.length + (hasTotal ? 1 : 0); i++) {
        final type = i < specs.length ? specs[i].type : 'money';
        if (!['money', 'date'].contains(type)) continue;
        for (var r = 1; r <= entries.length; r++) {
          sheet
              .cell(
                x.CellIndex.indexByColumnRow(columnIndex: i + 2, rowIndex: r),
              )
              .cellStyle = x.CellStyle(
            numberFormat: x.NumFormat.custom(
              formatCode: type == 'money' ? '"₹" #,##0.00' : 'dd/mm/yyyy',
            ),
          );
        }
        if (type == 'money' && entries.isNotEmpty) {
          final column = x.CellIndex.indexByColumnRow(
            columnIndex: i + 2,
            rowIndex: 0,
          ).cellId.replaceAll('1', '');
          sheet.cell(
              x.CellIndex.indexByColumnRow(
                columnIndex: i + 2,
                rowIndex: entries.length + 1,
              ),
            )
            ..value = x.FormulaCellValue(
              'SUM(${column}2:$column${entries.length + 1})',
            )
            ..cellStyle = x.CellStyle(
              bold: true,
              numberFormat: x.NumFormat.custom(formatCode: '"₹" #,##0.00'),
            );
        }
      }
    }
    summary.setColumnWidth(0, 28);
    summary.setColumnWidth(1, 65);
    for (var col = 0; col < 2; col++) {
      summary
          .cell(x.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 0))
          .cellStyle = x.CellStyle(
        bold: true,
        backgroundColorHex: x.ExcelColor.fromHexString('#14243B'),
        fontColorHex: x.ExcelColor.white,
      );
    }
    final expenseAmountColumn = x.CellIndex.indexByColumnRow(
      columnIndex:
          fields('expenses', f).indexWhere((s) => s.key == 'total') + 2,
      rowIndex: 0,
    ).cellId.replaceAll('1', '');
    if (expenses.isNotEmpty) {
      summary.cell(x.CellIndex.indexByString('B5')).value = x.FormulaCellValue(
        "SUM('Expenses'!$expenseAmountColumn"
        "2:$expenseAmountColumn${expenses.length + 1})",
      );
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
