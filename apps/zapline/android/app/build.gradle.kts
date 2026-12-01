import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from android/key.properties (never committed) or,
// in CI, from ZAPLINE_KEYSTORE_* environment variables. Without either,
// release builds fall back to the debug key so local builds still work.
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
fun signingValue(prop: String, env: String): String? =
    keyProps.getProperty(prop) ?: System.getenv(env)

android {
    namespace = "app.zapline.player"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Codename id; final once published on a store.
        applicationId = "app.zapline.player"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // A test build (-P zaplineTest=true) installs next to the released
        // app, with its own data, so it can be tried without uninstalling.
        val test = project.findProperty("zaplineTest") == "true"
        if (test) applicationIdSuffix = ".test"
        manifestPlaceholders["appLabel"] = if (test) "Zapline Test" else "Zapline"
    }

    signingConfigs {
        val storeFile = signingValue("storeFile", "ZAPLINE_KEYSTORE_PATH")
        if (storeFile != null) {
            create("release") {
                this.storeFile = file(storeFile)
                storePassword = signingValue("storePassword", "ZAPLINE_KEYSTORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "ZAPLINE_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "ZAPLINE_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
                ?: signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // FileProvider, to hand a downloaded update to the installer.
    implementation("androidx.core:core:1.13.1")
    // Zapline's own player (Media3Host.kt): one ExoPlayer per player screen,
    // reused from channel to channel. Same Media3 version as video_player.
    val media3 = "1.9.2"
    implementation("androidx.media3:media3-exoplayer:$media3")
    implementation("androidx.media3:media3-exoplayer-hls:$media3")
    implementation("androidx.media3:media3-ui:$media3")
    // Sound in the background on phones, with a media notification.
    implementation("androidx.media3:media3-session:$media3")
    // For Media3's FFmpeg audio decoder, whose classes are copied into
    // src/main/java (Google doesn't publish the module) and whose native
    // library is built by tools/ffmpeg-android/build.sh into jniLibs.
    implementation("androidx.media3:media3-decoder:$media3")
    // Annotations those classes use, needed only to compile them.
    compileOnly("org.checkerframework:checker-qual:3.43.0")
}
