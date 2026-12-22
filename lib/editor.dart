import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'drive_sync.dart';
import 'layout.dart';
import 'models.dart';
import 'page_paint.dart';
import 'pdf_io.dart';

enum Tool { pen, highlighter, eraser, text, hand }

class _Snap {
  _Snap(this.page, this.before, this.after);
  final PageData page;
  final List<Stroke> before;
  final List<Stroke> after;
}

/// Which input devices may scroll the page list.
class _ScrollDevices extends MaterialScrollBehavior {
  const _ScrollDevices(this.devices);
  final Set<PointerDeviceKind> devices;
  @override
  Set<PointerDeviceKind> get dragDevices => devices;
}

/// Shared between all pages of an editor. Remembers when the stylus was last
/// seen (touching or hovering) so the palm resting on the screen is ignored.
class InputGuard {
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  bool stylusEverSeen = false;
  VoidCallback? onFirstStylus;
  VoidCallback? onActivity;

  bool get stylusRecent => DateTime.now().difference(_last).inMilliseconds < 1200;

  void stylusActivity() {
    _last = DateTime.now();
    if (!stylusEverSeen) {
      stylusEverSeen = true;
      onFirstStylus?.call();
    }
    onActivity?.call();
  }
}

const _palette = <int>[
  0xFF000000, 0xFF3A3A3C, 0xFF8E8E93, 0xFFFFFFFF,
  0xFFFF3B30, 0xFFFF9500, 0xFFFFCC00, 0xFF34C759,
  0xFF00C7BE, 0xFF30B0C7, 0xFF007AFF, 0xFF5856D6,
  0xFFAF52DE, 0xFFFF2D55, 0xFFA2845E, 0xFF1B5E20,
];

class EditorPage extends StatefulWidget {
  const EditorPage({super.key, required this.nb});
  final Notebook nb;

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  Notebook get nb => widget.nb;

  Tool tool = Tool.pen;
  Color color = Colors.black;
  double width = 3; // page units (page is 1000 wide)
  bool fingerDraw = true;
  bool _full = false;
  bool _barVisible = true;
  bool _writing = false; // stylus near or on screen: freeze scrolling
  Timer? _writingTimer;

  final _guard = InputGuard();
  final _undo = <_Snap>[];
  final _redo = <_Snap>[];

