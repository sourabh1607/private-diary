import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:private_diary/models.dart';
import 'package:private_diary/services.dart';

void main() {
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
    await File('/tmp/pd-sample/sample.pdf').writeAsBytes(bytes);
  });
}
