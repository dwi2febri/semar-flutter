package com.bkkjateng.siabsen

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

class SemarMessagingService : FirebaseMessagingService() {
    companion object {
        const val CHANNEL = "semar_activity"
        const val EXTRA_ID = "semar_notification_id"
        var onTokenRefresh: (() -> Unit)? = null

        fun setSignedIn(context: Context, signedIn: Boolean) {
            context.getSharedPreferences("semar_push", Context.MODE_PRIVATE).edit()
                .putBoolean("signed_in", signedIn).apply()
            if (!signedIn) context.getSystemService(NotificationManager::class.java).cancelAll()
        }
    }

    override fun onNewToken(token: String) {
        Handler(Looper.getMainLooper()).post { onTokenRefresh?.invoke() }
    }

    override fun onMessageReceived(message: RemoteMessage) {
        if (!getSharedPreferences("semar_push", Context.MODE_PRIVATE).getBoolean("signed_in", false)) return
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "Notifikasi SEMAR", NotificationManager.IMPORTANCE_HIGH)
        )
        val id = message.data["notification_id"]?.takeIf { it.matches(Regex("[1-9][0-9]{0,18}")) }
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            if (id != null) putExtra(EXTRA_ID, id)
        }
        val notificationId = id?.hashCode() ?: message.messageId?.hashCode() ?: 1
        val pending = PendingIntent.getActivity(this, notificationId, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        manager.notify(notificationId, builder.setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(message.data["title"] ?: message.notification?.title ?: "Informasi SEMAR")
            .setContentText(message.data["body"] ?: message.notification?.body ?: "Buka SEMAR untuk melihat informasi terbaru.")
            .setVisibility(Notification.VISIBILITY_PRIVATE).setAutoCancel(true).setContentIntent(pending).build())
    }
}
