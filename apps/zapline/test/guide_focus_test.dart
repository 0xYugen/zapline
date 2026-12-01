import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zapline/main.dart';
import 'package:zapline/src/app_state.dart';
import 'package:zapline/src/playback/playback_engine.dart';
import 'package:zapline/src/screens/guide_screen.dart';
import 'package:zapline/src/widgets/focus_card.dart';
import 'package:zapline_core/zapline_core.dart';

import '../tool/screenshots/shots.dart' show FakeEngine;
import 'helpers.dart';

// Real guides are messy: holes between programmes, one-minute fillers,
// two programmes starting at once, programmes that overlap, channels with
// nothing. However the remote moves over them, focus stays on a programme
// of the grid: never on nothing.

Programme _p(int ch, String title, DateTime start, int fromMin, int toMin) =>
    Programme(
      channelId: 'g$ch',
      start: start.add(Duration(minutes: fromMin)),
      stop: start.add(Duration(minutes: toMin)),
      title: title,
    );

/// Each channel a different kind of mess, hour after hour.
List<Programme> _messy(int ch, DateTime h) => switch (ch % 7) {
  // Ordinary: one programme an hour.
  1 => [_p(ch, 'Show $ch ${h.hour}', h, 0, 60)],
  // Holes: 40 minutes on, 20 off.
  2 => [_p(ch, 'Gappy $ch ${h.hour}', h, 0, 40)],
  // A one-minute filler before each programme.
  3 => [
    _p(ch, 'Promo $ch ${h.hour}', h, 0, 1),
    _p(ch, 'After promo $ch ${h.hour}', h, 1, 60),
  ],
  // Two programmes starting at once.
  4 => [
    _p(ch, 'Twin A $ch ${h.hour}', h, 0, 60),
    _p(ch, 'Twin B $ch ${h.hour}', h, 0, 60),
  ],
  // Overlapping programmes.
  5 => [
    _p(ch, 'Long $ch ${h.hour}', h, 0, 50),
    _p(ch, 'Overlap $ch ${h.hour}', h, 20, 60),
  ],
  // Nothing at all.
  6 => const [],
  // Many short ones: 5, 10 and 45 minutes.
  _ => [
    _p(ch, 'Five $ch ${h.hour}', h, 0, 5),
    _p(ch, 'Ten $ch ${h.hour}', h, 5, 15),
    _p(ch, 'Rest $ch ${h.hour}', h, 15, 60),
  ],
};

/// Whether focus is on a programme of the guide grid.
bool _onGridCell() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  return ctx != null &&
      ctx.findAncestorWidgetOfExactType<FocusCard>() != null &&
      ctx.findAncestorWidgetOfExactType<GuideGrid>() != null;
}

/// Whether focus is on something the remote can see and use: a programme,
/// or the groups that left leads to where the guide starts.
bool _onACard() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  return ctx != null && ctx.findAncestorWidgetOfExactType<FocusCard>() != null;
}

/// Back into the grid from the groups.
Future<void> _backToGrid(WidgetTester tester) async {
  // From the menu, right goes to the groups first.
  for (var i = 0; i < 2 && !_onGridCell(); i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
  }
  expect(_onGridCell(), isTrue, reason: 'back in the grid: ${_where()}');
}

String _where() => FocusManager.instance.primaryFocus?.debugLabel ?? 'nothing';

Future<void> _home(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1920, 1080));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  debugEngineFactory = FakeEngine.new;
  addTearDown(() => debugEngineFactory = null);
  final state = fakeState(count: 14, programmes: _messy);
  await state.addSource(
    const SourceInput(url: 'http://x.example/get.php?username=a&password=b'),
  );
  await tester.pumpWidget(ZaplineApp(state: state));
  await tester.pumpAndSettle();
  expect(_onGridCell(), isTrue, reason: 'starts on ${_where()}');
}

void main() {
  testWidgets('right and left over a messy guide never lose focus', (
    tester,
  ) async {
    await _home(tester);
    for (var row = 0; row < 8; row++) {
      for (final (key, times) in [
        (LogicalKeyboardKey.arrowRight, 14),
        (LogicalKeyboardKey.arrowLeft, 14),
      ]) {
        for (var i = 0; i < times; i++) {
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
          expect(
            _onACard(),
            isTrue,
            reason: 'row $row, $key #$i: focus on ${_where()}',
          );
          if (!_onGridCell()) break;
        }
        await _backToGrid(tester);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(_onGridCell(), isTrue, reason: 'down from row $row');
    }
  });

  testWidgets('a held key (repeats faster than frames) never loses focus', (
    tester,
  ) async {
    await _home(tester);
    for (var row = 0; row < 7; row++) {
      for (final key in [
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowLeft,
      ]) {
        // A remote held down: a press, then repeats with a frame now and
        // then, as a slow Fire TV stick draws.
        await tester.sendKeyDownEvent(key);
        for (var i = 0; i < 12; i++) {
          await tester.sendKeyRepeatEvent(key);
          if (i.isOdd) await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.sendKeyUpEvent(key);
        await tester.pumpAndSettle();
        expect(
          _onACard(),
          isTrue,
          reason: 'row $row after holding $key: focus on ${_where()}',
        );
        await _backToGrid(tester);
        // And the remote still moves it.
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(_onACard(), isTrue, reason: 'row $row, one more $key');
        await _backToGrid(tester);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('up and down through the mess keep focus in the grid', (
    tester,
  ) async {
    await _home(tester);
    // Later in the evening, where the mess lines up differently.
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
    }
    for (final key in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowUp,
    ]) {
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(_onGridCell(), isTrue, reason: '$key #$i: ${_where()}');
      }
    }
  });

  testWidgets('every press moves to another programme, and it shows', (
    tester,
  ) async {
    await _home(tester);
    final grid = tester.state<GuideGridState>(find.byType(GuideGrid));
    final screen = Offset.zero & const Size(1920, 1080);
    Future<void> presses(int row, LogicalKeyboardKey key, int times) async {
      // Each walk starts from what's on now.
      grid.focusNow(row);
      await tester.pumpAndSettle();
      for (var i = 0; i < times; i++) {
        final was = _where();
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(_onGridCell(), isTrue, reason: 'row $row: ${_where()}');
        expect(_where(), isNot(was), reason: 'row $row, $key #$i');
        // A good part of it on screen, not a sliver.
        final box =
            FocusManager.instance.primaryFocus!.context!.findRenderObject()
                as RenderBox;
        final r = box.localToGlobal(Offset.zero) & box.size;
        expect(screen.contains(r.center), isTrue, reason: '$r');
        expect(r.width, greaterThan(40), reason: 'row $row: $r');
      }
    }

    for (var row = 0; row < 8; row++) {
      // Channel 6 has no guide: one cell, nowhere to move to.
      if (row == 5) continue;
      // Four hours of guide ahead at least, two behind.
      await presses(row, LogicalKeyboardKey.arrowRight, 4);
      await presses(row, LogicalKeyboardKey.arrowLeft, 2);
    }
  });
}
