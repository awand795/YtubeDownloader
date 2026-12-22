package com.ytdlp.yt_downloader

import android.content.Context
import android.net.Uri
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * Resolves TeraBox share links without any third-party server.
 *
 * Listing a public share (name, size, thumbnail, folders) works anonymously.
 * The original file link (`dlink`) is only handed out to sessions that carry a
 * free TeraBox account cookie (`ndus`), so the app stores that cookie from
 * Settings and falls back to a signed 30-second preview stream when it is
 * missing.
 */
object TeraboxResolver {
    private const val TAG = "TeraboxResolver"
    private const val BASE = "https://www.terabox.com"
    private const val UA =
        "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
    private const val SIGN_KEY = "iuuPc64E4Fhn0rTXEzrnbLph0o5qyEEa"
    private const val PREFS = "tubegrab_terabox"
    private const val PREF_COOKIE = "ndus"
    private const val MAX_FILES = 300
    private const val MAX_DEPTH = 4

    fun hasCookie(context: Context): Boolean = ndus(context).isNotEmpty()

    fun ndus(context: Context): String =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(PREF_COOKIE, null)
            ?.trim()
            .orEmpty()

    fun saveCookie(context: Context, raw: String): Boolean {
        val value = normalizeCookie(raw)
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(PREF_COOKIE, value)
            .apply()
        return value.isNotEmpty()
    }

    fun clearCookie(context: Context): Boolean {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .remove(PREF_COOKIE)
            .apply()
        return true
    }

    /** Accepts `ndus=...`, a full cookie string, or the bare cookie value. */
    fun normalizeCookie(raw: String): String {
        val text = raw.trim().trim('"')
        if (text.isEmpty()) return ""
        val match = Regex("(?:^|;\\s*)ndus=([^;]+)", RegexOption.IGNORE_CASE).find(text)
        if (match != null) return match.groupValues[1].trim().trim('"')
        if (text.startsWith("ndus=", ignoreCase = true)) {
            return text.substringAfter('=').trim().trim('"')
        }
        return text
    }

