package com.bkkjateng.siabsen

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class ApkUpdateCleanupReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            ApkUpdates.clearInstalledDownload(context)
        }
    }
}
