import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:zapline_core/zapline_core.dart';
import 'package:zapline_data/zapline_data.dart';

import 'secret_store.dart';
import 'countries.dart';
import 'db_write.dart';
import 'format.dart';
import 'free_epg.dart';
import 'settings.dart';
import 'updates.dart';

/// What the user typed or pasted on the "add source" screen.
class SourceInput {
  const SourceInput({
    required this.url,
    this.username = '',
    this.password = '',
    this.guideUrl = '',
  });

  final String url;
  final String username;
  final String password;

  /// Optional extra XMLTV guide.
  final String guideUrl;

  List<String> get _guides =>
      guideUrl.trim().isEmpty ? const [] : [guideUrl.trim()];

  /// Builds the record to persist: explicit credentials or credentials found
  /// in the URL mean Xtream, anything else is an M3U playlist.
  SourceRecord toRecord(String id) {
    final trimmed = url.trim();
    if (username.isNotEmpty) {
      final u = Uri.parse(
        trimmed.contains('://') ? trimmed : 'http://$trimmed',
      );
      return SourceRecord(
        id: id,
        kind: SourceKind.xtream,
        name: u.host,
        url: trimmed,
        username: username.trim(),
        password: password,
        extraGuideUrls: _guides,
      );
    }
    final creds = detectXtreamCredentials(trimmed);
    if (creds != null) {
      return SourceRecord(
        id: id,
        kind: SourceKind.xtream,
        name: creds.baseUrl.host,
        url: creds.baseUrl.toString(),
        username: creds.username,
        password: creds.password,
        extraGuideUrls: _guides,
      );
    }
    return SourceRecord(
      id: id,
      kind: SourceKind.m3u,
      name: Uri.tryParse(trimmed)?.host ?? trimmed,
      url: trimmed,
      extraGuideUrls: _guides,
    );
  }
}

typedef SyncRunner = Future<SyncResult> Function(
  SourceRecord source,
  void Function(SyncProgress) onProgress,
);

/// Runs [SourceSync] on a background isolate with its own database
/// connection, so parsing a large guide never blocks the UI.
/// [guideDays] is read at each sync, so a settings change applies to the
/// next refresh.
SyncRunner isolateSyncRunner(String dbPath, {int Function()? guideDays}) =>
    (source, onProgress) async {
      final port = ReceivePort();
      final send = port.sendPort;
      final sub = port.listen((m) => onProgress(m as SyncProgress));
      try {
        return await _syncInIsolate(
          dbPath,
          source,
          send,
          guideDays?.call() ?? 7,
        );
      } finally {
        await sub.cancel();
        port.close();
      }
    };

// Kept separate so the closure sent to the isolate captures only these three
// sendable values, not the caller's scope (which holds the app state).
Future<SyncResult> _syncInIsolate(
  String dbPath,
  SourceRecord source,
  SendPort progress,
  int guideDays,
) => Isolate.run(() async {
  final db = ZaplineDatabase.open(dbPath);
  try {
    return await SourceSync(
      db,
      guideAhead: Duration(days: guideDays),
    ).sync(source, onProgress: progress.send);
  } finally {
    db.close();
  }
});

/// Runs a job on another isolate with its own connection to the database,
/// for work that would hold up the screen (matching every channel to the
/// guides, searching the whole guide).
typedef DatabaseRunner = Future<R> Function<R>(R Function(ZaplineDatabase) job);

/// A [DatabaseRunner] over the database file at [dbPath].
DatabaseRunner isolateDatabaseRunner(String dbPath) =>
    <R>(job) => _runOnIsolate(dbPath, job);

// Top level, so the closure sent to the isolate holds only these two.
Future<R> _runOnIsolate<R>(String dbPath, R Function(ZaplineDatabase) job) =>
    Isolate.run(() {
      final db = ZaplineDatabase.open(dbPath);
      try {
        return job(db);
      } finally {
        db.close();
      }
    });

GuideCoverage _rebuildLinks(ZaplineDatabase db) => db.rebuildGuideLinks();

int _listsStamp(ZaplineDatabase db) => db.listsStamp();

List<(Channel, Programme)> Function(ZaplineDatabase) _programmeSearch(
  String query,
  DateTime from,
  ChannelVisibility visibility,
) =>
    (db) => db.searchProgrammes(query, from: from, visibility: visibility);

List<Movie> Function(ZaplineDatabase) _movieSearch(String query) =>
    (db) => db.searchMovies(query);

List<Show> Function(ZaplineDatabase) _showSearch(String query) =>
    (db) => db.searchShows(query);

/// How channel versions merge: see [AppState._mergeVersionsOf].
typedef _MergeOptions = ({
  bool merge,
  bool saveData,
  Map<String, String> choices,
  bool acrossSources,
});

/// [group]'s channels, merged, for [AppState.channelsReady] on another
/// isolate.
(List<Channel>, Map<String, List<Channel>>) Function(ZaplineDatabase)
_channelJob(
  String? group,
  ChannelVisibility visibility,
  _MergeOptions options,
) =>
    (db) => AppState._mergeVersionsOf(
      db.channels(group: group, visibility: visibility),
      options,
      options.acrossSources ? db.guideLinks() : null,
    );

/// [AppState._likelyCountryOf] on another isolate.
String? Function(ZaplineDatabase) _likelyCountryJob(String sourceId) =>
    (db) => AppState._likelyCountryOf(db, sourceId);

/// [AppState._needingGuideOf] on another isolate.
List<Channel> Function(ZaplineDatabase) _needingGuideJob(
  String sourceId,
  ChannelVisibility visibility,
  _MergeOptions options,
  Set<String> noGuide,
  bool acrossSources,
) =>
    (db) => AppState._needingGuideOf(
      db,
      sourceId,
      visibility,
      options,
      noGuide,
      acrossSources ? db.guideLinks() : null,
    );

/// App-wide state backed by the local database.
class AppState extends ChangeNotifier {
  AppState(
    this.db, {
    required this.syncRunner,
    SecretStore? secrets,
    this.guideFetcher,
    this.vod,
    this.updater,
    this.background,
  }) : secrets = secrets ?? MemorySecretStore() {
    _upgradeFreeEpgs();
    _reload();
  }

  /// Sources using a country's free EPG get guides added to the catalogue
  /// since, without asking again.
  void _upgradeFreeEpgs() {
    for (final s in db.sources()) {
      final missing = [
        for (final c in FreeEpg.countries)
          if (c.urls.any(s.extraGuideUrls.contains))
            for (final u in c.urls)
              if (!s.extraGuideUrls.contains(u)) u,
      ];
      if (missing.isEmpty) continue;
      db.saveSource(
        s.copyWith(extraGuideUrls: [...s.extraGuideUrls, ...missing]),
      );
    }
  }

  final ZaplineDatabase db;
  final SyncRunner syncRunner;

  /// Runs heavy database work off screen; `null` runs it here (tests).
  final DatabaseRunner? background;

  /// [job] on another isolate when there is one, here otherwise (tests).
  Future<R> _offScreen<R>(R Function(ZaplineDatabase) job) async {
    final run = background;
    return run == null ? job(db) : run(job);
  }

  final SecretStore secrets;

  /// Passwords loaded from [secrets], by source id.
  final _passwords = <String, String>{};

  /// False when the platform keystore failed (e.g. no libsecret on a Linux
  /// desktop); passwords then stay in the database as before.
  bool _keystoreWorks = true;

  static String _secretKey(String sourceId) => 'source:$sourceId:password';

  /// Loads passwords from the keystore, moving any still stored in the
  /// database (older versions) into it. Call once before showing the UI.
  Future<void> loadSecrets() => _secretsLoading ??= _loadSecrets();

  /// Set once loading starts; syncs wait for it so they never run with a
  /// password that has not been read yet.
  Future<void>? _secretsLoading;

  Future<void> _loadSecrets() async {
    for (final s in db.sources()) {
      try {
        if (s.password.isNotEmpty) {
          await secrets.write(_secretKey(s.id), s.password);
          db.saveSource(s.copyWith(password: ''));
          _passwords[s.id] = s.password;
        } else {
          final pw = await secrets.read(_secretKey(s.id));
          if (pw != null) _passwords[s.id] = pw;
        }
      } catch (e) {
        _keystoreWorks = false;
        debugPrint('Keystore unavailable, passwords stay local');
        break;
      }
    }
    // Passwords change no list: the lists loading meanwhile still count
    // (reloading here loaded every channel twice at each start).
    _reload(lists: false);
    _hideOldCredentials();
    notifyListeners();
  }

  /// Whether passwords are in the system's keystore; when it doesn't work
  /// they stay in Zapline's own database, and Settings says so.
  bool get passwordsInKeystore => _keystoreWorks;

  List<SourceRecord> sources = const [];
  Set<String> _favouriteKeys = const {};
  List<String> groups = const [];
  int channelCount = 0;

  /// Progress of the sync in flight, if any. Changes several times a
  /// second while a guide downloads, so only [syncProgress] tells: the
  /// screens showing it listen to that, not to the whole state.
  SyncProgress? get progress => syncProgress.value;
  final syncProgress = ValueNotifier<SyncProgress?>(null);

  /// This state and [syncProgress] together, for screens showing both.
  late final Listenable withProgress = Listenable.merge([this, syncProgress]);

  String? syncingSourceId;

  bool get isEmpty => channelCount == 0 && movieCount == 0 && showCount == 0;

  /// Films and series across sources.
  int movieCount = 0;
  int showCount = 0;
  bool get hasMovies => movieCount > 0;
  bool get hasShows => showCount > 0;
  bool get isSyncing => syncingSourceId != null;

  /// Incremented whenever stored channels change; screens use it to cache
  /// query results.
  int version = 0;

  /// Incremented when favourites change: only the favourites list goes
  /// stale, not every channel list.
  int favouritesVersion = 0;

  /// Incremented when a channel is watched (the recent channels).
  int recentsVersion = 0;

  /// Bumped when programmes arrive or guide links change without the
  /// channels changing; what shows programmes listens to it alone, so a
  /// burst of guides fetched channel by channel doesn't rebuild every
  /// screen.
  final guideVersion = ValueNotifier<int>(0);

  /// The channel the player was on when it closed, so the list it was
  /// opened from can follow.
  final lastPlayed = ValueNotifier<Channel?>(null);

  @override
  void dispose() {
    _autoRefresh?.cancel();
    _firstRefresh?.cancel();
    _guideArrived?.cancel();
    guideVersion.dispose();
    lastPlayed.dispose();
    syncProgress.dispose();
    super.dispose();
  }

