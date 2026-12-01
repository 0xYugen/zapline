import 'package:test/test.dart';
import 'package:zapline_core/zapline_core.dart';
import 'package:zapline_data/zapline_data.dart';

Channel _ch(String id, String name, {String? group}) => Channel(
  sourceId: 's',
  id: id,
  name: name,
  groupTitle: group,
  streamUrl: Uri.parse('http://s.example/$id.ts'),
);

void main() {
  late ZaplineDatabase db;
  final channels = [
    for (var i = 0; i < 50; i++) _ch('$i', 'Channel $i', group: 'G${i % 3}'),
  ];

  setUp(() {
    db = ZaplineDatabase.inMemory();
    db.saveSource(
      const SourceRecord(
        id: 's',
        kind: SourceKind.m3u,
        name: 's',
        url: 'http://s',
      ),
    );
    db.replaceChannels('s', channels);
  });
  tearDown(() => db.close());

  test('the same channels written again leave the stamp as it was', () {
    final before = db.listsStamp();
    db.replaceChannels('s', [...channels]);
    expect(db.listsStamp(), before);
  });

  test('a renamed, moved, added or removed channel changes it', () {
    final before = db.listsStamp();
    db.replaceChannels('s', [
      for (final c in channels)
        c.id == '7' ? _ch('7', 'Channel seven', group: c.groupTitle) : c,
    ]);
    final renamed = db.listsStamp();
    expect(renamed, isNot(before));

    db.replaceChannels('s', channels.reversed.toList());
    final moved = db.listsStamp();
    expect(moved, isNot(renamed));

    db.replaceChannels('s', [...channels, _ch('new', 'New')]);
    expect(db.listsStamp(), isNot(moved));

    db.replaceChannels('s', channels.skip(1).toList());
    expect(db.listsStamp(), isNot(before));
  });

  test('hiding a group or a channel changes it', () {
    final before = db.listsStamp();
    db.setGroupHidden('s', 'G1', true);
    final hiddenGroup = db.listsStamp();
    expect(hiddenGroup, isNot(before));
    db.setChannelHidden(channels.first, true);
    expect(db.listsStamp(), isNot(hiddenGroup));
  });

  test('a sync that brings nothing new leaves it as it was', () {
    final before = db.listsStamp();
    db.replaceChannels('s', [...channels]);
    db.markSynced('s', DateTime.utc(2026, 12, 1), serverOffset: Duration.zero);
    expect(db.listsStamp(), before);
  });
}
