import 'package:flutter_test/flutter_test.dart';
import 'package:private_diary/emoji_text.dart';

void main() {
  PdfTextSegment n(String t) => PdfTextSegment(t, PdfTextKind.normal);
  PdfTextSegment e(String t) => PdfTextSegment(t, PdfTextKind.emoji);
  PdfTextSegment d(String t) => PdfTextSegment(t, PdfTextKind.devanagari);

  test('plain text stays one normal segment', () {
    expect(splitPdfText('Dear diary, today was good.'),
        [n('Dear diary, today was good.')]);
  });

  test('emoji at start, middle and end', () {
    expect(splitPdfText('😀 hello'), [e('😀'), n(' hello')]);
    expect(splitPdfText('hello 😀 world'), [n('hello '), e('😀'), n(' world')]);
    expect(splitPdfText('hello 😀'), [n('hello '), e('😀')]);
    expect(splitPdfText('😀😀'), [e('😀😀')]);
  });

  test('heart with variation selector is one emoji cluster', () {
    expect(splitPdfText('I love you ❤️ so much'),
        [n('I love you '), e('❤️'), n(' so much')]);
  });

  test('ZWJ family stays one cluster', () {
    const family = '👨‍👩‍👧‍👦';
    expect(splitPdfText('family $family day'),
        [n('family '), e(family), n(' day')]);
  });

  test('skin tone modifier stays attached', () {
    expect(splitPdfText('👍🏽 done'), [e('👍🏽'), n(' done')]);
  });

  test('flag pair is one cluster', () {
    expect(splitPdfText('🇮🇳 India'), [e('🇮🇳'), n(' India')]);
  });

  test('keycap sequence is emoji, plain digits are not', () {
    expect(splitPdfText('1️⃣ first'), [e('1️⃣'), n(' first')]);
    expect(splitPdfText('room 101'), [n('room 101')]);
  });

  test('Hindi text is Devanagari, not emoji', () {
    expect(splitPdfText('आज का दिन अच्छा था 😊'),
        [d('आज का दिन अच्छा था'), n(' '), e('😊')]);
  });

  test('mixed title like the bug report', () {
    expect(splitPdfText('Loml 💕'), [n('Loml '), e('💕')]);
  });

  test('empty string', () {
    expect(splitPdfText(''), isEmpty);
  });

  test('clusters: adjacent emoji are separate segments', () {
    expect(splitPdfTextClusters('❤️❤️❤️ done'),
        [e('❤️'), e('❤️'), e('❤️'), n(' done')]);
    expect(splitPdfTextClusters('a👍🏽🇮🇳1️⃣b'),
        [n('a'), e('👍🏽'), e('🇮🇳'), e('1️⃣'), n('b')]);
  });

  test('clusters: ZWJ family remains a single segment', () {
    const family = '👨‍👩‍👧‍👦';
    expect(splitPdfTextClusters('$family$family'), [e(family), e(family)]);
  });
}
