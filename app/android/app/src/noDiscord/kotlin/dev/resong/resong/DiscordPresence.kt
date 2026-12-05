package dev.resong.resong

import android.app.Activity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal class DiscordPresence {
    private var channel: MethodChannel? = null

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "resong/discord_presence").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getStatus" -> result.success("unavailable")
                    "authorize", "setActivity", "clearActivity", "disconnect" ->
                        result.error("discord_unavailable", null, null)
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun close() {
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
