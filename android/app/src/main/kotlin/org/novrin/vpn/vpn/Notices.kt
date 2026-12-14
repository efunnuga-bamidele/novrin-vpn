package org.novrin.vpn.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import org.novrin.vpn.MainActivity
import org.novrin.vpn.R
import org.novrin.vpn.core.Failure
import org.novrin.vpn.core.ServiceControl

/** The app's one notification channel: the VPN's status (with Disconnect) and the "open the app" notice. */
object Notices {
    const val CHANNEL = "vpn"
    const val STATUS_ID = 1
    const val OPEN_APP_ID = 2

    fun channel(c: Context) {
        val ch = NotificationChannel(CHANNEL, c.getString(R.string.channel_name), NotificationManager.IMPORTANCE_LOW)
        c.getSystemService(NotificationManager::class.java).createNotificationChannel(ch)
    }

    private fun openApp(c: Context) = PendingIntent.getActivity(
        c, 0, Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE,
    )

    fun status(c: Context, text: String): Notification {
        channel(c)
        val stop = PendingIntent.getService(
            c, 1, Intent(c, NovrinVpnService::class.java).setAction(ServiceControl.ACTION_DISCONNECT), PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Builder(c, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(c.getString(R.string.app_name))
            .setContentText(text)
            .setContentIntent(openApp(c))
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null, c.getString(R.string.disconnect), stop).build())
            .build()
    }

    /** Always-on asked for the VPN but there is nothing to connect: say why, and open the app on a tap. */
    fun cannotConnect(c: Context, failure: Failure) {
        channel(c)
        val n = Notification.Builder(c, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(c.getString(R.string.notice_not_connected))
            .setContentText(c.getString(failureText(failure)))
            .setStyle(Notification.BigTextStyle().bigText(c.getString(failureText(failure))))
            .setContentIntent(openApp(c))
            .setAutoCancel(true)
            .build()
        val nm = c.getSystemService(NotificationManager::class.java)
        if (nm.areNotificationsEnabled()) nm.notify(OPEN_APP_ID, n)
    }

    fun failureText(f: Failure): Int = when (f) {
        Failure.RECONNECT_OFF -> R.string.failure_reconnect_off
        Failure.NO_LAST_LOCATION -> R.string.failure_no_last_location
        Failure.NO_KEY -> R.string.failure_no_key
        Failure.NOT_LISTED -> R.string.failure_not_listed
        Failure.NO_NETWORK -> R.string.failure_no_network
        Failure.TUNNEL -> R.string.failure_tunnel
    }
}