  /// Reads the sources and counts again. With [lists], the lists of
  /// channels already loaded are dropped too ([version] goes up).
  void _reload({bool lists = true}) {
    if (lists) {
      version++;
      _listSettings = _listSettingsNow;
    }
    sources = [
      for (final s in db.sources())
        s.password.isEmpty && _passwords.containsKey(s.id)
            ? s.copyWith(password: _passwords[s.id])
            : s,
    ];
    groups = db.groups();
    lockedGroups = db.lockedGroups();
    channelCount = db.channelCount();
    movieCount = db.movieCount();
    showCount = db.showCount();
    _favouriteKeys = db.favouriteKeys();
    _hasRecents = db.recents(limit: 1).isNotEmpty;
    // Names of channels that no longer exist pile up otherwise.
    if (_parsed.length > 60000) _parsed.clear();
  }

  // ------------------------------------------------------ preferences

  /// User preferences, stored in the database.
  late final settings = AppSettings(db);

  /// Parental lock opened with the PIN for this session.
  bool unlocked = false;

  Set<String> lockedGroups = const {};

  ChannelVisibility get _visibility =>
      unlocked ? ChannelVisibility.unlocked : ChannelVisibility.visible;

  bool isLocked(String group) => !unlocked && lockedGroups.contains(group);

  bool get hasPin => settings.pinHash != null;

  static String _hash(String pin) =>
      sha256.convert(utf8.encode('zapline-pin:$pin')).toString();

  void setPin(String? pin) {
    settings.pinHash = pin == null ? null : _hash(pin);
    if (pin == null) {
      // No PIN means nothing can stay locked.
      for (final s in sources) {
        for (final g in db.groupInfo(s.id)) {
          if (g.locked) db.setGroupLocked(s.id, g.title, false);
        }
      }
    }
    _reload();
    notifyListeners();
  }

  /// Opens locked groups for this session when [pin] is right.
  int _pinFailures = 0;
  DateTime? _pinWaitUntil;

  /// How long until the PIN can be tried again after several wrong ones.
  Duration? get pinRetryIn {
    final until = _pinWaitUntil;
    if (until == null) return null;
    final left = until.difference(DateTime.now());
    return left > Duration.zero ? left : null;
  }

  bool unlock(String pin) {
    if (pinRetryIn != null) return false;
    if (settings.pinHash != _hash(pin)) {
      // From the third wrong PIN, a growing wait: 30 s, 60 s… up to 5 min.
      _pinFailures++;
      if (_pinFailures >= 3) {
        final wait = 30 * (_pinFailures - 2);
        _pinWaitUntil = DateTime.now().add(
          Duration(seconds: wait > 300 ? 300 : wait),
        );
      }
      return false;
    }
    _pinFailures = 0;
    _pinWaitUntil = null;
    unlocked = true;
    _reload();
    notifyListeners();
    return true;
  }

  void lock() {
    unlocked = false;
    _reload();
    notifyListeners();
  }

  /// Redraws screens after a preference changed. Lists of channels load
  /// again only when a preference they are made with changed.
  void settingsChanged() {
    _reload(lists: _listSettings != _listSettingsNow);
    notifyListeners();
  }

  /// The preferences lists of channels are made with, when they last
  /// loaded.
  String? _listSettings;
  String get _listSettingsNow => [
    settings.mergeVersions,
    settings.saveData,
    settings.mergeSources,
    jsonEncode(settings.versionChoices),
    unlocked,
  ].join('|');

  /// Redraws screens after a preference that changes no list (the picture
  /// size), without reloading the channels.
  void displayChanged() => notifyListeners();

  /// Clock time in the user's 12/24-hour format.
  String time(DateTime t) => formatTime(t, h24: settings.clock24h);

  /// Number shown and dialled for [c] at [index] in its list.
  int channelNumber(Channel c, int index) =>
      settings.sequentialNumbers ? index + 1 : (c.number ?? index + 1);

  // --------------------------------------------------------- channels

  /// [group]'s channels (`null`: all of them), versions merged. Kept until
  /// the stored channels or the preferences change; a list loaded off
  /// screen by [channelsReady] is used here too.
  List<Channel> channels({String? group}) {
    _dropStaleLists();
    final cached = _lists[group];
    if (cached != null) return cached;
    final o = _mergeOptions;
    final (list, versions) = _mergeVersionsOf(
      db.channels(group: group, visibility: _visibility),
      o,
      o.acrossSources ? db.guideLinks() : null,
    );
    _versions.addAll(versions);
    return _lists[group] = list;
  }

  /// [group]'s channels when already loaded; otherwise `null`, and they
  /// load on another isolate (50,000 rows take a TV stick a second or
  /// two) and listeners are told when they are here.
  List<Channel>? channelsReady(String? group) {
    _dropStaleLists();
    final cached = _lists[group];
    if (cached != null) return cached;
    // A small playlist loads here at once: cheaper than another isolate.
    if (background == null || channelCount < 2000) {
      return channels(group: group);
    }
    if (!_loadingLists.contains(group)) {
      _loadingLists.add(group);
      final at = version;
      _offScreen(_channelJob(group, _visibility, _mergeOptions)).then(
        (r) {
          _loadingLists.remove(group);
          // Stale by now: the next ask loads again.
          if (at != version) return;
          final (list, versions) = r;
          _versions.addAll(versions);
          _lists[group] = list;
          notifyListeners();
        },
        onError: (Object e) {
          _loadingLists.remove(group);
          debugPrint('Channels not loaded: $e');
        },
      );
    }
    return null;
  }

  /// Every channel, loaded off screen when the list is large: for what
  /// needs the whole list after a tap or at start (resuming the last
  /// channel), without holding up the screen while 50,000 rows load.
  Future<List<Channel>> allChannels() async {
    final ready = channelsReady(null);
    if (ready != null) return ready;
    final done = Completer<List<Channel>>();
    void check() {
      if (done.isCompleted) return;
      // Loaded, or asked again after the lists were dropped meanwhile.
      final list = channelsReady(null);
      if (list != null) done.complete(list);
    }

    addListener(check);
    try {
      return await done.future.timeout(
        const Duration(seconds: 30),
        onTimeout: channels,
      );
    } finally {
      removeListener(check);
    }
  }

  final _lists = <String?, List<Channel>>{};
  final _loadingLists = <String?>{};
  int _listsAt = -1;

  void _dropStaleLists() {
    if (_listsAt == version) return;
    _listsAt = version;
    _lists.clear();
    _loadingLists.clear();
    _versions.clear();
  }

  List<Channel> search(String query) =>
      _mergeVersions(db.search(query, visibility: _visibility));

  // ------------------------------------------------ versions of a channel

  /// Every version of a merged channel by each version's key; filled as
  /// lists are merged, dropped when the stored channels change.
  final _versions = <String, List<Channel>>{};

  static final _parsed = <String, ChannelVariant>{};

  static ChannelVariant _variant(String name) =>
      _parsed[name] ??= ChannelVariant.parse(name);

  static String _versionKey(Channel c) =>
      '${c.sourceId}\u0000${_variant(c.name).key}';

  _MergeOptions get _mergeOptions => (
    merge: settings.mergeVersions,
    saveData: settings.saveData,
    choices: settings.versionChoices,
    // Across sources only when there are several.
    acrossSources: settings.mergeSources && sources.length > 1,
  );

  /// One entry per channel: its versions ("HD", "FHD", "4K", backups) fold
  /// into the preferred one, at the place of the first.
  List<Channel> _mergeVersions(List<Channel> list) {
    _dropStaleLists();
    final (out, versions) = _mergeVersionsOf(
      list,
      _mergeOptions,
      _mergeOptions.acrossSources ? db.guideLinks() : null,
    );
    _versions.addAll(versions);
    return out;
  }

  /// [list] merged, with every merged channel's versions by channel key.
  /// Versions are the same channel: in one source, names equal but for
  /// quality words ("Rai 1 HD", "Rai 1 FHD"); across sources (with
  /// [guides], each channel's guide channel), the same guide channel and
  /// the same plain name ("IT | Rai 1" and "RAI 1", but not "Rai 3" and
  /// "Rai 3 TGR Lazio", which share a guide). Static and plain, so it
  /// runs on another isolate as well.
  static (List<Channel>, Map<String, List<Channel>>) _mergeVersionsOf(
    List<Channel> list,
    _MergeOptions o, [
    Map<String, String>? guides,
  ]) {
    final versions = <String, List<Channel>>{};
    if (!o.merge || list.length < 2) return (list, versions);
    // Order of preference: best picture first, or HD first to save data.
    int rank(VideoQuality q) => o.saveData
        ? switch (q) {
            VideoQuality.hd || VideoQuality.unknown => 0,
            VideoQuality.sd => 1,
            VideoQuality.fhd => 2,
            VideoQuality.uhd => 3,
          }
        : -(q == VideoQuality.unknown ? VideoQuality.hd.index : q.index);

    // Union-find over the list's places: each rule joins a channel to the
    // first one sharing its key.
    final parent = List<int>.generate(list.length, (i) => i);
    int find(int i) {
      while (parent[i] != i) {
        parent[i] = parent[parent[i]];
        i = parent[i];
      }
      return i;
    }

    void join(Map<String, int> firstOf, String key, int i) {
      final first = firstOf.putIfAbsent(key, () => i);
      if (first == i) return;
      final a = find(first), b = find(i);
      // The earlier place stays the group's, so it keeps its place.
      if (a != b) a < b ? parent[b] = a : parent[a] = b;
    }

    final bySource = <String, int>{};
    final byGuide = <String, int>{};
    final byEpg = <String, int>{};
    final byName = <String, int>{};
    for (final (i, c) in list.indexed) {
      join(bySource, _versionKey(c), i);
      // The same guide id and name in one source: the same channel even
      // when the names differ by a country tag or punctuation ("IT: Rai 1
      // HD", "Rai 1 HD", "RAI 1 | HD").
      final epg = c.epgChannelId?.trim().toLowerCase();
      if (epg != null && epg.isNotEmpty) {
        final plain = normalizeChannelName(_variant(c.name).baseName);
        if (plain.isNotEmpty) {
          // Across sources too when merging them: guide ids are shared
          // between providers (the common XMLTV ones).
          final scope = o.acrossSources ? '' : c.sourceId;
          join(byEpg, '$scope\u0000$epg\u0000$plain', i);
        }
      }
      // Across sources, the same name, country tag included: "IT: Rai 2"
      // of one provider and "IT: Rai 2 HD" of another.
      if (o.acrossSources) join(byName, _variant(c.name).key, i);
      final guide = guides?[ZaplineDatabase.channelKey(c)];
      if (guide != null) {
        final plain = normalizeChannelName(_variant(c.name).baseName);
        if (plain.isNotEmpty) join(byGuide, '$guide\u0000$plain', i);
      }
    }
    final groups = <int, List<Channel>>{};
    for (var i = 0; i < list.length; i++) {
      (groups[find(i)] ??= []).add(list[i]);
    }
    if (groups.length == list.length) return (list, versions);
    final out = <Channel>[];
    for (var i = 0; i < list.length; i++) {
      final group = groups.remove(i);
      if (group == null) continue;
      if (group.length == 1) {
        out.add(group.single);
        continue;
      }
      // Best first; equal ones keep the list's order (source order).
      final sorted = [...group];
      mergeSort(
        sorted,
        compare: (a, b) =>
            rank(_variant(a.name).quality)
                .compareTo(rank(_variant(b.name).quality)),
      );
      for (final v in sorted) {
        versions[ZaplineDatabase.channelKey(v)] = sorted;
      }
      // A version picked by hand, kept under the key of the version picked.
      final keys = {for (final v in sorted) ZaplineDatabase.channelKey(v)};
      final chosen = [for (final v in sorted) ?o.choices[_versionKey(v)]]
          .where(keys.contains)
          .firstOrNull;
      out.add(
        sorted.firstWhere(
          (v) => ZaplineDatabase.channelKey(v) == chosen,
          orElse: () => sorted.first,
        ),
      );
    }
    return (out, versions);
  }

