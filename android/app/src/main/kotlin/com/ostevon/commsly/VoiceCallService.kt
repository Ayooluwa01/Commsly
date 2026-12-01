package com.ostevon.commsly

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Keeps Commsly running while the app is in the background or the screen
 * is off, for two reasons that can overlap:
 *
 *  - hosting a server: the WebSocket server and mDNS broadcast must keep
 *    answering nearby devices (type connectedDevice + multicast lock);
 *  - being in a voice room: the mic and audio must keep flowing
 *    (types microphone / mediaPlayback).
 *
 * A Wi-Fi lock and a partial wake lock keep the local network awake.
 * The service stops itself when neither reason applies.
 */
class VoiceCallService : Service() {

    /** What the app is doing right now; sent from Dart on every change. */
    data class KeepAlive(
        val serverName: String?,
        val room: String?,
        val micOn: Boolean,
        val audioOn: Boolean,
    ) {
        val hosting get() = serverName != null
        val inVoice get() = room != null
        val needed get() = hosting || inVoice

        fun toIntent(context: Context) = Intent(context, VoiceCallService::class.java).apply {
            putExtra(EXTRA_SERVER, serverName)
            putExtra(EXTRA_ROOM, room)
            putExtra(EXTRA_MIC_ON, micOn)
            putExtra(EXTRA_AUDIO_ON, audioOn)
        }

        companion object {
            fun from(intent: Intent?) = KeepAlive(
                serverName = intent?.getStringExtra(EXTRA_SERVER),
                room = intent?.getStringExtra(EXTRA_ROOM),
                micOn = intent?.getBooleanExtra(EXTRA_MIC_ON, false) ?: false,
                audioOn = intent?.getBooleanExtra(EXTRA_AUDIO_ON, true) ?: true,
            )
        }
    }

    companion object {
        private const val EXTRA_SERVER = "server"
        private const val EXTRA_ROOM = "room"
        private const val EXTRA_MIC_ON = "micOn"
        private const val EXTRA_AUDIO_ON = "audioOn"

        private const val CHANNEL_ID = "commsly_voice"
        private const val NOTIFICATION_ID = 7421

        /** The running service, so updates never restart it. */
        @Volatile
        var instance: VoiceCallService? = null
            private set
    }

    private var wifiLock: WifiManager.WifiLock? = null
    private var wifiHighPerfLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var currentType: Int? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        apply(KeepAlive.from(intent))
        return START_NOT_STICKY
    }

    /** Re-applies the foreground type, notification and locks. */
    fun apply(state: KeepAlive) {
        if (!state.needed) {
            stopForegroundCompat()
            stopSelf()
            return
        }

        val notification = buildNotification(state)
        val type = foregroundType(state)

        if (currentType != type) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, type)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            currentType = type
        } else {
            getSystemService(NotificationManager::class.java)
                .notify(NOTIFICATION_ID, notification)
        }

        acquireNetworkLocks()
        if (state.hosting) acquireMulticastLock() else releaseMulticastLock()
    }

    private fun foregroundType(state: KeepAlive): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return 0

        // connectedDevice covers serving nearby devices on the local network.
        var type = ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE

        if (state.inVoice) {
            type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            val micGranted = checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED
            if (micGranted) {
                type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            }
        }
        return type
    }

    private fun buildNotification(state: KeepAlive): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            manager.getNotificationChannel(CHANNEL_ID) == null
        ) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Servers and voice rooms",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Shown while you host a server or are in a voice room"
                    setShowBadge(false)
                },
            )
        }

        val openApp = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            openApp,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val title = when {
            state.inVoice -> "In ${state.room}"
            else -> "Hosting ${state.serverName}"
        }

        val text = buildList {
            if (state.inVoice) {
                add(if (state.micOn) "Mic on" else "Mic muted")
                if (!state.audioOn) add("Room audio off")
            }
            if (state.hosting) {
                add(if (state.inVoice) "Hosting ${state.serverName}" else "Nearby devices can join")
            }
        }.joinToString(" · ")

        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }

        return builder
            .setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setCategory(if (state.inVoice) Notification.CATEGORY_CALL else Notification.CATEGORY_SERVICE)
            .build()
    }

    // ---------------------------------------------------------------
    // LOCKS
    // ---------------------------------------------------------------

    @Suppress("DEPRECATION")
    private fun acquireNetworkLocks() {
        if (wifiLock == null) {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = wifi.createWifiLock(mode, "commsly:network").apply {
                setReferenceCounted(false)
                acquire()
            }
        }

        // Low-latency mode only applies while the screen is on and the app is
        // in front. A high-perf lock also keeps Wi-Fi out of power save in the
        // background / screen off, so voice packets don't arrive in bursts.
        if (wifiHighPerfLock == null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            wifiHighPerfLock = wifi.createWifiLock(
                WifiManager.WIFI_MODE_FULL_HIGH_PERF,
                "commsly:network-bg",
            ).apply {
                setReferenceCounted(false)
                acquire()
            }
        }

        if (wakeLock == null) {
            val power = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "commsly:network").apply {
                setReferenceCounted(false)
                acquire()
            }
        }
    }

    /** Keeps mDNS (Bonsoir) answering discovery while the screen is off. */
    private fun acquireMulticastLock() {
        if (multicastLock != null) return
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        multicastLock = wifi.createMulticastLock("commsly:mdns").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseMulticastLock() {
        multicastLock?.takeIf { it.isHeld }?.release()
        multicastLock = null
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        currentType = null
    }

    override fun onDestroy() {
        wifiLock?.takeIf { it.isHeld }?.release()
        wifiHighPerfLock?.takeIf { it.isHeld }?.release()
        wifiHighPerfLock = null
        wakeLock?.takeIf { it.isHeld }?.release()
        releaseMulticastLock()
        wifiLock = null
        wakeLock = null
        currentType = null
        instance = null
        super.onDestroy()
    }
}
