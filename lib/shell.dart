import 'package:flutter/material.dart';

import 'drive_sync.dart';
import 'editor.dart';
import 'layout.dart';
import 'models.dart';
import 'new_notebook.dart';
import 'pdf_io.dart';
import 'settings.dart';

/// App shell. Phone: bottom navigation + single-column library.
/// Tablet: permanent left sidebar + multi-column grid.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  final store = NoteStore.instance;
  final sync = DriveSync.instance;
  int tab = 0;

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.addListener(_rebuild);
    sync.addListener(_rebuild);
    sync.init().then((_) => sync.sync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(_rebuild);
    sync.removeListener(_rebuild);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) sync.sync();
    if (state == AppLifecycleState.paused) store.saveNow();
  }

  Future<void> _new() async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => const NewNotebookPage()));
    sync.sync();
  }

  Future<void> _importPdf() async {
    final nb = await importPdf(context);
    if (nb != null && mounted) _open(nb);
  }

  Future<void> _open(Notebook nb) async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => EditorPage(nb: nb)));
    sync.sync();
  }

  void _menu(Notebook nb) {
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(nb.title,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf),
            title: const Text('PDF export'),
            onTap: () {
              Navigator.pop(c);
              exportPdf(context, nb);
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: Colors.red),
            title: const Text('মুছুন'),
            onTap: () {
              Navigator.pop(c);
              nb.deleted = true;
              nb.updatedAt = DateTime.now();
              store.saveSoon();
              store.changed();
              sync.sync();
            },
          ),
        ]),
      ),
    );
  }

  Widget _library(bool tablet) {
    final list = store.visible;
    final primary = Theme.of(context).colorScheme.primary;

    Widget actionCard(IconData icon, String label, VoidCallback onTap) {
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: primary, width: 1.5),
          ),
          child: tablet
              ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon, size: 40, color: primary),
                  const SizedBox(height: 8),
                  Text(label,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: primary, fontWeight: FontWeight.w600)),
                ])
              : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon, color: primary),
                  const SizedBox(width: 8),
                  Text(label,
                      style: TextStyle(color: primary, fontWeight: FontWeight.w600)),
                ]),
        ),
      );
    }

    if (tablet) {
      return CustomScrollView(slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
          sliver: SliverToBoxAdapter(
            child: Text('আমার Notebook',
                style: Theme.of(context).textTheme.headlineMedium),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.all(24),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 210,
              childAspectRatio: 0.72,
              crossAxisSpacing: 20,
              mainAxisSpacing: 20,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) {
                if (i == 0) return actionCard(Icons.add_circle_outline, 'নতুন Notebook', _new);
                if (i == 1) return actionCard(Icons.picture_as_pdf_outlined, 'PDF খুলুন', _importPdf);
                final nb = list[i - 2];
                return _CoverCard(nb: nb, onTap: () => _open(nb), onMenu: () => _menu(nb));
              },
              childCount: list.length + 2,
            ),
          ),
        ),
      ]);
    }

    // Phone: single column.
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('আমার Notebook', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        SizedBox(height: 56, child: actionCard(Icons.add_circle_outline, 'নতুন Notebook', _new)),
        const SizedBox(height: 10),
        SizedBox(height: 56, child: actionCard(Icons.picture_as_pdf_outlined, 'PDF খুলুন', _importPdf)),
        const SizedBox(height: 16),
        for (final nb in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _RowCard(nb: nb, onTap: () => _open(nb), onMenu: () => _menu(nb)),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tablet = isTablet(context);
    final body = tab == 0 ? _library(tablet) : const SettingsPage();

    if (tablet) {
      return Scaffold(
        body: SafeArea(
          child: Row(children: [
            _Sidebar(
              tab: tab,
              onTab: (i) => setState(() => tab = i),
              onNew: _new,
              onImport: _importPdf,
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ]),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(child: body),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.book_outlined), label: 'Notebook'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'সেটিং'),
        ],
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.tab,
    required this.onTab,
    required this.onNew,
    required this.onImport,
  });
  final int tab;
  final ValueChanged<int> onTab;
  final VoidCallback onNew;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final sync = DriveSync.instance;
    final primary = Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: 250,
      child: Container(
        color: Theme.of(context).colorScheme.surface,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text('NoteFlow',
                  style: TextStyle(
                      fontSize: 24, fontWeight: FontWeight.w800, color: primary)),
            ),
            const SizedBox(height: 16),
            ListTile(
              selected: tab == 0,
              leading: const Icon(Icons.book_outlined),
              title: const Text('Notebook'),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              onTap: () => onTab(0),
            ),
            ListTile(
              selected: tab == 1,
              leading: const Icon(Icons.settings_outlined),
              title: const Text('সেটিং'),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              onTap: () => onTab(1),
            ),
            const Divider(),
            FilledButton.icon(
                onPressed: onNew,
                icon: const Icon(Icons.add),
                label: const Text('নতুন Notebook')),
            const SizedBox(height: 8),
            OutlinedButton.icon(
                onPressed: onImport,
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('PDF খুলুন')),
            const Spacer(),
            ListenableBuilder(
              listenable: sync,
              builder: (_, __) => ListTile(
                dense: true,
                leading: sync.busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(sync.signedIn ? Icons.cloud_done_outlined : Icons.cloud_off_outlined),
                title: Text(sync.status, maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: sync.signedIn ? sync.sync : () => onTab(1),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CoverCard extends StatelessWidget {
  const _CoverCard({required this.nb, required this.onTap, required this.onMenu});
  final Notebook nb;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final sub = [nb.subject, nb.className].where((e) => e.isNotEmpty).join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      onLongPress: onMenu,
      child: Container(
        decoration: BoxDecoration(
          color: Color(nb.coverColor),
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Align(
              alignment: Alignment.topRight,
              child: IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: onMenu,
                icon: const Icon(Icons.more_horiz, color: Colors.white),
              ),
            ),
            const Spacer(),
            Text(nb.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
            if (sub.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 13)),
              ),
            const SizedBox(height: 6),
            Text('${nb.pages.length} পাতা',
                style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _RowCard extends StatelessWidget {
  const _RowCard({required this.nb, required this.onTap, required this.onMenu});
  final Notebook nb;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final sub = [nb.subject, nb.className, nb.year]
        .where((e) => e.isNotEmpty)
        .join(' · ');
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        onLongPress: onMenu,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Container(
              width: 48,
              height: 64,
              decoration: BoxDecoration(
                color: Color(nb.coverColor),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(nb.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text('${nb.pages.length} পাতা',
                      style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12)),
                ],
              ),
            ),
            IconButton(onPressed: onMenu, icon: const Icon(Icons.more_vert)),
          ]),
        ),
      ),
    );
  }
}
