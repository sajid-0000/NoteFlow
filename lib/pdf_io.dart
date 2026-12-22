import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfx/pdfx.dart';
import 'package:printing/printing.dart';

import 'models.dart';
import 'page_paint.dart';

Future<T?> _withProgress<T>(
  BuildContext context,
  String title,
  Future<T> Function(ValueNotifier<String> msg) job,
) async {
  final msg = ValueNotifier<String>('');
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(title),
        content: ValueListenableBuilder<String>(
          valueListenable: msg,
          builder: (_, v, __) => Row(children: [
            const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 16),
            Expanded(child: Text(v)),
          ]),
        ),
      ),
    ),
  );
  try {
    return await job(msg);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('ব্যর্থ হয়েছে: $e')));
    }
    return null;
  } finally {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  }
}

/// Opens a PDF and turns it into a notebook: every PDF page becomes a notebook
/// page with the PDF page as background. You can then write and draw on top.
Future<Notebook?> importPdf(BuildContext context) async {
  final res = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['pdf'],
  );
  final path = res?.files.single.path;
  if (path == null || !context.mounted) return null;
  final fileName = res!.files.single.name;

  return _withProgress<Notebook>(context, 'PDF খোলা হচ্ছে', (msg) async {
    final doc = await PdfDocument.openFile(path);
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final pages = <PageData>[];
    var wMm = 210.0, hMm = 297.0;
    try {
      for (var i = 1; i <= doc.pagesCount; i++) {
        msg.value = 'পাতা $i / ${doc.pagesCount}';
        final pg = await doc.getPage(i);
        if (i == 1) {
          wMm = pg.width * 25.4 / 72;
          hMm = pg.height * 25.4 / 72;
        }
        final img = await pg.render(
          width: pg.width * 2,
          height: pg.height * 2,
          format: PdfPageImageFormat.png,
          backgroundColor: '#FFFFFF',
        );
        await pg.close();
        if (img == null) throw 'পাতা $i render হয়নি';
        final name = 'bg_${id}_$i.png';
        await NoteStore.instance.bgFile(name).writeAsBytes(img.bytes);
        pages.add(PageData(bg: name));
      }
    } finally {
      await doc.close();
    }
    final nb = Notebook(
      id: id,
      title: fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''),
      widthMm: wMm,
      heightMm: hMm,
      coverColor: 0xFFFF3B30,
      template: 'blank',
      hasFront: false,
      pages: pages,
    );
    NoteStore.instance.notebooks.add(nb);
    await NoteStore.instance.saveNow();
    NoteStore.instance.changed();
    return nb;
  });
}

Future<Uint8List> _renderPage(Notebook nb, PageData p, int pixelWidth) async {
  final w = pixelWidth.toDouble();
  final h = w * nb.aspect;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec, Rect.fromLTWH(0, 0, w, h));
  c.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white);
  final bg = p.bg == null ? null : await BgCache.get(p.bg!);
  paintPage(c, Size(w, h),
      aspect: nb.aspect,
      template: nb.template,
      strokes: p.strokes,
      bg: bg);
  final img = await rec.endRecording().toImage(w.round(), h.round());
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  return bd!.buffer.asUint8List();
}

/// Exports the notebook (background + your writing) as a PDF and opens the
/// Android share sheet, where you can save it or send it.
Future<void> exportPdf(BuildContext context, Notebook nb) async {
  await NoteStore.instance.saveNow();
  if (!context.mounted) return;
  await _withProgress<void>(context, 'PDF তৈরি হচ্ছে', (msg) async {
    final pdf = pw.Document();
    final fmt = PdfPageFormat(
        nb.widthMm * PdfPageFormat.mm, nb.heightMm * PdfPageFormat.mm);
    for (var i = 0; i < nb.pages.length; i++) {
      msg.value = 'পাতা ${i + 1} / ${nb.pages.length}';
      final png = await _renderPage(nb, nb.pages[i], 1600);
      pdf.addPage(pw.Page(
        pageFormat: fmt,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill),
      ));
    }
    msg.value = 'ফাইল সংরক্ষণ…';
    final bytes = await pdf.save();
    final safe = nb.title.replaceAll(RegExp(r'[^\w\u0980-\u09FF\- ]'), '_');
    await Printing.sharePdf(bytes: bytes, filename: '$safe.pdf');
  });
}