  @override
  void initState() {
    super.initState();
    _guard.onFirstStylus = () {
      if (!mounted) return;
      // A stylus was detected: from now on fingers only scroll.
      setState(() => fingerDraw = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Stylus পাওয়া গেছে। আঙুল এখন শুধু স্ক্রল করবে (Palm rejection)।'),
        duration: Duration(seconds: 3),
      ));
    };
    _guard.onActivity = _stylusActivity;
  }

  void _stylusActivity() {
    if (!_writing && mounted) setState(() => _writing = true);
    _writingTimer?.cancel();
    _writingTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _writing = false);
    });
  }

  void _commit(PageData page, List<Stroke> before, List<Stroke> after) {
    _undo.add(_Snap(page, before, after));
    _redo.clear();
    page.strokes = after;
    _touch();
  }

  void _touch() {
    nb.updatedAt = DateTime.now();
    NoteStore.instance.saveSoon(); // auto save
    setState(() {});
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    final s = _undo.removeLast();
    s.page.strokes = s.before;
    _redo.add(s);
    _touch();
  }

  void _doRedo() {
    if (_redo.isEmpty) return;
    final s = _redo.removeLast();
    s.page.strokes = s.after;
    _undo.add(s);
    _touch();
  }

  void _addPage() {
    // For a PDF notebook the new page is blank white.
    nb.pages.add(PageData());
    _touch();
  }

  Future<void> _saveSync() async {
    await NoteStore.instance.saveNow();
    DriveSync.instance.sync();
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('সেভ হয়েছে'), duration: Duration(seconds: 1)));
    }
  }

  void _setFull(bool v) {
    setState(() => _full = v);
    SystemChrome.setEnabledSystemUIMode(
        v ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _writingTimer?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    NoteStore.instance.saveNow();
    super.dispose();
  }

  // ---- keyboard shortcuts -------------------------------------------------

  bool _typing() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    return ctx != null && ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _g(VoidCallback f) {
    if (!_typing()) f();
  }

  void _setTool(Tool t) => setState(() => tool = t);

  Map<ShortcutActivator, VoidCallback> get _bindings => {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () => _g(_doUndo),
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): () => _g(_doRedo),
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): () => _g(_doRedo),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => _g(_addPage),
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => _g(_saveSync),
        const SingleActivator(LogicalKeyboardKey.keyE, control: true): () =>
            _g(() => exportPdf(context, nb)),
        const SingleActivator(LogicalKeyboardKey.keyP): () => _g(() => _setTool(Tool.pen)),
        const SingleActivator(LogicalKeyboardKey.keyH): () => _g(() => _setTool(Tool.highlighter)),
        const SingleActivator(LogicalKeyboardKey.keyE): () => _g(() => _setTool(Tool.eraser)),
        const SingleActivator(LogicalKeyboardKey.keyT): () => _g(() => _setTool(Tool.text)),
        const SingleActivator(LogicalKeyboardKey.keyV): () => _g(() => _setTool(Tool.hand)),
        const SingleActivator(LogicalKeyboardKey.keyF): () => _g(() => _setFull(!_full)),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_full) _setFull(false);
        },
        const SingleActivator(LogicalKeyboardKey.bracketLeft): () =>
            _g(() => setState(() => width = (width - 1).clamp(0.5, 24))),
        const SingleActivator(LogicalKeyboardKey.bracketRight): () =>
            _g(() => setState(() => width = (width + 1).clamp(0.5, 24))),
      };

  // ---- build --------------------------------------------------------------

  Set<ui.PointerDeviceKind> get _scrollDevices {
    if (tool == Tool.hand) {
      return {PointerDeviceKind.touch, PointerDeviceKind.stylus, PointerDeviceKind.mouse};
    }
    // Drawing tool: the stylus never scrolls; touch scrolls only when finger drawing is off.
    return fingerDraw
        ? {PointerDeviceKind.mouse}
        : {PointerDeviceKind.touch, PointerDeviceKind.mouse};
  }

  @override
  Widget build(BuildContext context) {
    final tablet = isTablet(context);
    final offset = nb.hasFront ? 1 : 0;
    final count = offset + nb.pages.length + 1;

    final list = ScrollConfiguration(
      behavior: _ScrollDevices(_scrollDevices),
      child: ListView.builder(
        physics: _writing ? const NeverScrollableScrollPhysics() : null,
        padding: EdgeInsets.fromLTRB(tablet ? 24 : 10, 10, tablet ? 24 : 10, 120),
        itemCount: count,
        itemBuilder: (context, i) {
          Widget child;
          if (nb.hasFront && i == 0) {
            child = _FrontPage(nb: nb, onChanged: _touch);
          } else if (i == count - 1) {
            child = Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: OutlinedButton.icon(
                onPressed: _addPage,
                icon: const Icon(Icons.add),
                label: const Text('নতুন পাতা'),
              ),
            );
          } else {
            final idx = i - offset;
            final page = nb.pages[idx];
            child = Column(
              children: [
                PageCanvas(
                  key: ValueKey(page),
                  page: page,
                  aspect: nb.aspect,
                  template: nb.template,
                  tool: tool,
                  color: color,
                  width: width,
                  fingerDraw: fingerDraw,
                  guard: _guard,
                  onCommit: (b, a) => _commit(page, b, a),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text('${idx + 1} / ${nb.pages.length}',
                      style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12)),
                ),
              ],
            );
          }
          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: tablet ? 1100 : 820),
              child: child,
            ),
          );
        },
      ),
    );

    return Focus(
      autofocus: true,
      child: CallbackShortcuts(
        bindings: _bindings,
        child: Scaffold(
          appBar: _full
              ? null
              : AppBar(
                  title: Text(nb.title, overflow: TextOverflow.ellipsis),
                  actions: [
                    IconButton(
                        tooltip: 'Undo (Ctrl+Z)',
                        onPressed: _undo.isEmpty ? null : _doUndo,
                        icon: const Icon(Icons.undo)),
                    IconButton(
                        tooltip: 'Redo (Ctrl+Shift+Z)',
                        onPressed: _redo.isEmpty ? null : _doRedo,
                        icon: const Icon(Icons.redo)),
                    IconButton(
                        tooltip: 'PDF export (Ctrl+E)',
                        onPressed: () => exportPdf(context, nb),
                        icon: const Icon(Icons.picture_as_pdf_outlined)),
                    IconButton(
                        tooltip: 'Full-screen (F)',
                        onPressed: () => _setFull(true),
                        icon: const Icon(Icons.fullscreen)),
                  ],
                ),
          body: Stack(children: [
            Positioned.fill(child: list),
            Positioned.fill(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: _barVisible
                    ? _bar(context, tablet)
                    : Padding(
                        padding: const EdgeInsets.all(16),
                        child: FloatingActionButton.small(
                          onPressed: () => setState(() => _barVisible = true),
                          child: const Icon(Icons.edit),
                        ),
                      ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ---- toolbar ------------------------------------------------------------

  Widget _toolBtn(Tool t, IconData icon, String tip) {
    final sel = tool == t;
    final c = Theme.of(context).colorScheme.primary;
    return IconButton(
      tooltip: tip,
      onPressed: () => setState(() => tool = t),
      icon: Icon(icon, color: sel ? c : null),
      style: IconButton.styleFrom(backgroundColor: sel ? c.withAlpha(40) : null),
    );
  }

  Widget _bar(BuildContext context, bool tablet) {
    final content = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(children: [
        if (_full)
          IconButton(
              tooltip: 'Full-screen থেকে বের হন (Esc)',
              onPressed: () {
                _setFull(false);
              },
              icon: const Icon(Icons.fullscreen_exit)),
        _toolBtn(Tool.pen, Icons.edit, 'কলম (P)'),
        _toolBtn(Tool.highlighter, Icons.border_color, 'Highlighter (H)'),
        _toolBtn(Tool.eraser, Icons.cleaning_services_outlined, 'ইরেজার (E)'),
        _toolBtn(Tool.text, Icons.text_fields, 'লেখা বসান (T)'),
        _toolBtn(Tool.hand, Icons.pan_tool_alt_outlined, 'স্ক্রল (V)'),
        const SizedBox(width: 6),
        GestureDetector(
          onTap: _colorSheet,
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Theme.of(context).hintColor),
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
            tooltip: 'Thickness ([ ])',
            onPressed: _widthSheet,
            icon: const Icon(Icons.line_weight)),
        IconButton(
          tooltip: fingerDraw ? 'আঙুলে লেখা চালু' : 'আঙুলে লেখা বন্ধ (শুধু stylus)',
          onPressed: () => setState(() => fingerDraw = !fingerDraw),
          icon: Icon(fingerDraw ? Icons.touch_app : Icons.do_not_touch_outlined),
        ),
        if (_full || tablet) ...[
          IconButton(
              tooltip: 'Undo',
              onPressed: _undo.isEmpty ? null : _doUndo,
              icon: const Icon(Icons.undo)),
          IconButton(
              tooltip: 'Redo',
              onPressed: _redo.isEmpty ? null : _doRedo,
              icon: const Icon(Icons.redo)),
        ],
        IconButton(
            tooltip: 'Toolbar লুকান',
            onPressed: () => setState(() => _barVisible = false),
            icon: const Icon(Icons.keyboard_arrow_down)),
      ]),
    );

    final surface = Theme.of(context).colorScheme.surface;
    if (tablet) {
      // Floating pen toolbar.
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Material(
              elevation: 8,
              color: surface,
              borderRadius: BorderRadius.circular(32),
              child: content,
            ),
          ),
        ),
      );
    }
    return SafeArea(
      top: false,
      child: Material(elevation: 6, color: surface, child: content),
    );
  }

  void _colorSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final hsv = HSVColor.fromColor(color);
        void pick(Color c) {
          setState(() => color = c);
          setS(() {});
        }

        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final c in _palette)
                GestureDetector(
                  onTap: () => pick(Color(c)),
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: Color(c),
                    child: color.value == c // ignore: deprecated_member_use
                        ? Icon(Icons.check,
                            size: 18,
                            color: c == 0xFFFFFFFF ? Colors.black : Colors.white)
                        : null,
                  ),
                ),
            ]),
            const SizedBox(height: 12),
            _slider('Hue', hsv.hue, 0, 360, (v) => pick(hsv.withHue(v).toColor())),
            _slider('Saturation', hsv.saturation, 0, 1,
                (v) => pick(hsv.withSaturation(v).toColor())),
            _slider('Brightness', hsv.value, 0, 1,
                (v) => pick(hsv.withValue(v).toColor())),
          ]),
        );
      }),
    );
  }

  Widget _slider(String label, double v, double min, double max, ValueChanged<double> onChanged) {
    return Row(children: [
      SizedBox(width: 90, child: Text(label)),
      Expanded(child: Slider(value: v.clamp(min, max), min: min, max: max, onChanged: onChanged)),
    ]);
  }

  void _widthSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 40,
              child: Center(
                child: Container(
                  height: width.clamp(1, 36),
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)),
                ),
              ),
            ),
            Slider(
              value: width,
              min: 0.5,
              max: 24,
              onChanged: (v) {
                setState(() => width = v);
                setS(() {});
              },
            ),
            Text('মোটা: ${width.toStringAsFixed(1)}  (লেখার সাইজও এর সাথে বদলায়)'),
          ]),
        );
      }),
    );
  }
}

