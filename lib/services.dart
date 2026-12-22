import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'emoji_image.dart';
import 'emoji_text.dart';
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

/// Fonts embedded in the PDF. Without these, package:pdf falls back to
/// Helvetica (WinAnsi), which has no emoji or Devanagari glyphs and
/// renders them as boxed-X tofu. All fonts are SIL OFL 1.1; license
/// texts live next to the font files in assets/fonts/.
class _PdfFonts {
  _PdfFonts(this.regular, this.bold, this.italic, this.boldItalic,
      this.emoji, this.devanagari, this.devanagariBold);
  final pw.Font regular;
  final pw.Font bold;
  final pw.Font italic;
  final pw.Font boldItalic;
  final pw.Font emoji;
  final pw.Font devanagari;
  final pw.Font devanagariBold;

  pw.ThemeData get theme => pw.ThemeData.withFont(
        base: regular,
        bold: bold,
        italic: italic,
        boldItalic: boldItalic,
        fontFallback: [emoji, devanagari],
      );
}

_PdfFonts? _pdfFontsCache;

Future<_PdfFonts> _loadPdfFonts() async {
  if (_pdfFontsCache != null) return _pdfFontsCache!;
  Future<pw.Font> load(String name) async =>
      pw.Font.ttf(await rootBundle.load('assets/fonts/$name'));
  return _pdfFontsCache = _PdfFonts(
    await load('NotoSans-Regular.ttf'),
    await load('NotoSans-Bold.ttf'),
    await load('NotoSans-Italic.ttf'),
    await load('NotoSans-BoldItalic.ttf'),
    await load('NotoEmoji-Regular.ttf'),
    await load('NotoSansDevanagari-Regular.ttf'),
    await load('NotoSansDevanagari-Bold.ttf'),
  );
}

/// RichText where emoji clusters use the emoji font and Devanagari runs
/// use the Devanagari font, preserving [style]'s size/weight/colour.
/// Noto Emoji (monochrome) has no glyphs for skin-tone modifiers, the
/// keycap combiner, or ZWJ ligatures — rendering them gives tofu boxes.
/// Drop those code points for display; the base emoji still shows.
/// Devanagari: package:pdf does no complex-text shaping, so move the
/// i-matra (U+093F) before its consonant, where it is drawn.
String _pdfDisplayText(PdfTextSegment seg) {
  final runes = seg.text.runes.toList();
  if (seg.kind == PdfTextKind.emoji) {
    return String.fromCharCodes(runes.where((r) =>
        !(r >= 0x1F3FB && r <= 0x1F3FF) && // skin tones
        r != 0xFE0F && // variation selector
        r != 0x20E3 && // keycap combiner
        r != 0x200D)); // ZWJ (components render side by side)
  }
  if (seg.kind == PdfTextKind.devanagari) {
    final out = <int>[];
    for (final r in runes) {
      if (r == 0x093F && out.isNotEmpty) {
        final consonant = out.removeLast();
        out.add(r);
        out.add(consonant);
      } else {
        out.add(r);
      }
    }
    return String.fromCharCodes(out);
  }
  return seg.text;
}

/// RichText with colour emoji: each emoji cluster is embedded as an
/// inline PNG rendered by the device text engine (see emoji_image.dart),
/// sized to the surrounding font. Clusters that fail to render fall
/// back to the monochrome emoji font. Devanagari runs use the
/// Devanagari font; bold/italic/colour come from [style].
pw.Widget _pdfRich(String text, pw.TextStyle style, _PdfFonts fonts,
    Map<String, EmojiImage> emojiImages) {
  final bold = style.fontWeight == pw.FontWeight.bold;
  final fontSize = style.fontSize ?? 12;
  // Rendered PNG includes ~13% transparent padding, so this height puts
  // the visible glyph at roughly the text size; baseline drops it onto
  // the text baseline instead of sitting on top of it.
  final emojiHeight = fontSize * 1.18;
  return pw.RichText(
    text: pw.TextSpan(
      style: style,
      children: [
        for (final seg in splitPdfTextClusters(text))
          if (seg.kind == PdfTextKind.emoji &&
              emojiImages.containsKey(seg.text))
            pw.WidgetSpan(
              baseline: -fontSize * 0.16,
              child: pw.Image(
                pw.MemoryImage(emojiImages[seg.text]!.pngBytes),
                width: emojiHeight * emojiImages[seg.text]!.aspectRatio,
                height: emojiHeight,
              ),
            )
          else
            pw.TextSpan(
              text: _pdfDisplayText(seg),
              style: switch (seg.kind) {
                PdfTextKind.emoji => style.copyWith(font: fonts.emoji),
                PdfTextKind.devanagari => style.copyWith(
                    font: bold ? fonts.devanagariBold : fonts.devanagari),
                PdfTextKind.normal => style,
              },
            ),
      ],
    ),
  );
}

/// Render every distinct emoji cluster used by [entries] once.
Future<Map<String, EmojiImage>> _renderEntryEmoji(
    List<Entry> entries) async {
  final clusters = <String>{};
  void collect(String text) {
    for (final seg in splitPdfTextClusters(text)) {
      if (seg.kind == PdfTextKind.emoji) clusters.add(seg.text);
    }
  }

  for (final e in entries) {
    collect(e.title);
    collect(e.mood);
    collect(e.tags.join(', '));
    for (final b in e.blocks) {
      if (!b.isImage) collect(b.text);
    }
  }
  final images = <String, EmojiImage>{};
  for (final cluster in clusters) {
    final img = await renderEmojiImage(cluster);
    if (img != null) images[cluster] = img;
  }
  return images;
}

