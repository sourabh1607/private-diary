import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:private_diary/emoji_image.dart';
import 'package:private_diary/models.dart';
import 'package:private_diary/services.dart';

void main() {
  emojiImageTests();
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PDF export embeds fonts and renders emoji entry', () async {
    final dir = await Directory.systemTemp.createTemp('pd_pdf_test');
    addTearDown(() => dir.delete(recursive: true));
    final samplePhoto = File('/tmp/pd-sample/photo.jpg');
    await (await samplePhoto.exists()
            ? samplePhoto
            : File('icons/icon-1024.png'))
        .copy('${dir.path}/photo.jpg');

    final entry = Entry(
      id: 'test1',
      title: 'Best day 💕',
      date: DateTime(2026, 12, 22, 23, 37),
      mood: '🥰',
      tags: ['food 🍜', 'family'],
      blocks: [
        Block.text('I love you so much ❤️❤️❤️'),
        Block.image('photo.jpg'),
        Block.text('आज का दिन बहुत अच्छा था 😊👍🏽', bold: true),
        Block.text('Family time 👨‍👩‍👧‍👦 🇮🇳 1️⃣', style: 'quote'),
      ],
    );

    final bytes = await buildPdfBytes([entry], docsDirectory: dir);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    // Embedded subset fonts make this far larger than a Helvetica PDF.
    expect(bytes.length, greaterThan(40000));
    // Colour emoji PNGs are embedded as images now.
    expect(String.fromCharCodes(bytes), contains('/XObject'));
    await Directory('/tmp/pd-sample').create(recursive: true);
    await File('/tmp/pd-sample/sample.pdf').writeAsBytes(bytes);
  });
}

void emojiImageTests() {
  test('emoji cluster renders to PNG bytes', () async {
    for (final cluster in ['🥰', '❤️', '👨‍👩‍👧‍👦', '🇮🇳', '1️⃣', '👍🏽']) {
      final img = await renderEmojiImage(cluster);
      // Host test engine may have no emoji font: then the tofu guard
      // returns null and PDF export falls back to the monochrome font.
      // On Android the device colour emoji font renders a real PNG.
      if (img == null) continue;
      // PNG magic number.
      expect(img.pngBytes.take(4), [0x89, 0x50, 0x4E, 0x47]);
      expect(img.aspectRatio, greaterThan(0.3));
    }
  });
}