  /// The versions of [c] in order of preference; just [c] when it has none.
  List<Channel> versionsOf(Channel c) =>
      _versions[ZaplineDatabase.channelKey(c)] ?? [c];

  /// [c]'s name without the quality words when it stands for several
  /// versions ("Rai 1" for "Rai 1 FHD").
  String displayName(Channel c) => withoutCountryTag(
    versionsOf(c).length > 1 ? _variant(c.name).baseName : c.name,
  );

  /// "4K", "FHD", "HD" or "SD" as [c]'s name says, if it says.
  String? qualityOf(Channel c) => _variant(c.name).quality.label;

  /// The version of [c]'s channel picked to play (by hand, or the one
  /// that worked when another didn't); [c] when none was.
  Channel preferredVersion(Channel c) {
    final versions = versionsOf(c);
    if (versions.length < 2) return c;
    final choices = settings.versionChoices;
    for (final v in versions) {
      final key = choices[_versionKey(v)];
      if (key == null) continue;
      for (final w in versions) {
        if (ZaplineDatabase.channelKey(w) == key) return w;
      }
    }
    return c;
  }

  /// Plays [c] from now on when its channel is opened.
  void preferVersion(Channel c) {
    final key = ZaplineDatabase.channelKey(c);
    final versions = versionsOf(c);
    final choices = {...settings.versionChoices};
    // Choices are kept under each version's own key: the one picked
    // before, under another version's, would win over this one.
    for (final v in versions) {
      choices.remove(_versionKey(v));
    }
    settings.versionChoices = {...choices, _versionKey(c): key};
    // The lists already loaded show it in the channel's place at once.
    // Not reloaded: that would drop every channel's versions (a player
    // open would have none to fall back on) and cost a TV stick a reload
    // of the whole list.
    final keys = {for (final v in versions) ZaplineDatabase.channelKey(v)};
    for (final list in _lists.values) {
      for (var i = 0; i < list.length; i++) {
        final k = ZaplineDatabase.channelKey(list[i]);
        if (k != key && keys.contains(k)) {
          try {
            list[i] = c;
          } on UnsupportedError {
            _lists.clear();
            break;
          }
        }
      }
    }
    notifyListeners();
  }

  /// Where [c], or another version of it, is in [list]; -1 if nowhere.
  int indexOfChannel(List<Channel> list, Channel c) {
    final exact = list.indexWhere(
      (e) => e.sourceId == c.sourceId && e.id == c.id,
    );
    if (exact >= 0) return exact;
    // Another version of it, from this source or (merged) another one.
    final keys = {for (final v in versionsOf(c)) ZaplineDatabase.channelKey(v)};
    final merged = list.indexWhere(
      (e) => keys.contains(ZaplineDatabase.channelKey(e)),
    );
    if (merged >= 0) return merged;
    final key = _versionKey(c);
    return list.indexWhere((e) => _versionKey(e) == key);
  }

  /// Programmes whose title has [query], from a day back; searched on
  /// another isolate, the whole guide can take a moment on a TV stick.
  Future<List<(Channel, Programme)>> searchProgrammes(String query) =>
      _offScreen(
        _programmeSearch(
          query,
          DateTime.now().toUtc().subtract(const Duration(days: 1)),
          _visibility,
        ),
      );

  List<Channel> favourites() => db.favourites(
    visibility: ChannelVisibility(hidden: true, locked: unlocked),
  );

  List<Channel> recents() => db.recents(visibility: _visibility);

  bool _hasRecents = false;
  bool get hasRecents => _hasRecents;

  void markWatched(Channel c) {
    // Never holds up a zap, even while a sync writes.
    writeSoon(() => db.markWatched(c));
    _hasRecents = true;
    recentsVersion++;
  }

  /// The channel to reopen at startup, if the user wants that.
  Channel? get resumeChannel =>
      settings.resumeLastChannel ? recents().firstOrNull : null;

  void setChannelHidden(Channel c, bool hidden) =>
      setChannelsHidden([c], hidden);

  /// Hides or shows several channels (a channel's versions) with one
  /// reload.
  void setChannelsHidden(Iterable<Channel> channels, bool hidden) {
    for (final c in channels) {
      db.setChannelHidden(c, hidden);
    }
    _reload();
    notifyListeners();
  }

  List<Channel> hiddenChannels(String sourceId) =>
      db.hiddenChannels(sourceId: sourceId);

  // ----------------------------------------------------- managing sources

  List<GroupInfo> groupInfo(String sourceId) => db.groupInfo(sourceId);

  /// Saves edits to a source (name, guides, filter, guide shift). The
  /// password stays wherever it already lives.
  void updateSource(SourceRecord record) {
    final keepPassword = !_passwords.containsKey(record.id);
    db.saveSource(keepPassword ? record : record.copyWith(password: ''));
    db.applyGroupVisibility(record.id, record.groupFilter);
    _reload();
    notifyListeners();
  }

  void setGroupHidden(SourceRecord s, String group, bool? hidden) {
    db.setGroupHidden(s.id, group, hidden);
    db.applyGroupVisibility(s.id, s.groupFilter);
    _reload();
    notifyListeners();
  }

  // ------------------------------------- categories of channels, films, series

  SourceRecord _record(String sourceId) =>
      sources.firstWhere((s) => s.id == sourceId);

  /// [sourceId]'s channel groups, or film or series categories, with
  /// whether each shows and why.
  List<CategoryInfo> categoriesOf(String sourceId, ContentKind kind) {
    if (kind == ContentKind.tv) {
      return [
        for (final g in db.groupInfo(sourceId))
          CategoryInfo(
            title: g.title,
            count: g.channels,
            hidden: g.hidden,
            explicit: g.explicit,
            locked: g.locked,
          ),
      ];
    }
    final s = _record(sourceId);
    final filter = filterOf(s, kind);
    final choices = kind == ContentKind.movies ? s.movieChoices : s.showChoices;
    final all = kind == ContentKind.movies
        ? db.movieCategories(sourceId: sourceId)
        : db.showCategories(sourceId: sourceId);
    return [
      for (final c in all)
        CategoryInfo(
          title: c.title,
          count: c.count,
          hidden:
              choices[c.title] ??
              filter.hides(c.title.isEmpty ? null : c.title),
          explicit: choices[c.title],
          locked: false,
        ),
    ];
  }

  GroupFilter filterOf(SourceRecord s, ContentKind kind) => switch (kind) {
    ContentKind.tv => s.groupFilter,
    ContentKind.movies => s.movieFilter,
    ContentKind.shows => s.showFilter,
  };

  /// Sets [kind]'s filter of [s]; with [resetChoices] hand-made choices go
  /// so the filter decides everything.
  void setFilter(
    SourceRecord s,
    ContentKind kind,
    GroupFilter filter, {
    bool resetChoices = false,
  }) {
    var record = switch (kind) {
      ContentKind.tv => s.copyWith(groupFilter: filter),
      ContentKind.movies => s.copyWith(movieFilter: filter),
      ContentKind.shows => s.copyWith(showFilter: filter),
    };
    if (resetChoices) {
      switch (kind) {
        case ContentKind.tv:
          for (final g in db.groupInfo(s.id)) {
            if (g.explicit != null) db.setGroupHidden(s.id, g.title, null);
          }
        case ContentKind.movies:
          record = record.copyWith(movieChoices: const {});
        case ContentKind.shows:
          record = record.copyWith(showChoices: const {});
      }
    }
    updateSource(record);
  }

  /// Shows (`false`) or hides (`true`) [titles] by hand; `null` lets the
  /// filter decide again.
  void setCategoriesHidden(
    String sourceId,
    ContentKind kind,
    Iterable<String> titles,
    bool? hidden,
  ) {
    final s = _record(sourceId);
    if (kind == ContentKind.tv) {
      for (final t in titles) {
        db.setGroupHidden(s.id, t, hidden);
      }
      db.applyGroupVisibility(s.id, s.groupFilter);
      _reload();
      notifyListeners();
      return;
    }
    final choices = {
      ...(kind == ContentKind.movies ? s.movieChoices : s.showChoices),
    };
    for (final t in titles) {
      if (hidden == null) {
        choices.remove(t);
      } else {
        choices[t] = hidden;
      }
    }
    updateSource(
      kind == ContentKind.movies
          ? s.copyWith(movieChoices: choices)
          : s.copyWith(showChoices: choices),
    );
  }

  /// [kind]'s filter and choices of [sourceId], to put back with [restore].
  CategorySnapshot snapshot(String sourceId, ContentKind kind) =>
      CategorySnapshot(
        sourceId: sourceId,
        kind: kind,
        filter: filterOf(_record(sourceId), kind),
        choices: {
          for (final c in categoriesOf(sourceId, kind)) c.title: c.explicit,
        },
      );

  void restore(CategorySnapshot snap) {
    final s = _record(snap.sourceId);
    if (snap.kind == ContentKind.tv) {
      for (final MapEntry(:key, :value) in snap.choices.entries) {
        db.setGroupHidden(s.id, key, value);
      }
      updateSource(s.copyWith(groupFilter: snap.filter));
      return;
    }
    final choices = {
      for (final MapEntry(:key, :value) in snap.choices.entries) key: ?value,
    };
    updateSource(
      snap.kind == ContentKind.movies
          ? s.copyWith(movieFilter: snap.filter, movieChoices: choices)
          : s.copyWith(showFilter: snap.filter, showChoices: choices),
    );
  }

  void setGroupLocked(SourceRecord s, String group, bool locked) {
    db.setGroupLocked(s.id, group, locked);
    _reload();
    notifyListeners();
  }

  /// What [filter] would leave visible on [sourceId], counting the user's
  /// explicit choices: (visible groups, all groups, visible channels).
  (int, int, int) previewFilter(String sourceId, GroupFilter filter) {
    var groups = 0, channels = 0;
    final all = db.groupInfo(sourceId);
    for (final g in all) {
      final hidden =
          g.explicit ?? filter.hides(g.title.isEmpty ? null : g.title);
      if (!hidden) {
        groups++;
        channels += g.channels;
      }
    }
    return (groups, all.length, channels);
  }

