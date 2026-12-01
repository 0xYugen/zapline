// The hand-written XMLTV scanner reads guides as package:xml's tokenizer
// did: the same items, the same broken XML refused, whatever the chunks.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';
import 'package:zapline_core/zapline_core.dart';

import 'support/legacy_xmltv_parser.dart';

/// What a parse gave, as text easy to compare and read in a failure.
class _Outcome {
  _Outcome(this.items, {required this.failed, required this.whole});

  final List<String> items;
  final bool failed;
  final bool whole;

  @override
  String toString() => 'failed: $failed, whole: $whole\n${items.join('\n')}';
}

String _describe(XmltvItem item) => switch (item) {
      XmltvChannel(:final id, :final displayNames, :final iconUrl) =>
        'channel ${jsonEncode([id, displayNames, '$iconUrl'])}',
      XmltvProgramme(:final programme) => 'programme ${jsonEncode([
              programme.channelId,
              programme.start.toIso8601String(),
              programme.stop.toIso8601String(),
              programme.title,
              programme.description,
              programme.category,
              programme.episode,
              '${programme.iconUrl}',
            ])}',
    };

final _now = DateTime.utc(2026, 11, 25, 20);

bool _wanted(XmltvChannel c) => !c.id.startsWith('skip');

Future<_Outcome> _run(
  Stream<XmltvItem> Function(void Function() onComplete) parse,
) async {
  var whole = false;
  final items = <String>[];
  var failed = false;
  try {
    await for (final item in parse(() => whole = true)) {
      items.add(_describe(item));
    }
  } on Object {
    failed = true;
  }
  return _Outcome(items, failed: failed, whole: whole);
}

Future<_Outcome> _legacy(List<int> bytes, {bool filter = false}) => _run(
      (done) => LegacyXmltvParser(
        onComplete: done,
        from: filter ? _now.subtract(const Duration(days: 1)) : null,
        to: filter ? _now.add(const Duration(days: 1)) : null,
        wanted: filter ? _wanted : null,
        around: filter ? _now : null,
      ).parseBytes(Stream.value(bytes)),
    );

Future<_Outcome> _scanned(
  List<int> bytes, {
  required int chunk,
  bool filter = false,
}) =>
    _run(
      (done) => XmltvParser(
        onComplete: done,
        from: filter ? _now.subtract(const Duration(days: 1)) : null,
        to: filter ? _now.add(const Duration(days: 1)) : null,
        wanted: filter ? _wanted : null,
        around: filter ? _now : null,
      ).parseBytes(_chunks(bytes, chunk)),
    );

Stream<List<int>> _chunks(List<int> bytes, int size) async* {
  for (var i = 0; i < bytes.length; i += size) {
    yield bytes.sublist(i, min(i + size, bytes.length));
  }
}

/// The new parser, in chunks of several sizes, against the old one given
/// the whole document (the old one read an entity cut by a chunk wrongly).
Future<void> _same(List<int> bytes, {bool filter = false}) async {
  final want = await _legacy(bytes, filter: filter);
  for (final chunk in [bytes.length + 1, 1, 2, 3, 7, 64, 1000]) {
    final got = await _scanned(bytes, chunk: chunk, filter: filter);
    expect('$got', '$want',
        reason: 'chunks of $chunk:\n${utf8.decode(
          bytes,
          allowMalformed: true,
        )}');
  }
}

Future<void> _sameText(String xml, {bool filter = false}) =>
    _same(utf8.encode(xml), filter: filter);

const _prog = '<programme start="20261125200000 +0000" '
    'stop="20261125210000 +0000" channel="a.example">';