    fun resolve(context: Context, link: String): String {
        val candidates = candidateSurls(link)
        if (candidates.isEmpty()) {
            throw RuntimeException("Tautan TeraBox tidak valid. Tempel tautan berbagi TeraBox.")
        }
        val ndus = ndus(context)
        val http = Http(ndus)

        // 1. Read the share page to get the share identity, file list fallback
        //    and the jsToken the list API expects.
        var page: JSONObject? = null
        var pageError = ""
        for (candidate in candidates) {
            for (pageUrl in pageUrls(candidate)) {
                try {
                    val html = http.get(pageUrl)
                    val state = extractInitialState(html)
                    if (state != null) {
                        page = state
                        break
                    }
                } catch (e: Throwable) {
                    pageError = e.message.orEmpty()
                    Log.w(TAG, "share page failed: $pageUrl (${e.message})")
                }
            }
            if (page != null) break
        }
        val jsToken = http.lastPageJsToken

        val share = page?.optJSONObject("share")
        val shareInfo = share?.optJSONObject("shareInfo")
        val errorMsg = share?.optString("errorMsg").orEmpty()
        if (page != null && shareInfo == null) {
            throw RuntimeException(
                if (errorMsg.isNotBlank()) "TeraBox menolak tautan ini: $errorMsg"
                else "Tautan TeraBox tidak bisa dibaca. Pastikan tautan masih aktif."
            )
        }

        val pageFiles = share?.optJSONArray("fileList")

        // 2. List the share through the API. This also checks password-protected
        //    links and returns `dlink` when a TeraBox cookie is available.
        var rootList: JSONArray? = null
        var rootMeta: JSONObject? = null
        var lastListError = ""
        for (candidate in candidates) {
            try {
                val response = fetchList(http, candidate, jsToken, null)
                val errno = response.optInt("errno", 0)
                if (errno == 0) {
                    rootList = response.optJSONArray("list")
                    rootMeta = response
                    break
                }
                lastListError = describeErrno(errno, response.optString("errmsg"))
                Log.w(TAG, "share/list errno=$errno for $candidate")
            } catch (e: Throwable) {
                lastListError = e.message.orEmpty()
                Log.w(TAG, "share/list failed for $candidate", e)
            }
        }

        if (rootList == null) {
            // Fall back to the file list embedded in the share page (anonymous
            // listing still works there).
            if (pageFiles != null && pageFiles.length() > 0) {
                rootList = pageFiles
            } else {
                val message = when {
                    errorMsg.isNotBlank() -> errorMsg
                    lastListError.isNotBlank() -> lastListError
                    pageError.isNotBlank() -> pageError
                    else -> "Daftar file TeraBox tidak bisa dibaca."
                }
                throw RuntimeException("Gagal membaca tautan TeraBox: $message")
            }
        }

        val surl = shareInfo?.optString("surl")?.takeIf { it.isNotBlank() }
            ?: candidates.getOrElse(1) { candidates.first() }
        val uk = shareInfo?.optString("uk")?.takeIf { it.isNotBlank() }
            ?: rootMeta?.optString("uk").orEmpty()
        val shareId = shareInfo?.optString("shareid")?.takeIf { it.isNotBlank() }
            ?: rootMeta?.optString("share_id").orEmpty()

        val files = ArrayList<JSONObject>()
        var folderCount = 0
        val seen = HashSet<String>()

        fun addFile(item: JSONObject) {
            if (files.size >= MAX_FILES) return
            val fsId = item.optString("fs_id")
            if (fsId.isNotEmpty() && !seen.add(fsId)) return
            val isVideo = item.optString("category") == "1" ||
                VIDEO_EXT.any { item.optString("server_filename").lowercase().endsWith(it) }
            val streamUrl = if (isVideo && uk.isNotEmpty() && shareId.isNotEmpty() && fsId.isNotEmpty()) {
                buildStreamUrl(uk, shareId, fsId)
            } else {
                ""
            }
            val thumbs = item.optJSONObject("thumbs")
            val thumb = thumbs?.optString("url2")?.takeIf { it.isNotBlank() }
                ?: thumbs?.optString("url3")?.takeIf { it.isNotBlank() }
                ?: thumbs?.optString("url1").orEmpty()
            val dlink = item.optString("dlink")
            val headers = JSONObject().apply {
                put("User-Agent", UA)
                put("Referer", "$BASE/")
                if (ndus.isNotEmpty()) put("Cookie", "ndus=$ndus")
            }
            files.add(
                JSONObject().apply {
                    put("fsId", fsId)
                    put("name", item.optString("server_filename").ifBlank { "Berkas" })
                    put("path", item.optString("path"))
                    put("size", item.optString("size", "0").toLongOrNull() ?: item.optLong("size", 0L))
                    put("category", item.optString("category", "6"))
                    put("thumb", thumb)
                    put("dlink", dlink)
                    put("streamUrl", streamUrl)
                    put("duration", item.optInt("duration", 0).takeIf { it > 0 })
                    put("width", item.optInt("width", 0).takeIf { it > 0 })
                    put("height", item.optInt("height", 0).takeIf { it > 0 })
                    put("headers", headers)
                }
            )
        }

        fun walk(items: JSONArray, surlForList: String, depth: Int) {
            for (i in 0 until items.length()) {
                if (files.size >= MAX_FILES) break
                val item = items.optJSONObject(i) ?: continue
                val isDir = item.optString("isdir") == "1" || item.optInt("isdir", 0) == 1
                if (isDir) {
                    folderCount++
                    if (depth >= MAX_DEPTH) continue
                    val path = item.optString("path")
                    try {
                        val child = fetchList(http, surlForList, jsToken, path)
                        val list = child.optJSONArray("list")
                        if (list != null) walk(list, surlForList, depth + 1)
                    } catch (e: Throwable) {
                        Log.w(TAG, "folder list failed for $path", e)
                    }
                } else {
                    addFile(item)
                }
            }
        }

        // Prefer the API list (it carries a fresh dlink with the cookie); fall
        // back to the embedded list if the API list was empty.
        if (rootList != null && rootList.length() > 0) {
            walk(rootList, candidates.first(), 0)
        }
        val pageSurl = shareInfo?.optString("surl").orEmpty()
        if (files.isEmpty() && pageFiles != null && pageFiles.length() > 0 && pageFiles !== rootList) {
            walk(pageFiles, pageSurl.ifBlank { candidates.first() }, 0)
        }

        val titleFromPage = (page?.optString("title").orEmpty()).ifBlank { "" }
        val titleFromList = rootMeta?.optString("title").orEmpty().trimStart('/')
        val title = when {
            titleFromPage.isNotBlank() && !titleFromPage.equals("TeraBox", true) -> titleFromPage
            titleFromList.isNotBlank() -> titleFromList.substringBeforeLast('.', titleFromList)
            files.isNotEmpty() -> files.first().optString("name")
            else -> "Berbagi TeraBox"
        }

        return JSONObject().apply {
            put("title", title)
            put("surl", surl)
            put("uk", uk)
            put("shareId", shareId)
            put("hasCookie", ndus.isNotEmpty())
            put("folderCount", folderCount)
            put("files", JSONArray(files))
        }.toString()
    }

