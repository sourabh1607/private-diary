import 'dart:convert';
import 'dart:math';

/// One ordered block in an entry: either text or an image.
/// Photos sit between paragraphs because blocks keep their exact sequence.
class Block {
  Block.text(
    this.text, {
    this.style = 'normal', // normal | heading | quote
    this.bold = false,
    this.italic = false,
  }) : type = 'text',
       imagePath = null;

  Block.image(this.imagePath)
    : type = 'image',
      text = '',
      style = 'normal',
      bold = false,
      italic = false;

  Block._(
    this.type,
    this.text,
    this.style,
    this.bold,
    this.italic,
    this.imagePath,
  );

  final String type; // text | image
  String text;
  String style;
  bool bold;
  bool italic;

  /// Relative path inside app documents, e.g. `attachments/<entryId>/img1.jpg`
  String? imagePath;

  bool get isImage => type == 'image';

  Map<String, dynamic> toJson() => {
    'type': type,
    if (type == 'text') ...{
      'text': text,
      'style': style,
      'bold': bold,
      'italic': italic,
    },
    if (type == 'image') 'imagePath': imagePath,
  };

  factory Block.fromJson(Map<String, dynamic> j) => Block._(
    j['type'] as String? ?? 'text',
    j['text'] as String? ?? '',
    j['style'] as String? ?? 'normal',
    j['bold'] as bool? ?? false,
    j['italic'] as bool? ?? false,
    j['imagePath'] as String?,
  );

  Block copy() => Block.fromJson(toJson());
}

const moods = [
  '😊',
  '😄',
  '🥰',
  '😌',
  '😐',
  '😔',
  '😢',
  '😠',
  '😴',
  '🤒',
  '🎉',
  '💭',
];

class Entry {
  Entry({
    required this.id,
    required this.title,
    required this.date,
    required this.blocks,
    this.mood = '',
    List<String>? tags,
    this.favourite = false,
    this.pinned = false,
    this.archived = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.deletedAt,
  }) : tags = tags ?? [],
       createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  final String id;
  String title;
  DateTime date;
  List<Block> blocks;
  String mood;
  List<String> tags;
  bool favourite;
  bool pinned;
  bool archived;
  DateTime createdAt;
  DateTime updatedAt;
  DateTime? deletedAt;

  String get plainText => blocks
      .where((b) => !b.isImage)
      .map((b) => b.text.trim())
      .where((t) => t.isNotEmpty)
      .join('\n\n');

  String get snippet {
    final t = plainText.replaceAll('\n', ' ');
    return t.length > 140 ? '${t.substring(0, 140)}…' : t;
  }

