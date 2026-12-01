import 'dart:async';
import 'dart:convert';

import '../models/channel.dart';

sealed class XmltvItem {
  const XmltvItem();
}

final class XmltvChannel extends XmltvItem {
  const XmltvChannel({
    required this.id,
    required this.displayNames,
    this.iconUrl,
  });

  final String id;
  final List<String> displayNames;
  final Uri? iconUrl;

  /// The first display name, or the id when the guide gives none.
  String get displayName => displayNames.isEmpty ? id : displayNames.first;

  @override
  String toString() => 'XmltvChannel($id, $displayNames)';
}

final class XmltvProgramme extends XmltvItem {
  const XmltvProgramme(this.programme);

  final Programme programme;

  @override
  String toString() => programme.toString();
}

/// Streaming XMLTV parser.
///
/// Guides are often hundreds of megabytes, so the document is never built in
/// memory: elements are emitted as the bytes arrive, and programmes outside
/// the optional [from]/[to] window are dropped early.
/// Decompress `.gz` files before handing the stream over.
class XmltvParser {
  const XmltvParser({
    this.from,
    this.to,
    this.onComplete,
    this.wanted,
    this.around,
    this.aroundSpan = const Duration(hours: 12),
  });

  /// Programmes ending before this instant are skipped.
  final DateTime? from;

  /// Programmes starting after this instant are skipped.
  final DateTime? to;

  /// Called when the document's closing `</tv>` has been read: the guide
  /// arrived whole, not cut short somewhere.
  final void Function()? onComplete;

  /// Asked once per `<channel>`: whether its programmes are wanted. Free
  /// guides list thousands of channels a user has a few hundred of; the
  /// programmes of the others are skipped at their start tag, unless they
  /// air within [aroundSpan] of [around] (what is on around now still
  /// tells a guide's channels apart and lines guides up). Programmes of
  /// channels the guide never announced are kept. `null` keeps everything.
  final bool Function(XmltvChannel channel)? wanted;
  final DateTime? around;
  final Duration aroundSpan;

  Stream<XmltvItem> parseBytes(Stream<List<int>> bytes) =>
      parseBytesBatches(bytes).expand((items) => items);

  Stream<XmltvItem> parse(Stream<String> chunks) =>
      parseBatches(chunks).expand((items) => items);

  /// [parseBytes], with the items of each chunk read handed over together:
  /// a big guide has a million of them, and passing each down a stream on
  /// its own costs more than reading it.
  Stream<List<XmltvItem>> parseBytesBatches(Stream<List<int>> bytes) =>
      // A stray byte that isn't UTF-8 (some free guides have a few) must
      // not lose the whole guide.
      parseBatches(const Utf8Decoder(allowMalformed: true).bind(bytes));

  /// [parse], with the items of each chunk handed over together.
  Stream<List<XmltvItem>> parseBatches(Stream<String> chunks) async* {
    final b = _Builder(from, to)
      ..wanted = wanted
      ..bandFrom = around?.subtract(aroundSpan)
      ..bandTo = around?.add(aroundSpan);
    final scanner = _Scanner(b);
    await for (final chunk in chunks) {
      final items = scanner.add(chunk);
      if (items.isNotEmpty) yield items;
      // What came before broken XML is kept; the rest isn't read.
      if (scanner.error case final e?) throw e;
    }
    final items = scanner.close();
    if (items.isNotEmpty) yield items;
    if (scanner.error case final e?) throw e;
    if (scanner.whole) onComplete?.call();
  }
}

// The element names the builder tells apart; any other is [_other].
const _other = 0,
    _tv = 1,
    _channel = 2,
    _programme = 3,
    _icon = 4,
    _displayName = 5,
    _title = 6,
    _desc = 7,
    _category = 8,
    _episodeNum = 9;

