import 'package:flutter/foundation.dart';

import 'db.dart';
import 'models.dart';
import 'services.dart';

class AppState extends ChangeNotifier {
  DiaryDb? db;
  List<Entry> entries = []; // not deleted
  List<Entry> trashEntries = [];
  String themeName = 'light';
  bool biometric = false;
  bool ready = false;

  Future<void> init() async {
    db = await DiaryDb.open();
    themeName = await Settings.theme();
    biometric = await Settings.biometric();
    await reload();
    ready = true;
    notifyListeners();
  }

  Future<void> reload() async {
    if (db == null) return;
    entries = await db!.all();
    trashEntries = await db!.trash();
    notifyListeners();
  }

  Future<void> save(Entry e) async {
    e.updatedAt = DateTime.now();
    await db!.upsert(e);
    await reload();
  }

  /// Merge imported/restored entries: same id -> newer updatedAt wins.
  /// Returns how many were written.
  Future<int> mergeIn(List<Entry> incoming) async {
    final existing = {
      for (final e in [...entries, ...trashEntries]) e.id: e,
    };
    var written = 0;
    for (final e in incoming) {
      final old = existing[e.id];
      if (old == null || e.updatedAt.isAfter(old.updatedAt)) {
        await db!.upsert(e);
        written++;
      }
    }
    await reload();
    return written;
  }

  Future<void> setTheme(String t) async {
    themeName = t;
    await Settings.setTheme(t);
    notifyListeners();
  }

  Future<void> setBiometric(bool v) async {
    biometric = v;
    await Settings.setBiometric(v);
    notifyListeners();
  }

  List<String> get allTags {
    final s = <String>{};
    for (final e in entries) {
      s.addAll(e.tags);
    }
    return s.toList()..sort();
  }
}
