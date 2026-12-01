# Native binaries and their licences

Zapline's own code is MIT. The video players it ships with are built by
others; this page records which binaries go into each release, under what
licence, and how that was checked. Rule (docs/ARCHITECTURE.md): LGPL only
where unavoidable, never GPL or "nonfree".

| Platform | Player | Binary in the release | Licence | Linking |
|---|---|---|---|---|
| Android (phones, TVs) | Media3 / ExoPlayer, `video_player` | Java/Kotlin libraries from Maven | Apache-2.0 | Bundled in the APK |
| Android (phones, TVs) | FFmpeg audio decoders (AC-3, E-AC-3, MP2, MP3) for Media3 | `libffmpegJNI.so`, built by tools/ffmpeg-android/build.sh | LGPL-2.1-or-later (details: THIRD_PARTY.md) | Shared library in the APK |
| Windows | libmpv via media_kit | `libmpv-2.dll` (FFmpeg n6.0 inside) | LGPL-3.0-or-later | Dynamic: a separate DLL next to `zapline.exe` |
| macOS | libmpv via media_kit | `libmpv-xcframeworks …macos-universal-video-default` | LGPL-2.1-or-later | Frameworks in the app bundle |
| iOS | libmpv via media_kit | `libmpv-xcframeworks …ios-universal-video-default` | LGPL-2.1-or-later | See "iOS" below |
| Linux | libmpv | Not shipped: the system's `libmpv` (README) | The distribution's | Dynamic |

## How it was checked (2026-12-01)

- **Windows.** `libmpv-2.dll` from the v0.1.0-127 release zip (it comes from
  github.com/media-kit/libmpv-win32-video-build, release 2023-09-24) carries
  FFmpeg's own configuration and licence strings: `--disable-gpl
  --disable-nonfree --enable-version3 --disable-postproc`,
  `libavcodec license: LGPL version 3 or later`, and mpv's `-Dgpl=false`.
  No GPL encoders (x264, x265) and no libpostproc.
  To check a new version: `grep -aoE -- "--(enable|disable)-(gpl|nonfree|version3)" libmpv-2.dll`
  and `grep -aoE "libavcodec license: [A-Za-z0-9 .+]+" libmpv-2.dll`.
- **macOS and iOS.** github.com/media-kit/libmpv-darwin-build documents its
  "default" flavour (the one media_kit_libs_macos_video 1.1.4 and
  media_kit_libs_ios_video 1.1.4 download) as mpv LGPL-2.1 (`-Dgpl=false`)
  and FFmpeg LGPL-2.1 (`--enable-gpl` and `--enable-nonfree` omitted), with
  no x264, x265 or rubberband; only its "encoders-GPL" flavour is GPL. This
  rests on that README, not on inspecting the binaries: check the built app's
  frameworks the same way as on Windows before an Apple release.

## What LGPL asks of a release

- Say that the app uses these libraries under the LGPL and where their
  source is (the build repositories above, and FFmpeg's and mpv's own).
- Let users replace the library with their own build. On Windows, macOS and
  Linux the library is a separate file that can be swapped.
- **iOS:** frameworks inside an App Store app can't be swapped by users;
  LGPL relinking there needs legal review before any iOS release (also noted
  in ARCHITECTURE.md). iOS is not distributed today.

## Not in any release

- GPL builds of FFmpeg or mpv, and FFmpeg built with `--enable-nonfree`.
- libmpv on Android (the APK dropped it: Media3 plays everything there,
  with FFmpeg only for the audio formats a device can't decode).