    // ------------------------------------------------------------------ api

    private fun fetchList(http: Http, surl: String, jsToken: String, dir: String?): JSONObject {
        val url = buildString {
            append(BASE).append("/share/list?app_id=250528&web=1&channel=dubox&clienttype=0")
            append("&shorturl=").append(enc(surl))
            append("&page=1&num=1000&by=name&order=asc")
            if (jsToken.isNotBlank()) append("&jsToken=").append(enc(jsToken))
            if (dir == null) append("&root=1") else append("&dir=").append(enc(dir))
        }
        val body = http.get(url, referer = "$BASE/")
        return JSONObject(body)
    }

    private fun describeErrno(errno: Int, errmsg: String): String = when (errno) {
        105 -> "Tautan TeraBox tidak ditemukan atau sudah kedaluwarsa."
        4000020, 400310 -> "TeraBox meminta verifikasi. Impor cookies TeraBox di Pengaturan."
        105110 -> "Tautan TeraBox butuh kata sandi."
        else -> if (errmsg.isNotBlank()) errmsg else "Kode kesalahan TeraBox $errno."
    }

    private fun pageUrls(surl: String): List<String> {
        val slug = if (surl.startsWith("1")) surl else "1$surl"
        return listOf(
            "$BASE/sharing/link?surl=${enc(surl)}",
            "$BASE/s/${enc(slug)}",
        )
    }

    private fun candidateSurls(link: String): List<String> {
        val uri = runCatching { Uri.parse(link.trim()) }.getOrNull() ?: return emptyList()
        val fromQuery = uri.getQueryParameter("surl")?.trim().orEmpty()
        var raw = fromQuery
        if (raw.isEmpty()) {
            val segments = (uri.path ?: "").split('/').filter { it.isNotBlank() }
            val sIndex = segments.indexOfFirst { it.equals("s", ignoreCase = true) }
            raw = when {
                sIndex >= 0 && sIndex + 1 < segments.size -> segments[sIndex + 1]
                segments.isNotEmpty() && segments.first().equals("s", ignoreCase = true) -> segments.last()
                segments.size >= 2 && segments[segments.size - 2].equals("s", ignoreCase = true) ->
                    segments.last()
                else -> ""
            }
        }
        raw = raw.substringBefore('?').substringBefore('#').trim()
        if (raw.isEmpty()) return emptyList()
        // Standard /s/<id> links carry a leading "1" that the list API drops.
        val stripped = if (raw.startsWith("1") && raw.length > 8) raw.substring(1) else raw
        val candidates = LinkedHashSet<String>()
        candidates.add(stripped)
        candidates.add(if (stripped.startsWith("1")) stripped.substring(1) else "1$stripped")
        if (raw != stripped) candidates.add(raw)
        return candidates.toList()
    }

    /** Pulls the JSON object assigned to `window.__INITIAL_STATE__`. */
    private fun extractInitialState(html: String): JSONObject? {
        val marker = "__INITIAL_STATE__="
        val start = html.indexOf(marker)
        if (start < 0) return null
        val jsonStart = start + marker.length
        var depth = 0
        var inString = false
        var escaped = false
        for (i in jsonStart until html.length) {
            val ch = html[i]
            if (inString) {
                if (escaped) escaped = false
                else if (ch == '\\') escaped = true
                else if (ch == '"') inString = false
                continue
            }
            when (ch) {
                '"' -> inString = true
                '{' -> depth++
                '}' -> {
                    depth--
                    if (depth == 0) {
                        return runCatching { JSONObject(html.substring(jsonStart, i + 1)) }.getOrNull()
                    }
                }
            }
        }
        return null
    }

