import 'dart:io';

import 'package:test/test.dart';
import 'package:zapline/src/app_state.dart';
import 'package:zapline_data/zapline_data.dart';

import 'helpers.dart';

/// Plain `test`: real isolates, each with its own connection to the file.
void main() {
  test('guide and title search, guide links run on another isolate', () async {
    // Jobs still running on other isolates hold the database files open.
    var running = 0;
    DatabaseRunner tracked(DatabaseRunner run) => <R>(job) async {
      running++;
      try {
        return await run(job);
      } finally {
        running--;
      }
    };
    final dir = await Directory.systemTemp.createTemp('zapline');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/z.db';
    final db = ZaplineDatabase.open(path);
    addTearDown(db.close);
    final state = fakeState(
      count: 5,
      vod: true,
      database: db,
      background: tracked(isolateDatabaseRunner(path)),
    );
    await state.addSource(
      const SourceInput(url: 'http://x.example/get.php?username=a&password=b'),
    );

    final found = await state.searchProgrammes('Show 3');
    expect(found, isNotEmpty);
    expect(found.every((e) => e.$2.title.startsWith('Show 3')), isTrue);

    // Films and series are matched off screen too (a full scan).
    final films = await state.searchMovies('film 1');
    expect(films.map((m) => m.name), contains('IT - Film 12 (2012)'));
    expect(await state.searchMovies('f'), isEmpty);
    expect((await state.searchShows('serie 3')).single.name, 'Serie 3');

    // Restoring on another device links guides there off screen too.
    final otherPath = '${dir.path}/other.db';
    final other = ZaplineDatabase.open(otherPath);
    addTearDown(other.close);
    final second = fakeState(
      database: other,
      background: tracked(isolateDatabaseRunner(otherPath)),
    );
    final restored = await second.restoreBackup(state.exportBackup());
    expect(restored, contains('1 sources restored'));
    // The restored source downloads in the background, partly on other
    // isolates: done before the files are deleted.
    // It starts a moment after the restore returns: quiet for a while
    // counts as done.
    var quiet = 0;
    for (var i = 0; i < 200 && quiet < 6; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      quiet = second.isSyncing || running > 0 ? 0 : quiet + 1;
    }
  });
}
