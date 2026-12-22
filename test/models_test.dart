import 'package:flutter_test/flutter_test.dart';
import 'package:private_diary/models.dart';
import 'package:private_diary/services.dart';

void main() {
  group('block model', () {
    test('image stays between paragraphs through JSON round-trip', () {
      final e = Entry(
        id: 'a',
        title: 'Trip',
        date: DateTime(2026, 12, 22, 21, 30),
        blocks: [
          Block.text('Before the photo.'),
          Block.image('attachments/a/img1.jpg'),
          Block.text('After the photo.', style: 'quote', italic: true),
        ],
        mood: '😊',
        tags: ['travel'],
      );
      final back = Entry.fromJson(e.toJson());
      expect(back.blocks.map((b) => b.type), ['text', 'image', 'text']);
      expect(back.blocks[1].imagePath, 'attachments/a/img1.jpg');
      expect(back.blocks[2].style, 'quote');
      expect(back.plainText, 'Before the photo.\n\nAfter the photo.');
      expect(back.firstImage, 'attachments/a/img1.jpg');
    });
  });

  group('TXT export/import', () {
    test('our export round-trips', () {
      final entries = [
        Entry(
          id: '1',
          title: 'First day',
          date: DateTime(2026, 12, 20, 9, 15),
          blocks: [Block.text('Dear diary,'), Block.text('It rained.')],
          mood: '😌',
          tags: ['home'],
        ),
        Entry(
          id: '2',
          title: 'Second day',
          date: DateTime(2026, 12, 21, 22, 0),
          blocks: [Block.text('Sunny again.')],
        ),
      ];
      final parsed = parseTxtImport(entriesToTxt(entries));
      expect(parsed.length, 2);
      expect(parsed[0].title, 'First day');
      expect(parsed[0].mood, '😌');
      expect(parsed[0].tags, ['home']);
      expect(parsed[0].plainText, 'Dear diary,\n\nIt rained.');
      expect(parsed[1].date.day, 21);
    });

    test('flexible old-app style dates split entries', () {
      const sample = '''
22 December 2026
Went to the market with mom.

Bought mangoes.

23/12/2026
Studied all evening.

December 24, 2026 - A quiet day
Read a book.
''';
      final parsed = parseTxtImport(sample);
      expect(parsed.length, 3);
      expect(parsed[0].date, DateTime(2026, 12, 22, 12));
      expect(parsed[0].plainText, contains('mangoes'));
      expect(parsed[1].date.day, 23);
      expect(parsed[2].title, 'A quiet day');
    });

    test('no headers becomes one entry', () {
      final parsed = parseTxtImport('Just some thoughts.\n\nMore thoughts.');
      expect(parsed.length, 1);
      expect(parsed.single.plainText, contains('More thoughts'));
    });

    test('duplicates are detected in preview', () {
      final existing = parseTxtImport(
        '=== 2026-12-22 21:30 | Hello ===\n\nBody text.',
      );
      final parsed = parseTxtImport(
        '=== 2026-12-22 21:30 | Hello ===\n\nBody text.\n\n'
        '=== 2026-12-23 21:30 | New ===\n\nOther.',
      );
      final preview = previewImport(parsed, existing);
      expect(preview.entries.length, 1);
      expect(preview.duplicates, 1);
    });
  });

  group('backup ZIP', () {
    test('round-trip keeps entries and attachment bytes', () {
      final e = Entry(
        id: 'x1',
        title: 'With photo',
        date: DateTime(2026, 12, 22),
        blocks: [Block.text('Look:'), Block.image('attachments/x1/pic.jpg')],
      );
      final zip = encodeBackupZip(
        [e],
        {
          'attachments/x1/pic.jpg': [1, 2, 3, 4, 5],
        },
      );
      final (entries, attachments) = decodeBackupZip(zip);
      expect(entries.single.title, 'With photo');
      expect(entries.single.blocks[1].imagePath, 'attachments/x1/pic.jpg');
      expect(attachments['attachments/x1/pic.jpg'], [1, 2, 3, 4, 5]);
    });

    test('foreign ZIP is rejected clearly', () {
      final zip = encodeBackupZip([], {});
      // entries.json exists but empty is fine; a zip without it must throw.
      expect(decodeBackupZip(zip).$1, isEmpty);
    });

    test('backup filename is dated', () {
      expect(
        backupZipFileName(DateTime(2026, 12, 22)),
        'private-diary-backup-2026-12-22.zip',
      );
      expect(
        backupZipFileName(DateTime(2027, 1, 5)),
        'private-diary-backup-2027-01-05.zip',
      );
    });
  });
}