/// Reads XML text as it arrives and tells the [_Builder] about the
/// elements and text it is made of.
///
/// Written by hand for speed: a general XML tokenizer made the events of
/// every tag and text of a guide, most of them thrown away at once, and
/// took most of the time of a sync. This one reads the same grammar as
/// package:xml's event parser did (so a guide reads the same, and the
/// same broken XML is refused), but only makes strings of what the builder
/// keeps: the attributes it asks for and the text of the elements it
/// captures. Comments, processing instructions, the XML declaration and
/// the DOCTYPE are read past.
///
/// Whatever can't be read yet (a tag cut in two by the chunks) waits for
/// the next chunk. XML that can never be read (a `<` that starts nothing)
/// stops the guide with a [FormatException] in [error], as does a document
/// that ends in the middle of a tag; what came before it is kept.
class _Scanner {
  _Scanner(this.b);

  final _Builder b;

  /// The end of the text read so far that is not yet understood.
  String _carry = '';

  /// Whether `</tv>` was read: the guide arrived whole.
  bool whole = false;

  List<XmltvItem> _out = [];

  /// Why reading stopped, when the XML couldn't be read.
  FormatException? error;

  /// The text being read, and the attributes of the last start tag as
  /// four offsets each into it: name start and end, value start and end.
  String _s = '';
  final _attrs = <int>[];

  List<XmltvItem> add(String chunk) {
    if (error != null) return const [];
    final s = _carry.isEmpty ? chunk : _carry + chunk;
    final at = _scan(s, false);
    _carry = at < s.length ? s.substring(at) : '';
    return _take();
  }

  List<XmltvItem> close() {
    if (error == null && _carry.isNotEmpty) {
      final s = _carry;
      _carry = '';
      final at = _scan(s, true);
      if (at < s.length) {
        error ??= FormatException('XML cut short', _excerpt(s, at));
      }
    }
    return _take();
  }

  List<XmltvItem> _take() {
    final out = _out;
    if (out.isNotEmpty) _out = [];
    return out;
  }

  static String _excerpt(String s, int at) =>
      s.substring(at, at + 40 < s.length ? at + 40 : s.length);

  /// The value of the attribute [name] of the start tag being read (the
  /// first one, if it's there twice), with its entities decoded.
  String? attr(String name) {
    final s = _s, a = _attrs;
    for (var k = 0; k < a.length; k += 4) {
      if (a[k + 1] - a[k] == name.length && s.startsWith(name, a[k])) {
        return _decode(s.substring(a[k + 2], a[k + 3]));
      }
    }
    return null;
  }

  /// Reads [s] from the start, and returns how far: the rest waits for
  /// more text, unless it's the [last] of it.
  int _scan(String s, bool last) {
    _s = s;
    final n = s.length;
    var i = 0;
    while (i < n) {
      if (s.codeUnitAt(i) != 0x3c) {
        // Text, up to the next tag. Only the text of captured elements is
        // kept, so the rest needs no string.
        final j = s.indexOf('<', i);
        if (j < 0) {
          // It may go on in the next chunk: kept whole, so an entity cut
          // in two still reads as one.
          if (b.capturing == _none) return n;
          if (!last) return i;
          b.addText(_decode(s.substring(i)));
          return n;
        }
        if (b.capturing != _none) b.addText(_decode(s.substring(i, j)));
        i = j;
        continue;
      }
      final end = _markup(s, i, last);
      if (end == _needMore) return i;
      if (end == _bad) {
        error = FormatException('Unreadable XML', _excerpt(s, i));
        return n;
      }
      i = end;
    }
    return n;
  }

  /// Reads the markup at [i] (a `<`) and returns where it ends, or
  /// [_needMore] or [_bad].
  int _markup(String s, int i, bool last) {
    final n = s.length;
    if (i + 1 >= n) return _needMore;
    switch (s.codeUnitAt(i + 1)) {
      case 0x2f: // </
        return _endTag(s, i);
      case 0x21: // <!
        if (s.startsWith('<!--', i)) return _comment(s, i);
        if (s.startsWith('<![CDATA[', i)) {
          final close = s.indexOf(']]>', i + 9);
          if (close < 0) return _needMore;
          if (b.capturing != _none) b.addText(s.substring(i + 9, close));
          return close + 3;
        }
        if (s.startsWith('<!DOCTYPE', i)) return _doctype(s, i, last);
        return _isPrefix(s, i, const ['<!--', '<![CDATA[', '<!DOCTYPE'])
            ? _needMore
            : _bad;
      case 0x3f: // <?
        if (s.startsWith('<?xml', i)) {
          final end = _declaration(s, i);
          if (end != _bad) return end;
        } else if (_isPrefix(s, i, const ['<?xml'])) {
          return _needMore;
        }
        return _processing(s, i);
      default:
        return _startTag(s, i);
    }
  }

