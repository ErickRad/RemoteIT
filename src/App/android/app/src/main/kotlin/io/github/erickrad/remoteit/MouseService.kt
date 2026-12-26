package io.github.erickrad.remoteit

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Android takes the Bluetooth mouse away from apps in the background, so locking the
 * phone for a moment meant seconds of reconnecting. A foreground service keeps it.
 */
class MouseService : Service() {
    companion object {
        private const val CHANNEL = "mouse"

        fun start(context: Context) {
            context.startForegroundService(Intent(context, MouseService::class.java))
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, MouseService::class.java))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "Bluetooth mouse", NotificationManager.IMPORTANCE_LOW)
        )
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        val notification = Notification.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
            .setContentTitle("RemoteIT is a Bluetooth mouse")
            .setContentText("Open the app to stop")
            .setContentIntent(open)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(1, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } else {
            startForeground(1, notification)
        }
        return START_NOT_STICKY
    }
}