  bool get hasFavourites => _favouriteKeys.isNotEmpty;

  bool isFavourite(Channel c) =>
      _favouriteKeys.contains(ZaplineDatabase.channelKey(c));

  void toggleFavourite(Channel c) {
    final key = ZaplineDatabase.channelKey(c), add = !isFavourite(c);
    writeSoon(() => db.setFavourite(c, add));
    // Shown at once, whenever the database takes it. Channel lists stay as
    // they are: only the favourites change.
    _favouriteKeys = {..._favouriteKeys}..remove(key);
    if (add) _favouriteKeys.add(key);
    favouritesVersion++;
    notifyListeners();
  }

  // ------------------------------------------------------ guide mapping

  (int, List<XmltvChannel>)? _guideCache;

  /// All guide channels; cached until the stored data changes.
  List<XmltvChannel> get guideChannels {
    final cached = _guideCache;
    if (cached != null && cached.$1 == version) return cached.$2;
    final list = db.guideChannels()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
    _guideCache = (version, list);
    return list;
  }

  List<Channel> unmatchedChannels(String sourceId) =>
      db.unmatchedChannels(sourceId: sourceId);

  (List<XmltvChannel>, GuideIndex)? _guideIndex;

  /// [guideChannels] with their names prepared for ranking, made once.
  GuideIndex get _index {
    final channels = guideChannels;
    final cached = _guideIndex;
    if (cached != null && identical(cached.$1, channels)) return cached.$2;
    final index = GuideIndex(channels);
    _guideIndex = (channels, index);
    return index;
  }

  List<(XmltvChannel, double)> guideSuggestions(Channel c) =>
      _index.rank(c.name);

  /// Which of [channels] have a guide channel matching at least [minScore],
  /// worked out on another isolate (thousands of channels against
  /// thousands of guide channels would freeze the screen).
  Future<List<(Channel, XmltvChannel)>> sureGuides(
    List<Channel> channels, {
    double minScore = 0.9,
  }) async {
    final guides = guideChannels;
    final names = [for (final c in channels) c.name];
    final picks = await Isolate.run(() {
      final index = GuideIndex(guides);
      return [
        for (final (i, n) in names.indexed)
          if (index.rank(n, limit: 1).firstOrNull case (final g, final score)
              when score >= minScore)
            (i, g.id),
      ];
    });
    final byId = {for (final g in guides) g.id: g};
    return [
      for (final (i, id) in picks)
        if (byId[id] case final g?) (channels[i], g),
    ];
  }

  (List<XmltvChannel>, List<(XmltvChannel, List<String>)>)? _guideNames;

  /// [guideChannels] with their id and names normalised once, not on
  /// every key typed in the guide search.
  List<(XmltvChannel, List<String>)> get _normalisedGuides {
    final channels = guideChannels;
    final cached = _guideNames;
    if (cached != null && identical(cached.$1, channels)) return cached.$2;
    final list = [
      for (final g in channels)
        (
          g,
          [
            normalizeChannelName(g.id),
            for (final n in g.displayNames) normalizeChannelName(n),
          ],
        ),
    ];
    _guideNames = (channels, list);
    return list;
  }

  /// Guide channels whose name or id contains [query].
  List<XmltvChannel> searchGuide(String query, {int limit = 30}) {
    final q = normalizeChannelName(query);
    if (q.isEmpty) return const [];
    return [
      for (final (g, names) in _normalisedGuides)
        if (names.any((n) => n.contains(q))) g,
    ].take(limit).toList();
  }

  /// Links [c] to [guideId] for good; survives re-syncs.
  /// Links [c] and its other versions to guide channel [guideId].
  void assignGuide(Channel c, String guideId) {
    for (final v in versionsOf(c)) {
      db.linkGuide(ZaplineDatabase.channelKey(v), guideId);
    }
    _askAfterLink([c]);
    // Channels of several sources merge by their guide channel.
    if (_mergeOptions.acrossSources) _reload();
    _guideChanged();
    notifyListeners();
  }

  /// Links several channels at once (the sure matches).
  void assignGuides(Iterable<(Channel, String)> links) {
    for (final (c, id) in links) {
      for (final v in versionsOf(c)) {
        db.linkGuide(ZaplineDatabase.channelKey(v), id);
      }
    }
    _askAfterLink([for (final (c, _) in links) c]);
    if (_mergeOptions.acrossSources) _reload();
    _guideChanged();
    notifyListeners();
  }

  /// A guide channel linked by hand may have been imported only around the
  /// last sync (the import keeps the full days for channels it knew were
  /// wanted; the next sync brings them all). Meanwhile the source's own
  /// short guide fills in what's on now.
  void _askAfterLink(Iterable<Channel> channels) {
    for (final c in channels) {
      _guideAsked.remove(ZaplineDatabase.channelKey(c));
      _wantGuide(c);
    }
  }

  /// Channels of [sourceId] worth matching to a guide: shown, without a
  /// guide in any of their versions, and not marked as having none.
  /// A large playlist's are worked out off screen (every channel is read
  /// and merged): meanwhile the last answer, or `null` before the first,
  /// and listeners are told when they're here.
  List<Channel>? channelsNeedingGuide(String sourceId) {
    // Screens ask on every redraw; worked out again only once the
    // channels, guide links or "no guide" marks change.
    final key = _needingGuideKey;
    final cached = _needingGuide[sourceId];
    if (cached != null && cached.$1 == key) return cached.$2;
    if (_small) {
      final o = _mergeOptions;
      final list = _needingGuideOf(
        db,
        sourceId,
        _visibility,
        o,
        settings.noGuideChannels,
        o.acrossSources ? db.guideLinks() : null,
      );
      _needingGuide[sourceId] = (key, list);
      return list;
    }
    unawaited(channelsNeedingGuideReady(sourceId));
    return cached?.$2;
  }

  /// [channelsNeedingGuide] once it's worked out.
  Future<List<Channel>> channelsNeedingGuideReady(String sourceId) {
    final key = _needingGuideKey;
    final cached = _needingGuide[sourceId];
    if (cached != null && cached.$1 == key) return Future.value(cached.$2);
    if (_small) return Future.value(channelsNeedingGuide(sourceId));
    final running = _needingGuideRuns[sourceId];
    if (running != null && running.$1 == key) return running.$2;
    final o = _mergeOptions;
    final job = _offScreen(
      _needingGuideJob(
        sourceId,
        _visibility,
        o,
        settings.noGuideChannels,
        o.acrossSources,
      ),
    );
    _needingGuideRuns[sourceId] = (key, job);
    job.then(
      (list) {
        if (_needingGuideRuns[sourceId]?.$1 == key) {
          _needingGuideRuns.remove(sourceId);
        }
        final before = _needingGuide[sourceId]?.$2;
        // Guides arriving channel by channel change the key every half
        // second: redraw only when the answer did.
        final same =
            before != null &&
            listEquals(
              [for (final c in before) ZaplineDatabase.channelKey(c)],
              [for (final c in list) ZaplineDatabase.channelKey(c)],
            );
        _needingGuide[sourceId] = (key, same ? before : list);
        if (!same) notifyListeners();
      },
      onError: (Object e) {
        _needingGuideRuns.remove(sourceId);
        debugPrint('Channels without a guide not worked out: $e');
      },
    );
    return job;
  }

  (int, int, int) get _needingGuideKey =>
      (version, guideVersion.value, settings.noGuideChannels.length);

  final _needingGuide = <String, ((int, int, int), List<Channel>)>{};
  final _needingGuideRuns =
      <String, ((int, int, int), Future<List<Channel>>)>{};

  /// Few enough channels to go through here at once, cheaper than
  /// another isolate (as in [channelsReady]); always here in tests.
  bool get _small => background == null || channelCount < 2000;

  /// Channels of [sourceId] worth a guide: shown, with no guide in any of
  /// their versions and not marked as having none. Static and plain, so
  /// it also runs on another isolate (it reads every channel of a source).
  static List<Channel> _needingGuideOf(
    ZaplineDatabase db,
    String sourceId,
    ChannelVisibility visibility,
    _MergeOptions options,
    Set<String> noGuide,
    Map<String, String>? guides,
  ) {
    final missing = {
      for (final c in db.unmatchedChannels(sourceId: sourceId))
        ZaplineDatabase.channelKey(c),
    };
    if (missing.isEmpty) return const [];
    final (merged, versions) = _mergeVersionsOf(
      db.channels(sourceId: sourceId, visibility: visibility),
      options,
      guides,
    );
    return [
      for (final c in merged)
        if (!noGuide.contains(ZaplineDatabase.channelKey(c)) &&
            (versions[ZaplineDatabase.channelKey(c)] ?? [c]).every(
              (v) => missing.contains(ZaplineDatabase.channelKey(v)),
            ))
          c,
    ];
  }

  /// Stops asking for a guide for [c].
  void markNoGuide(Channel c) {
    settings.noGuideChannels = {
      ...settings.noGuideChannels,
      ZaplineDatabase.channelKey(c),
    };
    notifyListeners();
  }

  /// What guide channel [guideId] airs now, if its guide is loaded.
  Programme? airingOn(String guideId) =>
      db.airingOn(guideId, DateTime.now().toUtc());

  /// The archive URL for [p] on [c], or `null` if it cannot be replayed.
  /// The account's user name and password for [sourceId]'s stream
  /// addresses, which are stored without them.
  (String, String)? _credentials(String sourceId) {
    final s = sources.where((s) => s.id == sourceId).firstOrNull;
    if (s == null) return null;
    if (s.username.isNotEmpty && s.password.isNotEmpty) {
      return (s.username, s.password);
    }
    return credentialsInLink(s.url);
  }

  Uri _reveal(String sourceId, Uri u) {
    final c = _credentials(sourceId);
    return c == null ? u : revealCredentials(u, c.$1, c.$2);
  }

  /// [c] with its stream address ready to open.
  Channel playable(Channel c) {
    final url = _reveal(c.sourceId, c.streamUrl);
    if (identical(url, c.streamUrl)) return c;
    return Channel(
      sourceId: c.sourceId,
      id: c.id,
      name: c.name,
      streamUrl: url,
      number: c.number,
      groupTitle: c.groupTitle,
      logoUrl: c.logoUrl,
      epgChannelId: c.epgChannelId,
      catchup: c.catchup,
      httpHeaders: c.httpHeaders,
    );
  }

  /// One-time clean-up of addresses saved with credentials by older
  /// versions.
  void _hideOldCredentials() {
    if (db.setting('credentialsHidden') == '1') return;
    for (final s in sources) {
      final c = _credentials(s.id);
      if (c != null) db.hideStoredCredentials(s.id, c.$1, c.$2);
    }
    db.setSetting('credentialsHidden', '1');
  }

