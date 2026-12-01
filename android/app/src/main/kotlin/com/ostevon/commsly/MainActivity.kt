package com.ostevon.commsly

import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.webrtc.NetworkMonitor
import org.webrtc.PeerConnectionFactory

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
                    // Let WebRTC use every network interface, including this
                    // phone's own hotspot. Android doesn't list a hotspot as a
                    // connected network, so WebRTC's network monitor drops it
                    // by default: a host running the hotspot then offers only
                    // loopback addresses and calls never connect. Field trials
                    // are read when a peer connection builds its transports,
                    // so this must run after flutter_webrtc initializes and
                    // before the first peer connection.
                    "enableAllNetworkInterfaces" -> {
                        try {
                            PeerConnectionFactory.initializeFieldTrials(
                                "WebRTC-AndroidNetworkMonitor-IsAdapterAvailable/Disabled/",
                            )
                            // Report the hotspot interface to WebRTC so it
                            // can open sockets on it (see the class docs).
                            NetworkMonitor.getInstance().setNetworkChangeDetectorFactory { observer, ctx ->
                                HotspotAwareNetworkDetector(observer, ctx)
                            }
                            val extra = HotspotAwareNetworkDetector
                                .unlistedLocalInterfaces(emptySet())
                                .joinToString { it.name }
                            android.util.Log.i("Commsly", "Extra WebRTC interfaces: $extra")
                            result.success(true)
                        } catch (e: Throwable) {
                            result.error("FIELD_TRIALS", e.message, null)
                        }
                    }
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