  /// Whether the text from [i] to the end of [s] is the start of one of
  /// [tokens], cut short by the chunk.
  static bool _isPrefix(String s, int i, List<String> tokens) {
    final rest = s.length - i;
    for (final t in tokens) {
      if (rest < t.length && t.startsWith(s.substring(i))) return true;
    }
    return false;
  }

  int _startTag(String s, int i) {
    final n = s.length;
    final nameEnd = _name(s, i + 1);
    if (nameEnd < 0) return nameEnd;
    final a = _attrs..clear();
    var p = nameEnd;
    // Attributes: (space name (space? = space? value)?)*. A name with no
    // value, or a value that doesn't read, gives ''.
    for (;;) {
      var q = p;
      while (q < n && _isXmlSpace(s.codeUnitAt(q))) {
        q++;
      }
      if (q == n) return _needMore;
      if (q == p) break;
      final an = _name(s, q);
      if (an == _needMore) return _needMore;
      if (an == _bad) break;
      var vs = an, ve = an, next = an;
      var t = an;
      while (t < n && _isXmlSpace(s.codeUnitAt(t))) {
        t++;
      }
      if (t == n) return _needMore;
      if (s.codeUnitAt(t) == 0x3d) {
        t++;
        while (t < n && _isXmlSpace(s.codeUnitAt(t))) {
          t++;
        }
        if (t == n) return _needMore;
        final c = s.codeUnitAt(t);
        if (c == 0x22 || c == 0x27) {
          final close = s.indexOf(c == 0x22 ? '"' : "'", t + 1);
          if (close < 0) return _needMore;
          vs = t + 1;
          ve = close;
          next = close + 1;
        } else {
          final v = _name(s, t);
          if (v == _needMore) return _needMore;
          if (v >= 0) {
            vs = t;
            ve = next = v;
          }
        }
      }
      a
        ..add(q)
        ..add(an)
        ..add(vs)
        ..add(ve);
      p = next;
    }
    while (p < n && _isXmlSpace(s.codeUnitAt(p))) {
      p++;
    }
    if (p == n) return _needMore;
    final bool selfClosing;
    switch (s.codeUnitAt(p)) {
      case 0x3e:
        selfClosing = false;
        p++;
      case 0x2f:
        if (p + 1 == n) return _needMore;
        if (s.codeUnitAt(p + 1) != 0x3e) return _bad;
        selfClosing = true;
        p += 2;
      default:
        return _bad;
    }
    b.startTag(_nameId(s, i + 1, nameEnd), selfClosing, this);
    return p;
  }

  int _endTag(String s, int i) {
    final n = s.length;
    final nameEnd = _name(s, i + 2);
    if (nameEnd < 0) return nameEnd;
    var p = nameEnd;
    while (p < n && _isXmlSpace(s.codeUnitAt(p))) {
      p++;
    }
    if (p == n) return _needMore;
    if (s.codeUnitAt(p) != 0x3e) return _bad;
    final name = _nameId(s, i + 2, nameEnd);
    if (name == _tv) whole = true;
    final item = b.endTag(name);
    if (item != null) _out.add(item);
    return p + 1;
  }

  static int _comment(String s, int i) {
    final close = s.indexOf('-->', i + 4);
    return close < 0 ? _needMore : close + 3;
  }

  /// `<?xml` attributes `?>`.
  int _declaration(String s, int i) {
    final n = s.length;
    var p = i + 5;
    for (;;) {
      var q = p;
      while (q < n && _isXmlSpace(s.codeUnitAt(q))) {
        q++;
      }
      if (q == n) return _needMore;
      if (q == p) break;
      final an = _name(s, q);
      if (an == _needMore) return _needMore;
      if (an == _bad) break;
      final v = _assignment(s, an);
      if (v == _needMore) return _needMore;
      p = v;
    }
    while (p < n && _isXmlSpace(s.codeUnitAt(p))) {
      p++;
    }
    if (p + 1 >= n) return _needMore;
    return s.startsWith('?>', p) ? p + 2 : _bad;
  }