  Uri? catchupUrl(Channel c, Programme p) {
    if (!canReplay(c, p)) return null;
    final source = sources.where((s) => s.id == c.sourceId).firstOrNull;
    return buildCatchupUrl(
      playable(c),
      start: p.start,
      stop: p.stop,
      serverOffset: source?.serverOffset ?? Duration.zero,
    );
  }

  /// Programmes of one channel overlapping [from]–[to], in order.
  List<Programme> schedule(Channel c, DateTime from, DateTime to) {
    final list =
        guide([c], from, to)[ZaplineDatabase.channelKey(c)] ??
        const <Programme>[];
    if (list.isEmpty) _wantGuide(c);
    return list;
  }

  /// What [c] airs now and next. Kept per channel until the programme
  /// ends or the guide changes: channel rows ask on every build, and every
  /// change of the app's state rebuilds them.
  (Programme?, Programme?) nowNext(Channel c) {
    final at = DateTime.now().toUtc();
    final stamp = (version, guideVersion.value);
    if (_nowNextAt != stamp || _nowNext.length > 4000) {
      _nowNext.clear();
      _nowNextAt = stamp;
    }
    final key = ZaplineDatabase.channelKey(c);
    final hit = _nowNext[key];
    final (Programme?, Programme?) result;
    if (hit != null && at.isBefore(hit.$1)) {
      result = hit.$2;
    } else {
      result = db.nowNext(c, at);
      final (now, next) = result;
      // Good until what airs ends, or (between programmes, or with no
      // guide) the next one starts; checked again within the hour anyway,
      // as only programmes in the next hours are looked at.
      var until = now?.stop ?? next?.start ?? at.add(_nowNextNoGuide);
      final latest = at.add(const Duration(hours: 1));
      if (until.isAfter(latest)) until = latest;
      _nowNext[key] = (until, result);
    }
    // Asked each time, as before: it's how what's on screen goes first.
    if (result.$1 == null) _wantGuide(c);
    return result;
  }

  /// How long "nothing on" is believed for a channel without a guide; a
  /// guide arriving bumps [guideVersion], which drops it sooner.
  static const _nowNextNoGuide = Duration(minutes: 5);

  final _nowNext = <String, (DateTime, (Programme?, Programme?))>{};
  (int, int)? _nowNextAt;

  // ----------------------------------------- guides fetched per channel

  /// Asks Xtream sources for what's on when their XMLTV guide has nothing
  /// for a channel. `null` turns it off (tests).
  final ChannelGuideFetcher? guideFetcher;

  final _guideAsked = <String, DateTime>{};
  final _guideQueue = <(SourceRecord, Channel)>[];

  /// Channels without a guide asked for after a sync, behind what's on
  /// screen: what they air lets a full guide be found for them.
  final _guideBackground = <(SourceRecord, Channel)>[];
  int _guideRunning = 0;
  Timer? _guideArrived;

  /// Queues [c] for a per-channel fetch; called while rows are built, so
  /// what's on screen is asked for first and each channel at most every
  /// 15 minutes.
  void _wantGuide(Channel c) {
    if (guideFetcher == null) return;
    final key = ZaplineDatabase.channelKey(c);
    final now = DateTime.now();
    final last = _guideAsked[key];
    if (last != null && now.difference(last) < const Duration(minutes: 15)) {
      return;
    }
    final source = sources.where((s) => s.id == c.sourceId).firstOrNull;
    if (source == null || !ChannelGuideFetcher.supports(source)) return;
    _guideAsked[key] = now;
    _guideQueue.add((source, c));
    // Scrolled past: drop the oldest requests, they can be asked again.
    while (_guideQueue.length > 40) {
      final (_, old) = _guideQueue.removeAt(0);
      _guideAsked.remove(ZaplineDatabase.channelKey(old));
    }
    _pumpGuides();
  }

  /// Queues [s]'s channels that have no guide at all.
  /// After a sync: when the XMLTV guide covers less than half of [s]'s
  /// channels, the rest are asked of the panel one by one. Worked out off
  /// screen (it reads every channel); with a good guide nothing is asked,
  /// sparing the panel hundreds of requests (some ban for that).
  Future<void> _askGuidesWithout(SourceRecord s) async {
    if (guideFetcher == null || !ChannelGuideFetcher.supports(s)) return;
    if (coverage(s.id).ratio >= 0.5) return;
    final o = _mergeOptions;
    final needing = await _offScreen(
      _needingGuideJob(
        s.id,
        _visibility,
        o,
        settings.noGuideChannels,
        o.acrossSources,
      ),
    );
    final now = DateTime.now();
    final wanted = [
      for (final c in needing.take(400))
        // Marked as asked, so the screen doesn't queue them a second time.
        if (_guideAsked.putIfAbsent(ZaplineDatabase.channelKey(c), () => now) ==
            now)
          (s, c),
    ];
    _guideBackground
      ..removeWhere((e) => e.$1.id == s.id)
      ..addAll(wanted);
    _pumpGuides();
  }

  void _pumpGuides() {
    final fetcher = guideFetcher!;
    while (_guideRunning < 4 &&
        (_guideQueue.isNotEmpty ||
            // Background work keeps a slot free for the screen, and waits
            // while a channel plays: the panel serves that stream too.
            (_guideRunning < 2 &&
                nowPlaying == null &&
                _guideBackground.isNotEmpty))) {
      final (source, c) = _guideQueue.isNotEmpty
          ? _guideQueue.removeLast()
          : _guideBackground.removeAt(0);
      _guideRunning++;
      fetcher
          .fetch(source, c)
          .then((n) {
            if (n > 0) {
              for (final v in versionsOf(c)) {
                _fetchedKeys.add(ZaplineDatabase.channelKey(v));
              }
              _fetchedKeys.add(ZaplineDatabase.channelKey(c));
              _guideFetched();
            }
          }, onError: (Object _) {})
          .whenComplete(() {
            _guideRunning--;
            _pumpGuides();
          });
    }
  }

  /// Channels fetched since the guide was last said to have changed.
  final _fetchedKeys = <String>{};

  /// The channels (by key) whose programmes changed at the last
  /// [guideVersion] change; `null` when any may have.
  Set<String>? guideChangedKeys;

  void _guideChanged([Set<String>? keys]) {
    guideChangedKeys = keys;
    guideVersion.value++;
  }

  /// Redraws what shows programmes once for a burst of fetched channels.
  void _guideFetched() {
    _guideArrived ??= Timer(const Duration(milliseconds: 500), () {
      _guideArrived = null;
      // Programmes only: channel lists and other screens stay as they are,
      // and the guide loads again only these channels' rows.
      final keys = {..._fetchedKeys};
      _fetchedKeys.clear();
      _guideChanged(keys);
    });
  }

  final _likelyEpg = <String, (int, FreeEpg?)>{};
  final _likelyEpgRuns = <String, (int, Future<FreeEpg?>)>{};

  /// The country a source's channels are mostly from, judged by prefixes
  /// such as "IT:", "IT |", "ITA" or a group called "Italia". A large
  /// playlist's channels are read off screen: `null` until then (the last
  /// answer once there is one), and listeners are told.
  FreeEpg? likelyFreeEpg(String sourceId) {
    final cached = _likelyEpg[sourceId];
    if (cached != null && cached.$1 == version) return cached.$2;
    if (_small) {
      final best = _freeEpg(_likelyCountryOf(db, sourceId));
      _likelyEpg[sourceId] = (version, best);
      return best;
    }
    unawaited(likelyFreeEpgReady(sourceId));
    return cached?.$2;
  }

  /// [likelyFreeEpg] once it's worked out.
  Future<FreeEpg?> likelyFreeEpgReady(String sourceId) {
    final at = version;
    final cached = _likelyEpg[sourceId];
    if (cached != null && cached.$1 == at) return Future.value(cached.$2);
    if (_small) return Future.value(likelyFreeEpg(sourceId));
    final running = _likelyEpgRuns[sourceId];
    if (running != null && running.$1 == at) return running.$2;
    final job = _offScreen(_likelyCountryJob(sourceId)).then(_freeEpg);
    _likelyEpgRuns[sourceId] = (at, job);
    job.then(
      (best) {
        if (_likelyEpgRuns[sourceId]?.$1 == at) _likelyEpgRuns.remove(sourceId);
        final before = _likelyEpg[sourceId];
        _likelyEpg[sourceId] = (at, best);
        if (before == null || before.$2 != best) notifyListeners();
      },
      onError: (Object e) {
        _likelyEpgRuns.remove(sourceId);
        debugPrint('Country of the channels not worked out: $e');
      },
    );
    return job;
  }

  static FreeEpg? _freeEpg(String? code) => code == null
      ? null
      : FreeEpg.countries.where((e) => e.code == code).firstOrNull;

  /// The country code of most of [sourceId]'s channels. Static, so it
  /// also runs on another isolate.
  static String? _likelyCountryOf(ZaplineDatabase db, String sourceId) {
    final votes = <String, int>{};
    final all = db.channels(
      sourceId: sourceId,
      visibility: ChannelVisibility.all,
    );
    for (final c in all) {
      final code = _countryOf(c.groupTitle) ?? _countryOf(c.name);
      if (code != null) votes[code] = (votes[code] ?? 0) + 1;
    }
    if (votes.isEmpty) return null;
    final top = votes.entries.reduce((a, b) => a.value >= b.value ? a : b);
    // A country counts once a fifth of the channels carry its tag.
    return top.value * 5 >= all.length ? top.key : null;
  }

  static final _leadingTag = RegExp(r'^\W*([A-Za-z]{2,3})(?!\w)');
  static const _tagAliases = {
    'uk': 'gb',
    'ita': 'it',
    'ger': 'de',
    'deu': 'de',
    'fra': 'fr',
    'esp': 'es',
    'spa': 'es',
    'por': 'pt',
    'pol': 'pl',
    'tur': 'tr',
    'usa': 'us',
  };

  static String? _countryOf(String? text) {
    if (text == null) return null;
    final t = text.trim();
    final lower = t.toLowerCase();
    if (lower.startsWith('italia') || lower.startsWith('italy')) return 'it';
    final m = _leadingTag.firstMatch(t);
    if (m == null) return null;
    final tag = m.group(1)!;
    // Only upper-case tags: "Rai 1" or "Sky Uno" are not country codes.
    if (tag != tag.toUpperCase()) return null;
    final code = _tagAliases[tag.toLowerCase()] ?? tag.toLowerCase();
    return FreeEpg.countries.any((e) => e.code == code) ? code : null;
  }

  /// Whether [s] already uses a free EPG from the catalogue.
  bool hasFreeEpg(SourceRecord s) =>
      s.extraGuideUrls.any((u) => FreeEpg.ofUrl(u) != null);

  /// Adds [epg]'s guides to [s] and refreshes it so they load at once.
  Future<SyncResult> addFreeEpg(SourceRecord s, FreeEpg epg) {
    final record = s.copyWith(
      extraGuideUrls: [
        ...s.extraGuideUrls,
        for (final u in epg.urls)
          if (!s.extraGuideUrls.contains(u)) u,
      ],
    );
    updateSource(record);
    return refresh(sources.firstWhere((e) => e.id == s.id));
  }

