import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:zapline_core/zapline_core.dart';
import 'package:zapline_data/zapline_data.dart';

import '../app_state.dart';
import '../input_mode.dart';
import '../l10n.dart';
import '../layout.dart';
import '../mobile/programme_sheet.dart';
import '../desktop_window.dart';
import '../device_controls.dart';
import '../playback/playback_engine.dart';
import '../playback/player_sound.dart';
import '../theme.dart';
import '../cast/cast_ui.dart';
import '../widgets/channel_logo.dart';
import '../widgets/channel_versions.dart';
import '../widgets/focus_card.dart';
import '../widgets/tracks_sheet.dart';
import 'search_screen.dart';

/// Full-screen player for live channels and catch-up.
///
/// Remote keys: Up/Down and Channel+/- zap, digits jump to a channel number,
/// Left restarts the current programme from the archive, Right returns to
/// live, Select opens the channel list, Info toggles the info bar, Back
/// exits. The info bar shows the
/// measured zap time (request → first frame) to compare engines and devices.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.state,
    required this.channels,
    required this.initialIndex,
    this.replay,
  });

  final AppState state;
  final List<Channel> channels;
  final int initialIndex;

  /// Start by replaying this programme of the initial channel.
  final Programme? replay;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static const _infoBarHeight = 200.0;

  /// The info bar has slid out of sight and isn't drawn.
  bool _infoBarGone = false;

  late final PlaybackEngine _engine = createDefaultEngine(
    ownPlayer: widget.state.settings.ownPlayer,
    background: widget.state.settings.backgroundAudio && !FormFactor.isTv,
    matchFrameRate: widget.state.settings.matchFrameRate && FormFactor.isTv,
  );

  /// Volume, mute and full screen keys and buttons.
  late final _sound = PlayerSound(_engine, widget.state.settings);

  /// The list being zapped through; digits typed for a channel outside it
  /// switch to all channels.
  late List<Channel> _channels = widget.channels;
  late int _index = widget.initialIndex;

  /// The archived programme being replayed, `null` when live.
  late Programme? _replay = widget.replay;

  final _zapWatch = Stopwatch();
  Duration? _lastZap;
  String? _error;
  bool _overlay = true;

  /// The channel list over the picture.
  bool _list = false;
  final _focus = FocusNode(debugLabel: 'player');
  Timer? _hideTimer;
  final _subs = <StreamSubscription<Object?>>[];

  /// Digits typed on the remote, applied after a short pause.
  String _digits = '';
  Timer? _digitTimer;

  /// Another version of the channel (4K, HD…) picked or fallen back to.
  Channel? _version;

  /// Versions that failed to play on this channel, by channel key: versions
  /// can come from several sources, whose ids may be the same.
  final _failed = <String>{};

  Channel get _channel => _version ?? _channels[_index];

  // ------------------------------------------------------------ zapping

  /// Keys pressed closer together than this are one burst: the info bar
  /// follows every press, the stream opens once the keys stop. A single
  /// press opens at once.
  static const _zapPause = Duration(milliseconds: 350);
  DateTime _lastZapAt = DateTime(0);
  Timer? _zapTimer;

  /// Bumped by every open, so one superseded while it waited stops there.
  int _openSeq = 0;

  /// What plays now and what played before it, for "back to the last
  /// channel" (0 on the remote, or the options).
  _Tuned? _playing;
  _Tuned? _previous;

  // ----------------------------------------------- loading and recovery

  /// Waiting for the first picture, or stalled to fill the buffer.
  bool _opening = false;
  bool _stalled = false;

  /// Shown only after a short wait, so quick zaps don't flash it.
  final _spinner = ValueNotifier<bool>(false);
  Timer? _spinnerDelay;

  /// Automatic attempts after a live stream failed or stalled.
  static const _maxRetries = 3;

  /// Tries for the failure being retried: a stream that didn't start in
  /// time rarely does on the third go, and each try is a long wait.
  int _triesFor = _maxRetries;
  int _retries = 0;
  Timer? _retryTimer;
  Timer? _openTimeout;
  Timer? _retriesReset;

  /// A picture frozen 10 s while watching won't come back by itself; in
  /// the first seconds, 5 s frozen is a start that didn't take.
  void _watchStall() {
    _stallTimer?.cancel();
    final started = _startedAt;
    final watching =
        _engine.hasPicture &&
        started != null &&
        DateTime.now().difference(started) > const Duration(seconds: 10);
    _stallTimer = Timer(Duration(seconds: watching ? 10 : 5), () {
      if (mounted && _stalled) _onFailure(_streamTimeout);
    });
  }

  /// Checks, a moment after a channel starts, that it shows a picture.
  Timer? _pictureTimer;

  /// A version of this channel was given up for another: the one that
  /// then plays well is remembered (see [_checkPicture]).
  bool _fellBack = false;

  /// When the stream playing first moved; a stall in its first seconds
  /// is a start that didn't take, later one of the connection.
  DateTime? _startedAt;
  Timer? _stallTimer;

  // -------------------------------------------- what's on, cached

  /// What's on the current channel; read once per open and refreshed by
  /// [_clock] and when guides arrive, not on every build.
  Programme? _now;
  Programme? _next;

  /// [_now] when it can be watched from the start.
  Programme? _restartable;
  Timer? _clock;

  /// Bumped when what's on was read again (the clock, guides arriving):
  /// the info bar and the channel list redraw, not the whole screen with
  /// the picture under it.
  final _guideShown = ValueNotifier<int>(0);

  /// Bumped when the channel shown or the zap time changes: the info bar
  /// (or the phone's controls) redraw alone.
  final _infoShown = ValueNotifier<int>(0);

  /// The channel list as last built; built again only when it opens or the
  /// channel changes, so the screen's other changes leave it be.
  _ChannelList? _listShown;

  /// How far a vertical drag on the picture went; `null` when it started
  /// at the top edge (the system bar) and must not zap.
  double? _dragFrom;

  /// What a drag on a side of the picture sets, and where it is (0–1);
  /// shown while it changes.
  _Level? _levelKind;
  double? _level;
  final _levelShown = ValueNotifier<(_Level, double)?>(null);
  Timer? _levelHide;
  bool _brightnessChanged = false;

  Future<void> _startLevel(_Level kind) async {
    _levelKind = kind;
    final v = kind == _Level.volume
        ? await DeviceControls.volume()
        : await DeviceControls.brightness();
    // Still the same drag, and no value moved yet.
    if (_levelKind == kind && _level == null) _level = v ?? 0.5;
  }

  void _moveLevel(double dy) {
    final kind = _levelKind, start = _level;
    if (kind == null || start == null) return;
    // Up raises; the whole height of the picture is the whole range.
    final h = MediaQuery.sizeOf(context).height;
    final v = (start - dy / (h * 0.8)).clamp(0.0, 1.0);
    _level = v;
    if (kind == _Level.volume) {
      DeviceControls.setVolume(v);
    } else {
      _brightnessChanged = true;
      DeviceControls.setBrightness(v);
    }
    _levelShown.value = (kind, v);
    _levelHide?.cancel();
    _levelHide = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) _levelShown.value = null;
    });
  }

  /// Lets the preloaded channels go a while after the last zap: someone
  /// watching doesn't need them, and providers count connections.
  Timer? _preloadDrop;

  /// With Zapline's player and the setting on: the channels before and
  /// after this one load their first seconds, so the next Up or Down shows
  /// at once. Only while zapping.
  Future<void> _preloadNeighbours() async {
    final n = _channels.length;
    if (_replay != null || n < 2 || !widget.state.settings.preloadNeighbours) {
      return;
    }
    // Each preloaded channel is one more connection to the provider: the
    // account must allow them, or the channel playing could be cut.
    final allowed = await widget.state.connectionsAllowed(_channel.sourceId);
    if (!mounted || (allowed != null && allowed < 2)) return;
    final index = _index;
    Uri url(int i) => widget.state.playable(_channels[(i + n) % n]).streamUrl;
    // Ranks around this one. Both neighbours only when the account is
    // known to allow three connections; two, or a limit nobody told us
    // (M3U lists, a panel that didn't answer): only the next one, which
    // is where most zapping goes. With two channels both are one anyway.
    _engine.preload(index, [
      (index + 1, url(index + 1)),
      if (n > 2 && allowed != null && allowed >= 3) (index - 1, url(index - 1)),
    ]);
    // The native side won't play a preload older than 10 s (a live
    // stream's first seconds are behind by then): its connection is let
    // go at the same time instead of held for nothing.
    _preloadDrop?.cancel();
    _preloadDrop = Timer(const Duration(seconds: 10), () {
      if (mounted) _engine.preload(_index, const []);
    });
  }

  /// OK held down: options instead of the channel list.
  DateTime? _okDownAt;
  bool _okLong = false;
  Timer? _okTimer;

  @override
  void initState() {
    super.initState();
    _sound; // the saved volume, before the first stream
    DesktopWindow.fullScreen.addListener(_fullScreenChanged);
    DesktopWindow.mini.addListener(_fullScreenChanged);
    DeviceControls.inPip.addListener(_pipChanged);
    widget.state.guideVersion.addListener(_guideArrived);
    _subs
      ..add(
        // A phone that sent this channel here works as the remote.
        widget.state.remoteKeys.stream.listen((k) {
          if (k == 'up') _zap(-1);
          if (k == 'down') _zap(1);
        }),
      )
      ..add(
        // Zap ends when playback position first advances on the new stream.
        // (Resolution events are not enough: two channels often share it.)
        _engine.position.listen((p) {
          if (p <= Duration.zero || !mounted) return;
          if (_opening) {
            _opening = false;
            _openTimeout?.cancel();
            _updateSpinner();
            _startedAt = DateTime.now();
            _preloadNeighbours();
            _checkPicture();
            // Stalled from the start: watched from now.
            if (_stalled) _watchStall();
            if (_retries > 0) {
              // Playing well for a while again: the next failure gets its
              // full set of tries. Not at once: a stream that starts and
              // stalls each time would be retried for ever.
              _retriesReset?.cancel();
              _retriesReset = Timer(const Duration(seconds: 20), () {
                if (mounted && !_stalled && !_opening) {
                  setState(() => _retries = 0);
                }
              });
            }
          }
          if (_zapWatch.isRunning) {
            _zapWatch.stop();
            _lastZap = _zapWatch.elapsed;
            _infoShown.value++;
          }
        }),
      )
      ..add(
        _engine.buffering.listen((b) {
          if (!mounted || b == _stalled) return;
          _stalled = b;
          _stallTimer?.cancel();
          if (b && !_opening) _watchStall();
          _updateSpinner();
        }),
      )
      ..add(
        _engine.errors.listen((e) {
          if (mounted) _onFailure(e);
        }),
      );
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) _guideChanged();
    });
    _readGuide();
    _open();
  }

  /// Phones play full screen and sideways, like any video app.
  bool _phoneChrome = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_phoneChrome && context.isPhone) {
      _phoneChrome = true;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      // Home while watching: the channel goes on in a small window.
      DeviceControls.enablePip();
    }
  }

  @override
  void dispose() {
    _pictureTimer?.cancel();
    _retriesReset?.cancel();
    if (_phoneChrome) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations(const []);
    }
    widget.state.guideVersion.removeListener(_guideArrived);
    DesktopWindow.fullScreen.removeListener(_fullScreenChanged);
    DesktopWindow.mini.removeListener(_fullScreenChanged);
    DesktopWindow.exitMini();
    DeviceControls.inPip.removeListener(_pipChanged);
    DeviceControls.disablePip();
    // The brightness set by a swipe was for watching.
    if (_brightnessChanged) DeviceControls.setBrightness(null);
    _levelHide?.cancel();
    _levelShown.dispose();
    // The home and other screens are never full screen.
    DesktopWindow.exitFullScreen();
    _sound.dispose();
    for (final t in [
      _hideTimer,
      _digitTimer,
      _zapTimer,
      _spinnerDelay,
      _retryTimer,
      _openTimeout,
      _stallTimer,
      _clock,
      _okTimer,
      _preloadDrop,
    ]) {
      t?.cancel();
    }
    for (final s in _subs) {
      s.cancel();
    }
    widget.state.nowPlaying = null;
    // The list the user came from follows the channel they ended on; told
    // once this frame is done, not while the tree is being taken down.
    final lastPlayed = widget.state.lastPlayed, last = _channels[_index];
    scheduleMicrotask(() => lastPlayed.value = last);
    _engine.dispose();
    _focus.dispose();
    _spinner.dispose();
    _guideShown.dispose();
    _infoShown.dispose();
    super.dispose();
  }

  void _guideArrived() {
    if (mounted) _guideChanged();
  }

  void _guideChanged() {
    _readGuide();
    _guideShown.value++;
  }

  void _fullScreenChanged() {
    if (mounted) setState(() {});
  }

  void _pipChanged() {
    if (!mounted) return;
    // Back from the small window: the controls come back with it.
    setState(() {
      if (!DeviceControls.inPip.value) _overlay = true;
    });
  }

  void _readGuide() {
    if (_replay != null) {
      _now = _next = _restartable = null;
      return;
    }
    final c = _channel;
    final (now, next) = widget.state.nowNext(c);
    _now = now;
    _next = next;
    _restartable = now != null && widget.state.catchupUrl(c, now) != null
        ? now
        : null;
  }

  /// Moves playback to a TV or PC running Zapline; this phone stops.
  Future<void> _sendToTv() async {
    final request = castRequestFor(widget.state, channel: _channel);
    if (request == null) return;
    await sendToTv(
      context,
      widget.state,
      request: request,
      title: widget.state.displayName(_channel),
      stopHere: () => Navigator.of(context).pop(),
      channels: _channels,
      index: _index,
    );
  }

  void _updateSpinner() {
    final want =
        (_opening || _stalled || _retryTimer != null) && _error == null;
    if (!want) {
      _spinnerDelay?.cancel();
      _spinnerDelay = null;
      _spinner.value = false;
    } else if (!_spinner.value && _spinnerDelay == null) {
      _spinnerDelay = Timer(const Duration(milliseconds: 400), () {
        _spinnerDelay = null;
        if (mounted) _spinner.value = true;
      });
    }
  }

  Future<void> _open({bool retry = false}) async {
    final seq = ++_openSeq;
    // The version remembered for this channel, even if the list this
    // player was given still shows another.
    if (_version == null) {
      final listed = _channels[_index];
      final preferred = widget.state.preferredVersion(listed);
      if (!identical(preferred, listed)) _version = preferred;
    }
    _zapTimer?.cancel();
    _retryTimer?.cancel();
    _retryTimer = null;
    _openTimeout?.cancel();
    _pictureTimer?.cancel();
    _retriesReset?.cancel();
    _stallTimer?.cancel();
    _startedAt = null;
    final retriesWere = _retries;
    if (!retry) _retries = 0;
    final replay = _replay;
    final url = replay == null
        ? widget.state.playable(_channel).streamUrl
        : widget.state.catchupUrl(_channel, replay);
    _channelShown(url == null ? _noArchive : null, retriesWere);
    if (!retry) _showOverlay();
    // Stop first so a late position event from the old stream cannot end
    // the measurement early.
    _zapWatch.stop();
    _opening = url != null;
    _stalled = false;
    _updateSpinner();
    await _engine.stop();
    if (url == null || seq != _openSeq || !mounted) return;
    if (replay == null) {
      widget.state.markWatched(_channel);
      final tuned = _Tuned(_channels, _index);
      if (_playing case final p? when !p.same(tuned)) _previous = p;
      _playing = tuned;
    }
    widget.state.nowPlaying = (
      title: widget.state.displayName(_channel),
      subtitle: (replay ?? _now)?.title,
    );
    // Dead channels now fail fast natively; 15 s still lets a slow
    // provider start.
    // With another version to fall back on, a channel that hasn't started
    // in 6 s gives way to it.
    final otherVersion =
        replay == null &&
        widget.state
            .versionsOf(_channel)
            .any(
              (v) =>
                  ZaplineDatabase.channelKey(v) !=
                      ZaplineDatabase.channelKey(_channel) &&
                  !_failed.contains(ZaplineDatabase.channelKey(v)),
            );
    _openTimeout = Timer(Duration(seconds: otherVersion ? 6 : 12), () {
      if (mounted && _opening && _engine.currentPosition == Duration.zero) {
        _onFailure(_streamTimeout);
      }
    });
    _zapWatch
      ..reset()
      ..start();
    await _engine.open(url, headers: _channel.httpHeaders);
  }

  /// Playback failed: another version of the channel, then a few new
  /// attempts with growing pauses, then the error with a way to retry.
  void _onFailure(String error) {
    _retriesReset?.cancel();
    _openTimeout?.cancel();
    _stallTimer?.cancel();
    _opening = _stalled = false;
    if (_tryNextVersion()) return;
    if (_retries == 0) _triesFor = error == _streamTimeout ? 1 : _maxRetries;
    if (_retries < _triesFor) {
      _retries++;
      _engine.stop();
      setState(() {});
      _retryTimer = Timer(Duration(seconds: [1, 3, 6][_retries - 1]), () {
        _retryTimer = null;
        if (mounted) _open(retry: true);
      });
      _updateSpinner();
      return;
    }
    setState(() => _error = error);
    _updateSpinner();
  }

  /// A moment after a channel starts, it should show a picture and have
  /// sound:
  /// * neither picture nor sound (stuck loading, or nothing the device can
  ///   decode) counts as failed: the next version, or tried again;
  /// * a picture without voice, or a voice without picture (a format the
  ///   device can't decode, a broken stream), on a channel with other
  ///   versions goes on to the next; alone (a radio has no picture) it
  ///   keeps playing.
  /// The version that plays well after another was given up is
  /// remembered: the channel starts on it from then on.
  void _checkPicture() {
    _pictureTimer?.cancel();
    if (_replay != null) return;
    final seq = _openSeq;
    _pictureTimer = Timer(_pictureWait, () async {
      if (!mounted || seq != _openSeq || _opening) return;
      final picture = _engine.hasPicture;
      if (!picture &&
          (_stalled || !_engine.isPlaying || _engine.playsNothing)) {
        _onFailure(_streamTimeout);
        return;
      }
      final sound = await _engine.hasSound();
      if (!mounted || seq != _openSeq) return;
      final good = picture && sound != false;
      if (!good &&
          widget.state.versionsOf(_channel).length > 1 &&
          _tryNextVersion()) {
        return;
      }
      if (good && _fellBack) {
        _fellBack = false;
        widget.state.preferVersion(_channel);
      }
    });
  }

  static const _pictureWait = Duration(seconds: 4);

  /// Tries again from the first attempt, after the automatic ones gave up.
  void _retryNow() {
    _failed.clear();
    _fellBack = false;
    _version = null;
    _open();
  }

  void _zap(int delta) {
    final n = _channels.length;
    if (n == 0) return;
    _index = (_index + delta + n) % n;
    _replay = null;
    _version = null;
    _failed.clear();
    _fellBack = false;
    _scheduleOpen();
  }

  /// Opens at once, unless keys come in a burst (a held Up, quick taps):
  /// then the info bar follows and only the channel stopped on opens, so a
  /// cheap stick never starts a dozen players it throws away.
  void _scheduleOpen() {
    final now = DateTime.now();
    final burst = now.difference(_lastZapAt) < _zapPause;
    _lastZapAt = now;
    _zapTimer?.cancel();
    if (!burst) {
      _open();
      return;
    }
    _openSeq++;
    _retryTimer?.cancel();
    _retryTimer = null;
    _openTimeout?.cancel();
    _engine.stop();
    _opening = true;
    _stalled = false;
    _updateSpinner();
    _channelShown(null, _retries);
    _showOverlay();
    _zapTimer = Timer(_zapPause, _open);
  }

  /// Another channel is shown (opened, or passed in a burst of zaps): its
  /// programme is read and the info bar redraws. The whole screen only
  /// when an error comes or goes, the reconnecting count went, or the
  /// channel list is open (its current row moves).
  void _channelShown(String? error, int retriesWere) {
    _lastZap = null;
    _readGuide();
    if (error != _error || _retries != retriesWere || _list) {
      setState(() {
        _error = error;
        _listShown = null;
      });
    }
    _infoShown.value++;
  }

  void _goTo(int index, [List<Channel>? list]) {
    if (list != null && !identical(list, _channels)) {
      _channels = list;
    } else if (index == _index && _replay == null) {
      return;
    }
    _index = index;
    _replay = null;
    _version = null;
    _failed.clear();
    _fellBack = false;
    _open();
  }

  /// Back to the channel watched before this one.
  void _recall() {
    final p = _previous;
    if (p == null || p.index >= p.channels.length) return;
    _goTo(p.index, p.channels);
  }

  /// When a live version fails, plays the next one that hasn't (a 4K
  /// stream the connection can't keep up with falls back to Full HD).
  bool _tryNextVersion() {
    if (_replay != null) return false;
    _failed.add(ZaplineDatabase.channelKey(_channel));
    final next = widget.state
        .versionsOf(_channel)
        .where((v) => !_failed.contains(ZaplineDatabase.channelKey(v)))
        .firstOrNull;
    if (next == null) return false;
    _version = next;
    _fellBack = true;
    _open(retry: true);
    return true;
  }

  Future<void> _pickVersion() async {
    final picked = await pickChannelVersion(context, widget.state, _channel);
    if (picked == null || !mounted) return;
    if (picked.remember) widget.state.preferVersion(picked.channel);
    if (ZaplineDatabase.channelKey(picked.channel) ==
        ZaplineDatabase.channelKey(_channel)) {
      return;
    }
    _version = picked.channel;
    _failed.clear();
    _fellBack = false;
    _replay = null;
    _open();
  }

  void _showOverlay() {
    _hideTimer?.cancel();
    // Already up: only its time restarts.
    if (!_overlay) setState(() => _overlay = true);
    _hideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _overlay = false);
    });
  }

  /// The channel [number] stands for: in the list being watched, or else
  /// among all channels. `null` when there is none.
  (List<Channel>, int)? _channelNumbered(int number, {List<Channel>? all}) {
    int find(List<Channel> list) {
      for (var i = 0; i < list.length; i++) {
        if (widget.state.channelNumber(list[i], i) == number) return i;
      }
      return -1;
    }

    final here = find(_channels);
    if (here >= 0) return (_channels, here);
    // The preview while typing never waits for a large list to load.
    final list = all ?? widget.state.channelsReady(null) ?? const <Channel>[];
    final there = find(list);
    return there >= 0 ? (list, there) : null;
  }

  void _typeDigit(String d) {
    _digitTimer?.cancel();
    if (_digits.length < 4) setState(() => _digits += d);
    _digitTimer = Timer(const Duration(milliseconds: 1500), _applyDigits);
  }

  Future<void> _applyDigits() async {
    _digitTimer?.cancel();
    final n = int.tryParse(_digits);
    setState(() => _digits = '');
    if (n == null) return;
    // In this list at once; otherwise in every channel, loaded off screen.
    final found =
        _channelNumbered(n) ??
        _channelNumbered(n, all: await widget.state.allChannels());
    if (!mounted) return;
    if (found != null) return _goTo(found.$2, found.$1);
    // A lone 0 goes back to the last channel, as on most TV remotes.
    if (n == 0) _recall();
  }

  static final _digitKeys = {
    for (var i = 0; i <= 9; i++) ...{
      LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + i): '$i',
      LogicalKeyboardKey(LogicalKeyboardKey.numpad0.keyId + i): '$i',
    },
  };

  static final _okKeys = {
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
  };

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    // The channel list moves focus itself.
    if (_list) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (_okKeys.contains(k)) return _onOk(e);
    if (_sound.handleKey(e)) return KeyEventResult.handled;
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final digit = _digitKeys[k];
    if (digit != null && e is KeyDownEvent) {
      _typeDigit(digit);
    } else if (k == LogicalKeyboardKey.arrowUp ||
        k == LogicalKeyboardKey.channelUp ||
        k == LogicalKeyboardKey.pageUp) {
      _zap(-1);
    } else if (k == LogicalKeyboardKey.arrowDown ||
        k == LogicalKeyboardKey.channelDown ||
        k == LogicalKeyboardKey.pageDown) {
      _zap(1);
    } else if (k == LogicalKeyboardKey.arrowLeft && _restartable != null) {
      _restart();
    } else if (k == LogicalKeyboardKey.arrowRight && _replay != null) {
      _goLive();
    } else if (e is KeyDownEvent && k == LogicalKeyboardKey.contextMenu) {
      _openOptions();
    } else if (e is KeyDownEvent && k == LogicalKeyboardKey.backspace) {
      _recall();
    } else if (e is KeyDownEvent &&
        (k == LogicalKeyboardKey.browserSearch ||
            k == LogicalKeyboardKey.find)) {
      // Search takes the player's place: what's picked there plays in a
      // new one, instead of a player stacked on this one.
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => SearchScreen(state: widget.state),
        ),
      );
    } else if (k == LogicalKeyboardKey.info ||
        k == LogicalKeyboardKey.keyI ||
        k == LogicalKeyboardKey.space ||
        k == LogicalKeyboardKey.arrowLeft ||
        k == LogicalKeyboardKey.arrowRight) {
      _overlay ? setState(() => _overlay = false) : _showOverlay();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// OK: digits typed are applied at once, an error is retried, otherwise
  /// the channel list opens. Held down it opens the options; this works on
  /// remotes that send no key repeats too (Fire TV).
  KeyEventResult _onOk(KeyEvent e) {
    switch (e) {
      case KeyDownEvent():
        _okDownAt = DateTime.now();
        _okLong = false;
        _okTimer?.cancel();
        _okTimer = Timer(const Duration(milliseconds: 550), _okHeld);
      case KeyRepeatEvent():
        _okHeld();
      case KeyUpEvent():
        _okTimer?.cancel();
        // A release left over from the screen before opens nothing.
        if (_okDownAt == null || _okLong) break;
        _okDownAt = null;
        if (_digits.isNotEmpty) {
          _applyDigits();
        } else if (_error != null && _error != _noArchive) {
          _retryNow();
        } else {
          _openList();
        }
    }
    return KeyEventResult.handled;
  }

  void _okHeld() {
    _okTimer?.cancel();
    if (_okDownAt == null || _okLong || !mounted) return;
    _okLong = true;
    _okDownAt = null;
    swallowHeldKey(_okKeys);
    _openOptions();
  }

  void _openList() {
    _hideTimer?.cancel();
    setState(() {
      _list = true;
      _listShown = null;
      _overlay = false;
    });
  }

  void _closeList() {
    setState(() {
      _list = false;
      _listShown = null;
    });
    _focus.requestFocus();
  }

  void _restart() {
    _replay = _restartable;
    _open();
  }

  void _goLive() {
    _replay = null;
    _open();
  }

  String _hm(DateTime t) => widget.state.time(t);

  String _infoLine(Channel c) {
    final replay = _replay;
    if (replay != null) {
      return '${context.l10n.catchUpLine(replay.title)}  ·  '
          '${_hm(replay.start)}–${_hm(replay.stop)}';
    }
    final now = _now, next = _next;
    return [
      if (now != null) context.l10n.nowLine(now.title),
      if (next != null) '${_hm(next.start)} ${next.title}',
      if (now == null && next == null) c.groupTitle ?? '',
    ].join('   ·   ');
  }

  /// Remote hint as (icon, text); icons rather than ◀ ▶ characters, which
  /// Android renders as colour emoji.
  (IconData, String)? get _hint {
    if (_replay != null) {
      return (Icons.arrow_forward_rounded, context.l10n.backToLive);
    }
    if (_restartable != null) {
      return (Icons.arrow_back_rounded, context.l10n.watchFromStart);
    }
    return null;
  }

  String _fitName(BoxFit fit) => switch (fit) {
    BoxFit.cover => context.l10n.fitZoom,
    BoxFit.fill => context.l10n.fitStretch,
    _ => context.l10n.fitFit,
  };

  /// Remote and keyboard options for what's playing: audio and subtitles,
  /// picture size, version, programme details, favourite, last channel.
  Future<void> _openOptions() async {
    _hideTimer?.cancel();
    final state = widget.state;
    final l = context.l10n;
    final c = _channel;
    final p = _replay ?? _now;
    final previous = _previous;
    final back = previous == null || previous.index >= previous.channels.length
        ? null
        : previous.channels[previous.index];
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialog) {
          void close(VoidCallback then) {
            Navigator.of(dialog).pop();
            then();
          }

          final favourite = state.isFavourite(c);
          var first = true;
          // A row per option, its current value on the right; only the
          // focused one is a card.
          Widget action(
            IconData icon,
            String label,
            VoidCallback onPressed, {
            String? value,
          }) {
            final autofocus = first;
            first = false;
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: FocusCard(
                autofocus: autofocus,
                quiet: true,
                radius: 14,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                onPressed: onPressed,
                child: Builder(
                  builder: (context) {
                    final lit = Lit.of(context);
                    final muted = lit
                        ? const Color(0xFF5F6368)
                        : ZaplineColors.textMuted;
                    return Row(
                      children: [
                        Icon(icon, size: 22, color: muted),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (value != null) ...[
                          const SizedBox(width: 12),
                          Text(
                            value,
                            style: TextStyle(fontSize: 15, color: muted),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            );
          }

          return Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 60,
                      offset: Offset(0, 20),
                    ),
                  ],
                ),
                child: Material(
                  color: ZaplineColors.surface.withValues(alpha: 0.97),
                  borderRadius: BorderRadius.circular(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 26, 18, 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // The channel, and what's on it.
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  state.displayName(c),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (p != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      '${p.title} · ${_hm(p.start)}–${_hm(p.stop)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        color: ZaplineColors.textMuted,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const Divider(height: 1, color: Color(0x12FFFFFF)),
                          const SizedBox(height: 12),
                          action(
                            Icons.subtitles_outlined,
                            l.audioAndSubtitles,
                            () => close(_tracks),
                          ),
                          action(
                            Icons.aspect_ratio_rounded,
                            l.pictureSizeSetting,
                            value: _fitName(state.settings.videoFit),
                            () {
                              _cycleFit();
                              setDialog(() {});
                            },
                          ),
                          if (state.versionsOf(c).length > 1)
                            action(
                              Icons.hd_outlined,
                              l.channelVersion,
                              value: state.qualityOf(c),
                              () => close(_pickVersion),
                            ),
                          if (_replay != null)
                            action(
                              Icons.live_tv_rounded,
                              l.backToLive,
                              () => close(_goLive),
                            )
                          else if (_restartable != null)
                            action(
                              Icons.replay_rounded,
                              l.watchFromStart,
                              () => close(_restart),
                            ),
                          if (p != null)
                            action(
                              Icons.info_outline_rounded,
                              l.programmeInfo,
                              () => close(() => _showInfo(c, p)),
                            ),
                          action(
                            favourite
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            favourite
                                ? l.removeFromFavourites
                                : l.addToFavourites,
                            () {
                              state.toggleFavourite(c);
                              setDialog(() {});
                            },
                          ),
                          if (back != null)
                            action(
                              Icons.history_rounded,
                              l.backToChannel(state.displayName(back)),
                              () => close(_recall),
                            ),
                          action(
                            Icons.format_list_bulleted_rounded,
                            l.channelList,
                            () => close(_openList),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted) _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    // Showing again: drawn before it slides in.
    if (_overlay) _infoBarGone = false;
    final fullScreen = DesktopWindow.fullScreen.value;
    final mini = DesktopWindow.mini.value;
    // A phone's picture-in-picture or the desktop mini player: the
    // picture alone.
    final pip = DeviceControls.inPip.value || mini;
    return PopScope(
      // Back (Esc) closes the channel list, then full screen, before
      // leaving the player.
      canPop: !_list && !fullScreen && !mini,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_list) {
          _closeList();
        } else if (mini) {
          DesktopWindow.exitMini();
        } else if (fullScreen) {
          DesktopWindow.exitFullScreen();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: Listener(
            // Mouse: moving shows the info bar, the wheel zaps.
            onPointerHover: (_) {
              if (!_overlay) _showOverlay();
            },
            onPointerSignal: (e) {
              if (e is PointerScrollEvent && e.scrollDelta.dy != 0) {
                // The volume button may take this scroll first.
                GestureBinding.instance.pointerSignalResolver.register(
                  e,
                  (_) => _zap(e.scrollDelta.dy > 0 ? 1 : -1),
                );
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => context.isPhone && _overlay
                  ? setState(() => _overlay = false)
                  : _showOverlay(),
              // Phones: up and down on the left third sets the brightness,
              // on the right third the volume, in the middle a deliberate
              // swipe zaps. A short drag, or one from the top edge pulling
              // down the system bar, does nothing.
              onVerticalDragStart: (d) {
                _dragFrom = d.localPosition.dy < 40 ? null : 0;
                _level = null;
                final w = MediaQuery.sizeOf(context).width;
                if (_dragFrom == null || !context.isPhone) return;
                final x = d.localPosition.dx;
                if (x < w / 3) _startLevel(_Level.brightness);
                if (x > w * 2 / 3) _startLevel(_Level.volume);
              },
              onVerticalDragUpdate: (d) {
                if (_dragFrom != null) _dragFrom = _dragFrom! + d.delta.dy;
                if (_levelKind != null) _moveLevel(d.delta.dy);
              },
              onVerticalDragEnd: (d) {
                final moved = _dragFrom;
                _dragFrom = null;
                if (_levelKind != null) {
                  _levelKind = null;
                  return;
                }
                if (moved == null) return;
                final v = d.primaryVelocity ?? 0;
                if (moved.abs() >= 72 || v.abs() >= 900) {
                  _zap((moved.abs() >= 72 ? moved : v) < 0 ? 1 : -1);
                }
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Android draws the picture in a native view that would
                  // swallow taps, leaving no way to bring the controls back.
                  // A double click on the picture itself (not on the
                  // controls, which stay instant) is full screen, as video
                  // players do on a computer.
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTap: DesktopWindow.supported
                        ? DesktopWindow.toggleFullScreen
                        : null,
                    child: IgnorePointer(
                      child: _engine.buildView(
                        fit: widget.state.settings.videoFit,
                      ),
                    ),
                  ),
                  // The mini player moves with the mouse; a double click
                  // brings the window back.
                  if (mini)
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (_) => DesktopWindow.startDragging(),
                        onDoubleTap: DesktopWindow.exitMini,
                      ),
                    ),
                  // In picture-in-picture only the picture shows.
                  if (!pip) ...[
                    ValueListenableBuilder<bool>(
                      valueListenable: _spinner,
                      builder: (context, on, _) =>
                          on ? _loadingView() : const SizedBox.shrink(),
                    ),
                    if (_error != null) _errorView(),
                    if (_digits.isNotEmpty)
                      Positioned(top: 40, right: 56, child: _digitPreview()),
                    Positioned(
                      top: 40,
                      left: 0,
                      right: 0,
                      child: Center(child: VolumeBadge(sound: _sound)),
                    ),
                    if (context.isPhone)
                      Positioned.fill(
                        child: IgnorePointer(
                          ignoring: !_overlay,
                          child: AnimatedOpacity(
                            opacity: _overlay ? 1 : 0,
                            duration: const Duration(milliseconds: 180),
                            child: ListenableBuilder(
                              listenable: Listenable.merge([
                                _guideShown,
                                _infoShown,
                              ]),
                              builder: (context, _) => _phoneControls(_channel),
                            ),
                          ),
                        ),
                      )
                    else
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 180),
                        left: 0,
                        right: 0,
                        // All the way out: a strip left showing darkened
                        // the picture and kept Flutter drawing over it.
                        bottom: _overlay ? 0 : -_infoBarHeight,
                        onEnd: () {
                          if (!_overlay && mounted) {
                            setState(() => _infoBarGone = true);
                          }
                        },
                        // Gone once out of sight: nothing drawn over the
                        // video while it plays.
                        child: Visibility(
                          visible: _overlay || !_infoBarGone,
                          maintainState: true,
                          // Rebuild when switching between mouse and keys,
                          // and when what's on or the zap time change.
                          child: ListenableBuilder(
                            listenable: Listenable.merge([
                              InputMode.instance,
                              _guideShown,
                              _infoShown,
                            ]),
                            builder: (context, _) => _infoBar(_channel),
                          ),
                        ),
                      ),
                    if (_list && context.isPhone)
                      Positioned.fill(
                        child: GestureDetector(
                          onTap: _closeList,
                          child: const ColoredBox(color: Colors.black45),
                        ),
                      ),
                    if (_list)
                      Positioned(
                        top: 0,
                        bottom: 0,
                        left: 0,
                        width: MediaQuery.sizeOf(context).width < 480
                            ? MediaQuery.sizeOf(context).width
                            : 400,
                        // The same widget while nothing it shows changed:
                        // the overlay hiding, say, doesn't rebuild every row.
                        child: _listShown ??= _ChannelList(
                          state: widget.state,
                          channels: _channels,
                          current: _index,
                          guide: _guideShown,
                          onSelected: (i) {
                            _closeList();
                            _goTo(i);
                          },
                        ),
                      ),
                    ValueListenableBuilder(
                      valueListenable: _levelShown,
                      builder: (context, level, _) => level == null
                          ? const SizedBox.shrink()
                          : Center(child: _LevelBadge(level.$1, level.$2)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _cycleFit() {
    final s = widget.state.settings;
    s.videoFit = switch (s.videoFit) {
      BoxFit.contain => BoxFit.cover,
      BoxFit.cover => BoxFit.fill,
      _ => BoxFit.contain,
    };
    // Only the picture changes: no need to reload every list.
    widget.state.displayChanged();
    setState(() {});
    _showOverlay();
  }

  /// Touch controls on phones: back, channel and tools on top; previous
  /// channel, from the start / back to live and next channel in the middle;
  /// the programme with what comes next and its progress below. Tapping
  /// the picture shows or hides them.
  Widget _phoneControls(Channel c) {
    final l = context.l10n;
    final replay = _replay;
    final next = _next;
    final p = replay ?? _now;
    final t = DateTime.now();
    final progress = p == null || replay != null
        ? null
        : (t.difference(p.start).inSeconds /
                  p.stop.difference(p.start).inSeconds)
              .clamp(0.0, 1.0);
    const shadow = [Shadow(blurRadius: 8)];

    Widget tool(IconData icon, String tip, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(left: 4),
      child: IconButton(
        tooltip: tip,
        // Up to six tools share the top row of a phone held upright.
        visualDensity: VisualDensity.compact,
        style: IconButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.12),
          foregroundColor: Colors.white,
        ),
        onPressed: () {
          _hideTimer?.cancel();
          onTap();
        },
        icon: Icon(icon),
      ),
    );

    Widget round(
      IconData icon,
      String tip,
      VoidCallback onTap, {
      double size = 60,
      String? caption,
    }) => Material(
      color: Colors.black.withValues(alpha: 0.42),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          onTap();
          _showOverlay();
        },
        child: Tooltip(
          message: tip,
          child: SizedBox.square(
            dimension: size,
            // A caption inside a circle can't grow much with large text.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.15,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: size * 0.46, color: Colors.white),
                  if (caption != null)
                    Text(
                      caption,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xC0000000),
            Colors.transparent,
            Colors.transparent,
            Color(0xD9000000),
          ],
          stops: [0, 0.32, 0.58, 1],
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 16, 10),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: l.back,
                    color: Colors.white,
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  // Upright there is little room: the tools come first.
                  if (MediaQuery.sizeOf(context).width >= 600) ...[
                    ChannelLogo(channel: c, width: 52, height: 36),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${widget.state.channelNumber(c, _index)} · '
                                '${widget.state.displayName(c)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  shadows: shadow,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              flex: 0,
                              child: FittedBox(
                                child: _Badge(live: replay == null),
                              ),
                            ),
                          ],
                        ),
                        if (c.groupTitle != null)
                          Text(
                            c.groupTitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFFC9D2DE),
                            ),
                          ),
                      ],
                    ),
                  ),
                  ..._tools(c, p, tool),
                ],
              ),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    round(
                      Icons.skip_previous_rounded,
                      l.previousChannel,
                      () => _zap(-1),
                    ),
                    const SizedBox(width: 48),
                    if (replay != null)
                      round(
                        Icons.live_tv_rounded,
                        l.backToLive,
                        _goLive,
                        size: 76,
                        caption: l.liveShort,
                      )
                    else if (_restartable != null)
                      round(
                        Icons.replay_rounded,
                        l.watchFromStart,
                        _restart,
                        size: 76,
                        caption: l.startShort,
                      )
                    else
                      const SizedBox(width: 76),
                    const SizedBox(width: 48),
                    round(
                      Icons.skip_next_rounded,
                      l.nextChannel,
                      () => _zap(1),
                    ),
                  ],
                ),
              ),
              if (p != null)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Flexible(
                            child: Text(
                              p.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                shadows: shadow,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '${_hm(p.start)}–${_hm(p.stop)}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFFC9D2DE),
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(
                              replay == null && next != null
                                  ? l.nextAt(_hm(next.start), next.title)
                                  : '',
                              textAlign: TextAlign.right,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFFC9D2DE),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (progress != null) ...[
                        const SizedBox(height: 8),
                        LayoutBuilder(
                          builder: (context, box) => Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                height: 4,
                                decoration: BoxDecoration(
                                  color: Colors.white24,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              Container(
                                height: 4,
                                width: box.maxWidth * progress,
                                decoration: BoxDecoration(
                                  color: ZaplineColors.accent,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              Positioned(
                                left: box.maxWidth * progress - 7,
                                top: -5,
                                child: Container(
                                  width: 14,
                                  height: 14,
                                  decoration: const BoxDecoration(
                                    color: ZaplineColors.accent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                l.swipeHint,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFFC9D2DE),
                                ),
                              ),
                            ),
                            Text(
                              l.timeLeft(p.stop.difference(t)),
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFFC9D2DE),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The phone's tools, most used last (nearest the thumb). Upright there
  /// is room for the channel's name and three of them: the rest go in a
  /// "More" menu.
  List<Widget> _tools(
    Channel c,
    Programme? p,
    Widget Function(IconData, String, VoidCallback) tool,
  ) {
    final l = context.l10n;
    final state = widget.state;
    final favourite = state.isFavourite(c);
    final all = <(IconData, String, VoidCallback)>[
      if (p != null)
        (Icons.info_outline_rounded, l.programmeInfo, () => _showInfo(c, p)),
      (
        favourite ? Icons.star_rounded : Icons.star_outline_rounded,
        favourite ? l.removeFromFavourites : l.addToFavourites,
        () => setState(() => state.toggleFavourite(c)),
      ),
      (Icons.cast_rounded, l.castButton, _sendToTv),
      if (state.versionsOf(c).length > 1)
        (Icons.hd_outlined, l.channelVersion, _pickVersion),
      (Icons.aspect_ratio_rounded, l.pictureSize, _cycleFit),
      (Icons.subtitles_outlined, l.audioAndSubtitles, _tracks),
      (Icons.format_list_bulleted_rounded, l.channelList, _openList),
    ];
    if (MediaQuery.sizeOf(context).width >= 600) {
      return [for (final (i, t, f) in all) tool(i, t, f)];
    }
    final shown = all.sublist(all.length - 2);
    final more = all.sublist(0, all.length - 2);
    return [
      Padding(
        padding: const EdgeInsets.only(left: 4),
        child: PopupMenuButton<VoidCallback>(
          tooltip: l.moreOptions,
          icon: const Icon(Icons.more_horiz_rounded),
          style: IconButton.styleFrom(
            backgroundColor: Colors.white.withValues(alpha: 0.12),
            foregroundColor: Colors.white,
            visualDensity: VisualDensity.compact,
          ),
          onOpened: () => _hideTimer?.cancel(),
          onCanceled: _showOverlay,
          onSelected: (f) => f(),
          itemBuilder: (_) => [
            for (final (icon, text, f) in more)
              PopupMenuItem(
                value: f,
                child: Row(
                  children: [
                    Icon(icon, size: 20),
                    const SizedBox(width: 14),
                    Flexible(child: Text(text)),
                  ],
                ),
              ),
          ],
        ),
      ),
      for (final (i, t, f) in shown) tool(i, t, f),
    ];
  }

  /// The programme's sheet; its actions act on this player.
  void _showInfo(Channel c, Programme p) => showProgrammeSheet(
    context,
    state: widget.state,
    channels: _channels,
    index: _index,
    programme: p,
    onPlay: (replay) {
      _replay = replay;
      _open();
    },
  );

  Future<void> _tracks() =>
      showTracksSheet(context, _engine, onPicked: _showOverlay);

  /// Set as [_error] when a replay has no archive or a stream never
  /// started; translated when shown (opening can happen before
  /// translations are available).
  static const _noArchive = '\u0000no-archive';
  static const _streamTimeout = '\u0000timeout';

  /// The number being typed, with the channel it will open.
  Widget _digitPreview() {
    final n = int.tryParse(_digits);
    final found = n == null ? null : _channelNumbered(n);
    final name = found == null
        ? (n == null || n == 0 ? null : context.l10n.noChannelNumber(n))
        : widget.state.displayName(found.$1[found.$2]);
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 12),
      decoration: BoxDecoration(
        color: ZaplineColors.ground.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _digits,
            style: const TextStyle(
              fontSize: 64,
              fontWeight: FontWeight.w600,
              color: ZaplineColors.accent,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          if (name != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w500,
                  color: found == null
                      ? ZaplineColors.textMuted
                      : ZaplineColors.text,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// A spinner while the channel starts or the stream catches up, with the
  /// attempt when it reconnects by itself.
  Widget _loadingView() => IgnorePointer(
    child: Center(
      child: Semantics(
        label: context.l10n.loadingChannel,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox.square(
              dimension: 56,
              child: CircularProgressIndicator(
                strokeWidth: 5,
                color: ZaplineColors.accent,
              ),
            ),
            if (_retries > 0) ...[
              const SizedBox(height: 18),
              Text(
                context.l10n.reconnecting(_retries, _triesFor),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                  shadows: [Shadow(blurRadius: 8)],
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _errorView() {
    final l = context.l10n;
    final noArchive = _error == _noArchive;
    final keys = !InputMode.instance.touch && !InputMode.instance.pointer;
    final detail = switch (_error) {
      _noArchive => l.noArchive,
      _streamTimeout => l.streamTimeout,
      final e? => e,
      null => '',
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _replay == null ? l.channelUnavailable : l.archiveUnavailable,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              noArchive
                  ? l.pressRightForLive
                  : keys
                  ? l.pressOkToRetry
                  : l.tryAnotherChannelTouch,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                color: ZaplineColors.textMuted,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              detail,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                color: ZaplineColors.textMuted,
              ),
            ),
            if (!keys) ...[
              const SizedBox(height: 20),
              ExcludeFocus(
                child: noArchive
                    ? FilledButton.icon(
                        onPressed: _goLive,
                        icon: const Icon(Icons.live_tv_rounded),
                        label: Text(l.backToLive),
                      )
                    : FilledButton.icon(
                        onPressed: _retryNow,
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(l.retry),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Buttons for mouse and touch users. Not focusable: remote and keyboard
  /// users have keys for all of these.
  Widget _pointerControls() => ExcludeFocus(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: () => _zap(-1),
          icon: const Icon(Icons.keyboard_arrow_up_rounded),
          tooltip: context.l10n.prevChannelKey,
        ),
        IconButton(
          onPressed: () => _zap(1),
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          tooltip: context.l10n.nextChannelKey,
        ),
        IconButton(
          onPressed: _openList,
          icon: const Icon(Icons.list_rounded),
          tooltip: context.l10n.channelListKey,
        ),
        IconButton(
          onPressed: _openOptions,
          icon: const Icon(Icons.tune_rounded),
          tooltip: context.l10n.playerOptions,
        ),
        // Click mutes; the wheel over it sets the volume (elsewhere the
        // wheel zaps).
        Listener(
          onPointerSignal: (e) {
            if (e is PointerScrollEvent && e.scrollDelta.dy != 0) {
              GestureBinding.instance.pointerSignalResolver.register(e, (_) {
                _sound.step(e.scrollDelta.dy < 0 ? 5 : -5);
                setState(() {});
              });
            }
          },
          child: IconButton(
            onPressed: () => setState(_sound.toggleMute),
            icon: Icon(_sound.icon),
            tooltip: context.l10n.volumeKey,
          ),
        ),
        if (DesktopWindow.supported)
          IconButton(
            onPressed: DesktopWindow.toggleMini,
            icon: const Icon(Icons.picture_in_picture_alt_rounded),
            tooltip: context.l10n.miniPlayerKey,
          ),
        if (DesktopWindow.supported)
          IconButton(
            onPressed: DesktopWindow.toggleFullScreen,
            icon: Icon(
              DesktopWindow.fullScreen.value
                  ? Icons.fullscreen_exit_rounded
                  : Icons.fullscreen_rounded,
            ),
            tooltip: DesktopWindow.fullScreen.value
                ? context.l10n.exitFullScreen
                : context.l10n.fullScreenKey,
          ),
        if (_replay != null)
          TextButton.icon(
            onPressed: _goLive,
            icon: const Icon(Icons.live_tv_rounded),
            label: Text(context.l10n.backToLive),
          )
        else if (_restartable != null)
          TextButton.icon(
            onPressed: _restart,
            icon: const Icon(Icons.replay_rounded),
            label: Text(context.l10n.fromTheStart),
          ),
      ],
    ),
  );

  Widget _infoBar(Channel c) {
    final now = DateTime.now().toUtc();
    final on = _replay == null ? _now : null;
    final progress =
        on != null && !now.isBefore(on.start) && now.isBefore(on.stop)
        ? now.difference(on.start).inSeconds /
              on.stop.difference(on.start).inSeconds
        : null;
    // Fades in from the picture instead of a hard-edged bar over it.
    return Container(
      height: _infoBarHeight,
      padding: const EdgeInsets.fromLTRB(56, 56, 56, 30),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            ZaplineColors.ground.withValues(alpha: 0),
            ZaplineColors.ground.withValues(alpha: 0.82),
            ZaplineColors.ground.withValues(alpha: 0.95),
          ],
          stops: const [0, 0.45, 1],
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ChannelLogo(channel: c, width: 96, height: 64),
          ),
          const SizedBox(width: 24),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${widget.state.channelNumber(c, _index)}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                        color: ZaplineColors.textMuted,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 10),
                    _Badge(live: _replay == null),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  widget.state.displayName(c),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 30,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _infoLine(c),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    color: ZaplineColors.textMuted,
                  ),
                ),
                if (progress != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: SizedBox(
                      width: 360,
                      child: LinearProgressIndicator(
                        value: progress.clamp(0.0, 1.0),
                        minHeight: 3,
                        borderRadius: BorderRadius.circular(2),
                        color: ZaplineColors.accent,
                        backgroundColor: ZaplineColors.text.withValues(
                          alpha: 0.18,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (InputMode.instance.pointer) _pointerControls(),
              if (!InputMode.instance.pointer)
                for (final (icon, text) in [
                  ?_hint,
                  (
                    Icons.radio_button_checked_rounded,
                    context.l10n.holdOkForOptions,
                  ),
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 16, color: ZaplineColors.textMuted),
                        const SizedBox(width: 6),
                        Text(
                          text,
                          style: const TextStyle(
                            fontSize: 14,
                            color: ZaplineColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
              Text(
                // The zap time only matters when measuring engines and
                // devices; users see the clock.
                kReleaseMode || _lastZap == null
                    ? _hm(DateTime.now())
                    : '${_engine.name} · zap ${_lastZap!.inMilliseconds} ms',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w500,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What a drag on a side of the phone's picture sets.
enum _Level { brightness, volume }

/// The brightness or volume being set by a drag, in the middle of the
/// picture.
class _LevelBadge extends StatelessWidget {
  const _LevelBadge(this.kind, this.value);

  final _Level kind;
  final double value;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: ZaplineColors.ground.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            kind == _Level.brightness
                ? Icons.brightness_6_rounded
                : value == 0
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            size: 26,
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 140,
            child: LinearProgressIndicator(
              value: value,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              color: ZaplineColors.accent,
              backgroundColor: ZaplineColors.line,
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 40,
            child: Text(
              '${(value * 100).round()}',
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A channel tuned in: the list it was in and where.
class _Tuned {
  const _Tuned(this.channels, this.index);

  final List<Channel> channels;
  final int index;

  bool same(_Tuned o) =>
      ZaplineDatabase.channelKey(channels[index]) ==
      ZaplineDatabase.channelKey(o.channels[o.index]);
}

/// Channels of the list being watched, over the left of the picture. Opens
/// on the current channel; OK switches, Back closes.
class _ChannelList extends StatefulWidget {
  const _ChannelList({
    required this.state,
    required this.channels,
    required this.current,
    required this.guide,
    required this.onSelected,
  });

  final AppState state;
  final List<Channel> channels;
  final int current;

  /// Ticks when what's on may have changed (the clock, guides arriving).
  final Listenable guide;
  final ValueChanged<int> onSelected;

  @override
  State<_ChannelList> createState() => _ChannelListState();
}

class _ChannelListState extends State<_ChannelList> {
  static const _rowHeight = 72.0;

  late final _scroll = ScrollController(
    initialScrollOffset:
        (widget.current - 3).clamp(0, 1 << 30) *
        scaledExtent(context, _rowHeight),
  );

  final _currentFocus = FocusNode(debugLabel: 'current channel');

  @override
  void initState() {
    super.initState();
    // The player holds focus, so autofocus alone would not move it here.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _currentFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _currentFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    color: ZaplineColors.ground.withValues(alpha: 0.94),
    child: FocusTraversalGroup(
      child: ListenableBuilder(
        listenable: widget.guide,
        builder: (context, _) => _rows(context),
      ),
    ),
  );

  Widget _rows(BuildContext context) => ListView.builder(
    controller: _scroll,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    itemCount: widget.channels.length,
    itemExtent: scaledExtent(context, _rowHeight),
    itemBuilder: (context, i) {
      final c = widget.channels[i];
      final (now, _) = widget.state.nowNext(c);
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: FocusCard(
          focusNode: i == widget.current ? _currentFocus : null,
          selected: i == widget.current,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          onPressed: () => widget.onSelected(i),
          child: Row(
            children: [
              SizedBox(
                width: 44,
                child: Text(
                  '${widget.state.channelNumber(c, i)}',
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              ChannelLogo(channel: c, width: 48, height: 34),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.state.displayName(c),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    if (now != null)
                      // The card's own colour, faded: readable on the
                      // focused row without a layer per row.
                      Builder(
                        builder: (context) => Text(
                          now.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: DefaultTextStyle.of(context).style.color
                                ?.withValues(alpha: 0.75),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Badge extends StatelessWidget {
  const _Badge({required this.live});

  final bool live;

  @override
  Widget build(BuildContext context) {
    // A dot and a word, tinted: a solid red label shouted over the picture.
    final color = live ? ZaplineColors.live : ZaplineColors.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (live) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            live ? context.l10n.liveBadge : context.l10n.catchUpBadge,
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
