package dev.feedpulse.flutter

import android.content.Context
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class FeedpulsePluginTest {
    @Test
    fun storeWriteWithoutKeyReturnsBadArgs() {
        val plugin = attachedPlugin()
        val result = RecordingResult()
        plugin.onMethodCall(MethodCall("storeWrite", mapOf("value" to "v")), result)
        assertEquals("bad_args", result.errorCode)
        assertFalse(result.succeeded)
    }

    @Test
    fun storeWriteWithoutValueReturnsBadArgs() {
        val plugin = attachedPlugin()
        val result = RecordingResult()
        plugin.onMethodCall(MethodCall("storeWrite", mapOf("key" to "k")), result)
        assertEquals("bad_args", result.errorCode)
        assertFalse(result.succeeded)
    }

    @Test
    fun storeReadWithoutKeyReturnsBadArgs() {
        val plugin = attachedPlugin()
        val result = RecordingResult()
        plugin.onMethodCall(MethodCall("storeRead", emptyMap<String, Any>()), result)
        assertEquals("bad_args", result.errorCode)
        assertFalse(result.succeeded)
    }

    @Test
    fun storeWriteThenReadReturnsStoredValue() {
        val plugin = attachedPlugin()
        val write = RecordingResult()
        plugin.onMethodCall(MethodCall("storeWrite", mapOf("key" to "k", "value" to "v")), write)
        assertTrue(write.succeeded)
        assertNull(write.errorCode)

        val read = RecordingResult()
        plugin.onMethodCall(MethodCall("storeRead", mapOf("key" to "k")), read)
        assertEquals("v", read.successValue)
    }

    @Test
    fun attestSuccessCallbackFromBackgroundThreadRepliesOnceOnMainLooper() {
        assertAttestReplyFromBackgroundThread(
            fake = BackgroundThreadPlayIntegrityClient(token = "tok"),
            expectSuccess = true,
            expectedSuccess = mapOf("type" to "play_integrity", "token" to "tok"),
        )
    }

    @Test
    fun attestFailureCallbackFromBackgroundThreadRepliesOnceOnMainLooper() {
        assertAttestReplyFromBackgroundThread(
            fake = BackgroundThreadPlayIntegrityClient(failureMessage = "integrity down"),
            expectSuccess = false,
            expectedErrorCode = "play_integrity_failed",
        )
    }

    private fun assertAttestReplyFromBackgroundThread(
        fake: BackgroundThreadPlayIntegrityClient,
        expectSuccess: Boolean,
        expectedSuccess: Map<String, String>? = null,
        expectedErrorCode: String? = null,
    ) {
        val plugin = attachedPlugin(fake)
        val result = RecordingResult()
        plugin.onMethodCall(MethodCall("attest", mapOf("challenge" to "nonce")), result)

        assertTrue(fake.callbackFinished.await(5, TimeUnit.SECONDS))
        fake.callbackError?.let { throw it }
        assertFalse(Looper.getMainLooper().thread == fake.callbackThread)
        assertEquals(0, result.callCount)

        shadowOf(Looper.getMainLooper()).idle()

        assertEquals(1, result.callCount)
        assertEquals(Looper.getMainLooper().thread, result.thread)
        if (expectSuccess) {
            assertTrue(result.succeeded)
            assertEquals(expectedSuccess, result.successValue)
            assertNull(result.errorCode)
        } else {
            assertFalse(result.succeeded)
            assertEquals(expectedErrorCode, result.errorCode)
        }

        shadowOf(Looper.getMainLooper()).idle()
        assertEquals(1, result.callCount)
    }

    private fun attachedPlugin(
        playIntegrity: PlayIntegrityTokenClient = DefaultPlayIntegrityTokenClient,
    ): FeedpulsePlugin {
        val plugin = FeedpulsePlugin(playIntegrity)
        val binding = Mockito.mock(FlutterPlugin.FlutterPluginBinding::class.java)
        Mockito.`when`(binding.applicationContext).thenReturn(RuntimeEnvironment.getApplication())
        Mockito.`when`(binding.binaryMessenger).thenReturn(Mockito.mock(BinaryMessenger::class.java))
        plugin.onAttachedToEngine(binding)
        return plugin
    }
}

/** 成功・失敗のコールバックをメイン以外のスレッドから呼ぶ fake。 */
private class BackgroundThreadPlayIntegrityClient(
    private val token: String? = null,
    private val failureMessage: String? = null,
) : PlayIntegrityTokenClient {
    val callbackFinished = CountDownLatch(1)
    @Volatile var callbackThread: Thread? = null
    @Volatile var callbackError: Throwable? = null

    override fun request(
        context: Context,
        challenge: String,
        onSuccess: (String) -> Unit,
        onFailure: (String?) -> Unit,
    ) {
        Thread {
            try {
                callbackThread = Thread.currentThread()
                if (token != null) {
                    onSuccess(token)
                    // 二重返事の防止も、同じ fake 経路で見る。
                    onFailure("second")
                } else {
                    onFailure(failureMessage)
                    onSuccess("second")
                }
            } catch (t: Throwable) {
                callbackError = t
            } finally {
                callbackFinished.countDown()
            }
        }.start()
    }
}

private class RecordingResult : MethodChannel.Result {
    @Volatile var callCount = 0
    @Volatile var succeeded = false
    @Volatile var successValue: Any? = null
    @Volatile var errorCode: String? = null
    @Volatile var thread: Thread? = null

    override fun success(result: Any?) {
        thread = Thread.currentThread()
        successValue = result
        succeeded = true
        callCount += 1
    }

    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
        thread = Thread.currentThread()
        this.errorCode = errorCode
        callCount += 1
    }

    override fun notImplemented() {
        thread = Thread.currentThread()
        callCount += 1
    }
}
