package com.ytdlp.yt_downloader

import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.webkit.CookieManager
import android.webkit.JsPromptResult
import android.webkit.JsResult
import android.webkit.PermissionRequest
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.EditText
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import java.io.ByteArrayInputStream
import java.net.URLDecoder
import java.util.Locale
import java.util.concurrent.atomic.AtomicInteger

/**
 * Small built-in browser: ad/tracker host blocking, media link sniffing and a
 * capture dialog that queues links into the app's resumable downloader.
 *
 * It also offers "Segarkan tautan" for a failed browser download: the captured
 * source page opens, the user taps the media again, and the new URL resumes the
 * same `.part` file.
 */
class BrowserActivity : Activity() {

    companion object {
        const val EXTRA_URL = "browser_url"
        const val EXTRA_REFRESH_TASK_ID = "refresh_task_id"
        const val EXTRA_REFRESH_TITLE = "refresh_title"
        private const val TAG = "BrowserActivity"
        private const val HOME_URL = "https://duckduckgo.com/"
        private const val SEARCH_URL = "https://duckduckgo.com/?q="
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    private lateinit var webView: WebView
    private lateinit var addressBar: EditText
    private lateinit var progressBar: ProgressBar
    private lateinit var backButton: ImageButton
    private lateinit var forwardButton: ImageButton
    private lateinit var captureButton: TextView
    private lateinit var refreshBanner: TextView

    private var blockedHosts: Set<String> = emptySet()
    private val blockedCount = AtomicInteger(0)

    /** Captured links in insertion order (newest last), guarded by itself. */
    private val captures = LinkedHashMap<String, Captured>()

    @Volatile
    private var currentPageUrl: String = ""
    private var defaultUserAgent: String = ""

    private var refreshTaskId: String? = null
    private var refreshTitle: String = ""

    private var captureUiScheduled = false
    private val captureUiRunnable = Runnable { updateCaptureUi() }

    private data class Captured(
        val url: String,
        val fileName: String,
        val mime: String,
        val size: Long,
        val pageUrl: String,
        val headers: Map<String, String>,
        val explicit: Boolean,
    )

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        blockedHosts = loadBlocklist()
        refreshTaskId = intent.getStringExtra(EXTRA_REFRESH_TASK_ID)?.takeIf { it.isNotBlank() }
        refreshTitle = intent.getStringExtra(EXTRA_REFRESH_TITLE).orEmpty()

        window.statusBarColor = BG
        window.navigationBarColor = BG
        setContentView(buildUi())

        webView.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(
                view: WebView?,
                request: WebResourceRequest?,
            ): WebResourceResponse? = intercept(request)

            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?,
            ): Boolean = handleNavigation(request?.url)

            override fun onPageStarted(view: WebView?, url: String?, favicon: android.graphics.Bitmap?) {
                super.onPageStarted(view, url, favicon)
                if (!url.isNullOrBlank() && url.startsWith("http")) {
                    currentPageUrl = url
                    addressBar.setText(url)
                    addressBar.setSelection(addressBar.text.length)
                }
                progressBar.visibility = View.VISIBLE
                updateNavButtons()
            }

            override fun doUpdateVisitedHistory(view: WebView?, url: String?, isReload: Boolean) {
                super.doUpdateVisitedHistory(view, url, isReload)
                if (!url.isNullOrBlank() && url.startsWith("http")) {
                    currentPageUrl = url
                }
                updateNavButtons()
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                super.onPageFinished(view, url)
                progressBar.visibility = View.GONE
                updateNavButtons()
                view?.evaluateJavascript(
                    "(function(){try{window.open=function(){return null;};}catch(e){}})();",
                    null,
                )
            }

