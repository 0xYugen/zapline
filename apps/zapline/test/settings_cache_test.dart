import 'package:flutter_test/flutter_test.dart';
import 'package:zapline/src/settings.dart';
import 'package:zapline_data/zapline_data.dart';

void main() {
  test('JSON settings are decoded once and refreshed on write', () {
    final db = ZaplineDatabase.inMemory();
    final s = AppSettings(db);
    expect(s.versionChoices, isEmpty);
    s.versionChoices = {'a': 'b'};
    final first = s.versionChoices;
    expect(first, {'a': 'b'});
    // The same decoded map, not a fresh decode per read.
    expect(identical(s.versionChoices, first), isTrue);
    expect(() => first['c'] = 'd', throwsUnsupportedError);

    s.versionChoices = {...first, 'c': 'd'};
    expect(s.versionChoices, {'a': 'b', 'c': 'd'});

    s.noGuideChannels = {'x'};
    expect(s.noGuideChannels, {'x'});
    s.castTokens = {'t': 'Phone'};
    expect(s.castTokens, {'t': 'Phone'});
    expect(s.castPairs, isEmpty);
    db.close();
  });

  test('a reload reads what was written to the database directly', () {
    final db = ZaplineDatabase.inMemory();
    final s = AppSettings(db);
    s.noGuideChannels = {'x'};
    expect(s.noGuideChannels, {'x'});
    db.setSetting('noGuideChannels', '["y","z"]');
    expect(s.noGuideChannels, {'x'});
    s.reload();
    expect(s.noGuideChannels, {'y', 'z'});
    db.setSetting('castPairs', 'not json');
    s.reload();
    expect(s.castPairs, isEmpty);
    db.close();
  });
}