void main() {
  final cases = <String, String>{
    'entities in text and attributes': '<tv>'
        '<channel id="a&amp;b"><display-name>A &amp; B &lt;&gt; &quot;'
        '&apos; &#65;&#x42;&#X43; &nbsp; & alone &; &#xZZ; &#1114112; '
        '&#-5; &#+66; &#x+43; &amp</display-name>'
        '<icon src="http://x.example/a.png?a=1&amp;b=2"/></channel>'
        '$_prog<title>Tom &amp; Jerry; &bogus; ok</title></programme></tv>',
    'CDATA mixed with text': '<tv>$_prog<title> a <![CDATA[<b>&amp;</b>]]>'
        ' &amp;<![CDATA[]]> z </title><desc><![CDATA[ only ]]></desc>'
        '</programme></tv>',
    'attribute quoting': "<tv><channel id='single'><display-name lang=en>"
        'X</display-name><icon src = "a b" /></channel>'
        "<programme start='20261125200000 +0000' channel = 'single' "
        'stop="20261125203000 +0000"><title lang>T</title>'
        "<icon src='http://i.example/\"q\".png'/></programme></tv>",
    'attribute values with markup in them': '<tv>'
        '<channel id="a<b>c"><display-name>N</display-name></channel>'
        '<programme start="20261125200000 +0000" channel="a<b>c">'
        '<title>x</title></programme></tv>',
    'duplicate attributes, first wins': '<tv>'
        '<programme start="20261125200000 +0000" start="20201125200000" '
        'channel="a" channel="b"><title>D</title></programme></tv>',
    'several titles and languages': '<tv>$_prog'
        '<title lang="it">Primo</title><title lang="en">First</title>'
        '<desc lang="it"></desc><desc>Second desc</desc>'
        '<category>A</category><category>B</category>'
        '<episode-num system="xmltv_ns">0.1.</episode-num>'
        '<episode-num system="onscreen">S1E2</episode-num>'
        '</programme></tv>',
    'missing stop and missing channel': '<tv>'
        '<programme start="20261125200000 +0000" channel="a">'
        '<title>No stop</title></programme>'
        '<programme start="20261125200000 +0000"><title>No channel</title>'
        '</programme><programme channel="a" stop="20261125200000">'
        '<title>No start</title></programme>'
        '<programme start="garbage" channel="a"><title>Bad</title>'
        '</programme></tv>',
    'self-closing tags': '<tv><channel id="empty"/>'
        '<channel id="c"><display-name/><display-name>D</display-name>'
        '<icon/></channel>$_prog<title/><title>Real</title><desc/>'
        '<icon src="http://i.example/1.png"/><icon src="http://2"/>'
        '</programme><programme start="20261125220000 +0000" '
        'channel="c"/><channel id="after"><display-name>Z</display-name>'
        '<icon src="http://z"/></channel></tv>',
    'comments': '<!-- head --><tv><!-- <channel id="no"> -->'
        '<channel id="c"><display-name>A<!-- not -->B</display-name>'
        '</channel>$_prog<title>T<!-- x -- y -->U</title>'
        '<!----><!-- </programme> --></programme></tv><!-- tail -->',
    'processing instructions and declaration': '<?xml version="1.0" '
        "encoding='ISO-8859-1' standalone=\"yes\" ?>"
        '<?xml-stylesheet type="text/xsl" href="a.xsl"?><tv><?php echo 1 ?>'
        '$_prog<title>P<?pi?>Q</title></programme><?end?></tv>',
    'DOCTYPE with an internal subset': '<?xml version="1.0"?>\n'
        '<!DOCTYPE tv PUBLIC "-//x//EN" \'xmltv.dtd\' [\n'
        '  <!ENTITY e "]>">\n  <!-- ] -->\n  <?pi ] ?>\n  %pe;\n'
        '  <!ELEMENT tv (channel*, programme*)>\n'
        '  <!ATTLIST tv date CDATA #IMPLIED>\n]>\n'
        '<tv>$_prog<title>&e; stays</title></programme></tv>',
    'simple DOCTYPE': '<!DOCTYPE tv SYSTEM "xmltv.dtd">\n<tv>$_prog'
        '<title>T</title></programme></tv>',
    'whitespace and newlines': '<tv>\n\t<channel\n id="w"\t>\n'
        '<display-name>\n  Spaced  out \n</display-name>'
        '<display-name>   </display-name></channel>\n'
        '<programme\n start="20261125200000 +0000"\n channel="w"\n>\n'
        '<title>\r\n Multi\nline  </title>'
        '<desc>  </desc></programme   >\n</tv\n>',
    'non-ASCII names and spaces in tags': '<tv><tïtle>x</tïtle>'
        '<channel id="nb"><display-name>N</display-name></channel>'
        '$_prog<x:title>prefixed</x:title><title>Zürich – 日本 🎬</title>'
        '<日本 属性="値"/><a\u{1F3AC}b/></programme></tv>',
    'nested and unknown elements': '<tv>$_prog<title>a <b>bold</b> '
        'c</title><desc>x<p><i>y</i></p>z</desc>'
        '<display-name>ignored</display-name><unknown a="1">'
        '<title>nested</title></unknown></programme>'
        '<channel id="n"><display-name>A<b>B</b>C</display-name>'
        '<x><display-name>inner</display-name></x></channel></tv>',
    'markup characters in text': '<tv>$_prog'
        '<title>a > b ]]> c</title></programme></tv>',
    'end tags with spaces and mismatched': '<tv>$_prog<title>T</title >'
        '</wrong></programme></tv >',
    'no closing tv': '<tv>$_prog<title>T</title></programme>',
    'nothing but text': 'just some text & stuff',
    'empty document': '',
    'cut short in a tag': '<tv>$_prog<title>T</title></programme><progr',
    'cut short in an attribute': '<tv>$_prog<title>T</title></programme>'
        '<programme start="2026',
    'cut short in a comment': '<tv>$_prog</programme><!-- never',
    'cut short in CDATA': '<tv>$_prog<title><![CDATA[ab',
    'cut short in text': '<tv>$_prog<title>half a tit',
    'a stray < in text': '<tv>$_prog<title>a < b</title></programme>'
        '$_prog<title>after</title></programme></tv>',
    'a stray <! in text': '<tv>$_prog<title>T</title></programme>'
        '<!bogus>$_prog</programme></tv>',
    'bad start tag': '<tv>$_prog<title>T</title></programme>'
        '<programme start="1" x"y"></programme></tv>',
    'attribute without spaces between': '<tv>$_prog</programme>'
        '<a b="1"c="2"/></tv>',
    'attribute with = and no value': '<tv>$_prog</programme>'
        '<a b= ></a></tv>',
    'bad processing instruction': '<tv>$_prog</programme><? x?></tv>',
    'bad end tag': '<tv>$_prog</programme></ tv></tv>',
    'lower-case doctype': '<!doctype tv><tv>$_prog</programme></tv>',
  };
  group('the scanner reads as package:xml did:', () {
    for (final MapEntry(key: name, value: xml) in cases.entries) {
      test(name, () => _sameText(xml));
    }
  });

  test('a byte order mark', () async {
    await _same([0xef, 0xbb, 0xbf, ...utf8.encode(cases['comments']!)]);
    await _same([
      0xef,
      0xbb,
      0xbf,
      ...utf8.encode(cases['processing instructions and declaration']!),
    ]);
  });

  test('bytes that are not UTF-8', () async {
    await _same([
      ...utf8.encode('<tv>$_prog<title>Caff'),
      0xe8, 0xff, 0xc3, //
      ...utf8.encode('</title><desc>x'),
      0xc3,
      ...utf8.encode('</desc></programme></tv>'),
    ]);
  });

  test('a gzip guide, unpacked on the way', () async {
    final xml = utf8.encode(cases['several titles and languages']!);
    final packed = gzip.encode(xml);
    final want = await _legacy(xml);
    final got = await _run(
      (done) => XmltvParser(onComplete: done)
          .parseBytes(gzip.decoder.bind(_chunks(packed, 5))),
    );
    expect('$got', '$want');
    expect(got.items, hasLength(1));
  });

  test('the window and unwanted channels skip the same programmes', () async {
    final b = StringBuffer('<tv>');
    for (final c in ['a', 'skip1', 'b']) {
      b.write('<channel id="$c"><display-name>$c</display-name></channel>');
    }
    for (var h = -40; h < 40; h += 3) {
      final t = _now.add(Duration(hours: h));
      String ts(DateTime t) =>
          '${t.toIso8601String().replaceAll(RegExp('[-:T]'), '').substring(0, 14)}'
          ' +0000';
      for (final c in ['a', 'skip1', 'SKIP1', 'unlisted']) {
        b.write('<programme start="${ts(t)}" '
            '${h % 2 == 0 ? 'stop="${ts(t.add(const Duration(hours: 2)))}" ' : ''}'
            'channel="$c"><title>$c $h</title><icon src="http://$h"/>'
            '</programme>');
      }
    }
    b.write('</tv>');
    await _sameText(b.toString(), filter: true);
  });

  test('random documents read the same', () async {
    final r = Random(42);
    const pieces = [
      '<tv>',
      '</tv>',
      '<channel id="c1">',
      "<channel id='c2' >",
      '</channel>',
      '<display-name>',
      '</display-name>',
      '<title>',
      '<title lang="en">',
      '</title>',
      '<desc>',
      '</desc>',
      '<category>',
      '</category>',
      '<episode-num>',
      '</episode-num>',
      '<icon src="i"/>',
      '<icon src=\'http://a&amp;b\'/>',
      '<title/>',
      '<x>',
      '</x>',
      'text',
      ' ',
      '\n',
      '&amp;',
      '&lt;',
      '&#233;',
      '&nope;',
      '&',
      ';',
      '<![CDATA[c<d]]>',
      '<!-- c -->',
      '<?pi x?>',
      '</programme>',
      '<programme start="20261125200000 +0000" channel="c1">',
      '<programme start="20261125210000" stop="20261125220000" '
          'channel="C2">',
      '<programme start="20261125220000 +0100" channel="skip">',
      '<programme channel="c1"/>',
      'é',
      '日本',
      '🎬',
      '>',
      ']]>',
    ];
    for (var doc = 0; doc < 300; doc++) {
      final b = StringBuffer();
      final n = r.nextInt(60);
      for (var k = 0; k < n; k++) {
        b.write(pieces[r.nextInt(pieces.length)]);
      }
      // Now and then something broken.
      if (r.nextInt(5) == 0) {
        final s = b.toString();
        final at = s.isEmpty ? 0 : r.nextInt(s.length);
        b
          ..clear()
          ..write(s.substring(0, at))
          ..write(['<', '< ', '<!x', '"', '</ ', '<a b="'][r.nextInt(6)])
          ..write(s.substring(at));
      }
      await _sameText(b.toString(), filter: doc.isEven);
    }
  });
}
