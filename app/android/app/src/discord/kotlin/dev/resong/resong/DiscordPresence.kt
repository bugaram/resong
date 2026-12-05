package dev.resong.resong

import android.app.Activity
import android.os.Handler
import android.os.Looper
import com.discord.socialsdk.DiscordSocialSdkInit
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal class DiscordPresence {
    private val handler = Handler(Looper.getMainLooper())
    private val pending = mutableMapOf<Long, MethodChannel.Result>()
    private var nextRequest = 0L
    private var nativeHandle = 0L
    private var channel: MethodChannel? = null

    private val pump = object : Runnable {
        override fun run() {
            if (nativeHandle != 0L && nativePump(nativeHandle)) {
                handler.postDelayed(this, 50L)
            }
        }
    }

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        nativeHandle = try {
            DiscordSocialSdkInit.setEngineActivity(activity)
            System.loadLibrary("resong_discord_presence")
            nativeCreate()
        } catch (_: LinkageError) {
            0L
        } catch (_: RuntimeException) {
            0L
        }

        channel = MethodChannel(messenger, "resong/discord_presence").apply {
            setMethodCallHandler { call, result ->
                val handle = nativeHandle
                when (call.method) {
                    "getStatus" -> result.success(
                        when {
                            handle == 0L -> "unavailable"
                            nativeIsLinked(handle) -> "linked"
                            else -> "disconnected"
                        },
                    )
                    "authorize", "setActivity", "clearActivity", "disconnect" -> {
                        if (handle == 0L) {
                            result.error("discord_unavailable", null, null)
                            return@setMethodCallHandler
                        }
                        when (call.method) {
                            "authorize" -> submit(result) { nativeAuthorize(handle, it) }
                            "disconnect" -> submit(result) { nativeDisconnect(handle, it) }
                            "clearActivity" -> submit(result) { nativeClearActivity(handle, it) }
                            "setActivity" -> {
                                val args = call.arguments as? Map<*, *>
                                val title = args?.get("title") as? String
                                val artist = args?.get("artist") as? String
                                if (args?.get("type") != "listening" || title == null || artist == null) {
                                    result.error("invalid_activity", null, null)
                                } else {
                                    submit(result) {
                                        nativeSetActivity(handle, it, title.encodeToByteArray(), artist.encodeToByteArray())
                                    }
                                }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun close() {
        channel?.setMethodCallHandler(null)
        channel = null
        handler.removeCallbacks(pump)
        if (nativeHandle != 0L) {
            nativeDestroy(nativeHandle)
            nativeHandle = 0L
        }
        pending.values.forEach { it.error("discord_unavailable", null, null) }
        pending.clear()
    }

    private fun submit(result: MethodChannel.Result, operation: (Long) -> Unit) {
        val request = ++nextRequest
        pending[request] = result
        operation(request)
        handler.removeCallbacks(pump)
        handler.post(pump)
    }

    // Called by nativePump on the main looper. No SDK objects or tokens cross JNI.
    private fun complete(request: Long, error: String?) {
        val result = pending.remove(request) ?: return
        if (error == null) {
            result.success(null)
        } else {
            result.error(error, null, null)
        }
    }

    private external fun nativeCreate(): Long
    private external fun nativeDestroy(handle: Long)
    private external fun nativePump(handle: Long): Boolean
    private external fun nativeIsLinked(handle: Long): Boolean
    private external fun nativeAuthorize(handle: Long, request: Long)
    private external fun nativeDisconnect(handle: Long, request: Long)
    private external fun nativeClearActivity(handle: Long, request: Long)
    private external fun nativeSetActivity(handle: Long, request: Long, title: ByteArray, artist: ByteArray)
}