  // ------------------------------------------------------------ reminders

  /// Programmes the user asked to be reminded of, by channel key and start.
  /// Read once and kept: the guide asks for every programme it draws.
  List<Reminder> get reminders => _reminders ??= _readReminders();
  List<Reminder>? _reminders;

  List<Reminder> _readReminders() {
    final raw = db.setting('reminders');
    if (raw == null) return const [];
    try {
      return [
        for (final r in jsonDecode(raw) as List)
          Reminder(
            channelKey: r['k'] as String,
            start: DateTime.fromMillisecondsSinceEpoch(
              (r['s'] as int) * 1000,
              isUtc: true,
            ),
            title: r['t'] as String,
          ),
      ];
    } on Object {
      return const [];
    }
  }

  void _saveReminders(List<Reminder> list) {
    _reminders = List.unmodifiable(list);
    final json = jsonEncode([
      for (final r in list)
        {
          'k': r.channelKey,
          's': r.start.millisecondsSinceEpoch ~/ 1000,
          't': r.title,
        },
    ]);
    writeSoon(() => db.setSetting('reminders', json));
  }

  bool hasReminder(Channel c, Programme p) {
    final list = reminders;
    if (list.isEmpty) return false;
    final key = ZaplineDatabase.channelKey(c);
    return list.any((r) => r.channelKey == key && r.start == p.start);
  }

  void toggleReminder(Channel c, Programme p) {
    final key = ZaplineDatabase.channelKey(c);
    final list = reminders;
    final i = list.indexWhere((r) => r.channelKey == key && r.start == p.start);
    _saveReminders([
      for (final (j, r) in list.indexed)
        if (j != i) r,
      if (i < 0) Reminder(channelKey: key, start: p.start, title: p.title),
    ]);
    _guideChanged();
    notifyListeners();
  }

  /// Reminders whose programme starts within a minute (or started in the
  /// last ten); they are removed once returned. Old ones are dropped.
  List<(Reminder, Channel?)> takeDueReminders(DateTime now) {
    final list = reminders;
    if (list.isEmpty) return const [];
    final due = <Reminder>[], keep = <Reminder>[];
    for (final r in list) {
      final until = r.start.difference(now);
      if (until <= const Duration(minutes: 1)) {
        if (until > const Duration(minutes: -10)) due.add(r);
      } else {
        keep.add(r);
      }
    }
    if (due.isEmpty && keep.length == list.length) return const [];
    _saveReminders(keep);
    final all = due.isEmpty ? const <Channel>[] : channels();
    return [
      for (final r in due)
        (
          r,
          all
              .where((c) => ZaplineDatabase.channelKey(c) == r.channelKey)
              .firstOrNull,
        ),
    ];
  }

  // ------------------------------------------------------ films, series

  /// Opens films and series; `null` in tests that don't need it.
  final VodCatalog? vod;

  // ------------------------------------------------------------ updates

  /// Looks for and installs new releases; null in tests and store builds.
  final Updater? updater;

  /// A release newer than this build, once one was found.
  late AppUpdate? update = () {
    final u = AppUpdate.fromJson(_tryJson(settings.pendingUpdate));
    final build = buildOf(appVersion);
    return u != null && build != null && u.build > build ? u : null;
  }();

  static Object? _tryJson(String? s) {
    if (s == null) return null;
    try {
      return jsonDecode(s);
    } on FormatException {
      return null;
    }
  }

  /// Looks for a newer release: at most once an hour unless [now] (asked
  /// by hand), and never when turned off, in store builds or in development
  /// builds. Returns the update, or null when Zapline is up to date.
  Future<AppUpdate?> checkForUpdate({bool now = false}) async {
    final u = updater, build = buildOf(appVersion);
    if (u == null || build == null || !updatesSupported) return null;
    if (!now) {
      if (!settings.checkUpdates) return null;
      final last = DateTime.fromMillisecondsSinceEpoch(
        settings.updateCheckedAt,
      );
      if (DateTime.now().difference(last) < const Duration(hours: 1)) {
        _getUpdateReady();
        return update;
      }
    }
    final found = await u.check(build);
    settings
      ..updateCheckedAt = DateTime.now().millisecondsSinceEpoch
      ..pendingUpdate = found == null ? null : jsonEncode(found.toJson());
    if (found?.build != update?.build) {
      updateFile = null;
      _downloadSkipped = false;
    }
    update = found;
    notifyListeners();
    _getUpdateReady();
    return found;
  }

  /// Whether this device downloads and installs updates itself (Android
  /// builds that aren't from a store) and the release has a package for it.
  bool get installsUpdates =>
      updater != null && Updater.installsInApp && update?.apk != null;

  /// The share of the update downloaded while it downloads, else null.
  final updateProgress = ValueNotifier<double?>(null);

  /// The update's package, downloaded whole and ready to install.
  File? updateFile;

  /// The package wasn't fetched by itself (mobile data, or it failed): it
  /// downloads when the user asks.
  bool _downloadSkipped = false;

  /// Worth telling the user about: ready to install where Zapline installs
  /// updates itself, at once elsewhere.
  bool get updateReady =>
      update != null &&
      (!installsUpdates || updateFile != null || _downloadSkipped);

  Future<File>? _downloading;

  /// Downloads the update's package, once however often it is asked for.
  Future<File> downloadUpdate() {
    final u = updater, up = update;
    if (u == null || up == null || !installsUpdates) {
      return Future.error(StateError('No update to download'));
    }
    if (updateFile case final f?) return Future.value(f);
    return _downloading ??= () async {
      updateProgress.value = 0;
      try {
        final f = await u.download(
          up,
          onProgress: (d) => updateProgress.value = d,
        );
        if (update?.build == up.build) updateFile = f;
        return f;
      } finally {
        _downloading = null;
        updateProgress.value = null;
        notifyListeners();
      }
    }();
  }

  /// Fetches a new release's package in the background over Wi-Fi or
  /// Ethernet, so it installs at once when the user says so; tidies old
  /// packages away when there is nothing to install.
  void _getUpdateReady() {
    final u = updater;
    if (u == null || !Updater.installsInApp) return;
    if (update == null) {
      unawaited(u.clean().catchError((Object _) {}));
      return;
    }
    if (!installsUpdates || updateFile != null || _downloading != null) return;
    unawaited(() async {
      try {
        if (await u.metered()) throw StateError('metered');
        await downloadUpdate();
      } catch (_) {
        _downloadSkipped = true;
        notifyListeners();
      }
    }());
  }

  /// Android wanted Zapline allowed to install apps and opened its settings.
  bool _awaitingInstallPermission = false;

  /// Downloads the update if needed and hands it to Android's installer.
  Future<UpdateInstall> installUpdate() =>
      _installing ??= _installUpdate().whenComplete(() => _installing = null);
  Future<UpdateInstall>? _installing;

  Future<UpdateInstall> _installUpdate() async {
    final file = await downloadUpdate();
    final r = await updater!.install(file);
    _awaitingInstallPermission = r == UpdateInstall.permission;
    return r;
  }

  /// Back from Android's settings: if installing apps is now allowed, the
  /// install goes on without asking again. Null when there was nothing to
  /// go on with.
  Future<UpdateInstall?> resumeUpdateInstall() async {
    if (!_awaitingInstallPermission) return null;
    _awaitingInstallPermission = false;
    if (!await updater!.canInstall()) return null;
    return installUpdate();
  }

  (int, _VodVisibility, _VodVisibility)? _vodCache;

  /// What each source's film and series filters leave out, and the
  /// categories still shown across sources; worked out once per change.
  (_VodVisibility, _VodVisibility) get _vodVisibility {
    final cached = _vodCache;
    if (cached != null && cached.$1 == version) return (cached.$2, cached.$3);
    _VodVisibility work(
      List<VodCategory> Function(String sourceId) categoriesOf,
      GroupFilter Function(SourceRecord) filterOf,
      Map<String, bool> Function(SourceRecord) choicesOf,
    ) {
      final hidden = <(String, String)>{};
      final shown = <String, int>{};
      for (final s in sources) {
        final filter = filterOf(s);
        final choices = choicesOf(s);
        for (final c in categoriesOf(s.id)) {
          if (choices[c.title] ??
              filter.hides(c.title.isEmpty ? null : c.title)) {
            hidden.add((s.id, c.title));
          } else {
            shown[c.title] = (shown[c.title] ?? 0) + c.count;
          }
        }
      }
      return (
        hidden: hidden,
        categories: [
          for (final e in shown.entries) (title: e.key, count: e.value),
        ],
      );
    }

    final movies = work(
      (id) => db.movieCategories(sourceId: id),
      (s) => s.movieFilter,
      (s) => s.movieChoices,
    );
    final shows = work(
      (id) => db.showCategories(sourceId: id),
      (s) => s.showFilter,
      (s) => s.showChoices,
    );
    _vodCache = (version, movies, shows);
    return (movies, shows);
  }

  List<VodCategory> movieCategories() => _vodVisibility.$1.categories;

  List<VodCategory> showCategories() => _vodVisibility.$2.categories;

  /// Categories a filter would leave of [sourceId]'s films or series, and
  /// their titles: (categories shown, all categories, titles shown).
  (int, int, int) previewVodFilter(
    String sourceId,
    GroupFilter filter, {
    required bool movies,
  }) {
    final all = movies
        ? db.movieCategories(sourceId: sourceId)
        : db.showCategories(sourceId: sourceId);
    var shown = 0, titles = 0;
    for (final c in all) {
      if (filter.hides(c.title.isEmpty ? null : c.title)) continue;
      shown++;
      titles += c.count;
    }
    return (shown, all.length, titles);
  }

  List<Movie> movies({
    String? category,
    bool newest = false,
    int limit = 1 << 30,
    int offset = 0,
  }) => db.movies(
    category: category,
    hiddenCategories: _vodVisibility.$1.hidden,
    newest: newest,
    limit: limit,
    offset: offset,
  );

  List<Show> shows({
    String? category,
    bool newest = false,
    int limit = 1 << 30,
    int offset = 0,
  }) => db.shows(
    category: category,
    hiddenCategories: _vodVisibility.$2.hidden,
    newest: newest,
    limit: limit,
    offset: offset,
  );

  /// Off screen: a name is matched anywhere in it, which reads every
  /// title, tens of milliseconds for 100k films on a TV stick.
  Future<List<Movie>> searchMovies(String q) => q.trim().length < 2
      ? Future.value(const [])
      : _offScreen(_movieSearch(q));
  Future<List<Show>> searchShows(String q) =>
      q.trim().length < 2 ? Future.value(const []) : _offScreen(_showSearch(q));

  SourceRecord? _source(String id) =>
      sources.where((s) => s.id == id).firstOrNull;

