import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// A colour emoji cluster rendered to PNG by Flutter's own text engine.
///
/// On Android the engine paints emoji with the device colour emoji font
/// (Noto Color Emoji, the same artwork Gboard shows), so embedding these
/// PNGs in the PDF gives proper coloured emoji — something no embedded
/// PDF font can do, since package:pdf cannot use colour (CBDT/COLR)
/// fonts. The whole grapheme cluster is painted at once, so ZWJ
/// sequences, skin tones, flags and keycaps render exactly as the
/// device renders them.
class EmojiImage {
  const EmojiImage(this.pngBytes, this.aspectRatio);

  final Uint8List pngBytes;

  /// width / height of the rendered image (flags and ZWJ families are
  /// wider than a single emoji).
  final double aspectRatio;
}

final _cache = <String, Future<EmojiImage?>>{};

/// Render [cluster] (one emoji grapheme cluster) to a transparent PNG.
/// Cached per cluster; returns null if rendering fails, so callers can
/// fall back to the monochrome emoji font.
Future<EmojiImage?> renderEmojiImage(String cluster) =>
    _cache.putIfAbsent(cluster, () async {
      final img = await _render(cluster);
      if (img == null) return null;
      // If the device has no glyph for this cluster, the engine paints
      // the .notdef tofu box. Detect that by comparing against a
      // noncharacter that can never have a glyph, and fall back to the
      // monochrome emoji font instead of embedding a box.
      final notdef = await _notdefReference();
      if (notdef != null && _bytesEqual(img.pngBytes, notdef)) return null;
      return img;
    });

Future<Uint8List?>? _notdefCache;
Future<Uint8List?> _notdefReference() =>
    _notdefCache ??= _render('\u{10FFFE}').then((img) => img?.pngBytes);

bool _bytesEqual(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Future<EmojiImage?> _render(String cluster) async {
  try {
    const fontSize = 128.0;
    const pad = 10.0; // glyphs can paint slightly outside their advance
    final painter = TextPainter(
      text: TextSpan(
        text: cluster,
        style: const TextStyle(fontSize: fontSize, height: 1.0),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = (painter.width + pad * 2).ceil();
    final height = (painter.height + pad * 2).ceil();
    if (width <= 0 || height <= 0) return null;

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    painter.paint(canvas, const Offset(pad, pad));
    final image = await recorder.endRecording().toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null || data.lengthInBytes == 0) return null;
    return EmojiImage(data.buffer.asUint8List(), width / height);
  } catch (_) {
    return null;
  }
}
