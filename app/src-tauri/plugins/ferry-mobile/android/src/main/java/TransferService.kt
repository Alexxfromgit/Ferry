// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
package com.xenvaultinteractive.ferry.mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import java.util.UUID

/**
 * A foreground service that does no work itself: while it runs, Android keeps Ferry's process
 * (and so its network connections) alive with the screen off, and shows what Ferry is
 * transferring. It runs while files are being received, and while shares are on, so the phone
 * stays reachable for whoever opens the link. It also holds the CPU awake and keeps Wi-Fi out
 * of power saving, which otherwise slows a transfer to a crawl once the screen turns off.
 */
class TransferService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        wakeLock = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Ferry:transfer")
            .apply {
                setReferenceCounted(false)
                acquire(MAX_HOLD_MS)
            }
        @Suppress("DEPRECATION") // The replacement (low latency) only works with the screen on.
        wifiLock = applicationContext.getSystemService(WifiManager::class.java)
            ?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "Ferry:transfer")
            ?.apply {
                setReferenceCounted(false)
                acquire()
            }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP_SHARING) {
            // The notification's button. Ferry turns its shares off, then updates or stops this.
            onAction?.invoke("stopSharing")
            // Tapped as the service was going: this started a plain one, which would otherwise
            // hold the wake and Wi-Fi locks. (Its own startId only: a start queued after it stays.)
            synchronized(lock) { if (!running && !starting) stopSelf(startId) }
            return START_NOT_STICKY
        }
        synchronized(lock) {
            val content = latest
            try {
                // Every start through startForegroundService has to get here, stale ones too.
                startForeground(
                    NOTIFICATION_ID,
                    build(this, content.title, content.text, content.progress, content.sharing),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } catch (e: IllegalStateException) {
                // Android refused (ForegroundServiceStartNotAllowedException), as Android 15 does
                // once data-sync services have used their six hours for the day: tell Ferry, as
                // when that limit ends a running service.
                starting = false
                stopWanted = false
                running = false
                stopSelf()
                onAction?.invoke("timeout")
                return START_NOT_STICKY
            }
            if (intent?.getStringExtra(EXTRA_PROCESS) != PROCESS) {
                // Asked for by an earlier Ferry process that ended before the service got here
                // (restart() after a new device ID): Android hands such a start to the next one.
                // Unless this process is using the service itself, it goes again.
                if (!running && !starting) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    stopSelf(startId)
                }
                return START_NOT_STICKY
            }
            running = true
            starting = false
            if (stopWanted) {
                // Stopped while it was on its way: now that it's in the foreground, it can go.
                stopWanted = false
                running = false
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
        return START_NOT_STICKY
    }

    // Android 15 limits data-sync services to six hours a day. Stop, tell the user, and let
    // Ferry turn its shares off, since the phone can't be reached in the background any more.
    override fun onTimeout(startId: Int, fgsType: Int) {
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(
            TIMEOUT_NOTIFICATION_ID,
            NotificationCompat.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.drawable.ferry_ic_transfer)
                .setContentTitle(getString(R.string.ferry_timeout_title))
                .setContentText(getString(R.string.ferry_timeout_text))
                .setStyle(NotificationCompat.BigTextStyle().bigText(getString(R.string.ferry_timeout_text)))
                .setContentIntent(openApp(this))
                .setAutoCancel(true)
                .build(),
        )
        onAction?.invoke("timeout")
        // Going: a show() before onDestroy starts it afresh (or is refused) rather than posting
        // a notification no service is behind.
        synchronized(lock) { running = false }
        stopSelf()
    }

    override fun onDestroy() {
        synchronized(lock) { running = false }
        wifiLock?.takeIf { it.isHeld }?.release()
        wakeLock?.takeIf { it.isHeld }?.release()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL_ID = "ferry-transfers"
        private const val NOTIFICATION_ID = 7100
        private const val TIMEOUT_NOTIFICATION_ID = 7102
        private const val ACTION_STOP_SHARING = "com.xenvaultinteractive.ferry.mobile.STOP_SHARING"
        /** Which Ferry process asked for a start (see onStartCommand). */
        private const val EXTRA_PROCESS = "process"
        private val PROCESS = UUID.randomUUID().toString()
        /** Matches Android 15's daily limit for data-sync services. */
        private const val MAX_HOLD_MS = 6L * 60 * 60 * 1000

        /** What the notification says. */
        private class Content(val title: String, val text: String, val progress: Int?, val sharing: Boolean)

        /** Guards the state below. Everything that touches it runs on the main thread today
         *  (plugin commands and the service's callbacks alike); the lock keeps that from
         *  mattering if a caller ever moves off it. */
        private val lock = Any()

        /** In the foreground, with its notification up. */
        private var running = false

        /** Asked to start, and not in the foreground yet. */
        private var starting = false

        /**
         * Stopped while [starting]. A service started with startForegroundService has to reach
         * the foreground before it stops: Android ends the whole app if it's stopped before then
         * ("did not then call Service.startForeground"). That happens when a transfer ends at
         * once, as when copying a picked file fails straight away. So it stops itself as soon as
         * it's there.
         */
        private var stopWanted = false

        /** The latest notification asked for, shown once the service gets to the foreground. */
        private var latest = Content("", "", null, false)

        /** Set by the plugin: receives "stopSharing" and "timeout". */
        @Volatile
        var onAction: ((String) -> Unit)? = null

        fun show(context: Context, title: String, text: String, progress: Int?, sharing: Boolean) {
            synchronized(lock) {
                stopWanted = false
                latest = Content(title, text, progress, sharing)
                if (running) {
                    // Already in the foreground: just update the notification.
                    context.getSystemService(NotificationManager::class.java)
                        .notify(NOTIFICATION_ID, build(context, title, text, progress, sharing))
                    return
                }
                // On its way already: it shows the latest when it gets there.
                if (starting) return
                ContextCompat.startForegroundService(
                    context,
                    Intent(context, TransferService::class.java).putExtra(EXTRA_PROCESS, PROCESS),
                )
                // Only once that worked: Android refuses it while Ferry is in the background.
                starting = true
            }
        }

        fun stop(context: Context) {
            synchronized(lock) {
                if (starting) {
                    stopWanted = true
                    return
                }
                // Going: a show() from now on starts it afresh rather than updating a
                // notification that's about to be removed.
                running = false
                context.stopService(Intent(context, TransferService::class.java))
            }
        }

        private fun openApp(context: Context): PendingIntent? =
            context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
                PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            }

        private fun build(context: Context, title: String, text: String, progress: Int?, sharing: Boolean): Notification {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        context.getString(R.string.ferry_transfers_channel),
                        NotificationManager.IMPORTANCE_LOW,
                    ).apply { description = context.getString(R.string.ferry_transfers_channel_description) }
                )
            }
            val builder = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ferry_ic_transfer)
                .setContentTitle(title)
                .setContentText(text)
                .setContentIntent(openApp(context))
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setCategory(NotificationCompat.CATEGORY_PROGRESS)
                .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            // Receiving shows its progress (or an indeterminate bar while connecting); sharing
            // with nobody downloading shows no bar at all.
            if (progress != null || !sharing) builder.setProgress(100, progress ?: 0, progress == null)
            if (sharing) {
                val stop = PendingIntent.getService(
                    context,
                    1,
                    Intent(context, TransferService::class.java).setAction(ACTION_STOP_SHARING),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                )
                builder.addAction(0, context.getString(R.string.ferry_stop_sharing), stop)
            }
            return builder.build()
        }
    }
}
