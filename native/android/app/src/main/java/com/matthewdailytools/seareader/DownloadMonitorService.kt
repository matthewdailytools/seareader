package com.matthewdailytools.seareader

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder

/** Applies SeaReader's download checks while the system transfer outlives the reader window. */
internal class DownloadMonitorService : Service() {
    private val thread = HandlerThread("SeaReader downloads")
    private lateinit var worker: Handler
    private lateinit var downloads: SourceDownloads

    @Volatile private var latestStart = 0

    override fun onCreate() {
        super.onCreate()
        downloads = SourceDownloads(this)
        thread.start()
        worker = Handler(thread.looper)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        latestStart = startId
        val title = getString(R.string.checking_downloads)
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, getString(R.string.downloads), NotificationManager.IMPORTANCE_LOW)
        )
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notification = Notification.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentIntent(open)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTIFICATION, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(NOTIFICATION, notification)
        }
        worker.removeCallbacksAndMessages(null)
        worker.post { checkDownloads(startId) }
        return START_STICKY
    }

    private fun checkDownloads(startId: Int) {
        if (startId != latestStart) return
        val active = runCatching { downloads.records().any { it.isActive || it.needsCleanup } }.getOrDefault(false)
        if (startId != latestStart) return
        if (active) worker.postDelayed({ checkDownloads(startId) }, 750)
        else stopSelfResult(startId)
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        stopSelf()
    }

    override fun onDestroy() {
        latestStart = 0
        worker.removeCallbacksAndMessages(null)
        thread.quitSafely()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        private const val CHANNEL = "source-download-monitor"
        private const val NOTIFICATION = 2401

        fun start(context: Context) {
            // The system manages the transfer if it cannot start the monitor.
            runCatching { context.startForegroundService(Intent(context, DownloadMonitorService::class.java)) }
        }
    }
}
