import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'models.dart';

/// While a system picker / share sheet / biometric prompt is open the app
/// gets backgrounded; that must not trigger the lock screen on return.
class LockGuard {
  static bool suppressed = false;
  static Future<T> run<T>(Future<T> Function() fn) async {
    suppressed = true;
    try {
      return await fn();
    } finally {
      // Small grace period for the resume event to arrive first.
      Future.delayed(const Duration(seconds: 2), () => suppressed = false);
    }
  }
}

class Settings {
  static const _storage = FlutterSecureStorage();

  static Future<String?> _get(String k) => _storage.read(key: k);
  static Future<void> _set(String k, String v) =>
      _storage.write(key: k, value: v);

  // ---- PIN ----
  static Future<bool> hasPin() async => (await _get('pin_hash')) != null;

  static String _hash(String salt, String pin) {
    List<int> bytes = utf8.encode('$salt:$pin');
    for (var i = 0; i < 10000; i++) {
      bytes = sha256.convert(bytes).bytes;
    }
    return base64Encode(bytes);
  }

  static Future<void> setPin(String pin) async {
    final r = Random.secure();
    final salt = base64Encode(List.generate(16, (_) => r.nextInt(256)));
    await _set('pin_salt', salt);
    await _set('pin_hash', _hash(salt, pin));
  }

  static Future<bool> checkPin(String pin) async {
    final salt = await _get('pin_salt');
    final hash = await _get('pin_hash');
    if (salt == null || hash == null) return false;
    return _hash(salt, pin) == hash;
  }

  // ---- preferences ----
  static Future<String> theme() async => await _get('theme') ?? 'light';
  static Future<void> setTheme(String t) => _set('theme', t);
  static Future<bool> biometric() async => (await _get('biometric')) == 'true';
  static Future<void> setBiometric(bool v) => _set('biometric', '$v');

  /// When the user last saved/shared a manual backup ZIP (local note only).
  /// Falls back to the v1.0 key so the date survives the upgrade.
  static Future<String?> lastBackup() async =>
      await _get('last_backup') ?? await _get('last_drive_backup');
  static Future<void> setLastBackup(DateTime t) =>
      _set('last_backup', t.toIso8601String());
}

// ---- files / attachments ----

Future<Directory> docsDir() => getApplicationDocumentsDirectory();

Future<File> attachmentFile(String relPath) async {
  final dir = await docsDir();
  return File(p.join(dir.path, relPath));
}

/// Copy a picked image into `attachments/<entryId>/` and return the relative path.
Future<String> copyImageIntoEntry(String entryId, String sourcePath) async {
  final dir = await docsDir();
  final ext = p.extension(sourcePath).toLowerCase();
  final name = 'img-${DateTime.now().millisecondsSinceEpoch}$ext';
  final rel = p.join('attachments', entryId, name);
  final dest = File(p.join(dir.path, rel));
  await dest.parent.create(recursive: true);
  await File(sourcePath).copy(dest.path);
  return rel;
}

Future<File> writeTempFile(String name, List<int> bytes) async {
  final dir = await getTemporaryDirectory();
  final f = File(p.join(dir.path, name));
  await f.writeAsBytes(bytes, flush: true);
  return f;
}

// ---- backup ZIP (manual save/share/restore format; no sign-in, no sync) ----

/// Dated backup filename, e.g. `private-diary-backup-2026-12-22.zip`.
String backupZipFileName([DateTime? now]) {
  final d = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return 'private-diary-backup-${d.year}-${two(d.month)}-${two(d.day)}.zip';
}

List<int> encodeBackupZip(
  List<Entry> entries,
  Map<String, List<int>> attachmentBytes,
) {
  final archive = Archive();
  final manifest = jsonEncode({
    'app': 'Private Diary',
    'version': 1,
    'exportedAt': DateTime.now().toIso8601String(),
    'entries': entries.map((e) => e.toJson()).toList(),
  });
  final manifestBytes = utf8.encode(manifest);
  archive.addFile(
    ArchiveFile('entries.json', manifestBytes.length, manifestBytes),
  );
  attachmentBytes.forEach((rel, bytes) {
    archive.addFile(
      ArchiveFile(rel.replaceAll('\\', '/'), bytes.length, bytes),
    );
  });
  return ZipEncoder().encode(archive);
}

