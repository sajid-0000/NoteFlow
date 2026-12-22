import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import 'models.dart';

class _AuthClient extends http.BaseClient {
  _AuthClient(this._headers);
  final Map<String, String> _headers;
  final http.Client _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.addAll(_headers);
    return _inner.send(request);
  }
}

/// Syncs notebooks between devices through the hidden app folder of your own
/// Google Drive (appDataFolder). Other apps and the Drive website cannot see it.
///
/// Rule: per notebook, the copy with the newer "updated" time wins.
/// Each notebook is one JSON file (nb_<id>.json); PDF page images are separate
/// files (bg_<id>_<n>.png) and are uploaded only once.
class DriveSync extends ChangeNotifier {
  DriveSync._();
  static final DriveSync instance = DriveSync._();

  final GoogleSignIn _gsi =
      GoogleSignIn(scopes: [drive.DriveApi.driveAppdataScope]);

  GoogleSignInAccount? account;
  bool busy = false;
  String status = 'Drive সংযুক্ত নয়';
  DateTime? lastSync;

  bool get signedIn => account != null;

  Future<void> init() async {
    try {
      account = await _gsi.signInSilently();
      if (account != null) status = 'সংযুক্ত: ${account!.email}';
    } catch (_) {}
    notifyListeners();
  }

  Future<void> signIn() async {
    try {
      account = await _gsi.signIn();
      status = account == null ? 'সাইন-ইন বাতিল' : 'সংযুক্ত: ${account!.email}';
    } catch (e) {
      status = 'সাইন-ইন ব্যর্থ: $e';
    }
    notifyListeners();
    if (account != null) await sync();
  }

  Future<void> signOut() async {
    await _gsi.signOut();
    account = null;
    status = 'Drive সংযুক্ত নয়';
    notifyListeners();
  }

  Future<drive.DriveApi> _api() async =>
      drive.DriveApi(_AuthClient(await account!.authHeaders));

  Future<void> sync() async {
    if (account == null || busy) return;
    busy = true;
    status = 'সিঙ্ক চলছে…';
    notifyListeners();
    try {
      final api = await _api();
      final store = NoteStore.instance;
      await store.saveNow();

      // 1. List everything in the app folder.
      final remote = <String, drive.File>{};
      String? token;
      do {
        final r = await api.files.list(
          spaces: 'appDataFolder',
          $fields: 'nextPageToken,files(id,name,appProperties)',
          pageSize: 200,
          pageToken: token,
        );
        for (final f in r.files ?? <drive.File>[]) {
          if (f.name != null) remote[f.name!] = f;
        }
        token = r.nextPageToken;
      } while (token != null);

      // 2. Compare each local notebook with its remote copy.
      for (final nb in List<Notebook>.of(store.notebooks)) {
        final name = 'nb_${nb.id}.json';
        final rf = remote[name];
        final ru = int.tryParse(rf?.appProperties?['u'] ?? '') ?? -1;
        final lu = nb.updatedAt.millisecondsSinceEpoch;
        if (lu > ru) {
          for (final p in nb.pages) {
            final b = p.bg;
            if (b != null && !remote.containsKey(b)) {
              final file = store.bgFile(b);
              if (await file.exists()) {
                remote[b] = await _upload(
                    api, b, await file.readAsBytes(), null, 0, 'image/png');
              }
            }
          }
          remote[name] = await _upload(api, name,
              utf8.encode(jsonEncode(nb.toJson())), rf?.id, lu, 'application/json');
        } else if (ru > lu) {
          await _download(api, rf!, remote);
        }
      }

      // 3. Notebooks that exist only on Drive (made on the other device).
      for (final e in remote.entries.toList()) {
        if (!e.key.startsWith('nb_') || !e.key.endsWith('.json')) continue;
        final id = e.key.substring(3, e.key.length - 5);
        if (!store.notebooks.any((n) => n.id == id)) {
          await _download(api, e.value, remote);
        }
      }

      await store.saveNow();
      store.changed();
      lastSync = DateTime.now();
      status = 'সিঙ্ক সম্পন্ন';
    } catch (e) {
      status = 'সিঙ্ক ব্যর্থ: $e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<drive.File> _upload(
    drive.DriveApi api,
    String name,
    List<int> bytes,
    String? id,
    int updatedMs,
    String mime,
  ) {
    final media = drive.Media(Stream.value(bytes), bytes.length, contentType: mime);
    final meta = drive.File()
      ..name = name
      ..appProperties = {'u': '$updatedMs'};
    if (id == null) {
      meta.parents = ['appDataFolder'];
      return api.files.create(meta, uploadMedia: media, $fields: 'id,name');
    }
    return api.files.update(meta, id, uploadMedia: media, $fields: 'id,name');
  }

  Future<Uint8List> _bytes(drive.DriveApi api, String id) async {
    final media = await api.files.get(id,
        downloadOptions: drive.DownloadOptions.fullMedia) as drive.Media;
    final chunks = await media.stream.toList();
    return Uint8List.fromList([for (final c in chunks) ...c]);
  }

  Future<void> _download(
    drive.DriveApi api,
    drive.File rf,
    Map<String, drive.File> remote,
  ) async {
    final store = NoteStore.instance;
    final json = jsonDecode(utf8.decode(await _bytes(api, rf.id!)))
        as Map<String, dynamic>;
    final nb = Notebook.fromJson(json);
    for (final p in nb.pages) {
      final b = p.bg;
      if (b == null) continue;
      final file = store.bgFile(b);
      final rb = remote[b];
      if (!await file.exists() && rb?.id != null) {
        await file.writeAsBytes(await _bytes(api, rb!.id!));
      }
    }
    final i = store.notebooks.indexWhere((n) => n.id == nb.id);
    if (i >= 0) {
      store.notebooks[i] = nb;
    } else {
      store.notebooks.add(nb);
    }
  }
}
