import 'package:flutter/material.dart';

import 'editor.dart';
import 'models.dart';

class _Size {
  const _Size(this.name, this.w, this.h);
  final String name;
  final double w;
  final double h;
}

const _sizes = [
  _Size('A4', 210, 297),
  _Size('A5', 148, 210),
  _Size('B5', 176, 250),
  _Size('Letter', 216, 279),
  _Size('Square', 210, 210),
  _Size('Custom', 0, 0),
];

const _covers = [
  0xFF007AFF, 0xFF34C759, 0xFFFF9500, 0xFFFF3B30,
  0xFFAF52DE, 0xFF5856D6, 0xFF00C7BE, 0xFF8E8E93,
];

const _templates = {
  'blank': 'সাদা',
  'lines': 'লাইন',
  'grid': 'গ্রিড',
  'dots': 'ডট',
};

class NewNotebookPage extends StatefulWidget {
  const NewNotebookPage({super.key});

  @override
  State<NewNotebookPage> createState() => _NewNotebookPageState();
}

class _NewNotebookPageState extends State<NewNotebookPage> {
  final title = TextEditingController();
  final subject = TextEditingController();
  final className = TextEditingController();
  final year = TextEditingController(text: DateTime.now().year.toString());
  final customW = TextEditingController(text: '200');
  final customH = TextEditingController(text: '280');

  _Size size = _sizes.first;
  bool landscape = false;
  String template = 'lines';
  int cover = _covers.first;

  void _create() {
    var w = size.w, h = size.h;
    if (size.name == 'Custom') {
      w = double.tryParse(customW.text) ?? 0;
      h = double.tryParse(customH.text) ?? 0;
      if (w < 50 || h < 50 || w > 1000 || h > 1000) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Custom size ৫০ থেকে ১০০০ mm-এর মধ্যে দিন')));
        return;
      }
    }
    if (landscape) {
      final t = w;
      w = h;
      h = t;
    }
    final nb = Notebook(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: title.text.trim().isEmpty ? 'নাম নেই' : title.text.trim(),
      subject: subject.text.trim(),
      className: className.text.trim(),
      year: year.text.trim(),
      widthMm: w,
      heightMm: h,
      coverColor: cover,
      template: template,
    );
    NoteStore.instance.notebooks.add(nb);
    NoteStore.instance.saveSoon();
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => EditorPage(nb: nb)));
  }

  Widget _label(String s) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(s, style: const TextStyle(fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('নতুন Notebook'),
        actions: [TextButton(onPressed: _create, child: const Text('তৈরি'))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
              controller: title,
              decoration: const InputDecoration(labelText: 'Notebook-এর নাম')),
          TextField(
              controller: subject,
              decoration: const InputDecoration(labelText: 'বিষয়')),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: className,
                    decoration: const InputDecoration(labelText: 'শ্রেণি'))),
            const SizedBox(width: 12),
            Expanded(
                child: TextField(
                    controller: year,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'সাল'))),
          ]),
          _label('Page size'),
          Wrap(
            spacing: 8,
            children: [
              for (final s in _sizes)
                ChoiceChip(
                  label: Text(s.name == 'Custom'
                      ? 'Custom'
                      : '${s.name} (${s.w.toInt()}×${s.h.toInt()})'),
                  selected: size == s,
                  onSelected: (_) => setState(() => size = s),
                ),
            ],
          ),
          if (size.name == 'Custom')
            Row(children: [
              Expanded(
                  child: TextField(
                      controller: customW,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'প্রস্থ (mm)'))),
              const SizedBox(width: 12),
              Expanded(
                  child: TextField(
                      controller: customH,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'উচ্চতা (mm)'))),
            ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Landscape (আড়াআড়ি)'),
            value: landscape,
            onChanged: (v) => setState(() => landscape = v),
          ),
          _label('Page template'),
          Wrap(
            spacing: 8,
            children: [
              for (final e in _templates.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: template == e.key,
                  onSelected: (_) => setState(() => template = e.key),
                ),
            ],
          ),
          _label('কভারের রং'),
          Wrap(
            spacing: 12,
            children: [
              for (final c in _covers)
                GestureDetector(
                  onTap: () => setState(() => cover = c),
                  child: CircleAvatar(
                    radius: 18,
                    backgroundColor: Color(c),
                    child: cover == c
                        ? const Icon(Icons.check, color: Colors.white)
                        : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 32),
          FilledButton(onPressed: _create, child: const Text('Notebook তৈরি করুন')),
        ],
      ),
    );
  }
}
