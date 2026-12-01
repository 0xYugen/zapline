# Roadmap

Estimates assume one full-time developer, including ~20% margin for device
bugs. Part-time (20 h/week) roughly doubles them.

## Phase 0 — Foundations (~6 weeks)

- [x] Monorepo, MIT licence, contribution rules, trademark policy
- [x] `zapline_core`: M3U parser, Xtream-compatible client, URL detection,
      streaming XMLTV parser, channel ↔ guide matcher, unit tests
- [x] CI (format, analyze, test for the core)
- [x] Flutter app shell with D-pad focus navigation, add-source screen with
      Xtream link detection, channel list, player with zapping and zap-time
      readout; Android TV/Fire TV manifest (leanback, banner placeholder)
- [x] Windows release build verified
- [x] Player abstraction (`PlaybackEngine`): Media3/ExoPlayer on Android and
      web via the official `video_player` plugin, libmpv on desktop and iOS.
      Verified on the Android TV emulator: playback, zapping (1.5–2.6 s to
      remote test CDNs), error screen, ~107 MB PSS while playing HD.
      Android APK no longer ships libmpv (17 MB instead of 29 MB)
- [ ] AC-3/E-AC-3/MP2 on Android: Media3 relies on the device's decoders;
      `video_player` cannot load the Media3 FFmpeg extension. If real devices
      lack them, write our own thin Media3 plugin
- [x] Verify whether media_kit's prebuilt libmpv/FFmpeg binaries (desktop,
      iOS) are LGPL; otherwise build our own: they are (docs/BINARIES.md)
- [x] Android release APKs (arm64, armv7, x86_64) built; tested on an
      Android TV emulator (API 36): onboarding, D-pad focus, channel list,
      zapping, playback
- [x] Playback verified on Windows against the mock panel (HLS)
- [x] Dev flags: `ZAPLINE_DEV_SOURCE`, `ZAPLINE_DEV_AUTOPLAY` (`--dart-define`)
- [x] LGPL builds of libmpv/FFmpeg, licences of all binaries documented
      (docs/BINARIES.md; iOS relinking still needs legal review)
- [ ] Prototype measured on a real Fire TV Stick 4K: zapping time, memory,
      MPEG-TS + AC-3 + MP2 playback
- [ ] Non-code: legal entity, trademark filing, store developer accounts

**Exit:** zapping and navigation measured on real hardware; binary licences
documented.

## Phase 1 — MVP (~22 weeks, month 7)

- [x] `zapline_data`: SQLite schema (sources, channels with FTS5 search,
      guide channels, programmes, guide links, manual overrides), batched
      guide import (48k programmes in ~0.25 s on desktop), retention window,
      guide coverage
- [x] Source sync: Xtream (+ `xmltv.php`), M3U (+ `url-tvg`), gzip guides
      detected by magic bytes with download backpressure, M3U catch-up
      attributes, guide failures don't fail the sync
- [x] App: sources persisted and shown instantly at startup, sync on a
      background isolate with progress, stale sources refreshed (12 h)
- [x] Channel list with current programme and progress; player info bar with
      now/next
- [x] TV guide grid: 2-hour window paging by 30 min at the D-pad edges,
      lazy rows, "now" line, details header; verified on Android TV emulator
- [x] Sources screen: add, refresh, remove (second press confirms), guide
      coverage
- [x] Manual guide mapping: unmatched channels, ranked suggestions
      (`rankGuideCandidates`), guide search; overrides survive re-syncs
- [x] Catch-up: URL builder for xtream/xc, default, append, shift,
      flussonic and vod with Kodi-compatible placeholders; Xtream panel UTC
      offset from `server_info`; archive programmes marked in the guide and
      playable with OK; "watch from the start" (Left) and "back to live"
      (Right) in the player
- [x] Favourites (hold OK, Menu key, long tap or right click), shown as a
      group; kept across re-syncs (database migration v1 → v2)
- [x] Number-key zapping in the player
- [x] Mouse and keyboard on desktop: Esc / mouse back button go back,
      on-screen back arrow in pointer mode, hover moves the highlight,
      Space/Enter activate, player buttons + wheel/Page Up/Down zapping,
      guide paging buttons and horizontal wheel
- [x] Channel search screen (prefix, accent-insensitive, live results)
- [x] QR onboarding: while "Add a source" is open the TV serves a small
      form on the LAN (PIN required, locks after 5 wrong codes, no cloud);
      verified on the emulator through a forwarded port
- [x] Duplicate sources are refused
- [x] Backup and restore (JSON: sources with credentials, favourites,
      manual guide links) through a PIN-protected page on the LAN, usable
      from a phone (QR) or the desktop browser; "Restore from a backup" on
      first run; verified end to end on the emulator
