# Media3's FFmpeg audio decoder (src/main/java/androidx/media3/decoder/ffmpeg),
# rules from its own module: libffmpegJNI.so finds these by name.

# The native methods' names are what the library binds to.
-keepclasseswithmembernames class * {
    native <methods>;
}

# Media3's DefaultRenderersFactory makes the renderer by its class name.
-keep class androidx.media3.decoder.ffmpeg.FfmpegAudioRenderer {
  <init>(...);
}

# Called from native code.
-keep, includedescriptorclasses class androidx.media3.decoder.ffmpeg.FfmpegAudioDecoder {
  private java.nio.ByteBuffer growOutputBuffer(androidx.media3.decoder.SimpleDecoderOutputBuffer, int);
}