  String? get firstImage {
    for (final b in blocks) {
      if (b.isImage && b.imagePath != null) return b.imagePath;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'date': date.toIso8601String(),
    'blocks': blocks.map((b) => b.toJson()).toList(),
    'mood': mood,
    'tags': tags,
    'favourite': favourite,
    'pinned': pinned,
    'archived': archived,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'deletedAt': deletedAt?.toIso8601String(),
  };

  factory Entry.fromJson(Map<String, dynamic> j) => Entry(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    date: DateTime.parse(j['date'] as String),
    blocks: (j['blocks'] as List? ?? [])
        .map((b) => Block.fromJson(Map<String, dynamic>.from(b as Map)))
        .toList(),
    mood: j['mood'] as String? ?? '',
    tags: (j['tags'] as List? ?? []).map((t) => '$t').toList(),
    favourite: j['favourite'] as bool? ?? false,
    pinned: j['pinned'] as bool? ?? false,
    archived: j['archived'] as bool? ?? false,
    createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
    updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
    deletedAt: DateTime.tryParse(j['deletedAt'] as String? ?? ''),
  );

  Entry copy() =>
      Entry.fromJson(jsonDecode(jsonEncode(toJson())) as Map<String, dynamic>);
}

String newId() {
  final r = Random.secure();
  final rand = List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join();
  return '${DateTime.now().millisecondsSinceEpoch.toRadixString(16)}-$rand';
}

String two(int n) => n.toString().padLeft(2, '0');

const monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String fmtDate(DateTime d) => '${d.day} ${monthNames[d.month - 1]} ${d.year}';

String fmtDateTime(DateTime d) =>
    '${fmtDate(d)}, ${two(d.hour)}:${two(d.minute)}';

String fmtIsoDate(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

/// TXT export of one entry. The header format is also what our importer
/// understands perfectly, so export -> import round-trips.
String entryToTxt(Entry e) {
  final b = StringBuffer();
  b.writeln(
    '=== ${fmtIsoDate(e.date)} ${two(e.date.hour)}:${two(e.date.minute)} | ${e.title} ===',
  );
  if (e.mood.isNotEmpty) b.writeln('Mood: ${e.mood}');
  if (e.tags.isNotEmpty) b.writeln('Tags: ${e.tags.join(', ')}');
  b.writeln();
  for (final block in e.blocks) {
    if (block.isImage) {
      final name = (block.imagePath ?? '').split('/').last;
      b.writeln('[Image: $name]');
    } else if (block.text.trim().isNotEmpty) {
      b.writeln(block.text.trim());
    }
    b.writeln();
  }
  return b.toString().trimRight();
}

String entriesToTxt(List<Entry> entries) =>
    entries.map(entryToTxt).join('\n\n---\n\n');

class ImportPreview {
  ImportPreview(this.entries, this.duplicates);
  final List<Entry> entries; // new entries that would be imported
  final int duplicates; // skipped because already present
  DateTime? get from => entries.isEmpty
      ? null
      : entries.map((e) => e.date).reduce((a, b) => a.isBefore(b) ? a : b);
  DateTime? get to => entries.isEmpty
      ? null
      : entries.map((e) => e.date).reduce((a, b) => a.isAfter(b) ? a : b);
}

String _dupKey(Entry e) =>
    '${fmtIsoDate(e.date)}|${e.title.trim().toLowerCase()}|${e.plainText.trim().toLowerCase()}';

ImportPreview previewImport(List<Entry> parsed, List<Entry> existing) {
  final seen = existing.map(_dupKey).toSet();
  final fresh = <Entry>[];
  var dups = 0;
  for (final e in parsed) {
    if (seen.contains(_dupKey(e))) {
      dups++;
    } else {
      seen.add(_dupKey(e));
      fresh.add(e);
    }
  }
  return ImportPreview(fresh, dups);
}

final _monthLookup = {
  for (var i = 0; i < monthNames.length; i++)
    monthNames[i].toLowerCase(): i + 1,
  'january': 1,
  'february': 2,
  'march': 3,
  'april': 4,
  'june': 6,
  'july': 7,
  'august': 8,
  'september': 9,
  'october': 10,
  'november': 11,
  'december': 12,
};

/// Try to read a line as an entry header. Returns (date, title) or null.
/// Handles our own export plus common diary-export shapes:
///   === 2026-12-22 21:30 | Title ===
///   2026-12-22  Title        22/12/2026        22 Dec 2026
///   December 22, 2026        Tue, 22 December 2026 - Title
(DateTime, String)? parseHeaderLine(String raw) {
  var line = raw.trim();
  if (line.isEmpty || line.length > 120) return null;
  line = line.replaceAll(RegExp(r'^[=#*\-\s]+|[=#*\s]+$'), '').trim();
  // Drop a leading weekday.
  line = line.replaceFirst(
    RegExp(
      r'^(monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tue|tues|wed|thu|thur|fri|sat|sun)[.,]?\s+',
      caseSensitive: false,
    ),
    '',
  );

  DateTime? date;
  var rest = '';

  var m = RegExp(
    r'^(\d{4})-(\d{1,2})-(\d{1,2})(?:[ T](\d{1,2}):(\d{2}))?\s*(.*)$',
  ).firstMatch(line);
  if (m != null) {
    date = DateTime(
      int.parse(m[1]!),
      int.parse(m[2]!),
      int.parse(m[3]!),
      int.parse(m[4] ?? '12'),
      int.parse(m[5] ?? '0'),
    );
    rest = m[6] ?? '';
  } else if ((m = RegExp(
        r'^(\d{1,2})[/.](\d{1,2})[/.](\d{4})(?:\s+(\d{1,2}):(\d{2}))?\s*(.*)$',
      ).firstMatch(line)) !=
      null) {
    // Day-first, as used in India.
    date = DateTime(
      int.parse(m![3]!),
      int.parse(m[2]!),
      int.parse(m[1]!),
      int.parse(m[4] ?? '12'),
      int.parse(m[5] ?? '0'),
    );
    rest = m[6] ?? '';
  } else if ((m = RegExp(
        r'^(\d{1,2})\s+([A-Za-z]+)\s+(\d{4})(?:\s+(\d{1,2}):(\d{2}))?\s*(.*)$',
      ).firstMatch(line)) !=
      null) {
    final mon = _monthLookup[m![2]!.toLowerCase()];
    if (mon == null) return null;
    date = DateTime(
      int.parse(m[3]!),
      mon,
      int.parse(m[1]!),
      int.parse(m[4] ?? '12'),
      int.parse(m[5] ?? '0'),
    );
    rest = m[6] ?? '';
  } else if ((m = RegExp(
        r'^([A-Za-z]+)\s+(\d{1,2}),?\s+(\d{4})(?:\s+(\d{1,2}):(\d{2}))?\s*(.*)$',
      ).firstMatch(line)) !=
      null) {
    final mon = _monthLookup[m![1]!.toLowerCase()];
    if (mon == null) return null;
    date = DateTime(
      int.parse(m[3]!),
      mon,
      int.parse(m[2]!),
      int.parse(m[4] ?? '12'),
      int.parse(m[5] ?? '0'),
    );
    rest = m[6] ?? '';
  } else {
    return null;
  }

  if (date.year < 1990 || date.year > 2100) return null;
  var title = rest.trim().replaceFirst(RegExp(r'^[|\-–—:]\s*'), '').trim();
  if (title.length > 90) return null; // probably body text, not a header
  return (date, title);
}

/// Split a TXT export (ours or the old app's) into entries.
/// Paragraphs become text blocks; [Image: name] lines are kept as a note
/// because a TXT export carries no image data.
List<Entry> parseTxtImport(String content) {
  final lines = content.replaceAll('\r\n', '\n').split('\n');
  final entries = <Entry>[];
  DateTime? curDate;
  var curTitle = '';
  var curMood = '';
  var curTags = <String>[];
  var paragraphs = <String>[];
  var buf = <String>[];

  void flushParagraph() {
    final p = buf.join('\n').trim();
    if (p.isNotEmpty) paragraphs.add(p);
    buf = [];
  }

  void flushEntry() {
    flushParagraph();
    if (curDate == null && paragraphs.isEmpty) return;
    final blocks = paragraphs.map((p) => Block.text(p)).toList();
    var title = curTitle;
    if (title.isEmpty) {
      title = paragraphs.isNotEmpty
          ? (paragraphs.first.length > 60
                ? '${paragraphs.first.substring(0, 60)}…'
                : paragraphs.first)
          : 'Untitled';
    }
    entries.add(
      Entry(
        id: newId(),
        title: title,
        date: curDate ?? DateTime.now(),
        blocks: blocks.isEmpty ? [Block.text('')] : blocks,
        mood: curMood,
        tags: curTags,
      ),
    );
    paragraphs = [];
    curMood = '';
    curTags = [];
    curTitle = '';
  }

  for (final raw in lines) {
    final line = raw.trimRight();
    final header = parseHeaderLine(line);
    if (header != null) {
      flushEntry();
      curDate = header.$1;
      curTitle = header.$2;
      continue;
    }
    final t = line.trim();
    if (t == '---' || t == '***' || t == '===') {
      flushParagraph();
      continue;
    }
    if (curDate != null && paragraphs.isEmpty && buf.isEmpty) {
      final moodM = RegExp(
        r'^mood\s*[:\-]\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(t);
      if (moodM != null) {
        curMood = moodM[1]!.trim();
        continue;
      }
      final tagM = RegExp(
        r'^tags?\s*[:\-]\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(t);
      if (tagM != null) {
        curTags = tagM[1]!
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
        continue;
      }
    }
    if (t.isEmpty) {
      flushParagraph();
    } else {
      buf.add(line);
    }
  }
  flushEntry();
  return entries
      .where((e) => e.plainText.trim().isNotEmpty || e.title != 'Untitled')
      .toList();
}