  final _connections = <String, Future<int?>>{};

  /// How many streams [sourceId]'s account may open at once, as an Xtream
  /// panel says (asked once per session); `null` when unknown. Preloading
  /// channels needs spare ones: on a one-connection account a second
  /// connection can cut the channel playing.
  Future<int?> connectionsAllowed(String sourceId) =>
      _connections.putIfAbsent(sourceId, () async {
        final s = _source(sourceId);
        if (s == null || s.kind != SourceKind.xtream) return null;
        try {
          final account = await XtreamClient(
            SourceSync.credentialsOf(s),
            timeout: const Duration(seconds: 10),
          ).authenticate();
          return account.maxConnections;
        } catch (_) {
          return null;
        }
      });

  Future<MovieDetails?> movieDetails(Movie m) async {
    final source = _source(m.sourceId);
    if (source == null || vod == null) return null;
    return vod!.movieDetails(source, m);
  }

  Future<ShowDetails> showDetails(Show s) async {
    final source = _source(s.sourceId);
    if (source == null || vod == null) {
      return ShowDetails(episodes: db.playlistEpisodes(s.sourceId, s.id));
    }
    return vod!.showDetails(source, s);
  }

  Uri? movieUrl(Movie m, [MovieDetails? details]) {
    final source = _source(m.sourceId);
    final url = source == null || vod == null
        ? m.streamUrl
        : vod!.movieUrl(source, m, details: details);
    return url == null ? null : _reveal(m.sourceId, url);
  }

  Uri? episodeUrl(Show s, Episode e) {
    final source = _source(s.sourceId);
    final url = source == null || vod == null
        ? e.streamUrl
        : vod!.episodeUrl(source, e);
    return url == null ? null : _reveal(s.sourceId, url);
  }

  PlaybackPosition? positionOf(String key) => db.position(key);

  /// Saves where playback stopped; screens redraw when the player closes.
  void savePosition(String key, Duration position, Duration duration) {
    if (duration <= Duration.zero) return;
    writeSoon(() => db.savePosition(key, position, duration));
  }

  /// What this device plays now, for a phone controlling it ("Send to
  /// TV"); set by the players. While set, background work waits.
  ({String title, String? subtitle})? get nowPlaying => _nowPlaying;
  ({String title, String? subtitle})? _nowPlaying;
  set nowPlaying(({String title, String? subtitle})? value) {
    _nowPlaying = value;
    // The player closed: the guides asked of the panel can go on.
    if (value == null && guideFetcher != null) _pumpGuides();
  }

  /// Port this device receives "Send to TV" on, to leave itself out of the
  /// devices it finds.
  int? castPort;

  /// Keys from a phone controlling this device: "up", "down", "toggle".
  final remoteKeys = StreamController<String>.broadcast();

  /// Called when the player closes so rows like "Continue watching" update.
  void positionsChanged() => notifyListeners();

  /// Positions of a series' episodes, by episode id.
  Map<String, PlaybackPosition> episodePositions(Show s) => {
    for (final p in db.positions(prefix: 'episode:${s.sourceId}/${s.id}/'))
      p.key.substring(p.key.lastIndexOf('/') + 1): p,
  };

  /// Films and series started and not finished, most recent first; for a
  /// series, its latest episode.
  List<ContinueItem> continueWatching({int limit = 20}) {
    final out = <ContinueItem>[];
    final seenShows = <String>{};
    for (final p in db.positions(limit: 200)) {
      if (out.length >= limit) break;
      final key = p.key;
      if (key.startsWith('movie:')) {
        if (!p.resumable) continue;
        final (src, id) = _split(key.substring(6));
        final m = db.movie(src, id);
        if (m != null) out.add(ContinueItem(position: p, movie: m));
      } else if (key.startsWith('episode:')) {
        final rest = key.substring(8);
        final parts = rest.split('/');
        if (parts.length < 3) continue;
        final showKey = '${parts[0]}/${parts[1]}';
        if (!seenShows.add(showKey)) continue;
        final show = db.show(parts[0], parts[1]);
        if (show != null) {
          out.add(ContinueItem(position: p, show: show, episodeId: parts.last));
        }
      }
    }
    return out;
  }

  static (String, String) _split(String sourceAndId) {
    final i = sourceAndId.indexOf('/');
    return (sourceAndId.substring(0, i), sourceAndId.substring(i + 1));
  }

  bool inMyList(String key) => db.inMyList(key);

  void toggleMyList(String key) {
    db.setInMyList(key, !db.inMyList(key));
    notifyListeners();
  }

  List<Movie> myMovies() => [
    for (final (src, id) in _myList('movie:')) ?db.movie(src, id),
  ];

  List<Show> myShows() => [
    for (final (src, id) in _myList('show:')) ?db.show(src, id),
  ];

  Iterable<(String, String)> _myList(String prefix) => db
      .myList()
      .where((k) => k.startsWith(prefix))
      .map((k) => _split(k.substring(prefix.length)));

  /// What the last sync got from [sourceId]'s TV guides.
  GuideStatus? guideStatus(String sourceId) {
    final raw = db.setting('guideStatus:$sourceId');
    if (raw == null) return null;
    final j = jsonDecode(raw) as Map<String, Object?>;
    return GuideStatus(
      programmes: j['programmes'] as int? ?? 0,
      errors: [for (final e in j['errors'] as List? ?? const []) '$e'],
      perChannel: ChannelGuideFetcher.supports(
        sources.firstWhere(
          (s) => s.id == sourceId,
          orElse: () => const SourceRecord(
            id: '',
            kind: SourceKind.m3u,
            name: '',
            url: '',
          ),
        ),
      ),
    );
  }

  Map<String, List<Programme>> guide(
    List<Channel> channels,
    DateTime from,
    DateTime to,
  ) => db.guide(channels, from, to);

  /// The description of one programme from [guideRows], which leaves
  /// them out.
  String? programmeDescription(Programme p) {
    if (p.description != null) return p.description;
    try {
      return db.programmeDescription(p.channelId, p.start);
    } catch (e) {
      if (isBusy(e)) return null;
      rethrow;
    }
  }

  /// [guide] for rows on screen: channels with nothing on now are asked of
  /// their source, as the channel lists do.
  Map<String, List<Programme>> guideRows(
    List<Channel> channels,
    DateTime from,
    DateTime to,
  ) {
    // Descriptions are read only for the programme the panel shows.
    final found = db.guide(channels, from, to, withDescriptions: false);
    final now = DateTime.now().toUtc();
    // A source's own short guide covers around now: worth asking only
    // when that is on screen.
    if (guideFetcher != null && !now.isBefore(from) && now.isBefore(to)) {
      for (final c in channels) {
        if (found[ZaplineDatabase.channelKey(c)]?.isNotEmpty != true) {
          _wantGuide(c);
        }
      }
    }
    return found;
  }

  GuideCoverage coverage(String sourceId) =>
      db.guideCoverage(sourceId: sourceId);

  /// Saves and synchronises a new source. On failure nothing is kept and the
  /// error is rethrown for display.
  Future<SyncResult> addSource(SourceInput input) async {
    final record = input.toRecord(_newId());
    if (_isDuplicate(record)) {
      throw Exception('This source is already added');
    }
    final result = await _addRecord(record);
    _epgSuggestion = record.id;
    return result;
  }

  String? _epgSuggestion;

  /// A source just added whose guide covers less than 80% of its
  /// channels and that uses no free EPG yet: worth offering one, once.
  SourceRecord? takeEpgSuggestion() {
    final id = _epgSuggestion;
    _epgSuggestion = null;
    final s = sources.where((e) => e.id == id).firstOrNull;
    if (s == null || hasFreeEpg(s)) return null;
    final cov = coverage(s.id);
    return cov.channels > 0 && cov.ratio < 0.8 ? s : null;
  }

  static int _idCounter = 0;
  static String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '${(_idCounter++).toRadixString(36)}';

  bool _isDuplicate(SourceRecord r) => sources.any(
    (s) => s.kind == r.kind && s.url == r.url && s.username == r.username,
  );

  Future<SyncResult> _addRecord(SourceRecord record) async {
    await _storeSource(record);
    try {
      return await _sync(record);
    } catch (_) {
      deleteSource(record.id);
      rethrow;
    }
  }

  /// Saves [record], keeping its password in the keystore when possible.
  Future<void> _storeSource(SourceRecord record) async {
    var stored = record;
    if (record.password.isNotEmpty && _keystoreWorks) {
      try {
        await secrets.write(_secretKey(record.id), record.password);
        _passwords[record.id] = record.password;
        stored = record.copyWith(password: '');
      } catch (e) {
        _keystoreWorks = false;
        debugPrint('Keystore unavailable, password stays local');
      }
    }
    db.saveSource(stored);
  }

  // ------------------------------------------------------------- backup

  /// The user's setup as JSON, passwords included.
  /// Preferences a backup or transfer carries; the PIN only when asked.
  static const _portableSettings = [
    'language',
    'clock24h',
    'sequentialNumbers',
    'resumeLastChannel',
    'guideDays',
    'refreshHours',
    'videoFit',
    'mergeVersions',
    'saveData',
    'keepScreenOn',
    'versionChoices',
    'noGuideChannels',
  ];

  String exportBackup({
    Set<BackupPart> parts = const {...BackupPart.values},
    bool includePin = false,
  }) => Backup.export(
    db,
    passwordOf: (s) => _passwords[s.id] ?? s.password,
    parts: parts,
    settings: {
      for (final k in [..._portableSettings, if (includePin) 'pinHash'])
        k: ?db.setting(k),
    },
  );