/// The first page of every normal notebook: name, subject, class, year.
class _FrontPage extends StatelessWidget {
  const _FrontPage({required this.nb, required this.onChanged});
  final Notebook nb;
  final VoidCallback onChanged;

  Widget _field(String label, String value, ValueChanged<String> set) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: TextFormField(
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        onChanged: (v) {
          set(v);
          onChanged();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1 / nb.aspect,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8)],
        ),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: ThemeData(brightness: Brightness.light, useMaterial3: true),
          child: Column(children: [
            Container(height: 14, color: Color(nb.coverColor)),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('NoteFlow',
                      style: TextStyle(color: Colors.black45, letterSpacing: 2)),
                  _field('নাম', nb.title, (v) => nb.title = v),
                  _field('বিষয়', nb.subject, (v) => nb.subject = v),
                  _field('শ্রেণি', nb.className, (v) => nb.className = v),
                  _field('সাল', nb.year, (v) => nb.year = v),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// One writable page. Works on a PDF page background as well.
class PageCanvas extends StatefulWidget {
  const PageCanvas({
    super.key,
    required this.page,
    required this.aspect,
    required this.template,
    required this.tool,
    required this.color,
    required this.width,
    required this.fingerDraw,
    required this.guard,
    required this.onCommit,
  });

  final PageData page;
  final double aspect;
  final String template;
  final Tool tool;
  final Color color;
  final double width;
  final bool fingerDraw;
  final InputGuard guard;
  final void Function(List<Stroke> before, List<Stroke> after) onCommit;

  @override
  State<PageCanvas> createState() => _PageCanvasState();
}

class _PageCanvasState extends State<PageCanvas> {
  Stroke? _live;
  List<Stroke>? _erasing;
  List<Stroke>? _erasedFrom;
  Offset? _textAt;
  int? _pointer;
  bool _erase = false;
  double _scale = 1; // page units per pixel
  ui.Image? _bg;

  @override
  void initState() {
    super.initState();
    _loadBg();
  }

  @override
  void didUpdateWidget(covariant PageCanvas old) {
    super.didUpdateWidget(old);
    if (old.page.bg != widget.page.bg) _loadBg();
  }

  Future<void> _loadBg() async {
    final name = widget.page.bg;
    if (name == null) return;
    final img = await BgCache.get(name);
    if (mounted) setState(() => _bg = img);
  }

  static bool _isStylus(PointerEvent e) =>
      e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus;

  /// Palm rejection rules for touch:
  ///  - finger drawing must be on,
  ///  - not within 1.2 s of the stylus (touching or hovering),
  ///  - big contact areas (a palm) are ignored.
  bool _accept(PointerEvent e) {
    if (widget.tool == Tool.hand) return false;
    if (_isStylus(e)) {
      widget.guard.stylusActivity();
      return true;
    }
    if (e.kind == PointerDeviceKind.touch) {
      if (!widget.fingerDraw) return false;
      if (widget.guard.stylusRecent) return false;
      if (e.radiusMajor > 24) return false;
    }
    return true;
  }

  double _pressure(PointerEvent e) {
    if (_isStylus(e)) {
      final r = e.pressureMax - e.pressureMin;
      if (r <= 0) return 0.5; // device reports no pressure
      return ((e.pressure - e.pressureMin) / r).clamp(0.0, 1.0);
    }
    return 0.5;
  }

  void _hover(PointerHoverEvent e) {
    if (_isStylus(e)) widget.guard.stylusActivity();
  }

  void _down(PointerDownEvent e) {
    if (_pointer != null || !_accept(e)) return;
    _pointer = e.pointer;
    final p = e.localPosition * _scale;

    if (widget.tool == Tool.text) {
      _textAt = p;
      return;
    }
    // Stylus eraser end or the S Pen side button also erase.
    final penButton = _isStylus(e) && (e.buttons & kPrimaryStylusButton) != 0;
    _erase = widget.tool == Tool.eraser ||
        e.kind == PointerDeviceKind.invertedStylus ||
        penButton;
    if (_erase) {
      _erasedFrom = widget.page.strokes;
      _erasing = List.of(widget.page.strokes);
      _eraseAt(p);
    } else {
      final hl = widget.tool == Tool.highlighter;
      _live = Stroke(
        color: widget.color.value, // ignore: deprecated_member_use
        width: hl ? widget.width * 3 : widget.width,
        highlighter: hl,
        points: [p],
        pressures: [_pressure(e)],
      );
    }
    setState(() {});
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    if (_isStylus(e)) widget.guard.stylusActivity();
    if (_textAt != null) return;
    final p = e.localPosition * _scale;
    if (_erase) {
      _eraseAt(p);
    } else {
      final s = _live!;
      if ((s.points.last - p).distance < 0.8) return;
      s.points.add(p);
      s.pressures.add(_pressure(e));
    }
    setState(() {});
  }

  void _eraseAt(Offset p) {
    _erasing!.removeWhere((s) => s.hits(p, 14));
  }

  Future<void> _up(PointerEvent e) async {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_isStylus(e)) widget.guard.stylusActivity();

    if (_textAt != null) {
      final at = _textAt!;
      _textAt = null;
      final text = await _askText();
      if (text != null && text.trim().isNotEmpty && mounted) {
        final before = widget.page.strokes;
        widget.onCommit(before, [
          ...before,
          Stroke(
            color: widget.color.value, // ignore: deprecated_member_use
            width: 1,
            points: [at],
            pressures: [0.5],
            text: text,
            fontSize: 20 + widget.width * 4,
          ),
        ]);
      }
      return;
    }

    if (_erase) {
      final before = _erasedFrom!;
      final after = _erasing!;
      _erasing = null;
      _erasedFrom = null;
      if (after.length != before.length) widget.onCommit(before, after);
    } else if (_live != null) {
      final before = widget.page.strokes;
      final s = _live!;
      _live = null;
      widget.onCommit(before, [...before, s]);
    }
    if (mounted) setState(() {});
  }

  Future<String?> _askText() {
    final ctl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('লেখা'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          minLines: 1,
          maxLines: 6,
          decoration: const InputDecoration(hintText: 'এখানে লিখুন'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('বাতিল')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('বসান')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      _scale = kBase / w;
      return Container(
        height: w * widget.aspect,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8)],
        ),
        clipBehavior: Clip.antiAlias,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerHover: _hover,
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: _up,
          onPointerCancel: _up,
          child: CustomPaint(
            size: Size(w, w * widget.aspect),
            painter: _PagePainter(
              strokes: _erasing ?? widget.page.strokes,
              live: _live,
              template: widget.template,
              aspect: widget.aspect,
              bg: _bg,
            ),
          ),
        ),
      );
    });
  }
}

class _PagePainter extends CustomPainter {
  _PagePainter({
    required this.strokes,
    required this.live,
    required this.template,
    required this.aspect,
    required this.bg,
  });

  final List<Stroke> strokes;
  final Stroke? live;
  final String template;
  final double aspect;
  final ui.Image? bg;

  @override
  void paint(Canvas canvas, Size size) => paintPage(canvas, size,
      aspect: aspect, template: template, strokes: strokes, live: live, bg: bg);

  @override
  bool shouldRepaint(covariant _PagePainter old) => true;
}