Future<Uint8List> buildPdfBytes(List<Entry> entries,
    {Directory? docsDirectory}) async {
  final dir = docsDirectory ?? await docsDir();
  final fonts = await _loadPdfFonts();
  final emojiImages = await _renderEntryEmoji(entries);
  final doc = pw.Document(title: 'Private Diary');
  final sorted = [...entries]..sort((a, b) => a.date.compareTo(b.date));

  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  for (final e in sorted) {
    String two(int n) => n.toString().padLeft(2, '0');
    final widgets = <pw.Widget>[
      // Date row: large day number + month/year on the left, mood
      // emoji large at the top-right. No brand header.
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.RichText(
            text: pw.TextSpan(children: [
              pw.TextSpan(
                text: '${e.date.day} ',
                style: const pw.TextStyle(
                    fontSize: 28, color: PdfColors.grey900),
              ),
              pw.TextSpan(
                text: '${months[e.date.month - 1]} ${e.date.year}',
                style: const pw.TextStyle(
                    fontSize: 16, color: PdfColors.grey600),
              ),
              pw.TextSpan(
                text: '  ·  ${two(e.date.hour)}:${two(e.date.minute)}',
                style: const pw.TextStyle(
                    fontSize: 12, color: PdfColors.grey500),
              ),
            ]),
          ),
          pw.Spacer(),
          if (e.mood.isNotEmpty)
            _pdfRich(
              e.mood,
              const pw.TextStyle(fontSize: 28),
              fonts,
              emojiImages,
            ),
        ],
      ),
      pw.Divider(height: 24, thickness: 0.7, color: PdfColors.grey300),
      _pdfRich(
        e.title.isEmpty ? 'Untitled' : e.title,
        const pw.TextStyle(
          fontSize: 20,
          fontWeight: pw.FontWeight.bold,
          height: 1.25,
          color: PdfColors.grey900,
        ),
        fonts,
        emojiImages,
      ),
      if (e.tags.isNotEmpty) ...[
        pw.SizedBox(height: 5),
        _pdfRich(
          e.tags.join('  ·  '),
          const pw.TextStyle(fontSize: 10.5, color: PdfColors.grey500),
          fonts,
          emojiImages,
        ),
      ],
      pw.SizedBox(height: 14),
    ];
    for (final block in e.blocks) {
      if (block.isImage) {
        final f = block.imagePath == null
            ? null
            : File(p.join(dir.path, block.imagePath!));
        if (f != null && await f.exists()) {
          widgets.add(
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 6, bottom: 14),
              child: pw.Center(
                child: pw.ClipRRect(
                  horizontalRadius: 8,
                  verticalRadius: 8,
                  child: pw.Image(
                    pw.MemoryImage(await f.readAsBytes()),
                    // Full content width (A4 595pt - 2x68pt margins),
                    // aspect preserved, capped so a tall portrait photo
                    // cannot swallow the whole page.
                    width: 459,
                    height: 430,
                    fit: pw.BoxFit.contain,
                  ),
                ),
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
            height: 1.4,
            color: PdfColors.grey800,
            fontWeight: pw.FontWeight.bold,
            fontStyle: block.italic ? pw.FontStyle.italic : pw.FontStyle.normal,
          ),
          'quote' => const pw.TextStyle(
            fontSize: 13.5,
            height: 1.8,
            fontStyle: pw.FontStyle.italic,
            color: PdfColors.grey700,
          ),
          _ => pw.TextStyle(
            fontSize: 13.5,
            height: 1.85,
            color: PdfColors.grey700,
            fontWeight: block.bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            fontStyle: block.italic ? pw.FontStyle.italic : pw.FontStyle.normal,
          ),
        };
        final text = _pdfRich(block.text.trim(), style, fonts, emojiImages);
        widgets.add(
          block.style == 'quote'
              ? pw.Container(
                  margin: const pw.EdgeInsets.only(top: 4, bottom: 12),
                  padding: const pw.EdgeInsets.only(left: 14, top: 2, bottom: 2),
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(
                      left: pw.BorderSide(width: 2.5, color: PdfColors.grey400),
                    ),
                  ),
                  child: text,
                )
              : pw.Padding(
                  padding: pw.EdgeInsets.only(
                      top: block.style == 'heading' ? 10 : 0, bottom: 10),
                  child: text,
                ),
        );
      }
    }
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(68, 56, 68, 54),
        theme: fonts.theme,
        // Discreet page numbers only when the export spans multiple
        // pages or entries; a single-entry page stays clean.
        footer: (ctx) => (sorted.length == 1 && ctx.pagesCount == 1)
            ? pw.SizedBox()
            : pw.Align(
                alignment: pw.Alignment.center,
                child: pw.Text(
                  '${ctx.pageNumber} / ${ctx.pagesCount}',
                  style: const pw.TextStyle(
                      fontSize: 9, color: PdfColors.grey500),
                ),
              ),
        build: (_) => widgets,
      ),
    );
  }
  if (sorted.isEmpty) {
    doc.addPage(
      pw.Page(
        theme: fonts.theme,
        build: (_) => pw.Center(child: pw.Text('No entries yet.')),
      ),
    );
  }
  return doc.save();
}