  /// `<?` name (space anything)? `?>`.
  static int _processing(String s, int i) {
    final n = s.length;
    final nameEnd = _name(s, i + 2);
    if (nameEnd < 0) return nameEnd;
    if (nameEnd + 1 >= n) return _needMore;
    if (s.startsWith('?>', nameEnd)) return nameEnd + 2;
    if (!_isXmlSpace(s.codeUnitAt(nameEnd))) return _bad;
    final close = s.indexOf('?>', nameEnd + 1);
    return close < 0 ? _needMore : close + 2;
  }

  /// After an attribute's name at [p]: where its value ends, or [p] when
  /// it has none that reads.
  static int _assignment(String s, int p) {
    final n = s.length;
    var t = p;
    while (t < n && _isXmlSpace(s.codeUnitAt(t))) {
      t++;
    }
    if (t == n) return _needMore;
    if (s.codeUnitAt(t) != 0x3d) return p;
    t++;
    while (t < n && _isXmlSpace(s.codeUnitAt(t))) {
      t++;
    }
    final v = _value(s, t);
    if (v == _needMore) return _needMore;
    return v == _bad ? p : v;
  }

  /// A quoted or bare attribute value at [t]: where it ends.
  static int _value(String s, int t) {
    if (t >= s.length) return _needMore;
    final c = s.codeUnitAt(t);
    if (c == 0x22 || c == 0x27) {
      final close = s.indexOf(c == 0x22 ? '"' : "'", t + 1);
      return close < 0 ? _needMore : close + 1;
    }
    return _name(s, t);
  }

  /// `<!DOCTYPE` space name (space external id)? space? ([ subset ])?
  /// space? `>`.
  static int _doctype(String s, int i, bool last) {
    final n = s.length;
    var p = i + 9;
    var q = p;
    while (q < n && _isXmlSpace(s.codeUnitAt(q))) {
      q++;
    }
    if (q == n) return _needMore;
    if (q == p) return _bad;
    p = _name(s, q);
    if (p < 0) return p;
    // An external id, when there is one.
    q = p;
    while (q < n && _isXmlSpace(s.codeUnitAt(q))) {
      q++;
    }
    if (q == n) return _needMore;
    if (q > p) {
      final id = _externalId(s, q);
      if (id == _needMore) return _needMore;
      if (id >= 0) p = id;
    }
    while (p < n && _isXmlSpace(s.codeUnitAt(p))) {
      p++;
    }
    if (p == n) return _needMore;
    if (s.codeUnitAt(p) == 0x5b) {
      final end = _internalSubset(s, p + 1, last);
      if (end < 0) return end;
      p = end;
      while (p < n && _isXmlSpace(s.codeUnitAt(p))) {
        p++;
      }
      if (p == n) return _needMore;
    }
    return s.codeUnitAt(p) == 0x3e ? p + 1 : _bad;
  }

  /// `SYSTEM` space value, or `PUBLIC` space value space value.
  static int _externalId(String s, int p) {
    final n = s.length;
    final int values;
    if (s.startsWith('SYSTEM', p)) {
      values = 1;
    } else if (s.startsWith('PUBLIC', p)) {
      values = 2;
    } else {
      return _isPrefix(s, p, const ['SYSTEM', 'PUBLIC']) ? _needMore : _bad;
    }
    p += 6;
    for (var k = 0; k < values; k++) {
      var q = p;
      while (q < n && _isXmlSpace(s.codeUnitAt(q))) {
        q++;
      }
      if (q == n) return _needMore;
      if (q == p) return _bad;
      p = _value(s, q);
      if (p < 0) return p;
    }
    return p;
  }