  /// Adds the backup's sources (a source already here takes the backup's
  /// filters and guides) and restores everything else that came along at
  /// once, then downloads the sources in the background: on a TV stick
  /// that takes minutes, and nothing chosen on the phone (groups, filters,
  /// favourites, settings) may wait on it or be lost if it fails.
  /// Returns a summary for display.
  Future<String> restoreBackup(String json) async {
    final contents = Backup.parse(json);
    final ids = <int, String>{};
    var added = 0, updated = 0;
    final toSync = <SourceRecord>[];
    for (final (i, s) in contents.sources.indexed) {
      final existing = sources
          .where(
            (e) =>
                e.kind == s.kind && e.url == s.url && e.username == s.username,
          )
          .firstOrNull;
      if (existing != null) {
        ids[i] = existing.id;
        db.saveSource(
          existing.copyWith(
            extraGuideUrls: s.extraGuideUrls,
            guideOffset: s.guideOffset,
            guideShifts: s.guideShifts,
            groupFilter: s.groupFilter,
            movieFilter: s.movieFilter,
            showFilter: s.showFilter,
            movieChoices: s.movieChoices,
            showChoices: s.showChoices,
          ),
        );
        toSync.add(_recordFromDb(existing.id));
        updated++;
        continue;
      }
      final record = SourceRecord(
        id: _newId(),
        kind: s.kind,
        name: s.name,
        url: s.url,
        username: s.username,
        password: s.password,
        extraGuideUrls: s.extraGuideUrls,
        guideOffset: s.guideOffset,
        guideShifts: s.guideShifts,
        groupFilter: s.groupFilter,
        movieFilter: s.movieFilter,
        showFilter: s.showFilter,
        movieChoices: s.movieChoices,
        showChoices: s.showChoices,
      );
      await _storeSource(record);
      ids[i] = record.id;
      toSync.add(record);
      added++;
    }
    for (final (i, channel) in contents.favourites) {
      final id = ids[i];
      if (id != null) db.addFavouriteKey('$id/$channel');
    }
    for (final (i, channel, guide) in contents.guideOverrides) {
      final id = ids[i];
      if (id != null) db.setGuideOverrideKey('$id/$channel', guide);
    }
    for (final (i, channel) in contents.hiddenChannels) {
      final id = ids[i];
      if (id != null) db.hideChannelKey('$id/$channel');
    }
    for (final (i, group, hidden, locked) in contents.groupPrefs) {
      final id = ids[i];
      if (id == null) continue;
      if (hidden != null) db.setGroupHidden(id, group, hidden);
      if (locked) db.setGroupLocked(id, group, true);
    }
    for (final s in sources) {
      if (ids.containsValue(s.id)) {
        db.applyGroupVisibility(s.id, _recordFromDb(s.id).groupFilter);
      }
    }

    // Keys holding the old device's source ids move to this device's.
    final moved = {
      for (final (i, old) in contents.sourceIds.indexed) old: ?ids[i],
    };
    String? remap(String key) => Backup.remapKey(key, moved);
    for (final k in contents.myList) {
      if (remap(k) case final key?) db.setInMyList(key, true);
    }
    for (final (k, pos, dur) in contents.positions) {
      if (remap(k) case final key?) {
        db.savePosition(
          key,
          Duration(milliseconds: pos),
          Duration(milliseconds: dur),
        );
      }
    }
    for (final MapEntry(:key, :value) in contents.settings.entries) {
      switch (key) {
        case 'versionChoices':
          final choices = <String, String>{};
          try {
            for (final MapEntry(key: k, value: v)
                in (jsonDecode(value) as Map).entries) {
              if (remap('$k') case final nk?) {
                if (remap('$v') case final nv?) choices[nk] = nv;
              }
            }
          } on Object {
            continue;
          }
          settings.versionChoices = {...settings.versionChoices, ...choices};
        case 'noGuideChannels':
          try {
            settings.noGuideChannels = {
              ...settings.noGuideChannels,
              for (final k in jsonDecode(value) as List) ?remap('$k'),
            };
          } on Object {
            continue;
          }
        case 'language':
          settings.setLanguage(value);
        case 'pinHash' when hasPin && !unlocked:
          continue;
        case _ when key == 'pinHash' || _portableSettings.contains(key):
          db.setSetting(key, value);
      }
    }
    // Written past the settings' own copy: read them again.
    settings.reload();
    await _offScreen(_rebuildLinks);
    _reload();
    notifyListeners();
    restoreDownloads = _syncRestored(toSync);
    lastRestore = (added: added, updated: updated);
    return [
      '$added sources restored',
      if (updated > 0) '$updated updated',
    ].join(', ');
  }

  /// Sources the last restore added and updated, for a translated summary.
  ({int added, int updated})? lastRestore;

  /// The downloads started by the last restore: the receiving screen
  /// follows them.
  Future<void>? restoreDownloads;

  /// Downloads restored sources one after the other. One that can't be
  /// reached stays, with what was restored for it, and is tried again on
  /// the next refresh.
  Future<void> _syncRestored(List<SourceRecord> records) async {
    for (final r in records) {
      try {
        await _sync(_recordFromDb(r.id));
      } catch (e) {
        debugPrint(redactSecrets('Restored ${r.name} not downloaded: $e'));
      }
    }
  }

  SourceRecord _recordFromDb(String id) =>
      db.sources().firstWhere((s) => s.id == id);

  Future<SyncResult> refresh(SourceRecord source) => _sync(source);

  /// Re-syncs sources not refreshed within [maxAge]; errors are ignored so a
  /// temporarily unreachable server never blocks startup.
  Future<void> refreshStale({
    Duration? maxAge,
    bool whilePlaying = true,
  }) async {
    final hours = settings.refreshHours;
    if (maxAge == null && hours == 0) return; // automatic refresh is off
    maxAge ??= Duration(hours: hours);
    final cutoff = DateTime.now().toUtc().subtract(maxAge);
    for (final s in List.of(sources)) {
      if (s.syncedAt != null && s.syncedAt!.isAfter(cutoff)) continue;
      // Someone started watching: the rest waits, unless a source has no
      // data at all yet.
      if (!whilePlaying && nowPlaying != null && s.syncedAt != null) return;
      try {
        await _sync(s);
      } catch (e) {
        debugPrint(redactSecrets('Background refresh of ${s.name} failed: $e'));
      }
    }
  }

  Timer? _autoRefresh, _firstRefresh;
  bool _refreshAll = false;

  /// Refreshes stale sources when nobody is watching: a guide download of
  /// a hundred megabytes and its import take a TV stick's bandwidth and
  /// CPU from the channel playing. First 20 s after start, then every 15
  /// minutes while the app stays open (TVs are left on for days). A source
  /// with no data at all is refreshed even while a channel plays.
  /// [all] refreshes every source once, however recent.
  void startAutoRefresh({bool all = false}) {
    _refreshAll = all;
    _autoRefresh?.cancel();
    _firstRefresh?.cancel();
    _firstRefresh = Timer(const Duration(seconds: 20), maybeRefresh);
    _autoRefresh = Timer.periodic(
      const Duration(minutes: 15),
      (_) => maybeRefresh(),
    );
  }

  /// Refreshes now if it's a good time (see [startAutoRefresh]); also
  /// when the app comes back to the front.
  Future<void> maybeRefresh() async {
    if (isSyncing) return;
    final playing = nowPlaying != null;
    if (playing && sources.every((s) => s.syncedAt != null)) return;
    final all = _refreshAll;
    _refreshAll = false;
    try {
      await refreshStale(
        maxAge: all ? Duration.zero : null,
        whilePlaying: false,
      );
    } catch (e) {
      debugPrint('Refresh: $e');
    }
  }

  void deleteSource(String id) {
    _passwords.remove(id);
    secrets.delete(_secretKey(id)).catchError((Object _) {});
    db.deleteSource(id);
    db.setSetting('syncFailure:$id', null);
    _reload();
    notifyListeners();
    // The other sources' channels may take its guides' place: matched off
    // screen, shown once done.
    unawaited(
      _offScreen(_rebuildLinks).then((_) {
        _reload();
        _guideChanged();
        notifyListeners();
      }, onError: (Object e) => debugPrint('Guide links not rebuilt: $e')),
    );
  }

  /// Why the last update of [sourceId] failed, as the error said it;
  /// `null` once one succeeds. Kept across restarts so an expired
  /// subscription or a moved server shows on the sources, not just as
  /// channels that no longer play.
  String? syncFailure(String sourceId) => db.setting('syncFailure:$sourceId');

  Future<SyncResult> _sync(SourceRecord s) async {
    await _secretsLoading;
    // Re-read: the password may have arrived from the keystore meanwhile.
    s = sources.where((e) => e.id == s.id).firstOrNull ?? s;
    syncingSourceId = s.id;
    syncProgress.value = const SyncProgress(SyncStage.channels);
    notifyListeners();
    // What the lists are made from, before (read before the sync starts
    // writing): a sync that changes nothing, most refreshes, then keeps
    // the lists already loaded.
    int? was;
    try {
      was = await _offScreen(_listsStamp);
    } catch (_) {
      // Not known: the lists load again afterwards.
    }
    try {
      var shown = DateTime(0);
      final result = await syncRunner(s, (p) {
        // Only the progress readouts redraw, a few times a second at most.
        final now = DateTime.now();
        if (p.stage != progress?.stage ||
            now.difference(shown) > const Duration(milliseconds: 400)) {
          shown = now;
          syncProgress.value = p;
        }
      });
      db.setSetting(
        'guideStatus:${s.id}',
        jsonEncode({
          'programmes': result.guide.programmes,
          'errors': result.guideErrors,
        }),
      );
      db.setSetting('syncFailure:${s.id}', null);
      // A new sync may have brought a guide: ask again where it didn't.
      _guideAsked.clear();
      unawaited(_askGuidesWithout(s));
      return result;
    } catch (e) {
      db.setSetting('syncFailure:${s.id}', redactSecrets('$e'));
      rethrow;
    } finally {
      int? now;
      if (was != null) {
        try {
          now = await _offScreen(_listsStamp);
        } catch (_) {
          // Not known: loaded again.
        }
      }
      syncingSourceId = null;
      syncProgress.value = null;
      // Once: every reload redraws the open screens.
      _reload(lists: was == null || was != now);
      _guideChanged();
      notifyListeners();
    }
  }
}

/// Outcome of the TV guide part of a source's last sync.
class GuideStatus {
  const GuideStatus({
    required this.programmes,
    required this.errors,
    required this.perChannel,
  });

  /// Programmes imported from the XMLTV guides.
  final int programmes;

  /// Guides that could not be downloaded or read, with the reason.
  final List<String> errors;

  /// The source can be asked for what's on channel by channel instead.
  final bool perChannel;
}

/// A programme to be reminded of when it starts.
class Reminder {
  const Reminder({
    required this.channelKey,
    required this.start,
    required this.title,
  });

  final String channelKey;
  final DateTime start;
  final String title;
}

/// A film or series episode to resume.
class ContinueItem {
  const ContinueItem({
    required this.position,
    this.movie,
    this.show,
    this.episodeId,
  });

  final PlaybackPosition position;
  final Movie? movie;
  final Show? show;
  final String? episodeId;
}

typedef _VodVisibility = ({
  Set<(String, String)> hidden,
  List<VodCategory> categories,
});

/// Channels, films or series: what a filter or category applies to.
enum ContentKind { tv, movies, shows }

/// A channel group or a film or series category, as the filters see it.
class CategoryInfo {
  const CategoryInfo({
    required this.title,
    required this.count,
    required this.hidden,
    required this.explicit,
    required this.locked,
  });

  final String title;

  /// Channels or titles in it.
  final int count;
  final bool hidden;

  /// Shown or hidden by hand; `null` when the filter decides.
  final bool? explicit;

  /// Asks for the PIN (channel groups only).
  final bool locked;
}

/// Filters and choices as they were, for "Undo".
class CategorySnapshot {
  const CategorySnapshot({
    required this.sourceId,
    required this.kind,
    required this.filter,
    required this.choices,
  });

  final String sourceId;
  final ContentKind kind;
  final GroupFilter filter;
  final Map<String, bool?> choices;
}
