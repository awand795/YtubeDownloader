package com.ytdlp.yt_downloader

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import java.io.File
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import kotlin.math.pow

/**
 * Runs yt-dlp downloads in the foreground so Android does not kill the
 * process when the app is backgrounded or the screen turns off.
 *
 * Several tasks can run at once (the Dart side decides the limit). A single
 * foreground notification summarises them while more than one is active; each
 * task has its own notification with a pause and a cancel action.
 */
class DownloadService : Service() {

    private val worker = Executors.newFixedThreadPool(4)
    private val mainHandler = Handler(Looper.getMainLooper())

    private val activeTaskIds = ConcurrentHashMap.newKeySet<String>()
    private val lastProgress = ConcurrentHashMap<String, Int>()
    private val lastText = ConcurrentHashMap<String, String>()
    private var currentForegroundId = 0

    companion object {
        const val ACTION_START = "com.ytdlp.yt_downloader.DOWNLOAD_START"
        const val ACTION_CANCEL = "com.ytdlp.yt_downloader.DOWNLOAD_CANCEL"
        const val ACTION_PAUSE = "com.ytdlp.yt_downloader.DOWNLOAD_PAUSE"

        const val EXTRA_URL = "url"
        const val EXTRA_ARGS = "args"
        const val EXTRA_TASK_ID = "taskId"
        const val EXTRA_TEMPLATE = "template"

        const val NOTIF_ID = 4242
        const val CHANNEL_ID = "tubegrab_download"

        private val PROGRESS_LINE = Regex(
            """\[download\]\s+([\d.]+)%\s+of\s+~?\s*([\d.]+)\s*([KMGT]?i?B)(?:\s+at\s+([\d.]+)\s*([KMGT]?i?B)/s)?"""
        )

        // Callbacks into MainActivity (same process) for progress/result.
        @Volatile var onProgress: ((taskId: String, progress: Float, eta: Int, line: String) -> Unit)? = null
        @Volatile var onComplete: ((taskId: String, path: String) -> Unit)? = null
        @Volatile var onError: ((taskId: String, error: Throwable) -> Unit)? = null
        @Volatile var onPause: ((taskId: String) -> Unit)? = null
        @Volatile var currentTaskId: String? = null

        fun taskNotificationId(taskId: String): Int {
            val hash = taskId.hashCode() and 0x7fffffff
            return 6000 + (hash % 4000)
        }
    }

    private var currentTaskIdLocal: String? = null

