package dev.feedpulse.flutter

import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class FeedpulsePluginTest {
    private lateinit var plugin: FeedpulsePlugin

    @Before
    fun setUp() {
        plugin = FeedpulsePlugin()
        val binding = Mockito.mock(FlutterPlugin.FlutterPluginBinding::class.java)
        Mockito.`when`(binding.applicationContext).thenReturn(RuntimeEnvironment.getApplication())
        Mockito.`when`(binding.binaryMessenger).thenReturn(Mockito.mock(BinaryMessenger::class.java))
        plugin.onAttachedToEngine(binding)
    }

    @Test
    fun storeWriteWithoutKeyReturnsBadArgs() {
        val result = RecordingResult()
        plugin.onMethodCall(MethodCall("storeWrite", mapOf("value" to "v")), result)
        assertEquals("bad_args", result.errorCode)
        assertFalse(result.succeeded)
    }

    @Test
    fun storeWriteWithoutValueReturnsBadArgs() {
        val result = RecordingResult()
        plugin.onMethodCall(MethodCall("storeWrite", mapOf("key" to "k")), result)
        assertEquals("bad_args", result.errorCode)
        assertFalse(result.succeeded)
    }

    @Test
    fun storeReadWithoutKeyReturnsBadArgs() {
        val result = RecordingResult()
        plugin.onMethodCall(MethodCall("storeRead", emptyMap<String, Any>()), result)
        assertEquals("bad_args", result.errorCode)
        assertFalse(result.succeeded)
    }

    @Test
    fun storeWriteThenReadReturnsStoredValue() {
        val write = RecordingResult()
        plugin.onMethodCall(MethodCall("storeWrite", mapOf("key" to "k", "value" to "v")), write)
        assertTrue(write.succeeded)
        assertNull(write.errorCode)

        val read = RecordingResult()
        plugin.onMethodCall(MethodCall("storeRead", mapOf("key" to "k")), read)
        assertEquals("v", read.successValue)
    }

    @Test
    fun attestReplyFromBackgroundThreadIsDeliveredOnMainLooper() {
        val result = RecordingResult()
        val finished = CountDownLatch(1)
        val error = AtomicReference<Throwable>()
        Thread {
            try {
                plugin.onMethodCall(MethodCall("attest", mapOf("challenge" to "nonce")), result)
            } catch (t: Throwable) {
                error.set(t)
            } finally {
                finished.countDown()
            }
        }.start()
        assertTrue(finished.await(5, TimeUnit.SECONDS))
        error.get()?.let { throw it }

        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
        while (!result.completed && System.nanoTime() < deadline) {
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(20)
        }
        shadowOf(Looper.getMainLooper()).idle()

        assertTrue("attest の返事が届くこと", result.completed)
        assertEquals(Looper.getMainLooper().thread, result.thread)
    }
}

private class RecordingResult : MethodChannel.Result {
    @Volatile var completed = false
    @Volatile var succeeded = false
    @Volatile var successValue: Any? = null
    @Volatile var errorCode: String? = null
    @Volatile var thread: Thread? = null

    override fun success(result: Any?) {
        thread = Thread.currentThread()
        successValue = result
        succeeded = true
        completed = true
    }

    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
        thread = Thread.currentThread()
        this.errorCode = errorCode
        completed = true
    }

    override fun notImplemented() {
        thread = Thread.currentThread()
        completed = true
    }
}
