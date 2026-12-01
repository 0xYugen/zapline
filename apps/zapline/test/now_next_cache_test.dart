import 'package:flutter_test/flutter_test.dart';
import 'package:zapline/src/app_state.dart';
import 'package:zapline_data/zapline_data.dart';

import 'helpers.dart';

/// Channel rows ask for now and next on every build: it's kept per
/// channel until the guide or the channels change.
void main() {
  test('now and next are kept until the guide changes', () async {
    final db = ZaplineDatabase.inMemory();
    final state = fakeState(count: 3, database: db);
    await state.addSource(
      const SourceInput(url: 'http://x.example/get.php?username=a&password=b'),
    );
    final one = state.channels().first;
    final two = state.channels()[1];
    final (now, next) = state.nowNext(one);
    expect(now?.title, 'Show 1.0');
    expect(next?.title, 'Show 1.1');

    // Channel 1 now shows channel 2's guide; the kept answer stays until
    // the app says the guide changed.
    db.linkGuide(ZaplineDatabase.channelKey(one), 'g2');
    expect(state.nowNext(one).$1?.title, 'Show 1.0');
    expect(state.nowNext(two).$1?.title, 'Show 2.0');
    state.guideVersion.value++;
    expect(state.nowNext(one).$1?.title, 'Show 2.0');

    // Linked through the app: shown at once.
    state.assignGuide(one, 'g3');
    expect(state.nowNext(one).$1?.title, 'Show 3.0');
  });
}
