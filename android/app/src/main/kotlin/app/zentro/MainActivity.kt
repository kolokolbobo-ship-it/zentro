package app.zentro

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.os.Build
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore

class MainActivity : FlutterActivity() {
    private var pipChannel: MethodChannel? = null
    private var pipEnabled = false
    private var youTubeSession: YouTubeSession? = null

    private val pipReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                ACTION_PIP_TOGGLE -> pipChannel?.invokeMethod(
                    "pipAction",
                    mapOf("action" to "toggle"),
                )
                ACTION_PIP_CLOSE -> {
                    pipChannel?.invokeMethod(
                        "pipAction",
                        mapOf("action" to "close"),
                    )
                    (context as? Activity)?.finishAndRemoveTask()
                }
            }
        }
    }

    /**
     * The playback service asks for this same engine. With one of its own the
     * activity would leave the service to start a second, invisible Zentro on
     * the same database.
     */
    override fun provideFlutterEngine(context: Context): FlutterEngine =
        AudioServicePlugin.getFlutterEngine(context)

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        forgetAccount()
        val filter = IntentFilter().apply {
            addAction(ACTION_PIP_TOGGLE)
            addAction(ACTION_PIP_CLOSE)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(pipReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            // Older Androids open every receiver to other apps. This permission,
            // which androidx declares, belongs only to apps signed like this one.
            registerReceiver(pipReceiver, filter, "$packageName.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION", null)
        }
        // Media notifications need the runtime permission on Android 13+.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
        }
    }

    /** Earlier versions had accounts. Their saved session is of no use to anybody. */
    private fun forgetAccount() {
        deleteSharedPreferences("zentro_secure")
        try {
            KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.deleteEntry("zentro_account_v1")
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        youTubeSession?.dispose()
        try {
            unregisterReceiver(pipReceiver)
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (pipEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            enterPip()
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPipMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPipMode, newConfig)
        pipChannel?.invokeMethod("pipMode", mapOf("enabled" to isInPipMode))
    }

    private fun enterPip() {
        val toggleIntent = Intent(ACTION_PIP_TOGGLE).setPackage(packageName)
        val closeIntent = Intent(ACTION_PIP_CLOSE).setPackage(packageName)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val togglePending = PendingIntent.getBroadcast(this, 1, toggleIntent, flags)
        val closePending = PendingIntent.getBroadcast(this, 2, closeIntent, flags)
        val params = PictureInPictureParams.Builder()
            .setActions(
                listOf(
                    RemoteAction(
                        Icon.createWithResource(this, android.R.drawable.ic_media_pause),
                        "Pause",
                        "Pause",
                        togglePending,
                    ),
                    RemoteAction(
                        Icon.createWithResource(this, android.R.drawable.ic_menu_close_clear_cancel),
                        "Close",
                        "Close",
                        closePending,
                    ),
                ),
            )
            .build()
        try {
            enterPictureInPictureMode(params)
        } catch (_: Exception) {
            // Device/emulator without PiP support: foreground playback only.
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        youTubeSession = YouTubeSession(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.zentro/device",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isEmulator" -> result.success(isEmulator())
                "model" -> result.success(
                    if (Build.MODEL.startsWith(Build.MANUFACTURER, ignoreCase = true)) Build.MODEL
                    else "${Build.MANUFACTURER} ${Build.MODEL}",
                )
                else -> result.notImplemented()
            }
        }
        pipChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.zentro/pip",
        )
        pipChannel?.setMethodCallHandler { call, result ->
            if (call.method == "setPipEnabled") {
                pipEnabled = call.arguments as? Boolean ?: false
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    private companion object {
        const val ACTION_PIP_TOGGLE = "app.zentro.PIP_TOGGLE"
        const val ACTION_PIP_CLOSE = "app.zentro.PIP_CLOSE"
    }
}

/**
 * Emulator heuristics mirroring device_info_plus / media_kit Utils.isEmulator.
 * Used only to pick the video output: emulators cannot create the EGL
 * context the default gpu output needs, so playback falls back to
 * mediacodec_embed there (see player_controller.dart).
 */
private fun isEmulator(): Boolean {
    return try {
        Build.BRAND.startsWith("generic") && Build.DEVICE.startsWith("generic") ||
            Build.FINGERPRINT.startsWith("generic") ||
            Build.FINGERPRINT.startsWith("unknown") ||
            Build.HARDWARE.contains("goldfish") ||
            Build.HARDWARE.contains("ranchu") ||
            Build.MODEL.contains("google_sdk") ||
            Build.MODEL.contains("Emulator") ||
            Build.MODEL.contains("Android SDK built for x86") ||
            Build.MANUFACTURER.contains("Genymotion") ||
            Build.PRODUCT.contains("sdk_google") ||
            Build.PRODUCT.contains("google_sdk") ||
            Build.PRODUCT.contains("sdk") ||
            Build.PRODUCT.contains("sdk_x86") ||
            Build.PRODUCT.contains("vbox86p") ||
            Build.PRODUCT.contains("emulator") ||
            Build.PRODUCT.contains("simulator")
    } catch (error: Exception) {
        false
    }
}
