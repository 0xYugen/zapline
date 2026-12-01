import 'package:flutter_test/flutter_test.dart';
import 'package:zapline/src/app_state.dart';
import 'package:zapline_data/zapline_data.dart';

import 'helpers.dart';

/// A large playlist's channels without a guide, and its country, are
/// worked out off screen: the screens get the last answer meanwhile.
void main() {
  test('channels without a guide: off screen, once per change', () async {
    final db = ZaplineDatabase.inMemory();
    var jobs = 0;
    final state = fakeState(
      count: 2100,
      unmatched: {3, 4, 5},
      names: [
        for (var i = 1; i <= 2100; i++)
          i >= 3 && i <= 5 ? 'IT: Altro $i' : 'IT: Channel $i',
      ],
      epgIds: [for (var i = 1; i <= 2100; i++) i >= 3 && i <= 5 ? null : 'g$i'],
      database: db,
      background: <R>(job) async {
        jobs++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return job(db);
      },
    );
    await state.addSource(
      const SourceInput(url: 'http://x.example/get.php?username=a&password=b'),
    );
    final id = state.sources.single.id;
    var told = 0;
    state.addListener(() => told++);
    jobs = 0;

    expect(state.channelsNeedingGuide(id), isNull);
    expect(state.likelyFreeEpg(id), isNull);
    // Asked again while it runs: still one job each.
    expect(state.channelsNeedingGuide(id), isNull);
    expect(jobs, 2);
    final list = await state.channelsNeedingGuideReady(id);
    expect(list.map((c) => c.id), ['3', '4', '5']);
    expect((await state.likelyFreeEpgReady(id))?.code, 'it');
    expect(told, 2);
    expect(state.channelsNeedingGuide(id), same(list));
    expect(state.likelyFreeEpg(id)?.code, 'it');
    expect(jobs, 2);

    // Marked as having no guide: the old answer until the new one.
    state.markNoGuide(list.first);
    told = 0;
    expect(state.channelsNeedingGuide(id), same(list));
    final after = await state.channelsNeedingGuideReady(id);
    expect(after.map((c) => c.id), ['4', '5']);
    expect(told, 1);
    expect(jobs, 3);

    // Guides arriving change the key but not the answer: no redraw.
    told = 0;
    state.guideVersion.value++;
    await state.channelsNeedingGuideReady(id);
    expect(jobs, 4);
    expect(told, 0);
  });
}