  /// The DOCTYPE's internal subset from [p] (after its `[`) to past its
  /// `]`. Declarations, comments and processing instructions in it are
  /// read whole, so a `]` inside them doesn't end it; anything else is
  /// read past a character at a time.
  static int _internalSubset(String s, int p, bool last) {
    final n = s.length;
    while (p < n) {
      final c = s.codeUnitAt(p);
      if (c == 0x5d) return p + 1;
      var end = _bad;
      if (c == 0x3c) {
        if (s.startsWith('<!ELEMENT', p) ||
            s.startsWith('<!ATTLIST', p) ||
            s.startsWith('<!ENTITY', p) ||
            s.startsWith('<!NOTATION', p)) {
          end = _declarationInSubset(s, p + 2);
        } else if (s.startsWith('<!--', p)) {
          end = _comment(s, p);
        } else if (s.startsWith('<?', p)) {
          end = _processing(s, p);
        } else if (_isPrefix(s, p, const [
          '<!ELEMENT',
          '<!ATTLIST',
          '<!ENTITY',
          '<!NOTATION',
          '<!--',
        ])) {
          end = _needMore;
        }
      } else if (c == 0x25) {
        // %name;
        final e = _name(s, p + 1);
        if (e >= 0) {
          if (e == n) {
            end = _needMore;
          } else if (s.codeUnitAt(e) == 0x3b) {
            end = e + 1;
          }
        } else {
          end = e;
        }
      }
      if (end == _needMore) {
        // At the very end, what never finished is read past like any
        // other character.
        if (!last) return _needMore;
        end = _bad;
      }
      p = end == _bad ? p + 1 : end;
    }
    return _needMore;
  }

  /// A declaration's words up to its `>`: names, quoted values and single
  /// characters.
  static int _declarationInSubset(String s, int p) {
    final n = s.length;
    while (p < n) {
      final c = s.codeUnitAt(p);
      if (c == 0x3e) return p + 1;
      final v = _value(s, p);
      if (v == _needMore) return _needMore;
      p = v == _bad ? p + 1 : v;
    }
    return _needMore;
  }

  /// Where the XML name at [p] ends; [_bad] when there is none there.
  static int _name(String s, int p) {
    final n = s.length;
    if (p >= n) return _needMore;
    var c = s.codeUnitAt(p);
    var len = 1;
    if (c >= 0xd800 && c <= 0xdbff) {
      if (p + 1 >= n) return _needMore;
      final lo = s.codeUnitAt(p + 1);
      if (lo >= 0xdc00 && lo <= 0xdfff) {
        c = 0x10000 + ((c - 0xd800) << 10) + (lo - 0xdc00);
        len = 2;
      }
    }
    if (!_isNameStart(c)) return _bad;
    p += len;
    while (p < n) {
      c = s.codeUnitAt(p);
      len = 1;
      if (c < 0x80) {
        if (!_isAsciiNameChar(c)) return p;
      } else {
        if (c >= 0xd800 && c <= 0xdbff) {
          if (p + 1 >= n) return _needMore;
          final lo = s.codeUnitAt(p + 1);
          if (lo >= 0xdc00 && lo <= 0xdfff) {
            c = 0x10000 + ((c - 0xd800) << 10) + (lo - 0xdc00);
            len = 2;
          }
        }
        if (!_isNameStart(c) &&
            !(c == 0xb7 ||
                (c >= 0x300 && c <= 0x36f) ||
                (c >= 0x203f && c <= 0x2040))) {
          return p;
        }
      }
      p += len;
    }
    return p;
  }

  static int _nameId(String s, int start, int end) {
    bool named(String name) =>
        end - start == name.length && s.startsWith(name, start);
    switch (end - start) {
      case 2:
        if (named('tv')) return _tv;
      case 4:
        if (named('desc')) return _desc;
        if (named('icon')) return _icon;
      case 5:
        if (named('title')) return _title;
      case 7:
        if (named('channel')) return _channel;
      case 8:
        if (named('category')) return _category;
      case 9:
        if (named('programme')) return _programme;
      case 11:
        if (named('episode-num')) return _episodeNum;
      case 12:
        if (named('display-name')) return _displayName;
    }
    return _other;
  }
}

const _needMore = -1, _bad = -2;

