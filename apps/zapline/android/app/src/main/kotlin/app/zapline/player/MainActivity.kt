package app.zapline.player

import android.app.PictureInPictureParams
import android.app.PendingIntent
import android.app.UiModeManager
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.hardware.display.DisplayManager
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.provider.Settings
import android.util.Rational
import android.view.Display
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.content.IntentCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterShellArgs
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Lets the app hear phones looking for it on the network ("Send to TV"):
    // many devices drop broadcast packets without it.
    private var multicastLock: WifiManager.MulticastLock? = null

    private var channel: MethodChannel? = null

    // Zapline's own players (Media3Host.kt).
    private var media3: Media3Host? = null

    // Picture-in-picture while a player is open on a phone: the picture's
    // shape, or null when leaving the app should just leave it.
    private var pipAspect: Rational? = null

    // TVs draw with Skia: Impeller shows broken pictures and stalls on the
    // PowerVR graphics of Fire TV sticks and many TV boxes (flutter/181315),
    // and a TV's simple screens don't need it.
    override fun getFlutterShellArgs(): FlutterShellArgs {
        val args = super.getFlutterShellArgs()
        if (isTv()) args.add(FlutterShellArgs.ARG_DISABLE_IMPELLER)
        return args
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ContextCompat.registerReceiver(
            this,
            installStatus,
            IntentFilter(INSTALL_STATUS),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        multicastLock = (applicationContext.getSystemService(WIFI_SERVICE) as WifiManager)
            .createMulticastLock("zapline-cast")
            .apply {
                setReferenceCounted(false)
                acquire()
            }
        media3 = Media3Host(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
            .also {
                it.frameRate = { rate, done -> matchFrameRate(rate, done) }
                flutterEngine.platformViewsController.registry
                    .registerViewFactory("zapline/media3-view", Media3ViewFactory(it))
            }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zapline/device")
        channel!!.setMethodCallHandler { call, result ->
                when (call.method) {
                    // The player's own window brightness, 0–1 (the system's
                    // while it has none); null follows the system again.
                    // Nothing else on the phone changes.
                    "brightness" -> {
                        val b = window.attributes.screenBrightness
                        result.success(
                            if (b >= 0) b.toDouble()
                            else Settings.System.getInt(
                                contentResolver,
                                Settings.System.SCREEN_BRIGHTNESS,
                                128,
                            ) / 255.0
                        )
                    }
                    "setBrightness" -> {
                        val v = call.argument<Double>("value")
                        val attrs = window.attributes
                        attrs.screenBrightness = v?.toFloat()?.coerceIn(0.01f, 1f)
                            ?: android.view.WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                        window.attributes = attrs
                        result.success(null)
                    }
                    // Media volume, 0–1, as the volume keys set it.
                    "volume" -> {
                        val am = getSystemService(AUDIO_SERVICE) as AudioManager
                        val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        result.success(
                            am.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max
                        )
                    }
                    "setVolume" -> {
                        val am = getSystemService(AUDIO_SERVICE) as AudioManager
                        val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        val v = (call.argument<Double>("value") ?: 0.0).coerceIn(0.0, 1.0)
                        // No system slider: the player shows its own.
                        am.setStreamVolume(
                            AudioManager.STREAM_MUSIC,
                            Math.round(v * max).toInt(),
                            0,
                        )
                        result.success(null)
                    }
                    "setPip" -> {
                        val w = call.argument<Int>("width") ?: 0
                        val h = call.argument<Int>("height") ?: 0
                        pipAspect = if (call.argument<Boolean>("enabled") == true &&
                            !isTv() && w > 0 && h > 0
                        ) Rational(w, h) else null
                        updatePip()
                        result.success(pipSupported())
                    }
                    "isTv" -> result.success(isTv())
                    "deviceName" -> result.success(
                        Settings.Global.getString(contentResolver, "device_name")
                            ?: "${Build.MANUFACTURER} ${Build.MODEL}"
                    )
                    "installApk" -> installApk(
                        java.io.File(call.argument<String>("path")!!),
                        result,
                    )
                    "canInstall" -> result.success(canInstall())
                    "isMetered" -> result.success(
                        (getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager)
                            .isActiveNetworkMetered
                    )
                    else -> result.notImplemented()
                }
            }
    }

    // Android TV and Google TV report television mode; leanback covers older
    // TV boxes that don't, and Fire TV is told apart by Amazon's own feature
    // and its model names ("AFT…"), as not every Fire OS reports either.
    private fun isTv(): Boolean {
        val uiMode = getSystemService(UI_MODE_SERVICE) as UiModeManager
        return uiMode.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            packageManager.hasSystemFeature("android.hardware.type.television") ||
            packageManager.hasSystemFeature("amazon.hardware.fire_tv") ||
            Build.MODEL.startsWith("AFT")
    }

    private fun canInstall(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            packageManager.canRequestPackageInstalls()

    // An update downloaded by the app goes to Android's package installer.
    // The first time, Android wants Zapline allowed to install apps: its
    // settings page opens and "permission" comes back. Android 12 and later
    // install without asking when Zapline itself installed the running
    // version ("silent"); otherwise Android asks to confirm ("confirm").
    private fun installApk(apk: java.io.File, result: MethodChannel.Result) {
        if (!canInstall()) {
            try {
                startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:$packageName"),
                    )
                )
                result.success("permission")
                return
            } catch (_: ActivityNotFoundException) {
                // Some TV systems have no such page: the installer explains.
            }
        }
        pendingApk = apk
        val silent = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && installedBySelf()
        // Copying the package into the session takes a moment: not on the
        // UI thread.
        Thread {
            val answer = try {
                commitSession(apk)
                if (silent) "silent" else "confirm"
            } catch (_: Exception) {
                // Some systems refuse installer sessions: the plain installer.
                runOnUiThread { viewApk(apk) }
                "confirm"
            }
            runOnUiThread { result.success(answer) }
        }.start()
    }

    private fun installedBySelf(): Boolean = try {
        val source = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            packageManager.getInstallSourceInfo(packageName).installingPackageName
        } else {
            @Suppress("DEPRECATION")
            packageManager.getInstallerPackageName(packageName)
        }
        source == packageName
    } catch (_: Exception) {
        false
    }

    private fun commitSession(apk: java.io.File) {
        val installer = packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL
        ).apply {
            setAppPackageName(packageName)
            setSize(apk.length())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
        }
        val id = installer.createSession(params)
        try {
            installer.openSession(id).use { session ->
                apk.inputStream().use { input ->
                    session.openWrite("zapline.apk", 0, apk.length()).use { out ->
                        input.copyTo(out)
                        session.fsync(out)
                    }
                }
                val status = Intent(INSTALL_STATUS).setPackage(packageName)
                var flags = PendingIntent.FLAG_UPDATE_CURRENT
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    flags = flags or PendingIntent.FLAG_MUTABLE
                }
                session.commit(
                    PendingIntent.getBroadcast(this, id, status, flags).intentSender
                )
            }
        } catch (e: Exception) {
            installer.abandonSession(id)
            throw e
        }
    }

    private fun viewApk(apk: java.io.File) {
        val uri = FileProvider.getUriForFile(this, "$packageName.updates", apk)
        startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK
                )
        )
    }

    private var pendingApk: java.io.File? = null

    // How an installer session ended. Android asks to confirm through an
    // activity it hands back; a failure falls back to the plain installer,
    // which says what is wrong. Once the update installs, Zapline is closed.
    private val installStatus = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val status = intent.getIntExtra(
                PackageInstaller.EXTRA_STATUS,
                PackageInstaller.STATUS_FAILURE,
            )
            try {
                when (status) {
                    PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                        val confirm = IntentCompat.getParcelableExtra(
                            intent, Intent.EXTRA_INTENT, Intent::class.java
                        )
                        if (confirm != null) {
                            startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        } else {
                            pendingApk?.let(::viewApk)
                        }
                    }
                    PackageInstaller.STATUS_SUCCESS,
                    PackageInstaller.STATUS_FAILURE_ABORTED -> {}
                    else -> pendingApk?.let(::viewApk)
                }
            } catch (_: Exception) {
                // Nothing more to try: the Settings row offers it again.
            }
        }
    }

    // The display mode that shows [rate] frames per second evenly: the
    // same resolution, at a refresh that is a whole multiple of it (50 Hz
    // for 25 and 50 fps, 23.976 or 47.95 Hz for films). Null goes back to
    // the system's choice. Nothing happens if the TV offers no such mode.
    //
    // A mode that already suits the rate is kept: zapping from a 25 fps
    // channel to a 50 fps one leaves the TV as it is. True when the mode
    // is changing: [done] is called once the display reports the new mode,
    // or after 3 s if it never does (not every TV or Fire OS tells), and
    // never before this returns.
    private fun matchFrameRate(rate: Float?, done: () -> Unit): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val display = window.decorView.display ?: return false
        val attrs = window.attributes
        val wanted = if (rate == null) 0 else {
            val modes = display.supportedModes
            // What the screen shows, or is already changing to.
            val now = modes.firstOrNull { it.modeId == attrs.preferredDisplayModeId }
                ?: display.mode
            fun repeats(m: Display.Mode): Int? {
                val ratio = m.refreshRate / rate
                val whole = Math.round(ratio)
                // Within 0.1 %: 59.94 Hz isn't 60 fps' match, 60 Hz is.
                return if (whole >= 1 && Math.abs(ratio - whole) < 0.001f * whole) whole
                else null
            }
            if (repeats(now) != null) {
                now.modeId
            } else {
                modes
                    .filter {
                        it.physicalWidth == now.physicalWidth &&
                            it.physicalHeight == now.physicalHeight
                    }
                    .mapNotNull { m -> repeats(m)?.let { m to it } }
                    // The fewest repeats of each frame: 24 Hz before 48 Hz.
                    .minByOrNull { it.second }
                    ?.first?.modeId ?: return false
            }
        }
        if (attrs.preferredDisplayModeId == wanted) return false
        // The system's own mode may suit the rate already: then it is only
        // asked for, and closing the player gives the choice back.
        val switching = rate != null && display.mode.modeId != wanted
        attrs.preferredDisplayModeId = wanted
        window.attributes = attrs
        if (!switching) return false
        awaitMode(display.displayId, wanted, done)
        return true
    }

    // Ends the wait for a display mode at once, when a newer one starts.
    private var modeWait: (() -> Unit)? = null

    private fun awaitMode(displayId: Int, mode: Int, done: () -> Unit) {
        modeWait?.invoke()
        val dm = getSystemService(DISPLAY_SERVICE) as DisplayManager
        val handler = Handler(mainLooper)
        var finished = false
        lateinit var listener: DisplayManager.DisplayListener
        lateinit var finish: () -> Unit
        finish = {
            if (!finished) {
                finished = true
                dm.unregisterDisplayListener(listener)
                handler.removeCallbacksAndMessages(null)
                if (modeWait === finish) modeWait = null
                done()
            }
        }
        listener = object : DisplayManager.DisplayListener {
            override fun onDisplayAdded(id: Int) {}
            override fun onDisplayRemoved(id: Int) {}
            override fun onDisplayChanged(id: Int) {
                if (id == displayId && dm.getDisplay(id)?.mode?.modeId == mode) finish()
            }
        }
        dm.registerDisplayListener(listener, handler)
        handler.postDelayed({ finish() }, 3_000)
        modeWait = finish
    }

    private fun pipSupported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    // Android's extremes: wider than 2.39:1 or taller than 1:2.39 is refused.
    private fun pipParams(aspect: Rational): PictureInPictureParams {
        val clamped = when {
            aspect.toFloat() > 2.39f -> Rational(239, 100)
            aspect.toFloat() < 1 / 2.39f -> Rational(100, 239)
            else -> aspect
        }
        val b = PictureInPictureParams.Builder().setAspectRatio(clamped)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Android 12+: going home shrinks the player smoothly by itself.
            b.setAutoEnterEnabled(true).setSeamlessResizeEnabled(true)
        }
        return b.build()
    }

    private fun updatePip() {
        if (!pipSupported()) return
        val aspect = pipAspect
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            setPictureInPictureParams(
                if (aspect != null) pipParams(aspect)
                else PictureInPictureParams.Builder().setAutoEnterEnabled(false).build()
            )
        }
    }

    // Before Android 12 the app enters picture-in-picture itself when the
    // user leaves (Home, recent apps) while a player is open.
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        val aspect = pipAspect ?: return
        if (pipSupported() && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            try {
                enterPictureInPictureMode(pipParams(aspect))
            } catch (_: IllegalStateException) {
                // Turned off for this app in the system settings.
            }
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        channel?.invokeMethod("pip", isInPictureInPictureMode)
    }

    override fun onDestroy() {
        media3?.releaseAll()
        unregisterReceiver(installStatus)
        multicastLock?.release()
        super.onDestroy()
    }

    private companion object {
        const val INSTALL_STATUS = "app.zapline.player.INSTALL_STATUS"
    }
}
