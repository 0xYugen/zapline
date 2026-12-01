// Timings of the small reads the app makes while scrolling and zapping:
// films by date added, film search, a setting, a channel by key, now and
// next. 100k films and 50k channels with a guide of 2000 channels.
// Run with `dart run tool/bench_reads.dart [dir]`.
//
// Desktop numbers; a TV stick is several times slower.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:zapline_core/zapline_core.dart';
import 'package:zapline_data/zapline_data.dart';

final _now = DateTime.utc(2026, 11, 25, 20);
const _words = ['News', 'Sport', 'Cinema', 'Montalbano', 'Calcio', 'Meteo'];

T _time<T>(String label, T Function() f, {int runs = 1}) {
  late T r;
  f(); // warm the page cache
  final sw = Stopwatch()..start();
  for (var i = 0; i < runs; i++) {
    r = f();
  }
  sw.stop();
  final us = sw.elapsedMicroseconds / runs;
  print('${label.padRight(36)} ${us.toStringAsFixed(1).padLeft(10)} µs');
  return r;
}

Future<void> main(List<String> args) async {
  final dir = Directory(
    args.isEmpty ? Directory.systemTemp.path : args.first,
  ).createTempSync('zapline_bench');
  final db = ZaplineDatabase.open('${dir.path}/bench.db');
  db.saveSource(
    const SourceRecord(
      id: 'src',
      kind: SourceKind.m3u,
      name: 'Bench',
      url: 'http://panel.example',
    ),
  );
  db.replaceChannels('src', [
    for (var i = 0; i < 50000; i++)
      Channel(
        sourceId: 'src',
        id: '$i',
        name: 'Channel $i ${_words[i % _words.length]}',
        groupTitle: 'Group ${i ~/ 250}',
        streamUrl: Uri.parse('http://panel.example/live/u/p/$i.ts'),
        epgChannelId: i < 2000 ? 'g$i.it' : null,
      ),
  ]);
  db.replaceMovies('src', [
    for (var i = 0; i < 100000; i++)
      Movie(
        sourceId: 'src',
        id: '$i',
        name: 'Film $i ${_words[i % _words.length]} (${1950 + i % 75})',
        category: 'Cat ${i % 60}',
        // Providers often stamp a whole batch with the same time.
        addedAt: DateTime.utc(2020).add(Duration(hours: i ~/ 50)),
      ),
  ]);
  await db.importGuide(
    Stream.fromIterable([
      for (var c = 0; c < 2000; c++)
        XmltvChannel(id: 'g$c.it', displayNames: ['Guide $c']),
      for (var c = 0; c < 2000; c++)
        for (var h = -4; h < 20; h++)
          XmltvProgramme(
            Programme(
              channelId: 'g$c.it',
              start: _now.add(Duration(hours: h)),
              stop: _now.add(Duration(hours: h + 1)),
              title: 'Programme $c $h',
            ),
          ),
    ]),
    now: _now,
  );
  db.rebuildGuideLinks();
  db.setSetting('clock24h', 'true');
  db.maintain();

  _time(
    'movies(newest) first page',
    () => db.movies(newest: true, limit: 60),
    runs: 20,
  );
  _time(
    'movies(newest) page 50',
    () => db.movies(newest: true, limit: 60, offset: 3000),
    runs: 20,
  );
  _time('searchMovies("montal")', () => db.searchMovies('montal'), runs: 20);
  _time('searchMovies("zzzz")', () => db.searchMovies('zzzz'), runs: 20);
  _time('setting() x100', () {
    for (var i = 0; i < 100; i++) {
      db.setting('clock24h');
    }
  }, runs: 20);
  _time('channelByKey() x100', () {
    for (var i = 0; i < 100; i++) {
      db.channelByKey('src/${i * 400}');
    }
  }, runs: 20);
  final row = [for (var i = 0; i < 100; i++) db.channelByKey('src/${i * 13}')!];
  _time('nowNext() x100', () {
    for (final c in row) {
      db.nowNext(c, _now);
    }
  }, runs: 20);
  db.close();
  dir.deleteSync(recursive: true);
}