/// XML names as package:xml read them.
bool _isNameStart(int c) {
  if (c < 0x80) {
    return (c >= 0x61 && c <= 0x7a) ||
        (c >= 0x41 && c <= 0x5a) ||
        c == 0x3a ||
        c == 0x5f;
  }
  return (c >= 0xc0 && c <= 0xd6) ||
      (c >= 0xd8 && c <= 0xf6) ||
      (c >= 0xf8 && c <= 0x2ff) ||
      (c >= 0x370 && c <= 0x37d) ||
      (c >= 0x37f && c <= 0x1fff) ||
      (c >= 0x200c && c <= 0x200d) ||
      (c >= 0x2070 && c <= 0x218f) ||
      (c >= 0x2c00 && c <= 0x2fef) ||
      (c >= 0x3001 && c <= 0xd7ff) ||
      (c >= 0xf900 && c <= 0xfdcf) ||
      (c >= 0xfdf0 && c <= 0xfffd) ||
      (c >= 0x10000 && c <= 0xeffff);
}

bool _isAsciiNameChar(int c) =>
    (c >= 0x61 && c <= 0x7a) ||
    (c >= 0x41 && c <= 0x5a) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x2d ||
    c == 0x2e ||
    c == 0x3a ||
    c == 0x5f;

/// Whitespace between the parts of a tag, as package:xml read it.
bool _isXmlSpace(int c) {
  if (c <= 0x20) return c == 0x20 || (c >= 0x09 && c <= 0x0d);
  if (c < 0x85) return false;
  return c == 0x85 ||
      c == 0xa0 ||
      c == 0x1680 ||
      (c >= 0x2000 && c <= 0x200a) ||
      c == 0x2028 ||
      c == 0x2029 ||
      c == 0x202f ||
      c == 0x205f ||
      c == 0x3000 ||
      c == 0xfeff;
}

/// Decodes the XML entities in [s]: the five named ones and numeric ones.
/// Anything else that starts with `&` stays as written.
String _decode(String s) {
  var start = s.indexOf('&');
  if (start < 0) return s;
  // As package:xml did, quirks included: an entity runs to the next `;`.
  final out = StringBuffer(s.substring(0, start));
  for (;;) {
    final semi = s.indexOf(';', start + 1);
    final value =
        start + 1 < semi ? _entity(s.substring(start + 1, semi)) : null;
    if (value != null) {
      out.write(value);
      start = semi + 1;
    } else {
      out.write('&');
      start++;
    }
    final next = s.indexOf('&', start);
    if (next < 0) {
      out.write(s.substring(start));
      return out.toString();
    }
    out.write(s.substring(start, next));
    start = next;
  }
}

String? _entity(String e) {
  if (e.length > 1 && e.codeUnitAt(0) == 0x23) {
    final hex = e.length > 2 && (e[1] == 'x' || e[1] == 'X');
    final value = int.tryParse(e.substring(hex ? 2 : 1), radix: hex ? 16 : 10);
    if (value == null || value < 0 || value > 0x10ffff) return null;
    return String.fromCharCode(value);
  }
  return switch (e) {
    'amp' => '&',
    'lt' => '<',
    'gt' => '>',
    'quot' => '"',
    'apos' => "'",
    _ => null,
  };
}

const _none = -1;

class _Builder {
  _Builder(this.from, this.to);

  /// The window: a programme outside it is told apart by its times, at its
  /// start tag, and nothing else of it is read.
  final DateTime? from;
  final DateTime? to;

  /// Inside a programme outside the window.
  bool skipping = false;

  /// See [XmltvParser.wanted]: the ids (lower case) of channels announced
  /// and not wanted, and the band around now kept for them.
  bool Function(XmltvChannel)? wanted;
  DateTime? bandFrom, bandTo;
  final unwanted = <String>{};

  // Channel state
  String? channelId;
  final displayNames = <String>[];
  Uri? channelIcon;

  // Programme state
  String? progChannel;
  DateTime? progStart;
  DateTime? progStop;
  String? title;
  String? desc;
  String? category;
  String? episode;
  Uri? progIcon;

  // Text capture: the element whose text is read, or [_none]. Mostly one
  // piece of text, so no buffer.
  int capturing = _none;
  String text = '';

  // A guide lists a channel's programmes one after the other, each
  // starting when the one before stops: the last time read and the last
  // channel looked up are mostly the next ones too.
  String? _lastRaw, _lastRawChannel;
  DateTime? _lastTime;
  String? _lastChannel;
  bool _lastUnwanted = false;

