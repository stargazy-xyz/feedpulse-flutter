package dev.feedpulse.flutter

import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class MainThreadOnceResultTest {
    @Test
    fun backgroundSuccessIsPostedToMainLooper() {
        val recording = RecordingChannelResult()
        val reply = MainThreadOnceResult(recording)
        val done = CountDownLatch(1)
        Thread {
            reply.success("token")
            done.countDown()
        }.start()
        assertTrue(done.await(5, TimeUnit.SECONDS))
        assertFalse(recording.completed)

        shadowOf(Looper.getMainLooper()).idle()

        assertTrue(recording.completed)
        assertEquals("token", recording.successValue)
        assertEquals(Looper.getMainLooper().thread, recording.thread)
    }

    @Test
    fun secondReplyIsIgnored() {
        val recording = RecordingChannelResult()
        val reply = MainThreadOnceResult(recording)
        reply.success("first")
        reply.error("play_integrity_failed", "second", null)
        shadowOf(Looper.getMainLooper()).idle()

        assertTrue(recording.succeeded)
        assertEquals("first", recording.successValue)
        assertEquals(null, recording.errorCode)
    }
}

private class RecordingChannelResult : MethodChannel.Result {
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
