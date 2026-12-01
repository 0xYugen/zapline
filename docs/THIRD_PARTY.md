# Third-party code shipped in binaries

Zapline is MIT. What the apps carry besides Dart packages, and under which
licence, is listed here. Rules for new dependencies are in
[CONTRIBUTING.md](../CONTRIBUTING.md).

## FFmpeg audio decoders (Android)

Many IPTV channels carry AC-3, E-AC-3 or MPEG audio layer II sound. Phones
and many TV boxes have no decoder for them, so such a channel played
silent. The Android app now carries Media3's FFmpeg audio decoder as a
fallback: Media3 keeps the device's own decoders and passthrough to the TV
or amplifier first (`EXTENSION_RENDERER_MODE_ON` in `Media3Host.kt`), and
uses FFmpeg only for a track nothing else can play.

| Part | Where | Licence |
|---|---|---|
| Media3 `decoder_ffmpeg` Java classes, 1.9.2 (unchanged copies; Google doesn't publish the module) | `apps/zapline/android/app/src/main/java/androidx/media3/decoder/ffmpeg/` | Apache-2.0 |
| Media3 JNI wrapper `ffmpeg_jni.cc`, 1.9.2 | built into `libffmpegJNI.so` | Apache-2.0 |
| FFmpeg 6.0.1: `ac3`, `eac3`, `mp2`, `mp3` decoders, libswresample, libavutil | linked statically into `libffmpegJNI.so` | LGPL-2.1-or-later |

`libffmpegJNI.so` (arm64-v8a, armeabi-v7a, x86_64) is committed under
`apps/zapline/android/app/src/main/jniLibs/` and rebuilt with
[`tools/ffmpeg-android/build.sh`](../tools/ffmpeg-android/build.sh) (Linux
or WSL; NDK r26d). FFmpeg is configured with `--disable-everything` plus
those four decoders, without `--enable-gpl`, `--enable-version3` or
`--enable-nonfree`: its `config.h` reports `LGPL version 2.1 or later`.

Why this satisfies the LGPL in an MIT app: FFmpeg is unmodified, its
licence and the address of its source are shown on the app's licence page
(Settings, About: the Zapline row), and the rest of the program is open
source with the script that links it, so anyone can rebuild
`libffmpegJNI.so` with a changed FFmpeg and put it in the APK.

Size: the library adds about 0.7 MB to the arm64 APK and 0.6 MB to the
armv7 one (it is stored uncompressed, as Android maps it from the APK).

Not used: Jellyfin's prebuilt `org.jellyfin.media3:media3-ffmpeg-decoder`
is published as GPL-3.0, which an MIT app can't ship; it also carries many
more decoders (1.4 MB per ABI).
