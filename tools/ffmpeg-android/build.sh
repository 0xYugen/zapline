#!/usr/bin/env bash
# Builds libffmpegJNI.so, the native half of Media3's FFmpeg audio decoder
# (androidx/media libraries/decoder_ffmpeg), for the Android app. It lets
# channels with AC-3, E-AC-3 or MPEG audio layer II play with sound on
# devices that have no decoder of their own.
#
# Only those decoders go in, and FFmpeg is configured without any GPL or
# non-free part (no --enable-gpl, no --enable-nonfree): the result is LGPL
# 2.1+, which an MIT app may ship. See docs/THIRD_PARTY.md.
#
# Runs on Linux (WSL works): needs bash, make, curl, python3 and ~2 GB free.
#
#   tools/ffmpeg-android/build.sh            # downloads the NDK it needs
#   NDK_PATH=/path/to/ndk tools/ffmpeg-android/build.sh
#
# Writes apps/zapline/android/app/src/main/jniLibs/<abi>/libffmpegJNI.so,
# which is committed: the app builds on Windows without any of this.
set -euo pipefail

FFMPEG_VERSION=6.0.1     # Media3 recommends the 6.0 branch
MEDIA3_VERSION=1.9.2     # keep in step with android/app/build.gradle.kts
NDK_VERSION=r26d         # what Media3 tests the module with (r26)
API=24                   # the app's minSdk
DECODERS=(ac3 eac3 mp3 mp2)

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
out="$repo/apps/zapline/android/app/src/main/jniLibs"
work="${WORK_DIR:-$HOME/.cache/zapline-ffmpeg}"
mkdir -p "$work"
cd "$work"

if [[ -z "${NDK_PATH:-}" ]]; then
  NDK_PATH="$work/android-ndk-$NDK_VERSION"
  if [[ ! -d "$NDK_PATH" ]]; then
    curl -fL -o ndk.zip "https://dl.google.com/android/repository/android-ndk-$NDK_VERSION-linux.zip"
    # python, for want of unzip, keeping executable bits and symlinks
    # (clang is one).
    python3 - <<'EOF'
import os, stat, zipfile
with zipfile.ZipFile('ndk.zip') as z:
    for i in z.infolist():
        mode = i.external_attr >> 16
        if stat.S_ISLNK(mode):
            os.makedirs(os.path.dirname(i.filename), exist_ok=True)
            os.symlink(z.read(i).decode(), i.filename)
            continue
        p = z.extract(i)
        if mode: os.chmod(p, stat.S_IMODE(mode))
EOF
    rm ndk.zip
  fi
fi
bin="$NDK_PATH/toolchains/llvm/prebuilt/linux-x86_64/bin"

if [[ ! -d "ffmpeg-$FFMPEG_VERSION" ]]; then
  curl -fL "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz" | tar xJ
fi

# The JNI wrapper, from the same Media3 release as the Java classes in
# android/app/src/main/java/androidx/media3/decoder/ffmpeg.
jni="media3-$MEDIA3_VERSION"
mkdir -p "$jni"
curl -fsSL -o "$jni/ffmpeg_jni.cc" \
  "https://raw.githubusercontent.com/androidx/media/$MEDIA3_VERSION/libraries/decoder_ffmpeg/src/main/jni/ffmpeg_jni.cc"

options=(
  --target-os=android --enable-static --disable-shared
  --disable-doc --disable-programs --disable-everything
  --disable-avdevice --disable-avformat --disable-swscale
  --disable-postproc --disable-avfilter --disable-network
  --disable-symver --enable-swresample
  --disable-v4l2-m2m --disable-vulkan --disable-mediacodec --disable-jni
  # Smaller code: decoding a sound track costs little either way.
  --enable-small
)
for d in "${DECODERS[@]}"; do options+=(--enable-decoder="$d"); done

build() {
  local abi=$1 triple=$2 arch=$3 cpu=$4
  shift 4
  local prefix="$work/build/$abi"
  local src="$work/ffmpeg-$FFMPEG_VERSION"
  (
    cd "$src"
    make distclean >/dev/null 2>&1 || true
    ./configure --prefix="$prefix" --arch="$arch" --cpu="$cpu" \
      --cross-prefix="$bin/$triple$API-" \
      --nm="$bin/llvm-nm" --ar="$bin/llvm-ar" \
      --ranlib="$bin/llvm-ranlib" --strip="$bin/llvm-strip" \
      "${options[@]}" "$@"
    make -j"$(nproc)"
    make install-libs install-headers
  )
  local link=(-Wl,-z,max-page-size=16384)
  [[ $abi == arm64-v8a ]] && link+=(-Wl,-Bsymbolic)
  mkdir -p "$out/$abi"
  "$bin/$triple$API-clang++" -shared -fPIC -Os -std=c++11 \
    -I"$prefix/include" "$jni/ffmpeg_jni.cc" -o "$out/$abi/libffmpegJNI.so" \
    -L"$prefix/lib" -lswresample -lavcodec -lavutil -llog -landroid -lm \
    -static-libstdc++ -Wl,--gc-sections -Wl,--exclude-libs,ALL "${link[@]}"
  "$bin/llvm-strip" --strip-unneeded "$out/$abi/libffmpegJNI.so"
}

build armeabi-v7a armv7a-linux-androideabi arm armv7-a \
  --extra-cflags="-march=armv7-a -mfloat-abi=softfp" \
  --extra-ldflags="-Wl,--fix-cortex-a8"
build arm64-v8a aarch64-linux-android aarch64 armv8-a
# Emulators and the odd x86 box: no assembler needed.
build x86_64 x86_64-linux-android x86_64 x86-64 --disable-asm

ls -l "$out"/*/libffmpegJNI.so
