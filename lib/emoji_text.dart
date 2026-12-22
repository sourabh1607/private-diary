/// Splits user text into runs that need different PDF fonts.
///
/// package:pdf embeds one font per text span, and no single open font
/// covers Latin text, Devanagari, and emoji. This splitter keeps emoji
/// grapheme clusters (ZWJ sequences, skin tones, flags, keycaps,
/// variation selectors) together so each cluster can be rendered with
/// the emoji font while everything else uses the text fonts.
enum PdfTextKind { normal, devanagari, emoji }

class PdfTextSegment {
  const PdfTextSegment(this.text, this.kind);
  final String text;
  final PdfTextKind kind;

  @override
  bool operator ==(Object other) =>
      other is PdfTextSegment && other.text == text && other.kind == kind;

  @override
  int get hashCode => Object.hash(text, kind);

  @override
  String toString() => 'PdfTextSegment($kind, "$text")';
}

bool _isRegionalIndicator(int r) => r >= 0x1F1E6 && r <= 0x1F1FF;
bool _isSkinTone(int r) => r >= 0x1F3FB && r <= 0x1F3FF;
bool _isDevanagari(int r) =>
    (r >= 0x0900 && r <= 0x097F) || (r >= 0xA8E0 && r <= 0xA8FF);

/// Code points that are emoji by default (Emoji_Presentation), plus the
/// common text-presentation symbols that become emoji with U+FE0F.
bool _isEmojiBase(int r) {
  if (r >= 0x1F000 && r <= 0x1FAFF) return true; // pictographs, emoticons…
  if (r >= 0x2600 && r <= 0x27BF) return true; // misc symbols + dingbats
  if (r >= 0x2300 && r <= 0x23FF) {
    // ⌚ ⏰ ⏳ ⌨ ⏏ ⏩–⏺ etc. (not the whole technical block)
    return r == 0x231A ||
        r == 0x231B ||
        r == 0x2328 ||
        r == 0x23CF ||
        (r >= 0x23E9 && r <= 0x23F3) ||
        (r >= 0x23F8 && r <= 0x23FA);
  }
  return const {
    0x203C, 0x2049, 0x2122, 0x2139, 0x2194, 0x2195, 0x2196, 0x2197,
    0x2198, 0x2199, 0x21A9, 0x21AA, 0x24C2, 0x25AA, 0x25AB, 0x25B6,
    0x25C0, 0x25FB, 0x25FC, 0x25FD, 0x25FE, 0x2934, 0x2935, 0x2B05,
    0x2B06, 0x2B07, 0x2B1B, 0x2B1C, 0x2B50, 0x2B55, 0x3030, 0x303D,
    0x3297, 0x3299,
  }.contains(r);
}

bool _isKeycapBase(int r) =>
    r == 0x23 || r == 0x2A || (r >= 0x30 && r <= 0x39); // # * 0-9

bool _isCombining(int r) =>
    (r >= 0x0300 && r <= 0x036F) || // combining diacriticals
    (r >= 0x1AB0 && r <= 0x1AFF) ||
    (r >= 0x1DC0 && r <= 0x1DFF) ||
    (r >= 0x20D0 && r <= 0x20FF) || // includes keycap U+20E3
    (r >= 0xFE20 && r <= 0xFE2F);

const _zwj = 0x200D;
const _vs16 = 0xFE0F;
const _vs15 = 0xFE0E;

/// Splits [input] into merged runs of normal / Devanagari / emoji text.
List<PdfTextSegment> splitPdfText(String input) => _split(input, true);

/// Like [splitPdfText] but every emoji segment is a single grapheme
/// cluster (ZWJ sequence, flag, keycap…), so each can be rendered to
/// its own image and lines can wrap between adjacent emoji.
List<PdfTextSegment> splitPdfTextClusters(String input) =>
    _split(input, false);

List<PdfTextSegment> _split(String input, bool mergeEmoji) {
  final runes = input.runes.toList();
  final segments = <PdfTextSegment>[];

  void add(List<int> cluster, PdfTextKind kind) {
    if (cluster.isEmpty) return;
    final text = String.fromCharCodes(cluster);
    if (segments.isNotEmpty &&
        segments.last.kind == kind &&
        (mergeEmoji || kind != PdfTextKind.emoji)) {
      segments[segments.length - 1] =
          PdfTextSegment(segments.last.text + text, kind);
    } else {
      segments.add(PdfTextSegment(text, kind));
    }
  }

  var i = 0;
  while (i < runes.length) {
    final r = runes[i];

    // Flag: pair of regional indicators.
    if (_isRegionalIndicator(r)) {
      final cluster = [r];
      i++;
      if (i < runes.length && _isRegionalIndicator(runes[i])) {
        cluster.add(runes[i]);
        i++;
      }
      add(cluster, PdfTextKind.emoji);
      continue;
    }

    // Keycap sequence: [#*0-9] FE0F? 20E3
    if (_isKeycapBase(r)) {
      var j = i + 1;
      if (j < runes.length && runes[j] == _vs16) j++;
      if (j < runes.length && runes[j] == 0x20E3) {
        add(runes.sublist(i, j + 1), PdfTextKind.emoji);
        i = j + 1;
        continue;
      }
    }

    if (_isEmojiBase(r)) {
      final cluster = <int>[];
      // One emoji unit, then any ZWJ-joined units (family, professions…).
      while (true) {
        cluster.add(runes[i]);
        i++;
        // Variation selector + skin tone modifiers.
        while (i < runes.length &&
            (runes[i] == _vs16 || runes[i] == _vs15 || _isSkinTone(runes[i]))) {
          cluster.add(runes[i]);
          i++;
        }
        // Tag characters (subdivision flags).
        while (i < runes.length && runes[i] >= 0xE0020 && runes[i] <= 0xE007F) {
          cluster.add(runes[i]);
          i++;
        }
        if (i + 1 < runes.length &&
            runes[i] == _zwj &&
            _isEmojiBase(runes[i + 1])) {
          cluster.add(runes[i]); // ZWJ
          i++;
          continue;
        }
        break;
      }
      add(cluster, PdfTextKind.emoji);
      continue;
    }

    // Devanagari run (letters + their combining signs stay together).
    if (_isDevanagari(r)) {
      final cluster = <int>[];
      while (i < runes.length &&
          (_isDevanagari(runes[i]) ||
              _isCombining(runes[i]) ||
              // Keep spaces between Devanagari words in the same run.
              (runes[i] == 0x20 &&
                  i + 1 < runes.length &&
                  _isDevanagari(runes[i + 1])))) {
        cluster.add(runes[i]);
        i++;
      }
      add(cluster, PdfTextKind.devanagari);
      continue;
    }

    // Ordinary text run: stop before emoji/Devanagari/keycap starts.
    // A symbol followed by VS16 is an emoji presentation, handled above
    // via _isEmojiBase; bare combining marks stay with the text.
    final cluster = <int>[];
    while (i < runes.length) {
      final c = runes[i];
      if (_isEmojiBase(c) || _isDevanagari(c) || _isRegionalIndicator(c)) {
        break;
      }
      if (_isKeycapBase(c)) {
        var j = i + 1;
        if (j < runes.length && runes[j] == _vs16) j++;
        if (j < runes.length && runes[j] == 0x20E3) break;
      }
      cluster.add(c);
      i++;
    }
    add(cluster, PdfTextKind.normal);
  }
  return segments;
}
