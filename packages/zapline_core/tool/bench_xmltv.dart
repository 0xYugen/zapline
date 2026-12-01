// How long reading a big guide takes, without the database: the guide of
// packages/zapline_data/tool/bench_guide.dart (3,000 channels of 200
// programmes, about 140 MB of XML), read whole and with a tenth of its
// channels wanted, by the hand-written scanner and by the package:xml
// tokenizer it replaced. Run with `dart run tool/bench_xmltv.dart`, or
// compiled (`dart compile exe`) to time it as the app runs it.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:typed_data';

import 'package:zapline_core/zapline_core.dart';

import '../test/support/legacy_xmltv_parser.dart';

const _guideChannels = 3000;
const _perChannel = 200;

final _now = DateTime.utc(2026, 11, 25, 20);
final _start = _now.subtract(const Duration(days: 1));

String _ts(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}${two(t.month)}${two(t.day)}${two(t.hour)}${two(t.minute)}'
      '00 +0000';
}

/// The guide, cut in 64 KB chunks as a download arrives.
List<Uint8List> _guide() {
  final b = StringBuffer('<?xml version="1.0"?>\n<tv>\n');
  for (var c = 0; c < _guideChannels; c++) {
    b.write(
      '<channel id="g$c.it"><display-name>Guide $c</display-name>'
      '<icon src="http://logo.example/$c.png"/></channel>\n',
    );
  }
  for (var c = 0; c < _guideChannels; c++) {
    for (var i = 0; i < _perChannel; i++) {
      final s = _start.add(Duration(hours: i));
      b.write(
        '<programme start="${_ts(s)}" '
        'stop="${_ts(s.add(const Duration(hours: 1)))}" channel="g$c.it">'
        '<title lang="it">Programma $c $i</title>'
        '<desc lang="it">Una descrizione abbastanza lunga del programma $i, '
        'con un po\' di trama e qualche nome di attore.</desc>'
        '<category lang="it">Varie</category></programme>\n',
      );
    }
  }
  b.write('</tv>\n');
  final all = utf8.encode(b.toString());
  return [
    for (var i = 0; i < all.length; i += 1 << 16)
      Uint8List.sublistView(
        all,
        i,
        i + (1 << 16) < all.length ? i + (1 << 16) : all.length,
      ),
  ];
}

bool _wanted(XmltvChannel c) =>
    int.parse(c.id.substring(1, c.id.indexOf('.'))) < _guideChannels ~/ 10;

/// The best of five runs.
Future<void> _time(String label, Future<int> Function() run) async {
  var best = 1 << 30, n = 0;
  for (var k = 0; k < 5; k++) {
    final sw = Stopwatch()..start();
    n = await run();
    if (sw.elapsedMilliseconds < best) best = sw.elapsedMilliseconds;
  }
  print(
    '${label.padRight(30)} ${best.toString().padLeft(6)} ms'
    '  ${n.toString().padLeft(7)} items',
  );
}

Future<void> main(List<String> args) async {
  final chunks = _guide();
  final mb = chunks.fold<int>(0, (a, c) => a + c.length) / (1 << 20);
  print('${mb.toStringAsFixed(0)} MB of XML');
  final from = _now.subtract(const Duration(days: 1));
  final to = _now.add(const Duration(days: 7));
  final legacy = args.contains('--legacy');
  for (final filter in [false, true]) {
    final wanted = filter ? _wanted : null;
    final what = filter ? '10% wanted' : 'everything';
    if (legacy) {
      await _time(
        'package:xml, $what',
        () => LegacyXmltvParser(
          from: from,
          to: to,
          wanted: wanted,
          around: _now,
        ).parseBytes(Stream.fromIterable(chunks)).length,
      );
    }
    await _time(
      'scanner, $what',
      () => XmltvParser(
        from: from,
        to: to,
        wanted: wanted,
        around: _now,
      ).parseBytes(Stream.fromIterable(chunks)).length,
    );
    await _time('scanner in batches, $what', () async {
      var n = 0;
      await for (final items in XmltvParser(
        from: from,
        to: to,
        wanted: wanted,
        around: _now,
      ).parseBytesBatches(Stream.fromIterable(chunks))) {
        n += items.length;
      }
      return n;
    });
  }
}
