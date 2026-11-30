package com.ostevon.commsly

import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Lets Dart check OS-version-gated behaviour (e.g. the API 37
        // local network permission) without an extra plugin.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "commsly/platform")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sdkInfo" -> result.success(
                        mapOf(
                            "deviceSdk" to Build.VERSION.SDK_INT,
                            "targetSdk" to applicationInfo.targetSdkVersion,
                        ),
                    )
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "commsly/voice_service")
            .setMethodCallHandler { call, result ->
                if (call.method != "sync") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val state = VoiceCallService.KeepAlive(
                    serverName = call.argument<String>("serverName"),
                    room = call.argument<String>("room"),
                    micOn = call.argument<Boolean>("micOn") ?: false,
                    audioOn = call.argument<Boolean>("audioOn") ?: true,
                )

                try {
                    val running = VoiceCallService.instance
                    when {
                        // Already running: update in place (works from background too).
                        running != null -> running.apply(state)
                        !state.needed -> Unit
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O ->
                            startForegroundService(state.toIntent(this))
                        else -> startService(state.toIntent(this))
                    }
                    result.success(true)
                } catch (e: Exception) {
                    result.error("KEEP_ALIVE", e.message, null)
                }
            }
    }
}
