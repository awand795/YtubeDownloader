package com.ytdlp.yt_downloader

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import android.webkit.MimeTypeMap
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import com.yausername.youtubedl_android.YoutubeDLResponse
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Timer
import java.util.TimerTask
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Hosts the on-device yt-dlp engine (youtubedl-android) and the small amount of
 * Android glue the downloader needs: progress events, MediaStore copies into the
 * public Download folder, and opening/sharing/deleting the finished files.
 */
class MainActivity : FlutterActivity() {

    private val worker = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var progressSink: EventChannel.EventSink? = null
    private var linkSink: EventChannel.EventSink? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    /** A YouTube link handed over by another app's share sheet. */
    @Volatile
    private var pendingSharedLink: String? = null

    @Volatile
    private var initialized = false

    @Volatile
    private var updating = false

    @Volatile
    private var lastUpdateStatus: String = "not-attempted"

    @Volatile
    private var pendingCookiesResult: MethodChannel.Result? = null

    @Volatile
    private var pendingDownloadResult: MethodChannel.Result? = null

    @Volatile
    private var pendingDownloadTaskId: String? = null

    private val cookiesFile by lazy { File(filesDir, "cookies.txt") }

    private val prefs by lazy { getSharedPreferences("tubegrab_engine", MODE_PRIVATE) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "tubegrab/progress")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    progressSink = events
                }

                override fun onCancel(arguments: Any?) {
                    progressSink = null
                }
            })

        // Links shared into TubeGrab while it is already running.
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "tubegrab/links")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    linkSink = events
                    pendingSharedLink?.let { link ->
                        pendingSharedLink = null
                        events?.success(link)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    linkSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tubegrab/engine")
            .setMethodCallHandler { call, result -> dispatch(call, result) }
    }

    private fun dispatch(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "init" -> runAsync(result) {
                ensureInitialized()
                engineInfo()
            }

            "engineInfo" -> runAsync(result) { engineInfo() }

            "updateEngine" -> runAsync(result) {
                ensureInitialized()
                updateEngine(force = true)
                engineInfo()
            }

            "workDir" -> runAsync(result) { workDir().absolutePath }

            "takeSharedLink" -> {
                val link = pendingSharedLink
                pendingSharedLink = null
                result.success(link)
            }

            "networkType" -> result.success(networkType())

            "saveSiblings" -> {
                val path = call.argument<String>("path")
                    ?: return result.error("BAD_ARGS", "path wajib diisi", null)
                runAsync(result) { saveSiblings(path) }
            }

            "playlist" -> {
                val url = call.argument<String>("url")
                    ?: return result.error("BAD_ARGS", "url wajib diisi", null)
                val limit = call.argument<Int>("limit") ?: 25
                runAsync(result) {
                    ensureInitialized()
                    waitForUpdate()
                    val request = YoutubeDLRequest(url).apply {
                        addOption("--dump-single-json")
                        addOption("--flat-playlist")
                        addOption("--yes-playlist")
                        addOption("--playlist-end", limit.toString())
                        addOption("--no-warnings")
                        addOption("--no-colors")
                        addOption("--socket-timeout", "15")
                        addOption("--extractor-retries", "1")
                        if (cookiesFile.exists()) {
                            addOption("--cookies", cookiesFile.absolutePath)
                        }
                    }
                    executeWithTimeout(request, "playlist-${System.nanoTime()}", 30_000).out.trim()
                }
            }

            "analyze" -> {
                val url = call.argument<String>("url")
                    ?: return result.error("BAD_ARGS", "url wajib diisi", null)
                // Carousels and stories are playlists; the caller asks for them
                // explicitly. Everything else keeps the single-item behaviour.
                val playlist = call.argument<Boolean>("playlist") ?: false
                runAsync(result) {
                    ensureInitialized()
                    // Prefer a freshly updated engine when one is being fetched.
                    waitForUpdate()
                    val request = YoutubeDLRequest(url).apply {
                        addOption("--dump-single-json")
                        addOption(if (playlist) "--yes-playlist" else "--no-playlist")
                        addOption("--no-warnings")
                        addOption("--no-check-formats")
                        addOption("--no-colors")
                        addOption("--socket-timeout", "15")
                        addOption("--extractor-retries", "1")
                        if (!YtDlpArgs.hasYoutubeAuthCookies(cookiesFile)) {
                            addOption("--extractor-args", YtDlpArgs.YOUTUBE_FAST)
                        }
                        if (cookiesFile.exists()) {
                            addOption("--cookies", cookiesFile.absolutePath)
                        }
                    }
                    executeWithTimeout(request, "analyze-${System.nanoTime()}", 60_000).out.trim()
                }
            }

            "search" -> {
                val query = call.argument<String>("query")
                    ?: return result.error("BAD_ARGS", "query wajib diisi", null)
                val limit = call.argument<Int>("limit") ?: 15
                runAsync(result) {
                    ensureInitialized()
                    waitForUpdate()
                    val request = YoutubeDLRequest("ytsearch$limit:$query").apply {
                        addOption("--dump-single-json")
                        addOption("--flat-playlist")
                        addOption("--no-warnings")
                        addOption("--no-colors")
                        addOption("--socket-timeout", "15")
                        addOption("--extractor-retries", "1")
                        addOption("--retries", "1")
                        if (cookiesFile.exists()) {
                            addOption("--cookies", cookiesFile.absolutePath)
                        }
                    }
                    // ytsearch builds its list from YouTube's results page. If
                    // YouTube stalls, stop the process instead of letting the
                    // search screen spin forever.
                    executeWithTimeout(request, "search-${System.nanoTime()}", 25_000).out.trim()
                }
            }

            "teraboxResolve" -> {
                val url = call.argument<String>("url")
                    ?: return result.error("BAD_ARGS", "url wajib diisi", null)
                runAsync(result) { TeraboxResolver.resolve(applicationContext, url) }
            }

            "teraboxCookieStatus" -> result.success(
                mapOf("hasCookie" to TeraboxResolver.hasCookie(applicationContext))
            )

            "saveTeraboxCookie" -> {
                val content = call.argument<String>("content")
                    ?: return result.error("BAD_ARGS", "content wajib diisi", null)
                runAsync(result) {
                    TeraboxResolver.saveCookie(applicationContext, content)
                    mapOf("hasCookie" to TeraboxResolver.hasCookie(applicationContext))
                }
            }

            "clearTeraboxCookie" -> runAsync(result) {
                TeraboxResolver.clearCookie(applicationContext)
                mapOf("hasCookie" to false)
            }

            "download" -> {
                val url = call.argument<String>("url")
                    ?: return result.error("BAD_ARGS", "url wajib diisi", null)
                val taskId = call.argument<String>("taskId")
                    ?: return result.error("BAD_ARGS", "taskId wajib diisi", null)
                val mediaArgs = call.argument<List<String>>("args") ?: emptyList()
                val template = call.argument<String>("template")
                    ?: "%(title).100B [%(id)s].%(ext)s"

                // Wire the service callbacks to this (single) download.
                DownloadService.onProgress = { tId, progress, eta, line ->
                    if (tId == taskId) {
                        mainHandler.post {
                            progressSink?.success(
                                mapOf(
                                    "taskId" to tId,
                                    "progress" to progress,
                                    "eta" to eta,
                                    "line" to line,
                                )
                            )
                        }
                    }
                }
                DownloadService.onComplete = { tId, path ->
                    if (tId == taskId) {
                        mainHandler.post {
                            pendingDownloadResult?.success(path)
                            pendingDownloadResult = null
                            pendingDownloadTaskId = null
                        }
                    }
                }
                DownloadService.onError = { tId, e ->
                    if (tId == taskId) {
                        mainHandler.post {
                            pendingDownloadResult?.error("ENGINE_ERROR", cleanMessage(e), null)
                            pendingDownloadResult = null
                            pendingDownloadTaskId = null
                        }
                    }
                }
                // "Jeda" tapped on the notification: report it as a pause, not a
                // failure, so the download can be resumed from its .part file.
                DownloadService.onPause = { tId ->
                    if (tId == taskId) {
                        mainHandler.post {
                            pendingDownloadResult?.error("PAUSED", "Unduhan dijeda", null)
                            pendingDownloadResult = null
                            pendingDownloadTaskId = null
                        }
                    }
                }

                pendingDownloadResult = result
                pendingDownloadTaskId = taskId

                worker.execute {
                    try {
                        ensureInitialized()
                        val deadline = System.currentTimeMillis() + 15_000
                        while (updating && System.currentTimeMillis() < deadline) {
                            Thread.sleep(200)
                        }
                        val intent = Intent(this@MainActivity, DownloadService::class.java).apply {
                            action = DownloadService.ACTION_START
                            putExtra(DownloadService.EXTRA_URL, url)
                            putStringArrayListExtra(DownloadService.EXTRA_ARGS, ArrayList(mediaArgs))
                            putExtra(DownloadService.EXTRA_TASK_ID, taskId)
                            putExtra(DownloadService.EXTRA_TEMPLATE, template)
                        }
                        androidx.core.content.ContextCompat.startForegroundService(this@MainActivity, intent)
                    } catch (e: Throwable) {
                        mainHandler.post {
                            pendingDownloadResult?.error("ENGINE_ERROR", cleanMessage(e), null)
                            pendingDownloadResult = null
                            pendingDownloadTaskId = null
                        }
                    }
                }
            }

            "cancel" -> {
                val taskId = call.argument<String>("taskId")
                    ?: return result.error("BAD_ARGS", "taskId wajib diisi", null)
                try {
                    YoutubeDL.getInstance().destroyProcessById(taskId)
                } catch (_: Throwable) {}
                val intent = Intent(this@MainActivity, DownloadService::class.java).apply {
                    action = DownloadService.ACTION_CANCEL
                    putExtra(DownloadService.EXTRA_TASK_ID, taskId)
                }
                startService(intent)
                result.success(true)
            }

            "fileSize" -> {
                val path = call.argument<String>("path") ?: ""
                result.success(if (path.isEmpty()) 0 else File(path).length())
            }

            "saveCaption" -> {
                val title = call.argument<String>("title") ?: "caption"
                val content = call.argument<String>("content") ?: ""
                if (needsLegacyStoragePermission()) {
                    return result.error("PERMISSION_REQUIRED", "Izin penyimpanan diperlukan", null)
                }
                runAsync(result) {
                    val safe = title
                        .replace(Regex("[\\\\/:*?\"<>|\\r\\n\\t]"), " ")
                        .replace(Regex("\\s+"), " ")
                        .trim()
                        .take(80)
                        .ifEmpty { "caption" }
                    val temp = File(cacheDir, "caption-${System.nanoTime()}.txt")
                    temp.writeText(content, Charsets.UTF_8)
                    try {
                        saveToDownloads(temp.absolutePath, "text/plain", "$safe caption.txt")
                    } finally {
                        temp.delete()
                    }
                }
            }

            "saveToDownloads" -> {
                val path = call.argument<String>("path")
                    ?: return result.error("BAD_ARGS", "path wajib diisi", null)
                val mime = call.argument<String>("mime") ?: guessMime(path)
                val name = call.argument<String>("name") ?: File(path).name
                if (needsLegacyStoragePermission()) {
                    return result.error("PERMISSION_REQUIRED", "Izin penyimpanan diperlukan", null)
                }
                runAsync(result) { saveToDownloads(path, mime, name) }
            }

            "requestStoragePermission" -> requestStoragePermission(result)

            "openFile" -> {
                val locator = call.argument<String>("locator")
                    ?: return result.error("BAD_ARGS", "locator wajib diisi", null)
                val mime = call.argument<String>("mime") ?: guessMime(locator)
                openOrShare(Intent.ACTION_VIEW, locator, mime, result)
            }

            "shareFile" -> {
                val locator = call.argument<String>("locator")
                    ?: return result.error("BAD_ARGS", "locator wajib diisi", null)
                val mime = call.argument<String>("mime") ?: guessMime(locator)
                openOrShare(Intent.ACTION_SEND, locator, mime, result)
            }

            "deleteFile" -> {
                val locator = call.argument<String>("locator")
                    ?: return result.error("BAD_ARGS", "locator wajib diisi", null)
                runAsync(result) { deleteLocator(locator) }
            }

            "cookiesStatus" -> runAsync(result) { cookiesStatus() }

            "saveCookies" -> {
                val content = call.argument<String>("content")
                    ?: return result.error("BAD_ARGS", "content wajib diisi", null)
                runAsync(result) { saveCookies(content) }
            }

            "clearCookies" -> runAsync(result) { clearCookies() }

            "pickCookiesFile" -> pickCookiesFile(result)

            else -> result.notImplemented()
        }
    }

    // -------------------------------------------------------------- lifecycle

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleSharedIntent(intent)
        requestNotificationPermissionIfNeeded()
    }

    /** Android 13+ hides foreground-service notices from the shade without this. */
    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        ) return
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            NOTIFICATION_PERMISSION_REQUEST,
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleSharedIntent(intent)
    }

    /** Picks a link out of "Bagikan ke YtubeDownloader" or a supported "Buka dengan". */
    private fun handleSharedIntent(intent: Intent?) {
        val payload = extractSharePayload(intent) ?: return
        val sink = linkSink
        if (sink != null) {
            mainHandler.post { sink.success(payload) }
        } else {
            pendingSharedLink = payload
        }
    }

    /**
     * Collects the shared caption (or clicked link). The whole caption is sent
     * to Flutter so Dart can pick the first supported URL even when the text
     * holds several links or extra words around the link.
     */
    private fun extractSharePayload(intent: Intent?): String? {
        if (intent == null) return null
        val candidates = ArrayList<String>()
        when (intent.action) {
            Intent.ACTION_SEND -> {
                intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.let { candidates.add(it) }
                intent.getCharSequenceExtra(Intent.EXTRA_SUBJECT)?.toString()?.let { candidates.add(it) }
                intent.clipData?.let { clip ->
                    for (index in 0 until clip.itemCount) {
                        val item = clip.getItemAt(index)
                        item.text?.toString()?.let { candidates.add(it) }
                        item.uri?.toString()?.let { candidates.add(it) }
                    }
                }
                intent.dataString?.let { candidates.add(it) }
            }
            Intent.ACTION_VIEW -> intent.dataString?.let { candidates.add(it) }
            else -> return null
        }
        val withUrl = candidates.firstOrNull { SHARE_LINK.containsMatchIn(it) }
        val withDomain = candidates.firstOrNull { DOMAIN_LIKE.containsMatchIn(it.trim()) }
        return (withUrl ?: withDomain ?: return null).trim().take(4000)
    }

    private fun waitForUpdate() {
        // Give a background engine update more time to finish before running
        // an analysis, so a search tap right after app start does not race
        // with the yt-dlp download and time out.
        val deadline = System.currentTimeMillis() + 5_000
        while (updating && System.currentTimeMillis() < deadline) {
            Thread.sleep(200)
        }
    }

    /**
     * Runs yt-dlp with a hard deadline. On timeout the child process is killed
     * so the Flutter call returns an error instead of hanging on a spinner.
     */
    private fun executeWithTimeout(
        request: YoutubeDLRequest,
        processId: String,
        timeoutMs: Long,
    ): YoutubeDLResponse {
        val timedOut = AtomicBoolean(false)
        val timer = Timer(true)
        timer.schedule(object : TimerTask() {
            override fun run() {
                timedOut.set(true)
                runCatching { YoutubeDL.getInstance().destroyProcessById(processId) }
            }
        }, timeoutMs)
        try {
            val response = YoutubeDL.getInstance().execute(request, processId)
            if (timedOut.get()) {
                throw RuntimeException("Server tidak menjawab tepat waktu. Coba lagi.")
            }
            return response
        } catch (e: YoutubeDL.CanceledException) {
            if (timedOut.get()) {
                throw RuntimeException("Server tidak menjawab tepat waktu. Coba lagi.")
            }
            throw e
        } finally {
            timer.cancel()
        }
    }

    private fun networkType(): String {
        val manager = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return "none"
        val capabilities = manager.activeNetwork?.let { manager.getNetworkCapabilities(it) }
            ?: return "none"
        return when {
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            // Ethernet behaves like an unmetered connection for our purposes.
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "wifi"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
            else -> "other"
        }
    }

    /**
     * Publishes subtitle/thumbnail files that yt-dlp wrote next to the media
     * file. Returns the locators so the app can list them with the download.
     */
    private fun saveSiblings(mainPath: String): List<Map<String, Any?>> {
        val main = File(mainPath)
        val dir = main.parentFile ?: return emptyList()
        val stem = main.name.substringBeforeLast('.')
        val allowed = setOf("srt", "vtt", "ass", "jpg", "jpeg", "png", "webp")
        val siblings = dir.listFiles()
            ?.filter { file ->
                file.isFile &&
                    file.absolutePath != main.absolutePath &&
                    !file.name.endsWith(".part") &&
                    file.name.substringBeforeLast('.').startsWith(stem) &&
                    file.extension.lowercase() in allowed
            }
            ?: return emptyList()
        return siblings.mapNotNull { file ->
            runCatching {
                val mime = guessMime(file.absolutePath)
                val locator = saveToDownloads(file.absolutePath, mime, file.name)
                mapOf("name" to file.name, "locator" to locator, "mime" to mime)
            }.getOrNull()
        }
    }

    // ---------------------------------------------------------------- engine

    @Synchronized
    private fun ensureInitialized() {
        if (initialized) return
        YoutubeDL.getInstance().init(applicationContext)
        FFmpeg.getInstance().init(applicationContext)
        // Start with the yt-dlp bundled in the APK so analysis works even when
        // the device cannot reach GitHub to update.
        runCatching { YtDlpUpdater.ensureBundled(applicationContext) }
            .onFailure { Log.w(TAG, "bundled yt-dlp install failed", it) }
        // Mark ready immediately so analysis/downloads are not blocked by the
        // optional network update of yt-dlp. The update runs in the background.
        initialized = true
        scheduleEngineUpdate()
    }

    private fun scheduleEngineUpdate() {
        val lastRun = prefs.getLong("last_update", 0L)
        if (System.currentTimeMillis() - lastRun <= UPDATE_INTERVAL_MS) return
        if (updating) return
        updating = true
        worker.execute {
            try {
                updateEngine(force = false)
            } catch (e: Throwable) {
                lastUpdateStatus = "gagal: ${e.message}"
            } finally {
                updating = false
            }
        }
    }

    private fun updateEngine(force: Boolean): String {
        return try {
            val version = YtDlpUpdater.update(applicationContext)
            lastUpdateStatus = "diperbarui: $version"
            prefs.edit().putLong("last_update", System.currentTimeMillis()).apply()
            lastUpdateStatus
        } catch (e: Throwable) {
            val fallback = YtDlpUpdater.installedVersion(applicationContext)
            if (fallback != null) {
                // A working engine is already installed (bundled or older), so
                // the app keeps going instead of failing the whole request.
                lastUpdateStatus = "memakai mesin $fallback (pembaruan online gagal)"
                lastUpdateStatus
            } else {
                lastUpdateStatus = "gagal: ${e.message}"
                if (force) {
                    throw RuntimeException(
                        "Gagal memperbarui mesin yt-dlp dan tidak ada mesin bawaan. " +
                            "Pasang ulang aplikasi. (${e.message})"
                    )
                }
                lastUpdateStatus
            }
        }
    }

    private fun engineInfo(): Map<String, Any?> {
        val version = runCatching { YoutubeDL.getInstance().version(applicationContext) }.getOrNull()
        return mapOf(
            "version" to (version ?: "bundled"),
            "update" to lastUpdateStatus,
            "ready" to true,
        )
    }

    private fun workDir(): File {
        val base = getExternalFilesDir(null) ?: filesDir
        return File(base, "media").apply { mkdirs() }
    }

    private fun download(
        url: String,
        mediaArgs: List<String>,
        taskId: String,
        template: String,
    ): String {
        val dir = workDir()
        val existing = dir.listFiles()?.map { it.absolutePath }?.toHashSet() ?: emptySet<String>()
        val startedAt = System.currentTimeMillis()
        val request = YoutubeDLRequest(url).apply {
            // Playlist items (Instagram carousel slides, stories) pass their own
            // --yes-playlist flag; those jobs must keep playlist processing on.
            if ("--yes-playlist" !in mediaArgs) addOption("--no-playlist")
            addOption("--no-mtime")
            addOption("--no-warnings")
            addOption("--no-colors")
            addOption("--newline")
            addOption("--windows-filenames")
            // Fail fast on a dead connection instead of hanging at 0%.
            addOption("--socket-timeout", "20")
            addOption("--retries", "10")
            addOption("--fragment-retries", "15")
            // YouTube serves video in fragments; parallel fetches are much faster.
            addOption("--concurrent-fragments", "8")
            addOption("--http-chunk-size", "1M")
            if (cookiesFile.exists()) {
                addOption("--cookies", cookiesFile.absolutePath)
            }
            mediaArgs.forEach { addOption(it) }
            addOption("-o", "${dir.absolutePath}/$template")
            addOption("--no-simulate")
        }

        val response = YoutubeDL.getInstance().execute(request, taskId) { progress, eta, line ->
            mainHandler.post {
                progressSink?.success(
                    mapOf(
                        "taskId" to taskId,
                        "progress" to progress,
                        "eta" to eta,
                        "line" to line.takeLast(160),
                    )
                )
            }
        }

        // yt-dlp writes the final file into our own directory, so the newest new
        // file is the result. (Using --print to ask for the path would switch
        // yt-dlp into quiet mode and hide the progress lines the UI streams.)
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
    }

    // --------------------------------------------------------------- storage

    private fun needsLegacyStoragePermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.WRITE_EXTERNAL_STORAGE,
            ) != PackageManager.PERMISSION_GRANTED

    private fun requestStoragePermission(result: MethodChannel.Result) {
        if (!needsLegacyStoragePermission()) {
            result.success(true)
            return
        }
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
            STORAGE_PERMISSION_REQUEST,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != STORAGE_PERMISSION_REQUEST) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingPermissionResult?.success(granted)
        pendingPermissionResult = null
    }

    private fun saveToDownloads(sourcePath: String, mime: String, displayName: String): String {
        val source = File(sourcePath)
        if (!source.exists()) throw RuntimeException("Berkas hasil unduhan hilang")

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, displayName)
                put(MediaStore.Downloads.MIME_TYPE, mime)
                put(
                    MediaStore.Downloads.RELATIVE_PATH,
                    Environment.DIRECTORY_DOWNLOADS + File.separator + FOLDER_NAME,
                )
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw RuntimeException("Tidak bisa membuat berkas di folder Download")
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    source.inputStream().use { input -> input.copyTo(out) }
                } ?: throw RuntimeException("Tidak bisa menulis ke folder Download")
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            } catch (e: Exception) {
                runCatching { resolver.delete(uri, null, null) }
                throw e
            }
            source.delete()
            return uri.toString()
        }

        val publicDir = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            FOLDER_NAME,
        ).apply { mkdirs() }
        val target = uniqueFile(publicDir, displayName)
        source.copyTo(target, overwrite = true)
        source.delete()
        MediaScannerConnection.scanFile(this, arrayOf(target.absolutePath), arrayOf(mime), null)
        return target.absolutePath
    }

    private fun uniqueFile(dir: File, name: String): File {
        var candidate = File(dir, name)
        if (!candidate.exists()) return candidate
        val dot = name.lastIndexOf('.')
        val base = if (dot > 0) name.substring(0, dot) else name
        val ext = if (dot > 0) name.substring(dot) else ""
        var index = 1
        while (candidate.exists()) {
            candidate = File(dir, "$base ($index)$ext")
            index++
        }
        return candidate
    }

    private fun openOrShare(action: String, locator: String, mime: String, result: MethodChannel.Result) {
        try {
            val uri: Uri = if (locator.startsWith("content://")) {
                Uri.parse(locator)
            } else {
                FileProvider.getUriForFile(
                    this,
                    "$packageName.fileprovider",
                    File(locator),
                )
            }
            val intent = if (action == Intent.ACTION_VIEW) {
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, mime)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            } else {
                Intent(Intent.ACTION_SEND).apply {
                    type = mime
                    putExtra(Intent.EXTRA_STREAM, uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            }
            startActivity(Intent.createChooser(intent, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            result.success(true)
        } catch (e: ActivityNotFoundException) {
            result.error("NO_APP", "Tidak ada aplikasi untuk membuka berkas ini", null)
        } catch (e: Exception) {
            result.error("OPEN_FAILED", e.message, null)
        }
    }

    private fun deleteLocator(locator: String): Boolean {
        return try {
            if (locator.startsWith("content://")) {
                contentResolver.delete(Uri.parse(locator), null, null) > 0
            } else {
                File(locator).delete()
            }
        } catch (e: Exception) {
            false
        }
    }

    private fun guessMime(path: String): String {
        val ext = path.substringAfterLast('.', "").lowercase()
        if (ext in listOf("srt", "vtt", "ass")) return "text/plain"
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
            ?: if (ext in listOf("mkv", "webm")) "video/*" else "*/*"
    }

    private fun cookiesStatus(): Map<String, Any?> {
        val file = cookiesFile
        return mapOf(
            "exists" to file.exists(),
            "path" to file.absolutePath,
            "size" to if (file.exists()) file.length() else 0L,
        )
    }

    private fun saveCookies(content: String): String {
        cookiesFile.writeText(content)
        return cookiesFile.absolutePath
    }

    private fun clearCookies(): Boolean = cookiesFile.delete()

    private fun pickCookiesFile(result: MethodChannel.Result) {
        mainHandler.post {
            if (pendingCookiesResult != null) {
                result.error("BUSY", "Pemilih berkas sedang berjalan", null)
                return@post
            }
            pendingCookiesResult = result
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
            }
            startActivityForResult(intent, COOKIES_PICK_REQUEST)
        }
    }

    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?,
    ) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != COOKIES_PICK_REQUEST) return
        val result = pendingCookiesResult
        pendingCookiesResult = null
        if (result == null) return
        if (resultCode != RESULT_OK || data?.data == null) {
            mainHandler.post { result.success(null) }
            return
        }
        try {
            contentResolver.openInputStream(data.data!!)?.use { input ->
                cookiesFile.outputStream().use { output -> input.copyTo(output) }
            } ?: throw RuntimeException("Berkas tidak bisa dibaca")
            mainHandler.post { result.success(cookiesFile.absolutePath) }
        } catch (e: Exception) {
            Log.e(TAG, "gagal mengimpor cookies", e)
            mainHandler.post { result.error("IMPORT_FAILED", e.message, null) }
        }
    }

    private fun runAsync(result: MethodChannel.Result, block: () -> Any?) {
        worker.execute {
            try {
                val value = block()
                mainHandler.post { result.success(value) }
            } catch (e: YoutubeDL.CanceledException) {
                mainHandler.post { result.error("CANCELLED", "Unduhan dibatalkan", null) }
            } catch (e: Throwable) {
                Log.e(TAG, "engine call failed", e)
                mainHandler.post {
                    result.error("ENGINE_ERROR", cleanMessage(e), null)
                }
            }
        }
    }

    private fun cleanMessage(e: Throwable): String {
        val chain = generateSequence(e) { it.cause }
            .take(3)
            .joinToString("\n") { "${it.javaClass.simpleName}: ${it.message.orEmpty()}" }
        return chain
            .lineSequence()
            .filter { it.isNotBlank() }
            .toList()
            .takeLast(6)
            .joinToString("\n")
            .ifBlank { "Terjadi kesalahan pada mesin unduhan" }
    }

    override fun onDestroy() {
        worker.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private val SHARE_LINK = Regex("https?://[^\\s<>\"']+")
        private val DOMAIN_LIKE = Regex("^[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+(:\\d+)?([/?#].*)?$")

        private const val TAG = "TubeGrab"
        private const val FOLDER_NAME = "YtubeDownloader"
        private const val STORAGE_PERMISSION_REQUEST = 4711
        private const val NOTIFICATION_PERMISSION_REQUEST = 4712
        private const val UPDATE_INTERVAL_MS = 12 * 60 * 60 * 1000L
        private const val COOKIES_PICK_REQUEST = 9001
    }
}