    private fun extractJsToken(html: String): String {
        // The WAP page ships `window.jsToken = fn("<token>")` URL-encoded.
        val encoded = Regex("fn%28%22([0-9A-Fa-f]{20,})%22%29").find(html)
        if (encoded != null) return encoded.groupValues[1]
        val plain = Regex("fn\\(\"([0-9A-Fa-f]{20,})\"\\)").find(html)
        return plain?.groupValues?.get(1).orEmpty()
    }

    private fun buildStreamUrl(uk: String, shareId: String, fid: String): String {
        val timestamp = System.currentTimeMillis() / 1000
        val sign = hmacSha1(SIGN_KEY, "5dubox$timestamp")
        val query = listOf(
            "uk" to uk,
            "shareid" to shareId,
            "type" to "M3U8_FLV_264_480",
            "fid" to fid,
            "sign" to sign,
            "timestamp" to timestamp.toString(),
            "esl" to "1",
            "isplayer" to "1",
            "ehps" to "1",
            "clienttype" to "5",
            "app_id" to "250528",
            "web" to "1",
            "channel" to "dubox",
            "jsToken" to "",
            "share_exp_num" to "a",
            "play_from" to "",
            "short_link" to "",
        ).joinToString("&") { (key, value) -> "$key=${enc(value)}" }
        return "$BASE/share/streaming.m3u8?$query"
    }

    private fun hmacSha1(key: String, message: String): String {
        val mac = Mac.getInstance("HmacSHA1")
        mac.init(SecretKeySpec(key.toByteArray(Charsets.UTF_8), "HmacSHA1"))
        val bytes = mac.doFinal(message.toByteArray(Charsets.UTF_8))
        return bytes.joinToString("") { "%02x".format(it) }
    }

    private fun enc(value: String): String = URLEncoder.encode(value, "UTF-8")

    private val VIDEO_EXT = listOf(
        ".mp4", ".mkv", ".mov", ".webm", ".avi", ".m4v", ".flv", ".ts", ".3gp", ".wmv",
    )

    /** Minimal cookie-aware HTTP helper for the TeraBox endpoints. */
    private class Http(private val ndus: String) {
        private val cookies = LinkedHashMap<String, String>()

        var lastPageJsToken: String = ""
            private set

        fun get(url: String, referer: String = "$BASE/"): String {
            val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = true
                connectTimeout = 15_000
                readTimeout = 25_000
                setRequestProperty("User-Agent", UA)
                setRequestProperty(
                    "Accept",
                    "text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8",
                )
                setRequestProperty("Accept-Language", "en-US,en;q=0.9")
                setRequestProperty("Referer", referer)
                val cookieHeader = cookieHeader()
                if (cookieHeader.isNotEmpty()) setRequestProperty("Cookie", cookieHeader)
            }
            try {
                val code = conn.responseCode
                captureCookies(conn)
                if (code !in 200..299) {
                    val errorBody = runCatching {
                        conn.errorStream?.bufferedReader()?.use { it.readText() }.orEmpty()
                    }.getOrDefault("")
                    throw RuntimeException("HTTP $code ${errorBody.take(120)}".trim())
                }
                val body = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
                if (body.contains("jsToken") || body.contains("__INITIAL_STATE__")) {
                    val token = extractJsToken(body)
                    if (token.isNotBlank()) lastPageJsToken = token
                }
                return body
            } finally {
                conn.disconnect()
            }
        }

        private fun cookieHeader(): String {
            val merged = LinkedHashMap<String, String>()
            merged.putAll(cookies)
            if (ndus.isNotEmpty()) merged["ndus"] = ndus
            return merged.entries.joinToString("; ") { "${it.key}=${it.value}" }
        }

        private fun captureCookies(conn: HttpURLConnection) {
            val fields = conn.headerFields ?: return
            for ((name, values) in fields) {
                if (!name.equals("Set-Cookie", ignoreCase = true)) continue
                for (value in values ?: continue) {
                    val pair = value.substringBefore(';')
                    val eq = pair.indexOf('=')
                    if (eq <= 0) continue
                    val key = pair.substring(0, eq).trim()
                    var cookieValue = pair.substring(eq + 1).trim()
                    if (cookieValue.length >= 2 && cookieValue.startsWith("\"") && cookieValue.endsWith("\"")) {
                        cookieValue = cookieValue.substring(1, cookieValue.length - 1)
                    }
                    if (key.isNotEmpty()) cookies[key] = cookieValue
                }
            }
        }
    }
}