  DateTime? _time(String? raw, String? channel) {
    if (raw != null && raw == _lastRaw && channel == _lastRawChannel) {
      return _lastTime;
    }
    _lastRaw = raw;
    _lastRawChannel = channel;
    return _lastTime = parseXmltvTime(raw, channelId: channel);
  }

  bool _isUnwanted(String channel) {
    if (unwanted.isEmpty) return false;
    if (channel != _lastChannel) {
      _lastChannel = channel;
      _lastUnwanted = unwanted.contains(channel.toLowerCase());
    }
    return _lastUnwanted;
  }

  void startTag(int name, bool isSelfClosing, _Scanner tag) {
    switch (name) {
      case _channel:
        channelId = tag.attr('id');
        displayNames.clear();
        channelIcon = null;
      case _programme:
        final ch = progChannel = tag.attr('channel');
        final start = progStart = _time(tag.attr('start'), ch);
        final stop = progStop = _time(tag.attr('stop'), ch);
        title = desc = category = episode = null;
        progIcon = null;
        // A missing stop counts as an hour (see the end tag).
        final end = stop ?? start?.add(const Duration(hours: 1));
        skipping = ch == null ||
            start == null ||
            (from != null && !end!.isAfter(from!)) ||
            (to != null && start.isAfter(to!)) ||
            (_isUnwanted(ch) &&
                (bandFrom == null ||
                    !end!.isAfter(bandFrom!) ||
                    !start.isBefore(bandTo!)));
      case _ when skipping:
        break;
      case _icon:
        final src = Uri.tryParse(tag.attr('src') ?? '');
        if (progChannel != null) {
          progIcon ??= src;
        } else if (channelId != null) {
          channelIcon ??= src;
        }
      case _displayName || _title || _desc || _category || _episodeNum
          when !isSelfClosing:
        // Keep the first of each; additional languages are ignored.
        capturing = name;
        text = '';
    }
  }

  void addText(String value) => text = text.isEmpty ? value : text + value;

  XmltvItem? endTag(int name) {
    if (name == capturing) {
      final v = text.trim();
      text = '';
      switch (name) {
        case _displayName when channelId != null && progChannel == null:
          if (v.isNotEmpty) displayNames.add(v);
        case _title:
          title ??= v;
        case _desc:
          desc ??= v;
        case _category:
          category ??= v;
        case _episodeNum:
          episode ??= v;
      }
      capturing = _none;
    }
    if (name == _channel && channelId != null) {
      final item = XmltvChannel(
        id: channelId!,
        displayNames: List.unmodifiable(displayNames),
        iconUrl: channelIcon,
      );
      channelId = null;
      final w = wanted;
      if (w != null && !w(item)) {
        unwanted.add(item.id.toLowerCase());
        _lastChannel = null;
      }
      return item;
    }
    if (name == _programme) {
      final ch = progChannel, start = progStart, stop = progStop;
      progChannel = null;
      if (skipping) {
        skipping = false;
        return null;
      }
      if (ch == null || start == null) return null;
      return XmltvProgramme(
        Programme(
          channelId: ch,
          start: start,
          // A missing stop is legal; the importer can fix it up from the
          // next programme. Default to one hour.
          stop: stop ?? start.add(const Duration(hours: 1)),
          title: title ?? '',
          description: (desc?.isEmpty ?? true) ? null : desc,
          category: category,
          episode: episode,
          iconUrl: progIcon,
        ),
      );
    }
    return null;
  }
}