(List<Entry>, Map<String, List<int>>) decodeBackupZip(List<int> bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  List<Entry>? entries;
  final attachments = <String, List<int>>{};
  for (final file in archive.files) {
    if (!file.isFile) continue;
    final content = file.content as List<int>;
    if (file.name == 'entries.json') {
      final j = jsonDecode(utf8.decode(content)) as Map<String, dynamic>;
      entries = (j['entries'] as List)
          .map((e) => Entry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } else if (file.name.startsWith('attachments/')) {
      attachments[file.name] = content;
    }
  }
  if (entries == null) {
    throw const FormatException(
      'This ZIP has no entries.json, so it is not a Private Diary backup.',
    );
  }
  return (entries, attachments);
}

Future<List<int>> buildBackupZipBytes(List<Entry> entries) async {
  final dir = await docsDir();
  final attachments = <String, List<int>>{};
  for (final e in entries) {
    for (final b in e.blocks) {
      if (b.isImage && b.imagePath != null) {
        final f = File(p.join(dir.path, b.imagePath!));
        if (await f.exists()) {
          attachments[b.imagePath!.replaceAll('\\', '/')] = await f
              .readAsBytes();
        }
      }
    }
  }
  return encodeBackupZip(entries, attachments);
}

/// Write attachment files from a decoded backup into app documents.
Future<void> restoreAttachmentFiles(Map<String, List<int>> attachments) async {
  final dir = await docsDir();
  for (final entry in attachments.entries) {
    // Guard against path traversal in a crafted ZIP.
    final rel = p.normalize(entry.key);
    if (rel.startsWith('..') || p.isAbsolute(rel)) continue;
    final f = File(p.join(dir.path, rel));
    await f.parent.create(recursive: true);
    await f.writeAsBytes(entry.value, flush: true);
  }
}

// ---- PDF export ----

Future<Uint8List> buildPdfBytes(List<Entry> entries) async {
  final dir = await docsDir();
  final doc = pw.Document(title: 'Private Diary');
  final sorted = [...entries]..sort((a, b) => a.date.compareTo(b.date));

  for (final e in sorted) {
    final widgets = <pw.Widget>[
      pw.Text(
        e.title.isEmpty ? 'Untitled' : e.title,
        style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
      ),
      pw.SizedBox(height: 4),
      pw.Text(
        '${fmtDateTime(e.date)}${e.tags.isEmpty ? '' : '   ·   ${e.tags.join(', ')}'}',
        style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
      ),
      pw.Divider(height: 18, color: PdfColors.grey400),
    ];
    for (final block in e.blocks) {
      if (block.isImage) {
        final f = block.imagePath == null
            ? null
            : File(p.join(dir.path, block.imagePath!));
        if (f != null && await f.exists()) {
          widgets.add(
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 8),
              child: pw.Image(
                pw.MemoryImage(await f.readAsBytes()),
                fit: pw.BoxFit.contain,
                height: 320,
              ),
            ),
          );
        } else {
          widgets.add(
            pw.Text(
              '[image missing]',
              style: const pw.TextStyle(color: PdfColors.grey600),
            ),
          );
        }
      } else if (block.text.trim().isNotEmpty) {
        final style = switch (block.style) {
          'heading' => pw.TextStyle(
            fontSize: 16,
            fontWeight: pw.FontWeight.bold,
            fontStyle: block.italic ? pw.FontStyle.italic : pw.FontStyle.normal,
          ),
          'quote' => const pw.TextStyle(
            fontSize: 12,
            fontStyle: pw.FontStyle.italic,
            color: PdfColors.grey800,
          ),
          _ => pw.TextStyle(
            fontSize: 12,
            height: 1.45,
            fontWeight: block.bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            fontStyle: block.italic ? pw.FontStyle.italic : pw.FontStyle.normal,
          ),
        };
        widgets.add(
          pw.Padding(
            padding: block.style == 'quote'
                ? const pw.EdgeInsets.only(left: 14, top: 4, bottom: 8)
                : const pw.EdgeInsets.only(bottom: 8),
            child: pw.Text(block.text.trim(), style: style),
          ),
        );
      }
    }
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(42),
        footer: (ctx) => pw.Align(
          alignment: pw.Alignment.center,
          child: pw.Text(
            '${ctx.pageNumber} / ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
          ),
        ),
        build: (_) => widgets,
      ),
    );
  }
  if (sorted.isEmpty) {
    doc.addPage(
      pw.Page(build: (_) => pw.Center(child: pw.Text('No entries yet.'))),
    );
  }
  return doc.save();
}