    @Volatile
    private var initialized = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
    }

    @Synchronized
    private fun ensureInitialized() {
        if (initialized) return
        YoutubeDL.getInstance().init(applicationContext)
        FFmpeg.getInstance().init(applicationContext)
        runCatching { YtDlpUpdater.ensureBundled(applicationContext) }
        initialized = true
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PAUSE -> {
                val id = intent.getStringExtra(EXTRA_TASK_ID) ?: currentTaskIdLocal
                if (id != null) {
                    try { YoutubeDL.getInstance().destroyProcessById(id) } catch (_: Throwable) {}
                    onPause?.invoke(id)
                    if (activeTaskIds.contains(id)) {
                        // The worker removes the task when the cancelled process
                        // unwinds; meanwhile hide its progress right away.
                        mainHandler.post {
                            if (activeTaskIds.contains(id)) refreshForeground()
                        }
                    } else {
                        refreshForeground()
                    }
                }
                return START_NOT_STICKY
            }
            ACTION_CANCEL -> {
                val id = intent.getStringExtra(EXTRA_TASK_ID) ?: currentTaskIdLocal
                if (id != null) {
                    try { YoutubeDL.getInstance().destroyProcessById(id) } catch (_: Throwable) {}
                    if (!activeTaskIds.contains(id)) refreshForeground()
                }
                return START_NOT_STICKY
            }
            ACTION_START -> {
                val url = intent.getStringExtra(EXTRA_URL) ?: return START_NOT_STICKY
                val args = intent.getStringArrayListExtra(EXTRA_ARGS) ?: arrayListOf()
                val taskId = intent.getStringExtra(EXTRA_TASK_ID) ?: return START_NOT_STICKY
                val template = intent.getStringExtra(EXTRA_TEMPLATE)
                    ?: "%(title).100B [%(id)s].%(ext)s"

                currentTaskIdLocal = taskId
                currentTaskId = taskId
                activeTaskIds.add(taskId)
                lastProgress[taskId] = 0
                lastText[taskId] = "Menyiapkan…"

                // Post the foreground notice immediately (Android requires it
                // within a few seconds of startForegroundService).
                refreshForeground()

                worker.execute {
                    try {
                        ensureInitialized()
                        val path = runDownload(url, args, taskId, template) { progress, eta, line ->
                            mainHandler.post {
                                val text = progressText(progress, line)
                                lastProgress[taskId] = progress.toInt()
                                lastText[taskId] = text
                                updateTaskNotification(taskId, progress.toInt(), text)
                                onProgress?.invoke(taskId, progress, eta, line)
                            }
                        }
                        mainHandler.post {
                            onComplete?.invoke(taskId, path)
                            finishTask(taskId)
                        }
                    } catch (e: Throwable) {
                        mainHandler.post {
                            onError?.invoke(taskId, e)
                            finishTask(taskId)
                        }
                    }
                }
            }
        }
        return START_NOT_STICKY
    }

    /** Removes a finished task and promotes the next one to the foreground. */
    @Synchronized
    private fun finishTask(taskId: String) {
        activeTaskIds.remove(taskId)
        lastProgress.remove(taskId)
        lastText.remove(taskId)
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val notifId = taskNotificationId(taskId)
        if (notifId != currentForegroundId) {
            manager.cancel(notifId)
        }
        refreshForeground()
    }

    @Synchronized
    private fun updateTaskNotification(taskId: String, progress: Int, text: String) {
        if (!activeTaskIds.contains(taskId)) return
        val count = activeTaskIds.size
        if (count <= 1) {
            // startForeground (not just notify) is the reliable way to refresh
            // a foreground-service notification on every OEM.
            startForeground(
                taskNotificationId(taskId),
                buildTaskNotification(taskId, progress, text, 1),
            )
            currentForegroundId = taskNotificationId(taskId)
        } else {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.notify(
                taskNotificationId(taskId),
                buildTaskNotification(taskId, progress, text, count),
            )
        }
    }

    /** Keeps exactly one foreground notification in sync with active tasks. */
    @Synchronized
    private fun refreshForeground() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val ids = activeTaskIds.toList()
        if (ids.isEmpty()) {
            if (currentForegroundId != 0) {
                stopForegroundCompat()
                currentForegroundId = 0
            }
            manager.cancel(NOTIF_ID)
            stopSelf()
            return
        }
        val targetId: Int
        val notification: Notification
        if (ids.size == 1) {
            val only = ids[0]
            targetId = taskNotificationId(only)
            notification = buildTaskNotification(
                only,
                lastProgress[only] ?: 0,
                lastText[only] ?: "Mengunduh…",
                1,
            )
        } else {
            targetId = NOTIF_ID
            notification = buildSummaryNotification(ids.size)
        }
        startForeground(targetId, notification)
        if (currentForegroundId != 0 && currentForegroundId != targetId) {
            manager.cancel(currentForegroundId)
        }
        currentForegroundId = targetId
        if (ids.size > 1) {
            for (id in ids) {
                manager.notify(
                    taskNotificationId(id),
                    buildTaskNotification(
                        id,
                        lastProgress[id] ?: 0,
                        lastText[id] ?: "Mengunduh…",
                        ids.size,
                    ),
                )
            }
        }
    }

    private fun workDir(): File {
        val base = getExternalFilesDir(null) ?: filesDir
        return File(base, "media").apply { mkdirs() }
    }

    private fun runDownload(
        url: String,
        mediaArgs: List<String>,
        taskId: String,
        template: String,
        onProgress: (Float, Int, String) -> Unit,
    ): String {
        val dir = workDir()
        val existing = dir.listFiles()?.map { it.absolutePath }?.toHashSet() ?: emptySet<String>()
        val startedAt = System.currentTimeMillis()
        // A job that brings its own Cookie header (TeraBox) must not also
        // receive the service cookies file, or the headers collide.
        val hasOwnCookie = mediaArgs.any { it.startsWith("Cookie:", ignoreCase = true) }
        val cookies = if (hasOwnCookie) null else ServiceCookies.materialize(applicationContext)
        try {
            val request = YoutubeDLRequest(url).apply {
                // Playlist slides (Instagram carousel, stories) carry their own
                // --yes-playlist flag and must keep playlist processing enabled.
                if ("--yes-playlist" !in mediaArgs) addOption("--no-playlist")
                addOption("--no-mtime")
                addOption("--no-warnings")
                addOption("--no-colors")
                addOption("--newline")
                addOption("--windows-filenames")
                addOption("--socket-timeout", "20")
                addOption("--retries", "10")
                addOption("--fragment-retries", "15")
                // Resume from the .part left behind by a paused download.
                addOption("--continue")
                // YouTube serves video in fragments; fetching several at once is the
                // main throughput lever on a fast connection.
                addOption("--concurrent-fragments", "8")
                // YouTube throttles each long request; smaller ranged chunks keep
                // the connection fast (measured ~20x on the same network).
                addOption("--http-chunk-size", "1M")
                if (cookies != null) {
                    addOption("--cookies", cookies.absolutePath)
                }
                // Same YouTube extractor flags as the analysis request, otherwise
                // the format picked there may not exist in this extraction. Kept
                // out when a signed-in YouTube cookies file is active, matching
                // the analysis path.
                if (!YtDlpArgs.hasYoutubeAuthCookies(cookies ?: File("/nonexistent"))) {
                    addOption("--extractor-args", YtDlpArgs.YOUTUBE_FAST)
                }
                mediaArgs.forEach { addOption(it) }
                addOption("-o", "${dir.absolutePath}/$template")
                addOption("--no-simulate")
            }

            val response = YoutubeDL.getInstance().execute(request, taskId) { progress, eta, line ->
                onProgress(progress, eta.toInt(), line.takeLast(160))
            }

            val files = dir.listFiles()
                ?.filter { it.isFile && !it.name.endsWith(".part") }
                ?: emptyList()
            val produced = files
                .filter { it.absolutePath !in existing }
                .maxByOrNull { it.lastModified() }
                ?: files
                    .filter { it.lastModified() >= startedAt - 2_000 }
                    .maxByOrNull { it.lastModified() }
                ?: throw RuntimeException(
                    "Unduhan selesai tetapi berkas tidak ditemukan (${response.out.takeLast(300)})"
                )
            return produced.absolutePath
        } finally {
            cookies?.delete()
        }
    }

    /** "45% · 2,1 MB/s · 820 MB / 1,8 GB" from a yt-dlp download line. */
    private fun progressText(progress: Float, line: String): String {
        val match = PROGRESS_LINE.find(line)
        if (match == null) {
            // Fall back to the raw line (which still carries the speed) instead
            // of a generic label, so the user always sees something useful.
            return if (line.isNotBlank()) line.take(80) else "Mengunduh… ${progress.toInt()}%"
        }
        val percent = match.groupValues[1].toDoubleOrNull() ?: return line.take(80)
        val totalValue = match.groupValues[2].toDoubleOrNull() ?: 0.0
        val unit = match.groupValues[3]
        val totalBytes = bytesOf(totalValue, unit)
        val speed = match.groupValues.getOrNull(4)?.toDoubleOrNull()?.let {
            humanBytes(bytesOf(it, match.groupValues[5])) + "/s"
        }
        return buildString {
            append(percent.toInt()).append('%')
            if (speed != null) append(" · ").append(speed)
            append(" · ")
                .append(humanBytes(totalBytes * percent / 100))
                .append(" / ")
                .append(humanBytes(totalBytes))
        }
    }

    private fun bytesOf(value: Double, unit: String): Double {
        val base = if (unit.contains('i')) 1024.0 else 1000.0
        val power = when (unit.firstOrNull()) {
            'K' -> 1
            'M' -> 2
            'G' -> 3
            'T' -> 4
            else -> 0
        }
        return value * base.pow(power)
    }

    private fun humanBytes(bytes: Double): String {
        val units = arrayOf("B", "KB", "MB", "GB", "TB")
        var value = bytes
        var index = 0
        while (value >= 1024 && index < units.lastIndex) {
            value /= 1024
            index++
        }
        val rendered = if (index == 0 || value >= 100) {
            String.format(Locale.US, "%.0f", value)
        } else {
            String.format(Locale.US, "%.1f", value)
        }
        return "$rendered ${units[index]}".replace('.', ',')
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Unduhan YtubeDownloader",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Progres unduhan video"
                setShowBadge(false)
            }
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .createNotificationChannel(channel)
        }
    }

    private fun buildTaskNotification(
        taskId: String,
        progress: Int,
        text: String,
        summaryCount: Int,
    ): Notification {
        val notifId = taskNotificationId(taskId)
        val cancelIntent = Intent(this, DownloadService::class.java).apply {
            action = ACTION_CANCEL
            putExtra(EXTRA_TASK_ID, taskId)
        }
        val cancelPending = PendingIntent.getService(
            this, notifId * 2 + 1, cancelIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val pauseIntent = Intent(this, DownloadService::class.java).apply {
            action = ACTION_PAUSE
            putExtra(EXTRA_TASK_ID, taskId)
        }
        val pausePending = PendingIntent.getService(
            this, notifId * 2, pauseIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this, notifId * 2 + 2, openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(
                if (summaryCount > 1) "YtubeDownloader · $summaryCount unduhan" else "YtubeDownloader",
            )
            .setContentText(text)
            .setContentIntent(openPending)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setSilent(true)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            // Android 12+ defers foreground-service notifications for ~10s by
            // default; show the progress notice immediately instead.
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setProgress(100, progress.coerceIn(0, 100), progress <= 0)
            .addAction(android.R.drawable.ic_media_pause, "Jeda", pausePending)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Batal", cancelPending)
        return builder.build()
    }

    private fun buildSummaryNotification(count: Int): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this, 1, openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("YtubeDownloader")
            .setContentText("$count unduhan berjalan")
            .setContentIntent(openPending)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setSilent(true)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setProgress(0, 0, true)
            .build()
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    override fun onDestroy() {
        worker.shutdownNow()
        super.onDestroy()
    }
}
