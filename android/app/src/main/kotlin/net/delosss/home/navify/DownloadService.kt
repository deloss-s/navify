package net.delosss.home.navify

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build

/**
 * Does nothing itself. While it runs, Android lets the app go on downloading
 * with the screen off.
 */
class DownloadService : Service() {
    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = notification(this, intent?.getStringExtra(TEXT) ?: "")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(ID, notification)
        }
        // It may have been stopped before it got here.
        if (!running) stopSelf()
        return START_NOT_STICKY
    }

    /** Android 15 allows six hours a day. The rest follows with the app open. */
    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    companion object {
        private const val TEXT = "text"
        private const val ID = 7
        private const val CHANNEL = "downloads"
        private var running = false

        /** Shows [text], or stops when it is null. */
        fun update(context: Context, text: String?) {
            val intent = Intent(context, DownloadService::class.java)
            if (text == null) {
                if (running) context.stopService(intent)
                running = false
                return
            }
            if (running) {
                context.getSystemService(NotificationManager::class.java)
                    .notify(ID, notification(context, text))
                return
            }
            running = true
            try {
                context.startForegroundService(intent.putExtra(TEXT, text))
            } catch (_: IllegalStateException) {
                // Not allowed while nobody sees the app. It downloads for as
                // long as Android lets it.
                running = false
            }
        }

        private fun notification(context: Context, text: String): Notification {
            context.getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, "Downloads", NotificationManager.IMPORTANCE_LOW),
            )
            return Notification.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle("Downloading music")
                .setContentText(text)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(
                    PendingIntent.getActivity(
                        context,
                        0,
                        Intent(context, MainActivity::class.java),
                        PendingIntent.FLAG_IMMUTABLE,
                    ),
                )
                .build()
        }
    }
}
