import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Every page is stored in a fixed coordinate space that is [kBase] units wide.
/// Height = kBase * (heightMm / widthMm). Strokes therefore look the same on a
/// phone and on a 13-inch tablet, which is what makes Drive sync work.
const double kBase = 1000;

/// A pen stroke, a highlighter stroke, or (when [text] is set) a typed text note.
class Stroke {
  Stroke({
    required this.color,
    required this.width,
    required this.points,
    required this.pressures,
    this.highlighter = false,
    this.text,
    this.fontSize = 0,
  });

  final int color; // ARGB
  final double width; // in page units
  final bool highlighter;
  final List<Offset> points;
  final List<double> pressures; // 0..1, same length as points
  final String? text; // typed text note, anchored at points.first
  final double fontSize; // page units

  bool hits(Offset p, double radius) {
    if (text != null) {
      final a = points.first;
      final lines = '\n'.allMatches(text!).length + 1;
      final longest = text!.split('\n').fold<int>(0, (m, l) => l.length > m ? l.length : m);
      return p.dx >= a.dx - radius &&
          p.dx <= a.dx + longest * fontSize * 0.6 + radius &&
          p.dy >= a.dy - radius &&
          p.dy <= a.dy + lines * fontSize * 1.3 + radius;
    }
    final r = radius + width / 2;
    for (final q in points) {
      if ((q - p).distance <= r) return true;
    }
    return false;
  }

  static double _r(double v) => double.parse(v.toStringAsFixed(1));

  Map<String, dynamic> toJson() => {
        'c': color,
        'w': width,
        'h': highlighter,
        if (text != null) 't': text,
        if (text != null) 'fs': fontSize,
        'd': [
          for (var i = 0; i < points.length; i++) ...[
            _r(points[i].dx),
            _r(points[i].dy),
            _r(pressures[i]),
          ]
        ],
      };

  factory Stroke.fromJson(Map<String, dynamic> j) {
    final d = (j['d'] as List).cast<num>();
    final pts = <Offset>[];
    final prs = <double>[];
    for (var i = 0; i + 2 < d.length; i += 3) {
      pts.add(Offset(d[i].toDouble(), d[i + 1].toDouble()));
      prs.add(d[i + 2].toDouble());
    }
    return Stroke(
      color: j['c'] as int,
      width: (j['w'] as num).toDouble(),
      highlighter: j['h'] as bool? ?? false,
      text: j['t'] as String?,
      fontSize: (j['fs'] as num?)?.toDouble() ?? 0,
      points: pts,
      pressures: prs,
    );
  }
}

class PageData {
  PageData({List<Stroke>? strokes, this.bg}) : strokes = strokes ?? [];
  List<Stroke> strokes;

  /// File name of a background image (a rendered PDF page), or null.
  String? bg;

  Map<String, dynamic> toJson() => {
        's': strokes.map((e) => e.toJson()).toList(),
        if (bg != null) 'bg': bg,
      };

  factory PageData.fromJson(Map<String, dynamic> j) => PageData(
        strokes: (j['s'] as List)
            .map((e) => Stroke.fromJson(e as Map<String, dynamic>))
            .toList(),
        bg: j['bg'] as String?,
      );
}

class Notebook {
  Notebook({
    required this.id,
    required this.title,
    this.subject = '',
    this.className = '',
    this.year = '',
    required this.widthMm,
    required this.heightMm,
    required this.coverColor,
    this.template = 'lines',
    this.hasFront = true,
    this.deleted = false,
    List<PageData>? pages,
    DateTime? updatedAt,
  })  : pages = pages ?? [PageData()],
        updatedAt = updatedAt ?? DateTime.now();

  final String id;
  String title;
  String subject;
  String className; // শ্রেণি
  String year;
  final double widthMm;
  final double heightMm;
  int coverColor;
  String template; // blank | lines | grid | dots
  bool hasFront; // false for imported PDFs
  bool deleted; // soft delete, synced so other devices hide it too
  List<PageData> pages;
  DateTime updatedAt;

  double get aspect => heightMm / widthMm;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subject': subject,
        'class': className,
        'year': year,
        'w': widthMm,
        'h': heightMm,
        'cover': coverColor,
        'tpl': template,
        'front': hasFront,
        'deleted': deleted,
        'updated': updatedAt.toIso8601String(),
        'pages': pages.map((e) => e.toJson()).toList(),
      };

  factory Notebook.fromJson(Map<String, dynamic> j) => Notebook(
        id: j['id'] as String,
        title: j['title'] as String,
        subject: j['subject'] as String? ?? '',
        className: j['class'] as String? ?? '',
        year: j['year'] as String? ?? '',
        widthMm: (j['w'] as num).toDouble(),
        heightMm: (j['h'] as num).toDouble(),
        coverColor: j['cover'] as int,
        template: j['tpl'] as String? ?? 'lines',
        hasFront: j['front'] as bool? ?? true,
        deleted: j['deleted'] as bool? ?? false,
        updatedAt: DateTime.tryParse(j['updated'] as String? ?? ''),
        pages: (j['pages'] as List)
            .map((e) => PageData.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Local storage (works offline). One JSON file plus a folder of page images.
class NoteStore extends ChangeNotifier {
  NoteStore._();
  static final NoteStore instance = NoteStore._();

  final List<Notebook> notebooks = [];
  late Directory _docs;
  Timer? _timer;

  List<Notebook> get visible => notebooks.where((n) => !n.deleted).toList()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  File bgFile(String name) => File('${_docs.path}/bg/$name');

  Future<File> _file() async => File('${_docs.path}/noteflow.json');

  Future<void> load() async {
    _docs = await getApplicationDocumentsDirectory();
    await Directory('${_docs.path}/bg').create(recursive: true);
    final f = await _file();
    if (!await f.exists()) return;
    final list = jsonDecode(await f.readAsString()) as List;
    notebooks
      ..clear()
      ..addAll(list.map((e) => Notebook.fromJson(e as Map<String, dynamic>)));
  }

  void changed() => notifyListeners();

  /// Auto save: called after every change, writes after a short pause.
  void saveSoon() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 700), saveNow);
  }

  Future<void> saveNow() async {
    _timer?.cancel();
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(
        jsonEncode(notebooks.map((e) => e.toJson()).toList()));
    await tmp.rename(f.path);
  }
}
