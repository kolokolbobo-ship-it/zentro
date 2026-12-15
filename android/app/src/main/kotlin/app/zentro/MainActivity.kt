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
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private var pipChannel: MethodChannel? = null
    private var deepLinkChannel: MethodChannel? = null
    private var pipEnabled = false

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

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        val filter = IntentFilter().apply {
            addAction(ACTION_PIP_TOGGLE)
            addAction(ACTION_PIP_CLOSE)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(pipReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(pipReceiver, filter)
        }
        // Media notifications need the runtime permission on Android 13+.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
        }
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(pipReceiver)
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        // Warm-start deep links: go_router only sees cold-start URIs, so
        // forward VIEW intents to Dart explicitly.
        intent.data?.toString()?.let { deepLinkChannel?.invokeMethod("open", it) }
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
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.zentro/secure_store",
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "read" -> result.success(SecureStore.read(this))
                    "write" -> {
                        val value = call.argument<String>("value")
                        if (value == null) {
                            result.error("bad_args", "Missing value", null)
                        } else {
                            SecureStore.write(this, value)
                            result.success(null)
                        }
                    }
                    "delete" -> {
                        SecureStore.delete(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("secure_store_error", error.message, null)
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.zentro/device",
        ).setMethodCallHandler { call, result ->
            if (call.method == "isEmulator") {
                result.success(isEmulator())
            } else {
                result.notImplemented()
            }
        }
        pipChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.zentro/pip",
        )
        deepLinkChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.zentro/deep_links",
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

/**
 * Small Keystore-backed secret store. The API key never touches plain
 * SharedPreferences: it is encrypted with an AES/GCM key held by Android
 * Keystore, and only the IV + ciphertext are persisted.
 */
private object SecureStore {
    private const val PREF_FILE = "zentro_secure"
    private const val PREF_VALUE = "youtube_api_key"
    private const val KEY_ALIAS = "zentro_api_key_v1"
    private const val KEYSTORE = "AndroidKeyStore"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val IV_BYTES = 12
    private const val TAG_BITS = 128

    private fun key(): SecretKey {
        val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        val existing = store.getEntry(KEY_ALIAS, null) as? KeyStore.SecretKeyEntry
        if (existing != null) return existing.secretKey

        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    fun write(context: Context, value: String) {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val ciphertext = cipher.doFinal(value.toByteArray(StandardCharsets.UTF_8))
        val payload = ByteArray(cipher.iv.size + ciphertext.size)
        cipher.iv.copyInto(payload, 0, 0, cipher.iv.size)
        ciphertext.copyInto(payload, cipher.iv.size, 0, ciphertext.size)
        context.getSharedPreferences(PREF_FILE, Context.MODE_PRIVATE)
            .edit()
            .putString(PREF_VALUE, Base64.encodeToString(payload, Base64.NO_WRAP))
            .apply()
    }

    fun read(context: Context): String? {
        val encoded = context.getSharedPreferences(PREF_FILE, Context.MODE_PRIVATE)
            .getString(PREF_VALUE, null) ?: return null
        val payload = Base64.decode(encoded, Base64.NO_WRAP)
        if (payload.size <= IV_BYTES) return null
        val iv = payload.copyOfRange(0, IV_BYTES)
        val ciphertext = payload.copyOfRange(IV_BYTES, payload.size)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(TAG_BITS, iv))
        return String(cipher.doFinal(ciphertext), StandardCharsets.UTF_8)
    }

    fun delete(context: Context) {
        context.getSharedPreferences(PREF_FILE, Context.MODE_PRIVATE)
            .edit()
            .remove(PREF_VALUE)
            .apply()
    }
}