- [x] Source passwords in the platform keystore (flutter_secure_storage),
      migrated automatically, loaded after the first frame; database
      fallback where no keystore exists
- [x] Stream addresses are stored without the account's username and
      password (placeholders), filled in when a stream opens; Xtream films
      and episodes are built at play time
- [x] Logos: disk cache, in-flight dedup, decoded at display size, bounded
      image memory (48 MB), initials badge as fallback; in list, guide and
      player
- [x] Packaging prepared: release workflow (Android APK/AAB, Windows,
      Linux, macOS → draft GitHub release with checksums), Android signing
      from key.properties or CI secrets, Flatpak/winget manifests, F-Droid
      fastlane metadata; see docs/RELEASING.md
- [ ] First real release: signing key, GitHub repository, run Linux/macOS
      jobs and a Flathub test build, signing key

SQLite data layer and sync · Xtream + M3U sources · automatic Xtream guide via
`xmltv.php` + external XMLTV · virtualised guide grid and mini-guide ·
catch-up (xc, shift, append, flussonic) · unlimited sources · favourites ·
QR onboarding · JSON backup · desktop builds · releases on GitHub, F-Droid,
Flathub, winget.

**Exit:** usable without an account; guide working right after the first
Xtream login.

## Phase 2 — Feature parity (~20 weeks, month 12)

- [x] Sources > Manage: rename, extra XMLTV guides, guide time shift,
      group filter (whole-word / `prefix*` / literal terms, include and
      exclude, presets such as "Italian only" and "Hide adult", live
      preview), per-group show/hide that wins over the filter, hidden
      channels (database migration v2 → v3)
- [x] Parental PIN: lock groups; locked groups stay out of lists, search
      and the guide until the PIN is entered for the session
- [x] Settings: sequential or provider numbering, open the last channel at
      startup, picture fit (fit/zoom/stretch), 12/24-hour clock, days of
      guide, auto-refresh interval
- [x] Channel menu (hold OK): favourite, hide, fix its guide
- [x] Recent channels group; channel list over the player (OK), Info key
      toggles the info bar
- [x] Programme search in the guide: plays live, replays from the archive,
      or opens the channel
- [x] Android TV: keyboard opens only on OK in text fields; Back no longer
      closes the app on Android 16 (it popped twice)
- [x] Audio and subtitle track selection (subtitles carried in the stream
      on desktop; Android shows audio tracks)
- [x] Programme reminders: set from the guide, search or a programme's
      details; a notice with "Watch" when the programme starts
- [x] Picture-in-picture on Android phones (Home while watching); desktop
      full screen and volume
- [x] Desktop mini-player (P, or the player's button): a small window in
      a corner above other apps, moved by dragging the picture
- [x] Background audio on phones, with Zapline's player (Settings): a media
      session and notification (PlaybackService.kt)
- [ ] Stalker portals
- [x] Logical channels with fallback across sources: channels of several
      sources with the same guide channel and name are one entry whose
      versions span the sources; when one fails the next plays
- [x] Movies/series with resume
- [x] Selectable video engine: on Android, Settings › "Zapline player (beta)"
      uses Media3Host.kt, one ExoPlayer per player screen reused from
      channel to channel, a 1 s start buffer, MPEG-TS started on the first
      showable picture, subtitles carried in the stream; video_player stays
      the default until it is proven on Fire TV sticks
- [x] Translations (Italian first), including the pages a phone opens
      from the TV's QR code
- [x] Player recovery and remote polish: zapping opens only the channel
      stopped on, a spinner while a channel starts or stalls, three
      automatic retries then OK to retry; options on hold OK / Menu (tracks,
      picture, version, programme, favourite, last channel); digits with a
      preview across all channels, 0 for the last channel
- [x] Guide on a remote: Page Up/Down and Channel +/- by a screen, digits
      jump to a channel, fast-forward/rewind by two hours, the full archive
      window, Back to now, focus follows the channel zapped to
- [ ] Move from `package:flutter/material.dart` (deprecated in Flutter 3.50)
      to `package:material_ui` once media_kit_video and flutter_zxing have
      moved too; until then CI and releases stay on Flutter 3.47.9
- [ ] Google Play and Amazon Appstore (Fire OS); iOS after licence review

## Phase 3 — Differentiation (~18 weeks, month 16)

Web PWA with self-hosted relay · recording · multi-view · device sync
(end-to-end encrypted or self-hosted) · Dispatcharr as a source.
Design: [PHASE3.md](PHASE3.md). tvOS and Fire TV Vega OS are out of scope
for now.

## Later

Samsung Tizen and LG webOS via Flutter; React Native client for Fire TV on
Vega OS depending on market share and Amazon policy.
