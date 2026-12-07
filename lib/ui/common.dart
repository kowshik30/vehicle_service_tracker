import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

void message(BuildContext context, Object text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$text')));
}

Future<bool> confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;
Future<String?> askText(
  BuildContext context,
  String title, {
  bool password = false,
  String initial = '',
  String? hint,
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        obscureText: password,
        decoration: InputDecoration(helperText: hint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, controller.text),
          child: const Text('Continue'),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

Future<void> shareFile(File file) async {
  await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
}

Future<void> saveFile(File file) async {
  final path = await FilePicker.saveFile(
    dialogTitle: 'Save ${p.basename(file.path)}',
    fileName: p.basename(file.path),
    bytes: await file.readAsBytes(),
  );
  if (path == null) return;
}

Future<void> openFile(BuildContext context, File file) async {
  if (!await file.exists()) {
    throw const FileSystemException(
      'File is missing. Regenerate the export or restore the attachment.',
    );
  }
  if (!context.mounted) return;
  final ext = p.extension(file.path).toLowerCase();
  if (ext == '.pdf') {
    final bytes = await file.readAsBytes();
    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(p.basename(file.path))),
          body: PdfPreview(
            build: (_) async => Uint8List.fromList(bytes),
            canChangeOrientation: false,
            canChangePageFormat: false,
            allowSharing: true,
            allowPrinting: true,
          ),
        ),
      ),
    );
  } else if (['.png', '.jpg', '.jpeg', '.webp'].contains(ext)) {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: const Text('Document preview'),
            actions: [
              IconButton(
                onPressed: () => shareFile(file),
                icon: const Icon(Icons.share),
              ),
              IconButton(
                onPressed: () => saveFile(file),
                icon: const Icon(Icons.download),
              ),
            ],
          ),
          body: Center(child: InteractiveViewer(child: Image.file(file))),
        ),
      ),
    );
  } else {
    final result = await OpenFilex.open(file.path);
    if (result.type != ResultType.done) {
      throw FileSystemException(result.message);
    }
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.title, this.subtitle, {super.key, this.action});
  final String title, subtitle;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.garage_outlined,
          size: 54,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 16),
        Text(
          title,
          style: Theme.of(context).textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(subtitle, textAlign: TextAlign.center),
        if (action != null)
          Padding(padding: const EdgeInsets.only(top: 16), child: action),
      ],
    ),
  );
}