/// Parses XMLTV timestamps (`YYYYMMDDhhmmss +hhmm`) into UTC.
///
/// Seconds and the offset are optional; without an offset the time is UTC,
/// as the XMLTV DTD specifies.
///
/// With the guide [channelId], a local time whose offset is the wrong one
/// of its European country's pair is fixed: guides are often left on
/// summer time after the clocks change (`+0200` for Italy in November),
/// which puts every programme an hour off. See [fixEuropeanOffset].
DateTime? parseXmltvTime(String? raw, {String? channelId}) {
  if (raw == null) return null;
  // Read by hand: two per programme, a million programmes in a big guide.
  final s = raw.trim();
  // The number in s[at, at + n), or -1 when it isn't all ASCII digits.
  int digits(int at, int n) {
    if (at + n > s.length) return -1;
    var v = 0;
    for (var i = at; i < at + n; i++) {
      final d = s.codeUnitAt(i) - 0x30;
      if (d < 0 || d > 9) return -1;
      v = v * 10 + d;
    }
    return v;
  }

  final year = digits(0, 4), month = digits(4, 2), day = digits(6, 2);
  final hour = digits(8, 2), minute = digits(10, 2);
  if (year < 0 || month < 0 || day < 0 || hour < 0 || minute < 0) return null;
  var i = 12;
  var second = digits(12, 2);
  if (second < 0) {
    second = 0;
  } else {
    i = 14;
  }
  final base = DateTime.utc(year, month, day, hour, minute, second);
  while (i < s.length && _isSpace(s.codeUnitAt(i))) {
    i++;
  }
  // `+hhmm`, `-hhmm` or `+hh:mm`; anything else means UTC.
  if (i >= s.length) return base;
  final signChar = s.codeUnitAt(i);
  if (signChar != 0x2b && signChar != 0x2d) return base;
  final hours = digits(i + 1, 2);
  if (hours < 0) return base;
  var j = i + 3;
  if (j < s.length && s.codeUnitAt(j) == 0x3a) j++;
  final mins = digits(j, 2);
  if (mins < 0) return base;
  var minutes = (signChar == 0x2d ? -1 : 1) * (hours * 60 + mins);
  if (channelId != null) {
    minutes = fixEuropeanOffset(base, minutes, channelId);
  }
  return base.subtract(Duration(minutes: minutes));
}

bool _isSpace(int c) =>
    c == 0x20 || (c >= 0x09 && c <= 0x0d) || c == 0xa0 || c == 0xfeff;

/// Standard offsets, in minutes, of the countries on the EU summer time
/// rule, by the country suffix guides put on channel ids (`Rai1.it`).
const _europeanZones = {
  'uk': 0, 'gb': 0, 'ie': 0, 'pt': 0, //
  'it': 60, 'de': 60, 'fr': 60, 'es': 60, 'at': 60, 'ch': 60, 'nl': 60,
  'be': 60, 'lu': 60, 'pl': 60, 'cz': 60, 'sk': 60, 'hu': 60, 'si': 60,
  'hr': 60, 'ba': 60, 'rs': 60, 'me': 60, 'mk': 60, 'al': 60, 'dk': 60,
  'se': 60, 'no': 60, 'mt': 60, 'sm': 60, 'va': 60, 'ad': 60, 'mc': 60,
  'li': 60, //
  'gr': 120, 'ro': 120, 'bg': 120, 'fi': 120, 'ee': 120, 'lv': 120,
  'lt': 120, 'cy': 120, 'ua': 120,
};

/// The offset (minutes) [local] really has in the country of [channelId].
///
/// Only an offset that is one of the country's two (standard or summer)
/// but wrong for the date is changed; anything else, including channels of
/// other countries or regions with their own time (`+0000` for the Canary
/// Islands), is returned as given.
int fixEuropeanOffset(DateTime local, int offset, String channelId) {
  final dot = channelId.lastIndexOf('.');
  if (dot < 0) return offset;
  final std = _europeanZones[channelId.substring(dot + 1).toLowerCase()];
  if (std == null || (offset != std && offset != std + 60)) return offset;
  final valid = _isSummer(local.subtract(Duration(minutes: offset))) ==
      (offset == std + 60);
  if (valid) return offset;
  return offset == std ? std + 60 : std;
}

/// EU summer time: from 01:00 UTC on the last Sunday of March to 01:00 UTC
/// on the last Sunday of October.
bool _isSummer(DateTime utc) {
  DateTime lastSunday(int month) {
    final last = DateTime.utc(utc.year, month + 1, 0, 1);
    return last.subtract(Duration(days: last.weekday % 7));
  }

  return !utc.isBefore(lastSunday(3)) && utc.isBefore(lastSunday(10));
}