            override fun onReceivedError(
                view: WebView?,
                request: WebResourceRequest?,
                error: WebResourceError?,
            ) {
                super.onReceivedError(view, request, error)
                if (request?.isForMainFrame == true) {
                    val text = error?.description?.toString().orEmpty()
                    toast(
                        if (text.isNotBlank()) "Gagal memuat halaman: $text"
                        else "Gagal memuat halaman",
                    )
                }
            }
        }

        webView.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView?, newProgress: Int) {
                progressBar.progress = newProgress
                progressBar.visibility = if (newProgress in 1..99) View.VISIBLE else View.GONE
            }

            override fun onPermissionRequest(request: PermissionRequest?) {
                // The browser never needs camera/microphone/location access.
                request?.deny()
            }

            override fun onJsAlert(view: WebView?, url: String?, message: String?, result: JsResult?): Boolean {
                AlertDialog.Builder(this@BrowserActivity)
                    .setMessage(message.orEmpty())
                    .setPositiveButton("OK") { _, _ -> result?.confirm() }
                    .setOnCancelListener { result?.cancel() }
                    .show()
                return true
            }

            override fun onJsConfirm(view: WebView?, url: String?, message: String?, result: JsResult?): Boolean {
                AlertDialog.Builder(this@BrowserActivity)
                    .setMessage(message.orEmpty())
                    .setPositiveButton("OK") { _, _ -> result?.confirm() }
                    .setNegativeButton("Batal") { _, _ -> result?.cancel() }
                    .setOnCancelListener { result?.cancel() }
                    .show()
                return true
            }

            override fun onJsPrompt(
                view: WebView?,
                url: String?,
                message: String?,
                defaultValue: String?,
                result: JsPromptResult?,
            ): Boolean {
                val input = EditText(this@BrowserActivity).apply {
                    setText(defaultValue.orEmpty())
                    setTextColor(TEXT)
                    setHintTextColor(MUTED)
                    setSingleLine()
                    setPadding(dp(12), dp(8), dp(12), dp(8))
                }
                AlertDialog.Builder(this@BrowserActivity)
                    .setMessage(message.orEmpty())
                    .setView(input)
                    .setPositiveButton("OK") { _, _ -> result?.confirm(input.text.toString()) }
                    .setNegativeButton("Batal") { _, _ -> result?.cancel() }
                    .setOnCancelListener { result?.cancel() }
                    .show()
                return true
            }
        }

        webView.setDownloadListener { url, userAgent, contentDisposition, mimetype, contentLength ->
            if (url.startsWith("http://", ignoreCase = true) ||
                url.startsWith("https://", ignoreCase = true)
            ) {
                val item = buildCaptured(
                    url = url,
                    userAgent = userAgent,
                    contentDisposition = contentDisposition,
                    mimetype = mimetype,
                    contentLength = contentLength,
                    explicit = true,
                )
                addCapture(item, force = true)
                updateCaptureUi()
                showCaptureDialog(preselectUrl = url)
            } else {
                toast("Tautan ini tidak bisa diunduh langsung dari browser.")
            }
        }

        val startUrl = intent.getStringExtra(EXTRA_URL)?.trim().orEmpty()
        if (startUrl.isNotEmpty()) navigateInput(startUrl) else webView.loadUrl(HOME_URL)
        updateCaptureUi()
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun buildUi(): View {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(BG)
            fitsSystemWindows = true
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
        }

        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(6), dp(8), dp(8), dp(4))
            setBackgroundColor(BG)
        }

        val close = ImageButton(this).apply {
            setImageResource(android.R.drawable.ic_menu_close_clear_cancel)
            setColorFilter(TEXT)
            background = null
            setPadding(dp(10), dp(10), dp(10), dp(10))
            setOnClickListener { finish() }
        }
        topBar.addView(close, LinearLayout.LayoutParams(dp(40), dp(40)))

        addressBar = EditText(this).apply {
            hint = "Cari atau ketik alamat"
            setHintTextColor(MUTED)
            setTextColor(TEXT)
            textSize = 13.5f
            isSingleLine = true
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            imeOptions = EditorInfo.IME_ACTION_GO
            setSelectAllOnFocus(false)
            background = rounded(SURFACE_ALT, STROKE, 12f)
            setPadding(dp(12), dp(8), dp(12), dp(8))
            setOnEditorActionListener { _, actionId, _ ->
                if (actionId == EditorInfo.IME_ACTION_GO || actionId == EditorInfo.IME_ACTION_DONE) {
                    navigateInput(text.toString())
                    true
                } else {
                    false
                }
            }
        }
        topBar.addView(
            addressBar,
            LinearLayout.LayoutParams(0, dp(40), 1f).apply { marginStart = dp(4); marginEnd = dp(4) },
        )

        val goButton = TextView(this).apply {
            text = "Buka"
            textSize = 12.5f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(ACCENT)
            gravity = Gravity.CENTER
            setPadding(dp(10), dp(8), dp(6), dp(8))
            setOnClickListener { navigateInput(addressBar.text.toString()) }
        }
        topBar.addView(goButton)
        root.addView(topBar)

        val secondBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(6), 0, dp(8), dp(4))
            setBackgroundColor(BG)
        }

        fun navButton(icon: Int, tooltip: String, onClick: () -> Unit): ImageButton {
            return ImageButton(this).apply {
                setImageResource(icon)
                setColorFilter(MUTED)
                background = null
                contentDescription = tooltip
                setPadding(dp(10), dp(10), dp(10), dp(10))
                setOnClickListener { onClick() }
            }
        }

        backButton = navButton(android.R.drawable.ic_media_previous, "Kembali") {
            if (webView.canGoBack()) webView.goBack()
        }
        forwardButton = navButton(android.R.drawable.ic_media_next, "Maju") {
            if (webView.canGoForward()) webView.goForward()
        }
        val reload = navButton(android.R.drawable.ic_menu_rotate, "Muat ulang") {
            webView.reload()
        }
        secondBar.addView(backButton, LinearLayout.LayoutParams(dp(38), dp(38)))
        secondBar.addView(forwardButton, LinearLayout.LayoutParams(dp(38), dp(38)))
        secondBar.addView(reload, LinearLayout.LayoutParams(dp(38), dp(38)))

        val spacer = View(this)
        secondBar.addView(spacer, LinearLayout.LayoutParams(0, 1, 1f))

        captureButton = TextView(this).apply {
            text = "Tangkap (0)"
            textSize = 11.5f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(TEXT)
            gravity = Gravity.CENTER
            background = rounded(SURFACE_ALT, STROKE, 9f)
            setPadding(dp(10), dp(6), dp(10), dp(6))
            setOnClickListener { showCaptureDialog(preselectUrl = null) }
        }
        secondBar.addView(captureButton)

        val pageButton = TextView(this).apply {
            text = "Unduh halaman"
            textSize = 11.5f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(ACCENT)
            gravity = Gravity.CENTER
            background = rounded(SURFACE_ALT, STROKE, 9f)
            setPadding(dp(10), dp(6), dp(10), dp(6))
            setOnClickListener {
                val url = currentPageUrl.ifBlank { webView.url.orEmpty() }
                if (url.startsWith("http")) {
                    val bridge = BrowserBridge.onSendLink
                    if (bridge == null) {
                        toast("Kembali ke aplikasi untuk mengunduh halaman ini.")
                    } else {
                        bridge.invoke(url)
                        finish()
                    }
                } else {
                    toast("Buka halaman dulu sebelum mengunduh.")
                }
            }
        }
        secondBar.addView(
            pageButton,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { marginStart = dp(6) },
        )
        root.addView(secondBar)

        refreshBanner = TextView(this).apply {
            setBackgroundColor(0x33FFB74D)
            setTextColor(WARN)
            textSize = 11.5f
            setPadding(dp(12), dp(7), dp(12), dp(7))
            visibility = View.GONE
        }
        root.addView(
            refreshBanner,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )

        progressBar = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 100
            progressTintList = ColorStateList.valueOf(ACCENT)
        }
        root.addView(
            progressBar,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(3)),
        )

        webView = WebView(this).apply {
            setBackgroundColor(BG)
            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                databaseEnabled = true
                javaScriptCanOpenWindowsAutomatically = false
                setSupportMultipleWindows(false)
                loadWithOverviewMode = true
                useWideViewPort = true
                builtInZoomControls = true
                displayZoomControls = false
                mediaPlaybackRequiresUserGesture = false
                allowFileAccess = false
                allowContentAccess = false
                mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            }
        }
        defaultUserAgent = webView.settings.userAgentString.orEmpty()
        CookieManager.getInstance().apply {
            setAcceptCookie(true)
            setAcceptThirdPartyCookies(webView, true)
        }
        root.addView(
            webView,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f),
        )
        return root
    }

    private fun intercept(request: WebResourceRequest?): WebResourceResponse? {
        if (request == null) return null
        val uri = request.url ?: return null
        val scheme = uri.scheme?.lowercase(Locale.US) ?: return null
        if (scheme != "http" && scheme != "https") return null
        val host = uri.host
        if (!request.isForMainFrame && hostBlocked(host)) {
            val count = blockedCount.incrementAndGet()
            if (count == 1) mainHandler.post { toast("Pemblokir iklan aktif") }
            return WebResourceResponse(
                "text/plain",
                "utf-8",
                ByteArrayInputStream(ByteArray(0)),
            )
        }
        if (!request.isForMainFrame && request.method.equals("GET", ignoreCase = true)) {
            sniffRequest(uri.toString(), request.requestHeaders)
        }
        return null
    }

    private fun sniffRequest(url: String, headers: Map<String, String>) {
        val ext = pathExtension(url)
        if (ext.isEmpty() || !SNIFF_EXTS.contains(ext)) return
        val page = currentPageUrl
        val requestHeaders = LinkedHashMap<String, String>()
        val ua = headers.entries.firstOrNull { it.key.equals("User-Agent", ignoreCase = true) }?.value
            ?: defaultUserAgent
        if (!ua.isNullOrBlank()) requestHeaders["User-Agent"] = ua
        if (page.startsWith("http")) requestHeaders["Referer"] = page
        val cookie = runCatching { CookieManager.getInstance().getCookie(url) }.getOrNull()
        if (!cookie.isNullOrBlank()) requestHeaders["Cookie"] = cookie
        val item = Captured(
            url = url,
            fileName = fileNameFor(url, "", ext),
            mime = EXT_MIME[ext] ?: "*/*",
            size = 0L,
            pageUrl = page,
            headers = requestHeaders,
            explicit = false,
        )
        addCapture(item, force = false)
        scheduleCaptureUi()
    }

    private fun addCapture(item: Captured, force: Boolean) {
        synchronized(captures) {
            val existing = captures[item.url]
            if (existing != null && !force && !existing.explicit) return
            if (existing != null && existing.explicit && !force) return
            captures.remove(item.url)
            // Re-insert so the newest capture is always at the end of the map.
            captures[item.url] = item
        }
    }

    private fun snapshotCaptures(): List<Captured> {
        synchronized(captures) {
            return captures.values.toList().reversed()
        }
    }

    private fun scheduleCaptureUi() {
        if (captureUiScheduled) return
        captureUiScheduled = true
        mainHandler.postDelayed({
            captureUiScheduled = false
            updateCaptureUi()
        }, 250)
    }

    private fun updateCaptureUi() {
        val count = synchronized(captures) { captures.size }
        captureButton.text = "Tangkap ($count)"
        captureButton.setTextColor(if (count > 0) ACCENT else TEXT)
        val armed = !refreshTaskId.isNullOrBlank()
        if (armed) {
            refreshBanner.text =
                "Segarkan tautan: ${refreshTitle.ifBlank { "unduhan" }}. Buka halaman lalu pilih tautan barunya."
            refreshBanner.visibility = View.VISIBLE
        } else {
            refreshBanner.visibility = View.GONE
        }
        updateNavButtons()
    }

    private fun updateNavButtons() {
        if (!::webView.isInitialized) return
        backButton.alpha = if (webView.canGoBack()) 1f else 0.35f
        forwardButton.alpha = if (webView.canGoForward()) 1f else 0.35f
    }

    private fun showCaptureDialog(preselectUrl: String?) {
        val list = snapshotCaptures()
        if (list.isEmpty()) {
            toast("Belum ada tautan yang tertangkap. Putar video atau buka tautan berkasnya.")
            return
        }
        val armed = !refreshTaskId.isNullOrBlank()
        val labels = list.map { item ->
            val host = runCatching { Uri.parse(item.url).host }.getOrNull().orEmpty()
            buildString {
                append(item.fileName)
                append('\n')
                append(host)
                if (item.size > 0) {
                    append(" · ")
                    append(humanBytes(item.size))
                }
                if (!item.explicit) append(" · dipindai")
            }
        }.toTypedArray()
        val checked = BooleanArray(list.size) {
            list[it].url == preselectUrl || (armed && preselectUrl == null && it == 0)
        }
        if (preselectUrl == null && !armed && list.size == 1) checked[0] = true

        AlertDialog.Builder(this)
            .setTitle(if (armed) "Pilih tautan baru" else "Tautan tertangkap")
            .setMultiChoiceItems(labels, checked) { _, which, isChecked -> checked[which] = isChecked }
            .setPositiveButton(if (armed) "Segarkan" else "Unduh") { _, _ ->
                val selected = list.filterIndexed { index, _ -> checked[index] }
                if (selected.isEmpty()) {
                    toast("Pilih minimal satu tautan")
                } else if (armed) {
                    sendCaptures(listOf(selected.first()), refresh = true)
                } else {
                    sendCaptures(selected, refresh = false)
                }
            }
            .setNegativeButton("Tutup", null)
            .show()
    }

    private fun sendCaptures(selected: List<Captured>, refresh: Boolean) {
        val bridge = BrowserBridge.onCapture
        if (bridge == null) {
            toast("Kembali ke aplikasi untuk menambahkan unduhan.")
            return
        }
        var remaining = selected.size
        var succeeded = 0
        for (item in selected) {
            val payload = hashMapOf<String, Any?>(
                "url" to item.url,
                "fileName" to item.fileName,
                "mime" to item.mime,
                "size" to item.size,
                "pageUrl" to item.pageUrl,
                "headers" to item.headers,
            )
            val taskId = refreshTaskId
            if (refresh && !taskId.isNullOrBlank()) payload["refreshTaskId"] = taskId
            bridge.invoke(payload) { ok ->
                runOnUiThread {
                    if (ok) {
                        succeeded++
                        synchronized(captures) { captures.remove(item.url) }
                    }
                    remaining--
                    if (remaining == 0) {
                        updateCaptureUi()
                        if (succeeded > 0) {
                            if (refresh) {
                                toast("Tautan baru diterima. Unduhan dilanjutkan.")
                                setResult(RESULT_OK)
                                finish()
                            } else {
                                toast(
                                    if (selected.size == 1) "Ditambahkan ke antrean unduhan"
                                    else "$succeeded tautan ditambahkan ke antrean",
                                )
                            }
                        } else {
                            toast("Gagal menambahkan ke antrean unduhan")
                        }
                    }
                }
            }
        }
    }

    private fun handleNavigation(uri: Uri?): Boolean {
        if (uri == null) return false
        val scheme = uri.scheme?.lowercase(Locale.US) ?: return false
        if (scheme == "http" || scheme == "https") {
            return hostBlocked(uri.host)
        }
        if (scheme == "intent") {
            runCatching {
                startActivity(Intent.parseUri(uri.toString(), Intent.URI_INTENT_SCHEME))
            }
            return true
        }
        if (scheme == "mailto" || scheme == "tel" || scheme == "sms") {
            runCatching { startActivity(Intent(Intent.ACTION_VIEW, uri)) }
            return true
        }
        return true
    }

    private fun navigateInput(raw: String) {
        val text = raw.trim()
        if (text.isEmpty()) return
        val url = when {
            text.startsWith("http://", ignoreCase = true) ||
                text.startsWith("https://", ignoreCase = true) -> text
            text.contains(" ") || !text.contains(".") -> SEARCH_URL + Uri.encode(text)
            else -> "https://$text"
        }
        addressBar.clearFocus()
        val imm = getSystemService(INPUT_METHOD_SERVICE) as? InputMethodManager
        imm?.hideSoftInputFromWindow(addressBar.windowToken, 0)
        webView.loadUrl(url)
    }

    private fun buildCaptured(
        url: String,
        userAgent: String?,
        contentDisposition: String?,
        mimetype: String?,
        contentLength: Long,
        explicit: Boolean,
    ): Captured {
        val pathExt = pathExtension(url)
        val rawMime = mimetype?.substringBefore(';')?.trim()?.lowercase(Locale.US).orEmpty()
        val cleanMime = if (rawMime == "application/octet-stream" || rawMime == "*/*") "" else rawMime
        val ext = pathExt.ifEmpty { MIME_EXT[cleanMime].orEmpty() }
        val resolvedMime = when {
            cleanMime.isNotEmpty() -> cleanMime
            ext.isNotEmpty() && EXT_MIME.containsKey(ext) -> EXT_MIME[ext]!!
            ext.isNotEmpty() && MIME_EXT.containsValue(ext) ->
                MIME_EXT.entries.firstOrNull { it.value == ext }?.key ?: "*/*"
            else -> "*/*"
        }
        val fromDisposition = fileNameFromDisposition(contentDisposition)
        val fileName = fileNameFor(url, fromDisposition, ext)
        val headers = LinkedHashMap<String, String>()
        val ua = userAgent?.takeIf { it.isNotBlank() } ?: defaultUserAgent
        if (!ua.isNullOrBlank()) headers["User-Agent"] = ua
        if (currentPageUrl.startsWith("http")) headers["Referer"] = currentPageUrl
        val cookie = runCatching { CookieManager.getInstance().getCookie(url) }.getOrNull()
        if (!cookie.isNullOrBlank()) headers["Cookie"] = cookie
        return Captured(
            url = url,
            fileName = fileName,
            mime = resolvedMime,
            size = contentLength.coerceAtLeast(0L),
            pageUrl = currentPageUrl,
            headers = headers,
            explicit = explicit,
        )
    }

    private fun fileNameFor(url: String, preferred: String, ext: String): String {
        val fallback = runCatching {
            val path = Uri.parse(url).path.orEmpty()
            val segment = path.substringAfterLast('/')
            if (segment.isBlank()) "" else URLDecoder.decode(segment, "UTF-8")
        }.getOrDefault("")
        val base = sanitizeFileName(
            listOf(preferred, fallback).firstOrNull { !it.isNullOrBlank() } ?: "berkas",
        )
        return ensureExtension(base, ext.ifEmpty { pathExtension(url) })
    }

    private fun fileNameFromDisposition(disposition: String?): String {
        if (disposition.isNullOrBlank()) return ""
        val star = Regex("filename\\*\\s*=\\s*(?:UTF-8'')?([^;]+)", RegexOption.IGNORE_CASE)
            .find(disposition)?.groupValues?.getOrNull(1)?.trim()?.trim('"')
        if (!star.isNullOrBlank()) {
            val decoded = runCatching { URLDecoder.decode(star, "UTF-8") }.getOrDefault(star)
            if (decoded.isNotBlank()) return decoded
        }
        val plain = Regex("filename\\s*=\\s*\"?([^\";]+)", RegexOption.IGNORE_CASE)
            .find(disposition)?.groupValues?.getOrNull(1)?.trim()?.trim('"')
        return plain.orEmpty()
    }

    private fun pathExtension(url: String): String {
        val clean = url.substringBefore('#').substringBefore('?')
        val name = clean.substringAfterLast('/')
        val dot = name.lastIndexOf('.')
        if (dot <= 0 || dot >= name.length - 1) return ""
        val ext = name.substring(dot + 1).lowercase(Locale.US)
        if (ext.isEmpty() || ext.length > 6 || !ext.all { it.isLetterOrDigit() }) return ""
        return ext
    }

    private fun sanitizeFileName(raw: String): String {
        var name = raw.replace(Regex("[\\\\/:*?\"<>|\\r\\n\\t]"), "_").trim().trim('.')
        if (name.isEmpty()) name = "berkas"
        if (name.length > 110) {
            val dot = name.lastIndexOf('.')
            name = if (dot > 0 && name.length - dot <= 9) {
                name.substring(0, 110 - (name.length - dot)) + name.substring(dot)
            } else {
                name.substring(0, 110)
            }
        }
        return name
    }

    private fun ensureExtension(name: String, ext: String): String {
        if (ext.isBlank()) return name
        return if (name.lowercase(Locale.US).endsWith(".$ext")) name else "$name.$ext"
    }

    private fun loadBlocklist(): Set<String> {
        val result = HashSet<String>()
        runCatching {
            assets.open("adblock_hosts.txt").bufferedReader().useLines { lines ->
                lines.forEach { raw ->
                    val line = raw.trim().lowercase(Locale.US)
                    if (line.isEmpty() || line.startsWith("#")) return@forEach
                    val host = line.removePrefix("0.0.0.0 ").trim().substringBefore(' ')
                    if (host.isNotEmpty()) result.add(host)
                }
            }
        }.onFailure { Log.w(TAG, "blocklist load failed", it) }
        return result
    }

    private fun hostBlocked(host: String?): Boolean {
        if (host.isNullOrBlank() || blockedHosts.isEmpty()) return false
        var current = host.lowercase(Locale.US).trimEnd('.')
        while (current.isNotEmpty()) {
            if (blockedHosts.contains(current)) return true
            val dot = current.indexOf('.')
            if (dot < 0) return false
            current = current.substring(dot + 1)
        }
        return false
    }

    private fun rounded(fill: Int, stroke: Int, radiusDp: Float): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            setColor(fill)
            setStroke(dp(1), stroke)
            cornerRadius = dp(radiusDp.toInt()).toFloat()
        }
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    private fun toast(message: String) {
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show()
    }

    private fun humanBytes(bytes: Long): String {
        if (bytes <= 0) return ""
        val units = arrayOf("B", "KB", "MB", "GB", "TB")
        var value = bytes.toDouble()
        var index = 0
        while (value >= 1024 && index < units.lastIndex) {
            value /= 1024
            index++
        }
        return if (index == 0) "${bytes} B"
        else String.format(Locale.US, "%.1f %s", value, units[index]).replace('.', ',')
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (::webView.isInitialized && webView.canGoBack()) {
            webView.goBack()
        } else {
            super.onBackPressed()
        }
    }

    override fun onPause() {
        super.onPause()
        if (::webView.isInitialized) webView.onPause()
        runCatching { CookieManager.getInstance().flush() }
    }

    override fun onResume() {
        super.onResume()
        if (::webView.isInitialized) webView.onResume()
    }

    override fun onDestroy() {
        mainHandler.removeCallbacksAndMessages(null)
        if (::webView.isInitialized) {
            webView.stopLoading()
            webView.destroy()
        }
        super.onDestroy()
    }

    private val BG = Color.parseColor("#0D0F12")
    private val SURFACE_ALT = Color.parseColor("#202328")
    private val STROKE = Color.parseColor("#2A2E35")
    private val TEXT = Color.parseColor("#E8EAED")
    private val MUTED = Color.parseColor("#9CA3AF")
    private val ACCENT = Color.parseColor("#FF5F4D")
    private val WARN = Color.parseColor("#FFB74D")

    private val EXT_MIME = mapOf(
        "mp4" to "video/mp4",
        "m4v" to "video/mp4",
        "webm" to "video/webm",
        "mkv" to "video/x-matroska",
        "mov" to "video/quicktime",
        "avi" to "video/x-msvideo",
        "3gp" to "video/3gpp",
        "flv" to "video/x-flv",
        "m3u8" to "application/vnd.apple.mpegurl",
        "mpd" to "application/dash+xml",
        "mp3" to "audio/mpeg",
        "m4a" to "audio/mp4",
        "aac" to "audio/aac",
        "flac" to "audio/flac",
        "wav" to "audio/wav",
        "ogg" to "audio/ogg",
        "opus" to "audio/ogg",
        "zip" to "application/zip",
        "rar" to "application/x-rar-compressed",
        "7z" to "application/x-7z-compressed",
        "tar" to "application/x-tar",
        "gz" to "application/gzip",
        "apk" to "application/vnd.android.package-archive",
        "xapk" to "application/octet-stream",
        "pdf" to "application/pdf",
        "epub" to "application/epub+zip",
        "mobi" to "application/x-mobipocket-ebook",
        "iso" to "application/x-iso9660-image",
        "doc" to "application/msword",
        "docx" to "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "xls" to "application/vnd.ms-excel",
        "xlsx" to "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "ppt" to "application/vnd.ms-powerpoint",
        "pptx" to "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        "exe" to "application/octet-stream",
        "msi" to "application/octet-stream",
        "bin" to "application/octet-stream",
        "jpg" to "image/jpeg",
        "jpeg" to "image/jpeg",
        "png" to "image/png",
        "webp" to "image/webp",
        "gif" to "image/gif",
    )

    private val MIME_EXT = mapOf(
        "video/mp4" to "mp4",
        "video/webm" to "webm",
        "video/quicktime" to "mov",
        "video/x-matroska" to "mkv",
        "video/x-msvideo" to "avi",
        "video/3gpp" to "3gp",
        "audio/mpeg" to "mp3",
        "audio/mp4" to "m4a",
        "audio/aac" to "aac",
        "audio/flac" to "flac",
        "audio/wav" to "wav",
        "audio/x-wav" to "wav",
        "audio/ogg" to "ogg",
        "application/pdf" to "pdf",
        "application/zip" to "zip",
        "application/vnd.android.package-archive" to "apk",
        "application/epub+zip" to "epub",
        "image/jpeg" to "jpg",
        "image/png" to "png",
        "image/webp" to "webp",
        "image/gif" to "gif",
    )

    /** Extensions worth sniffing from background resource requests. */
    private val SNIFF_EXTS = setOf(
        "mp4", "m4v", "webm", "mkv", "mov", "avi", "3gp", "flv",
        "m3u8", "mpd",
        "mp3", "m4a", "aac", "flac", "wav", "ogg", "opus",
        "zip", "rar", "7z", "tar", "gz", "apk", "xapk", "pdf", "epub", "mobi", "iso",
        "doc", "docx", "xls", "xlsx", "ppt", "pptx", "exe", "msi",
    )
}
