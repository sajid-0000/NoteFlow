import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'models.dart';

/// Loads and caches page background images (rendered PDF pages).
class BgCache {
  static final Map<String, ui.Image> _m = {};

  static Future<ui.Image?> get(String name) async {
    final hit = _m[name];
    if (hit != null) return hit;
    final f = NoteStore.instance.bgFile(name);
    if (!await f.exists()) return null;
    final img = await decodeImageFromList(await f.readAsBytes());
    _m[name] = img;
    return img;
  }
}

/// Paints a whole page. Used by the screen and by the PDF export, so what you
/// see is exactly what gets exported.
void paintPage(
  Canvas canvas,
  Size size, {
  required double aspect,
  required String template,
  required List<Stroke> strokes,
  Stroke? live,
  ui.Image? bg,
}) {
  canvas.save();
  canvas.scale(size.width / kBase);
  final h = kBase * aspect;
  if (bg != null) {
    paintImage(
      canvas: canvas,
      rect: Rect.fromLTWH(0, 0, kBase, h),
      image: bg,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    );
  } else {
    _template(canvas, template, h);
  }
  for (final s in strokes) {
    _stroke(canvas, s);
  }
  if (live != null) _stroke(canvas, live);
  canvas.restore();
}

void _template(Canvas canvas, String template, double h) {
  const gap = 36.0;
  final p = Paint()
    ..color = const Color(0x2A000000)
    ..strokeWidth = 1;
  switch (template) {
    case 'lines':
      for (var y = gap * 2; y < h; y += gap) {
        canvas.drawLine(Offset(0, y), Offset(kBase, y), p);
      }
    case 'grid':
      for (var y = gap; y < h; y += gap) {
        canvas.drawLine(Offset(0, y), Offset(kBase, y), p);
      }
      for (var x = gap; x < kBase; x += gap) {
        canvas.drawLine(Offset(x, 0), Offset(x, h), p);
      }
    case 'dots':
      p
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      for (var y = gap; y < h; y += gap) {
        for (var x = gap; x < kBase; x += gap) {
          canvas.drawPoints(ui.PointMode.points, [Offset(x, y)], p);
        }
      }
  }
}

void _stroke(Canvas canvas, Stroke s) {
  final base = Color(s.color);
  if (s.text != null) {
    final a = s.points.first;
    final tp = TextPainter(
      text: TextSpan(
        text: s.text,
        style: TextStyle(color: base, fontSize: s.fontSize, height: 1.25),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: (kBase - a.dx - 8).clamp(60.0, kBase));
    tp.paint(canvas, a);
    return;
  }
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;
  if (s.points.length == 1) {
    paint
      ..style = PaintingStyle.fill
      ..color = s.highlighter ? base.withAlpha(90) : base;
    canvas.drawCircle(s.points.first, s.width / 2, paint);
    return;
  }
  if (s.highlighter) {
    // One path with one alpha, so overlaps inside a stroke do not darken.
    paint
      ..color = base.withAlpha(90)
      ..strokeWidth = s.width
      ..strokeCap = StrokeCap.butt;
    final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
    for (var i = 1; i < s.points.length; i++) {
      path.lineTo(s.points[i].dx, s.points[i].dy);
    }
    canvas.drawPath(path, paint);
    return;
  }
  paint.color = base;
  for (var i = 0; i < s.points.length - 1; i++) {
    final pr = (s.pressures[i] + s.pressures[i + 1]) / 2;
    paint.strokeWidth = s.width * (0.5 + pr); // pressure: 0.5x .. 1.5x
    canvas.drawLine(s.points[i], s.points[i + 1], paint);
  }
}
