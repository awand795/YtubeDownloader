package com.ytdlp.yt_downloader

import android.content.Context
import android.net.Uri
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLDecoder
import java.net.URLEncoder
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * Resolves TeraBox share links without any third-party server.
 *
 * Listing a public share (name, size, thumbnail, folders) works anonymously.
 * The original file link (`dlink`) is only handed out when the request carries
 * the signed share metadata (`sign`, `timestamp`, `shareid`, `uk`, `sekey`) and
 * a logged-in session cookie (`ndus`). When the listing omits a `dlink`, the
 * share/download endpoint is asked to mint one; a signed 30-second preview
 * stream is still built for videos as a last resort.
 */
object TeraboxResolver {
    private const val TAG = "TeraboxResolver"
    private const val BASE = "https://www.terabox.com"
    private const val DATA_BASE = "https://data.terabox.com"
    private const val UA =
        "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
    private const val SIGN_KEY = "iuuPc64E4Fhn0rTXEzrnbLph0o5qyEEa"
    private const val PREFS = "tubegrab_terabox"
    private const val PREF_COOKIE = "cookie"
    private const val PREF_LEGACY_COOKIE = "ndus"
    private const val MAX_FILES = 300
    private const val MAX_DEPTH = 4

    /** TeraBox errnos meaning the jsToken/sign values are stale. */
    private val TOKEN_REFRESH_ERRNOS = setOf(4000020, 400141, 460020, -6)
    private val COOKIE_NAME = Regex("[A-Za-z0-9_\\-.]{1,40}")

    fun hasCookie(context: Context): Boolean = ndus(context).isNotEmpty()

    /** The stored `ndus` token (used by callers that only need the account key). */
    fun ndus(context: Context): String = parseCookieJar(storedCookieRaw(context))["ndus"].orEmpty()

    /** The full Cookie header value stored for TeraBox requests. */
    fun cookieHeader(context: Context): String =
        serializeCookies(parseCookieJar(storedCookieRaw(context)))

    fun saveCookie(context: Context, raw: String): Boolean {
        val jar = parseCookieJar(raw)
        if (jar["ndus"].orEmpty().isEmpty()) return false
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(PREF_COOKIE, SecretStore.encrypt(serializeCookies(jar)))
            .remove(PREF_LEGACY_COOKIE)
            .apply()
        return true
    }

    fun clearCookie(context: Context): Boolean {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .remove(PREF_COOKIE)
            .remove(PREF_LEGACY_COOKIE)
            .apply()
        return true
    }

    private fun storedCookieRaw(context: Context): String {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val stored = prefs.getString(PREF_COOKIE, null)
        if (!stored.isNullOrBlank()) return SecretStore.decrypt(stored)
        return prefs.getString(PREF_LEGACY_COOKIE, null).orEmpty()
    }

    /**
     * Accepts a bare `ndus` token, `ndus=...`, a full `k=v; k=v` Cookie header
     * (optionally prefixed with `Cookie:`), a JSON object or a Netscape-style
     * cookies.txt export. Every cookie is kept because TeraBox may also check
     * session cookies such as `TSID`, `csrfToken` or `bdstoken`.
     */
    fun parseCookieJar(raw: String): LinkedHashMap<String, String> {
        val jar = LinkedHashMap<String, String>()
        var text = raw.trim().trim('"')
        if (text.isEmpty()) return jar
        if (text.startsWith("Cookie:", ignoreCase = true)) {
            text = text.substringAfter(':').trim()
        }
        if (text.startsWith("{") && text.endsWith("}")) {
            try {
                val json = JSONObject(text)
                val keys = json.keys()
                while (keys.hasNext()) {
                    val key = keys.next().trim()
                    val value = json.opt(key)
                    if (key.isEmpty() || value == null || value == JSONObject.NULL) continue
                    val rendered = value.toString().trim().trim('"')
                    if (rendered.isNotEmpty()) jar[key] = rendered
                }
                if (jar.isNotEmpty()) return jar
            } catch (_: Throwable) {
                // Fall through to the key=value parser.
            }
        }
        if (text.contains('\t') || text.contains('\n')) {
            val fromFile = LinkedHashMap<String, String>()
            for (line in text.lines()) {
                val clean = line.trim()
                if (clean.isEmpty() || clean.startsWith("#")) continue
                val fields = clean.split('\t')
                if (fields.size < 7) continue
                val name = fields[5].trim()
                val value = fields[6].trim()
                if (name.isNotEmpty()) fromFile[name] = value
            }
            if (fromFile.isNotEmpty()) return fromFile
        }
        for (part in text.split(';')) {
            val piece = part.trim()
            if (piece.isEmpty()) continue
            val eq = piece.indexOf('=')
            if (eq <= 0) continue
            val key = piece.substring(0, eq).trim()
            val value = piece.substring(eq + 1).trim().trim('"')
            if (COOKIE_NAME.matches(key)) jar[key] = value
        }
        if (jar.isNotEmpty() && !jar.containsKey("ndus")) {
            // A bare ndus token may contain '=' (base64 padding) or '%' escapes.
            // When the text before the first '=' is not a cookie name, keep the
            // whole pasted value as ndus.
            val firstEq = text.indexOf('=')
            val before = if (firstEq > 0) text.substring(0, firstEq).trim() else text
            if (!COOKIE_NAME.matches(before)) {
                jar.clear()
                jar["ndus"] = text
            }
        }
        if (jar.isEmpty() && text.isNotEmpty()) jar["ndus"] = text
        return jar
    }

