package dev.feedpulse.flutter

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.google.android.play.core.integrity.IntegrityManagerFactory
import com.google.android.play.core.integrity.IntegrityTokenRequest
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Feedpulse のネイティブ側。アプリ証明（Play Integrity）、端末情報、config の保存を Dart に提供する。
 * 実機の Play Integrity 動作は CI では検証していない。
 */
class FeedpulsePlugin internal constructor(
    private val playIntegrity: PlayIntegrityTokenClient,
) : FlutterPlugin, MethodChannel.MethodCallHandler {
    constructor() : this(DefaultPlayIntegrityTokenClient)

    private lateinit var channel: MethodChannel
    private lateinit var context: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "dev.feedpulse/native")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "environment" -> {
                val info = try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        context.packageManager.getPackageInfo(
                            context.packageName,
                            PackageManager.PackageInfoFlags.of(0),
                        )
                    } else {
                        @Suppress("DEPRECATION")
                        context.packageManager.getPackageInfo(context.packageName, 0)
                    }
                } catch (e: Exception) {
                    null
                }
                val env = mutableMapOf<String, Any>(
                    "platform" to "android",
                    "appId" to context.packageName,
                    "os" to "Android ${Build.VERSION.RELEASE}",
                    "timezone" to TimeZone.getDefault().id,
                )
                info?.versionName?.let { env["appVersion"] = it }
                if (info != null) {
                    env["appBuild"] = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        info.longVersionCode.toString()
                    } else {
                        @Suppress("DEPRECATION")
                        info.versionCode.toString()
                    }
                }
                result.success(env)
            }
            "attest" -> {
                val challenge = call.argument<String>("challenge")
                if (challenge == null) {
                    result.error("bad_args", "challenge が無い", null)
                    return
                }
                // classic request。サーバーは復号した判定の nonce == challenge を照合する。
                // Play Integrity の Task コールバックはメイン以外でも走り得る。Flutter への返信は main で 1 回だけ行う。
                val reply = MainThreadOnceResult(result)
                try {
                    playIntegrity.request(
                        context,
                        challenge,
                        onSuccess = { token ->
                            reply.success(mapOf("type" to "play_integrity", "token" to token))
                        },
                        onFailure = { message ->
                            reply.error("play_integrity_failed", message, null)
                        },
                    )
                } catch (e: Exception) {
                    reply.error("play_integrity_failed", e.message, null)
                }
            }
            "commitAttestation", "resetAttestation" -> result.success(null)
            "storeRead" -> {
                val key = call.argument<String>("key")
                if (key == null) {
                    result.error("bad_args", "key が無い", null)
                    return
                }
                result.success(prefs().getString(key, null))
            }
            "storeWrite" -> {
                val key = call.argument<String>("key")
                val value = call.argument<String>("value")
                if (key == null || value == null) {
                    result.error("bad_args", "key または value が無い", null)
                    return
                }
                prefs().edit().putString(key, value).apply()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun prefs() = context.getSharedPreferences("dev.feedpulse", Context.MODE_PRIVATE)
}

/** Play Integrity のトークン要求。テストでは差し替える。 */
internal fun interface PlayIntegrityTokenClient {
    fun request(
        context: Context,
        challenge: String,
        onSuccess: (String) -> Unit,
        onFailure: (String?) -> Unit,
    )
}

internal object DefaultPlayIntegrityTokenClient : PlayIntegrityTokenClient {
    override fun request(
        context: Context,
        challenge: String,
        onSuccess: (String) -> Unit,
        onFailure: (String?) -> Unit,
    ) {
        IntegrityManagerFactory.create(context)
            .requestIntegrityToken(IntegrityTokenRequest.builder().setNonce(challenge).build())
            .addOnSuccessListener { onSuccess(it.token()) }
            .addOnFailureListener { onFailure(it.message) }
    }
}

/** MethodChannel の返事をメインスレッドで 1 回だけ返す。 */
internal class MainThreadOnceResult(
    private val result: MethodChannel.Result,
    private val handler: Handler = Handler(Looper.getMainLooper()),
) {
    private val replied = AtomicBoolean(false)

    fun success(value: Any?) = complete { result.success(value) }

    fun error(code: String, message: String?, details: Any?) = complete { result.error(code, message, details) }

    private fun complete(block: () -> Unit) {
        if (!replied.compareAndSet(false, true)) return
        if (Looper.myLooper() == handler.looper) {
            block()
        } else {
            handler.post(block)
        }
    }
}
