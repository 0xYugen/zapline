import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zapline/src/app_state.dart';
import 'package:zapline/src/secret_store.dart';
import 'package:zapline/src/widgets/channel_logo.dart';
import 'package:zapline_data/zapline_data.dart';

import 'helpers.dart';

// Lists of 50,000 channels take a TV stick a second or two to load: they
// load again only when what they are made of changed.

Future<AppState> _withSource({
  ZaplineDatabase? db,
  SecretStore? secrets,
}) async {
  final state = fakeState(count: 30, database: db, secrets: secrets);
  await state.addSource(
    const SourceInput(url: 'http://x.example/get.php?username=a&password=b'),
  );
  return state;
}

void main() {
  test('passwords read at start keep the lists loading meanwhile', () async {
    final db = ZaplineDatabase.inMemory();
    await _withSource(db: db);
    // The next start: the lists start loading, then the keystore answers.
    final state = fakeState(database: db, secrets: MemorySecretStore());
    final before = state.version;
    final list = state.channels();
    await state.loadSecrets();
    expect(state.version, before);
    expect(identical(state.channels(), list), isTrue);
  });

  test('a preference lists are not made with keeps them', () async {
    final state = await _withSource();
    final list = state.channels();
    final before = state.version;

    state.settings.clock24h = false;
    state.settings.sequentialNumbers = true;
    state.settingsChanged();
    expect(state.version, before);
    expect(identical(state.channels(), list), isTrue);

    // Merging versions makes other lists.
    state.settings.mergeVersions = !state.settings.mergeVersions;
    state.settingsChanged();
    expect(state.version, greaterThan(before));
    expect(identical(state.channels(), list), isFalse);
  });

  test('a refresh that changes nothing keeps the lists', () async {
    final state = await _withSource();
    final list = state.channels();
    final before = state.version;
    await state.refresh(state.sources.single);
    expect(state.version, before);
    expect(identical(state.channels(), list), isTrue);

    // A channel hidden is a change: the lists load again.
    state.setChannelsHidden([list.first], true);
    expect(state.version, greaterThan(before));
  });

  test('a guide change other than a fetch may concern any channel', () async {
    final state = await _withSource();
    final changes = <Set<String>?>[];
    state.guideVersion.addListener(() => changes.add(state.guideChangedKeys));
    // Anything else that changes the guide: any channel may have.
    state.toggleReminder(
      state.channels().first,
      state
          .guide(
            [state.channels().first],
            DateTime.now().toUtc(),
            DateTime.now().toUtc().add(const Duration(hours: 1)),
          )
          .values
          .first
          .first,
    );
    expect(changes.single, isNull);
  });

  group('logo downloads', () {
    tearDown(() {
      LogoCache.debugLoader = null;
      LogoCache.debugReset();
    });

    test('the oldest waiting are let go, and can be asked again', () async {
      final gates = <Completer<List<int>>>[];
      LogoCache.debugLoader = (url) {
        final c = Completer<List<int>>();
        gates.add(c);
        return c.future.then((b) => base64.decode(base64.encode(b)));
      };
      final total = LogoCache.parallel + LogoCache.maxWaiting + 5;
      final loads = [
        for (var i = 0; i < total; i++)
          LogoCache.load('http://l.example/$i.png')
              .then<Object?>((b) => b, onError: (Object e) => e),
      ];
      await Future<void>.delayed(Duration.zero);
      // Six downloading; the five asked first among the waiting let go.
      expect(gates, hasLength(LogoCache.parallel));
      for (final g in gates) {
        g.complete([1]);
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
      for (
        var i = gates.length;
        i < 300 && gates.any((g) => !g.isCompleted);
        i++
      ) {
        for (final g in [...gates]) {
          if (!g.isCompleted) g.complete([1]);
        }
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      final results = await Future.wait(loads);
      final dropped = [
        for (final (i, r) in results.indexed)
          if (r is! List<int>) i,
      ];
      expect(dropped, [for (var i = 0; i < 5; i++) LogoCache.parallel + i]);
      // Not marked as failed: shown again, it loads.
      final again = LogoCache.load('http://l.example/${dropped.first}.png');
      await Future<void>.delayed(Duration.zero);
      gates.last.complete([2]);
      expect(await again, isNotEmpty);
    });
  });
}