    private fun serializeCookies(jar: Map<String, String>): String =
        jar.entries.joinToString("; ") { "${it.key}=${it.value}" }

    fun resolve(context: Context, link: String): String {
        val candidates = candidateSurls(link)
        if (candidates.isEmpty()) {
            throw RuntimeException("Tautan TeraBox tidak valid. Tempel tautan berbagi TeraBox.")
        }
        val http = Http(parseCookieJar(storedCookieRaw(context)))
        val meta = ShareMeta()

        // 1. Open the main page first for a fresh jsToken + session cookies.
        primeSession(http)
        meta.jsToken = http.lastPageJsToken

        // 2. Read the share page: title, embedded file list fallback and the
        //    signed share metadata (sign/timestamp/shareid/uk/sekey/randsk).
        var page: JSONObject? = null
        var pageError = ""
        for (candidate in candidates) {
            for (pageUrl in pageUrls(candidate)) {
                try {
                    val html = http.get(pageUrl)
                    val token = extractJsToken(html)
                    if (token.isNotBlank()) {
                        http.lastPageJsToken = token
                        meta.jsToken = token
                    }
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

        val share = page?.optJSONObject("share")
        val shareInfo = share?.optJSONObject("shareInfo")
        val errorMsg = share?.optString("errorMsg").orEmpty()
        if (page != null && shareInfo == null) {
            throw RuntimeException(
                if (errorMsg.isNotBlank()) "TeraBox menolak tautan ini: $errorMsg"
                else "Tautan TeraBox tidak bisa dibaca. Pastikan tautan masih aktif."
            )
        }
        meta.mergeFrom(shareInfo)
        val pageFiles = share?.optJSONArray("fileList")
        val titleFromPage = share?.optString("title").orEmpty().ifBlank { meta.title }

        // 3. Ask shorturlinfo for signing values when the page omitted them.
        if (meta.sign.isBlank() || meta.shareId.isBlank() || meta.uk.isBlank()) {
            for (candidate in candidates) {
                val info = fetchShortInfo(http, candidate, meta.jsToken) ?: continue
                if (info.optInt("errno", 0) != 0) continue
                meta.mergeFrom(info)
                if (meta.surl.isBlank()) meta.surl = candidate
                if (meta.sign.isNotBlank() && meta.shareId.isNotBlank() && meta.uk.isNotBlank()) break
            }
        }
        if (meta.jsToken.isBlank()) meta.jsToken = http.lastPageJsToken
        if (meta.randsk.isNotBlank()) applyTsid(http, meta.randsk)

        // 4. Signed file listing. TeraBox normally returns `dlink` here once it
        //    trusts the session + signature; anonymous lists still return names.
        var rootList: JSONArray? = null
        var rootMeta: JSONObject? = null
        var lastListError = ""
        var usedSurl = ""
        for (candidate in candidates) {
            var attempt = 0
            while (attempt < 2) {
                attempt++
                try {
                    val response = fetchList(http, candidate, meta, meta.jsToken, null)
                    val errno = response.optInt("errno", 0)
                    if (errno == 0) {
                        rootList = response.optJSONArray("list") ?: JSONArray()
                        rootMeta = response
                        usedSurl = candidate
                        if (meta.surl.isBlank()) meta.surl = candidate
                        break
                    }
                    if (errno in TOKEN_REFRESH_ERRNOS && attempt == 1) {
                        // Stale jsToken/sign: refresh the session and share
                        // metadata once, then list again.
                        primeSession(http)
                        meta.jsToken = http.lastPageJsToken.ifBlank { meta.jsToken }
                        for (pageUrl in pageUrls(candidate)) {
                            try {
                                val again = extractInitialState(http.get(pageUrl))
                                meta.mergeFrom(again?.optJSONObject("share")?.optJSONObject("shareInfo"))
                                if (meta.randsk.isNotBlank()) applyTsid(http, meta.randsk)
                                if (again != null) break
                            } catch (_: Throwable) {
                            }
                        }
                        continue
                    }
                    lastListError = describeErrno(errno, response.optString("errmsg"))
                    Log.w(TAG, "share/list errno=$errno for $candidate")
                    break
                } catch (e: Throwable) {
                    lastListError = e.message.orEmpty()
                    Log.w(TAG, "share/list failed for $candidate", e)
                    break
                }
            }
            if (rootList != null) break
        }

        meta.mergeFrom(rootMeta)
        if (meta.shareId.isBlank()) {
            rootMeta?.optString("share_id")?.takeIf { it.isNotBlank() }?.let { meta.shareId = it }
        }

        // Fall back to the file list embedded in the share page when the API
        // listing failed or came back empty.
        if ((rootList == null || rootList.length() == 0) &&
            pageFiles != null && pageFiles.length() > 0 && pageFiles !== rootList
        ) {
            rootList = pageFiles
        }
        if (rootList == null) {
            val message = when {
                errorMsg.isNotBlank() -> errorMsg
                lastListError.isNotBlank() -> lastListError
                pageError.isNotBlank() -> pageError
                else -> "Daftar file TeraBox tidak bisa dibaca."
            }
            throw RuntimeException("Gagal membaca tautan TeraBox: $message")
        }

        val listSurl = usedSurl.ifBlank { meta.surl }.ifBlank { candidates.first() }
        val files = ArrayList<JSONObject>()
        var folderCount = 0
        val seen = HashSet<String>()

        fun addFile(item: JSONObject) {
            if (files.size >= MAX_FILES) return
            val fsId = item.optString("fs_id")
            if (fsId.isNotEmpty() && !seen.add(fsId)) return
            val isVideo = item.optString("category") == "1" ||
                VIDEO_EXT.any { item.optString("server_filename").lowercase().endsWith(it) }
            val streamUrl = if (isVideo && meta.uk.isNotBlank() && meta.shareId.isNotBlank() && fsId.isNotBlank()) {
                buildStreamUrl(meta.uk, meta.shareId, fsId)
            } else {
                ""
            }
            var dlink = textOf(item, "dlink").orEmpty()
            if (dlink.isBlank() && fsId.isNotBlank() && http.hasAuth() && meta.hasSigning) {
                dlink = acquireDlink(http, meta, fsId, meta.jsToken)
            }
            val thumbs = item.optJSONObject("thumbs")
            val thumb = thumbs?.optString("url2")?.takeIf { it.isNotBlank() }
                ?: thumbs?.optString("url3")?.takeIf { it.isNotBlank() }
                ?: thumbs?.optString("url1").orEmpty()
            val headers = JSONObject().apply {
                put("User-Agent", UA)
                put("Referer", "$BASE/")
                val cookie = http.cookieHeader()
                if (cookie.isNotBlank()) put("Cookie", cookie)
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

        fun walk(items: JSONArray, walkSurl: String, depth: Int) {
            for (i in 0 until items.length()) {
                if (files.size >= MAX_FILES) break
                val item = items.optJSONObject(i) ?: continue
                val isDir = item.optString("isdir") == "1" || item.optInt("isdir", 0) == 1
                if (isDir) {
                    folderCount++
                    if (depth >= MAX_DEPTH) continue
                    val path = item.optString("path")
                    try {
                        var child = fetchList(http, walkSurl, meta, meta.jsToken, path)
                        if (child.optInt("errno", 0) in TOKEN_REFRESH_ERRNOS) {
                            primeSession(http)
                            meta.jsToken = http.lastPageJsToken.ifBlank { meta.jsToken }
                            child = fetchList(http, walkSurl, meta, meta.jsToken, path)
                        }
                        val list = child.optJSONArray("list")
                        if (child.optInt("errno", 0) == 0 && list != null) walk(list, walkSurl, depth + 1)
                    } catch (e: Throwable) {
                        Log.w(TAG, "folder list failed for $path", e)
                    }
                } else {
                    addFile(item)
                }
            }
        }

        if (rootList.length() > 0) {
            walk(rootList, listSurl, 0)
            // Slides/docs sometimes only appear under the page's own surl.
            val pageSurl = shareInfo?.optString("surl").orEmpty()
            if (files.isEmpty() && pageFiles != null && pageFiles.length() > 0 &&
                pageFiles !== rootList && pageSurl.isNotBlank()
            ) {
                walk(pageFiles, pageSurl, 0)
            }
        }

        val titleFromList = rootMeta?.optString("title").orEmpty().trimStart('/')
        val title = when {
            titleFromPage.isNotBlank() && !titleFromPage.equals("TeraBox", true) &&
                titleFromPage != "null" -> titleFromPage
            titleFromList.isNotBlank() -> titleFromList.substringBeforeLast('.', titleFromList)
            files.isNotEmpty() -> files.first().optString("name")
            else -> "Berbagi TeraBox"
        }
        val resolvedSurl = meta.surl.ifBlank { shareInfo?.optString("surl").orEmpty() }
            .ifBlank { candidates.getOrElse(1) { candidates.first() } }

        return JSONObject().apply {
            put("title", title)
            put("surl", resolvedSurl)
            put("uk", meta.uk)
            put("shareId", meta.shareId)
            put("hasCookie", http.hasAuth())
            put("folderCount", folderCount)
            put("files", JSONArray(files))
        }.toString()
    }

    // ------------------------------------------------------------------ api

    private fun primeSession(http: Http) {
        try {
            val body = http.get("$BASE/main", referer = "$BASE/")
            val token = extractJsToken(body)
            if (token.isNotBlank()) http.lastPageJsToken = token
        } catch (e: Throwable) {
            Log.w(TAG, "main page failed: ${e.message}")
        }
    }

    private fun applyTsid(http: Http, randsk: String) {
        val value = try {
            URLDecoder.decode(randsk, "UTF-8")
        } catch (_: Throwable) {
            randsk
        }
        if (value.isNotBlank()) http.putCookie("TSID", value)
    }

    private fun fetchShortInfo(http: Http, surl: String, jsToken: String): JSONObject? {
        val url = buildString {
            append(BASE).append("/api/shorturlinfo?app_id=250528&web=1&channel=dubox&clienttype=0")
            append("&shorturl=").append(enc(surl))
            append("&root=1")
            if (jsToken.isNotBlank()) append("&jsToken=").append(enc(jsToken))
        }
        return try {
            JSONObject(http.get(url, referer = "$BASE/"))
        } catch (e: Throwable) {
            Log.w(TAG, "shorturlinfo failed: ${e.message}")
            null
        }
    }

    private fun fetchList(
        http: Http,
        surl: String,
        meta: ShareMeta,
        jsToken: String,
        dir: String?,
    ): JSONObject {
        val url = buildString {
            append(BASE).append("/share/list?app_id=250528&web=1&channel=dubox&clienttype=0")
            append("&shorturl=").append(enc(surl))
            append("&page=1&num=1000&by=name&order=asc")
            // Signed metadata is what makes TeraBox include real `dlink`s.
            if (meta.sign.isNotBlank()) append("&sign=").append(enc(meta.sign))
            if (meta.timestamp.isNotBlank()) append("&timestamp=").append(enc(meta.timestamp))
            if (meta.shareId.isNotBlank()) append("&shareid=").append(enc(meta.shareId))
            if (meta.uk.isNotBlank()) append("&uk=").append(enc(meta.uk))
            if (meta.sekey.isNotBlank()) append("&sekey=").append(enc(meta.sekey))
            if (jsToken.isNotBlank()) append("&jsToken=").append(enc(jsToken))
            if (dir == null) append("&root=1") else append("&dir=").append(enc(dir))
        }
        return JSONObject(http.get(url, referer = "$BASE/"))
    }

    /** Mints a fresh signed `dlink` for one file when the listing omitted it. */
    private fun acquireDlink(
        http: Http,
        meta: ShareMeta,
        fsId: String,
        jsToken: String,
    ): String {
        if (!meta.hasSigning || fsId.isBlank()) return ""
        val params = ArrayList<Pair<String, String>>().apply {
            add("app_id" to "250528")
            add("web" to "1")
            add("channel" to "dubox")
            add("clienttype" to "0")
            add("uk" to meta.uk)
            add("sign" to meta.sign)
            add("timestamp" to meta.timestamp)
            add("shareid" to meta.shareId)
            add("primaryid" to meta.shareId)
            add("product" to "share")
            add("nozip" to "0")
            add("fid_list" to "[$fsId]")
            if (jsToken.isNotBlank()) add("jsToken" to jsToken)
            if (meta.sekey.isNotBlank()) add("sekey" to meta.sekey)
        }
        val urls = listOf(
            "$BASE/share/download?${query(params)}",
            "$DATA_BASE/rest/2.0/share/download?${query(params + ("method" to "locatedownload"))}",
        )
        for (url in urls) {
            try {
                val body = http.get(url, referer = "$BASE/")
                val dlink = findDlink(JSONObject(body))
                if (dlink.isNotBlank()) return dlink
            } catch (e: Throwable) {
                Log.w(TAG, "download link request failed: ${e.message}")
            }
        }
        return ""
    }

    private fun query(params: List<Pair<String, String>>): String =
        params.joinToString("&") { (key, value) -> "${enc(key)}=${enc(value)}" }

    /** Finds the first non-empty `dlink` anywhere in a JSON response. */
    private fun findDlink(value: Any?, depth: Int = 0): String {
        if (depth > 6) return ""
        when (value) {
            is JSONObject -> {
                val direct = textOf(value, "dlink")
                if (direct != null && direct.isNotBlank()) return direct
                val keys = value.keys()
                while (keys.hasNext()) {
                    val found = findDlink(value.opt(keys.next()), depth + 1)
                    if (found.isNotBlank()) return found
                }
            }
            is JSONArray -> {
                for (i in 0 until value.length()) {
                    val found = findDlink(value.opt(i), depth + 1)
                    if (found.isNotBlank()) return found
                }
            }
        }
        return ""
    }

    private fun textOf(source: JSONObject, key: String): String? {
        val value = source.opt(key) ?: return null
        if (value == JSONObject.NULL || value == "null") return null
        val rendered = value.toString().trim()
        return rendered.takeIf { it.isNotEmpty() && it != "null" }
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
        val patterns = listOf(
            Regex("fn%28%22([^%\"&]{16,})%22%29"),
            Regex("fn\\(\"([^\"]{16,})\"\\)"),
            Regex("\"jsToken\"\\s*:\\s*\"([^\"]{16,})\""),
            Regex("jsToken\\s*[:=]\\s*[\"']([^\"']{16,})[\"']"),
        )
        for (pattern in patterns) {
            val match = pattern.find(html) ?: continue
            val token = match.groupValues[1].trim()
            if (token.isNotEmpty()) return token
        }
        return ""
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

    private class ShareMeta {
        var surl = ""
        var shareId = ""
        var uk = ""
        var sign = ""
        var timestamp = ""
        var sekey = ""
        var randsk = ""
        var title = ""
        var jsToken = ""

        val hasSigning: Boolean
            get() = shareId.isNotBlank() && uk.isNotBlank() &&
                sign.isNotBlank() && timestamp.isNotBlank()

        fun mergeFrom(source: JSONObject?) {
            if (source == null) return
            textOf(source, "surl")?.let { surl = it }
            (textOf(source, "shareid") ?: textOf(source, "shareId")
                ?: textOf(source, "share_id"))?.let { shareId = it }
            textOf(source, "uk")?.let { uk = it }
            textOf(source, "sign")?.let { sign = it }
            textOf(source, "timestamp")?.let { timestamp = it }
            textOf(source, "sekey")?.let { sekey = it }
            textOf(source, "randsk")?.let { randsk = it }
            textOf(source, "title")?.let { title = it }
            textOf(source, "jsToken")?.let { jsToken = it }
        }
    }

    /** Minimal cookie-aware HTTP helper for the TeraBox endpoints. */
    private class Http(initialCookies: Map<String, String>) {
        private val cookies = LinkedHashMap<String, String>()

        init {
            cookies.putAll(initialCookies)
        }

        var lastPageJsToken: String = ""

        fun hasAuth(): Boolean = cookies["ndus"].orEmpty().isNotBlank()

        fun putCookie(name: String, value: String) {
            if (name.isNotBlank() && value.isNotBlank()) cookies[name] = value
        }

        fun cookieHeader(): String =
            cookies.entries.joinToString("; ") { "${it.key}=${it.value}" }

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
