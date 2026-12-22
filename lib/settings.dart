import 'package:flutter/material.dart';

import 'drive_sync.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = DriveSync.instance;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('সেটিং', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Google Drive সিঙ্ক',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    const SizedBox(height: 6),
                    Text(sync.status),
                    if (sync.lastSync != null)
                      Text('শেষ সিঙ্ক: ${sync.lastSync!.toLocal().toString().substring(0, 16)}',
                          style: TextStyle(color: Theme.of(context).hintColor)),
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, children: [
                      if (!sync.signedIn)
                        FilledButton.icon(
                          onPressed: sync.signIn,
                          icon: const Icon(Icons.login),
                          label: const Text('Google দিয়ে সংযুক্ত হন'),
                        ),
                      if (sync.signedIn) ...[
                        FilledButton.icon(
                          onPressed: sync.busy ? null : sync.sync,
                          icon: const Icon(Icons.sync),
                          label: const Text('এখনই সিঙ্ক'),
                        ),
                        OutlinedButton(
                            onPressed: sync.signOut,
                            child: const Text('সংযোগ বিচ্ছিন্ন')),
                      ],
                    ]),
                    const SizedBox(height: 12),
                    Text(
                      'ফোন ও ট্যাবলেটে একই Google অ্যাকাউন্টে সংযুক্ত হলে নোট মিলে যাবে। '
                      'একই notebook দুই ডিভাইসে একসাথে বদলালে যেটি পরে সেভ হয়েছে সেটি থাকে।',
                      style: TextStyle(color: Theme.of(context).hintColor),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('কিবোর্ড শর্টকাট (Editor)',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    SizedBox(height: 8),
                    Text('Ctrl+Z  Undo\n'
                        'Ctrl+Shift+Z বা Ctrl+Y  Redo\n'
                        'Ctrl+N  নতুন পাতা\n'
                        'Ctrl+S  সেভ ও সিঙ্ক\n'
                        'Ctrl+E  PDF export\n'
                        'P কলম · H Highlighter · E ইরেজার · T লেখা · V স্ক্রল\n'
                        '[  ও  ]  সরু / মোটা\n'
                        'F  Full-screen · Esc  বের হওয়া'),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
