package com.ytdlp.yt_downloader

import android.content.Context
import android.net.Uri
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.math.BigInteger
import java.net.HttpURLConnection
import java.net.URL

/**
 * Reads the photo slides of an Instagram post (a single image or the image
 * entries of a carousel). Instagram only serves post media to a signed-in
 * session, so the app's imported cookies.txt is required.
 *
 * Videos still go through yt-dlp; this resolver only returns still images.
 */
object InstagramPhotos {
    private const val TAG = "InstagramPhotos"
    private const val UA =
        "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
    private const val ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

    fun resolve(context: Context, link: String): String {
        val shortcode = shortcodeOf(link)
            ?: throw RuntimeException("Tautan Instagram tidak dikenali. Salin ulang tautan postingan.")
        val mediaId = mediaId(shortcode)
        val cookieHeader = instagramCookies(ServiceCookies.readPlaintext(context))
        if (cookieHeader.isEmpty()) {
            throw RuntimeException(
                "Foto Instagram membutuhkan cookies akun. Impor cookies.txt di " +
                    "Pengaturan → Cookies layanan, lalu coba lagi."
            )
        }
        val endpoints = listOf(
            "https://www.instagram.com/api/v1/media/$mediaId/info/",
            "https://i.instagram.com/api/v1/media/$mediaId/info/",
        )
        var lastError = ""
        for (endpoint in endpoints) {
            try {
                val body = get(endpoint, cookieHeader)
                val json = JSONObject(body)
                val items = json.optJSONArray("items")
                if (items == null || items.length() == 0) {
                    lastError = "Instagram tidak mengembalikan media."
                    continue
                }
                val item = items.optJSONObject(0) ?: continue
                val result = parseItem(item, shortcode)
                if (result != null) return result.toString()
                lastError = "Postingan ini tidak berisi foto."
            } catch (e: Throwable) {
                lastError = e.message.orEmpty()
                Log.w(TAG, "media info failed: $endpoint (${e.message})")
            }
        }
        throw RuntimeException(
            "Foto Instagram tidak bisa dibaca" +
                (if (lastError.isNotBlank()) " ($lastError)" else "") +
                ". Pastikan cookies Instagram masih valid di Pengaturan → Cookies layanan."
        )
    }

    private fun parseItem(item: JSONObject, shortcode: String): JSONObject? {
        val photos = ArrayList<JSONObject>()
        val headers = JSONObject().apply {
            put("User-Agent", UA)
            put("Referer", "https://www.instagram.com/")
        }
        val carousel = item.optJSONArray("carousel_media")
        if (carousel != null && carousel.length() > 0) {
            for (i in 0 until carousel.length()) {
                val slide = carousel.optJSONObject(i) ?: continue
                if (!isPhotoSlide(slide)) continue
                val photo = pickImage(slide.optJSONObject("image_versions2")?.optJSONArray("candidates"))
                    ?: continue
                photos.add(
                    JSONObject().apply {
                        put("index", i + 1)
                        put("url", photo.get("url"))
                        put("ext", photo.get("ext"))
                        put("width", photo.get("width"))
                        put("height", photo.get("height"))
                        put("headers", headers)
                    },
                )
            }
        } else if (isPhotoSlide(item)) {
            val photo = pickImage(item.optJSONObject("image_versions2")?.optJSONArray("candidates"))
            if (photo != null) {
                photos.add(
                    JSONObject().apply {
                        put("index", 1)
                        put("url", photo.get("url"))
                        put("ext", photo.get("ext"))
                        put("width", photo.get("width"))
                        put("height", photo.get("height"))
                        put("headers", headers)
                    },
                )
            }
        }
        if (photos.isEmpty()) return null

        val user = item.optJSONObject("user")
        val username = user?.optString("username").orEmpty()
        val fullName = user?.optString("full_name").orEmpty()
        val caption = item.optJSONObject("caption")?.optString("text").orEmpty().trim()
        val first = photos.first()
        val title = when {
            caption.isNotEmpty() -> caption.lineSequence().first().trim().take(90)
            username.isNotEmpty() -> "Postingan @$username"
            else -> "Foto Instagram"
        }
        val thumbnail = (item.optString("thumbnail_url").ifBlank { first.optString("url") })
        return JSONObject().apply {
            put("id", shortcode)
            put("title", title)
            put("uploader", fullName.ifBlank { username.ifBlank { "Instagram" } })
            put("thumbnail", thumbnail)
            put("description", caption)
            put("photos", JSONArray(photos))
        }
    }

    /** A slide is a photo when it has image candidates and no video stream. */
    private fun isPhotoSlide(slide: JSONObject): Boolean {
        val versions = slide.optJSONArray("video_versions")
        if (slide.optInt("media_type", 0) == 2) return false
        if (versions != null && versions.length() > 0) return false
        return slide.optJSONObject("image_versions2") != null
    }

    private fun pickImage(candidates: JSONArray?): JSONObject? {
        if (candidates == null || candidates.length() == 0) return null
        var bestUrl = ""
        var bestWidth = -1
        var bestHeight = 0
        for (i in 0 until candidates.length()) {
            val candidate = candidates.optJSONObject(i) ?: continue
            val url = candidate.optString("url").trim()
            if (url.isEmpty()) continue
            val width = candidate.optInt("width", 0)
            if (width > bestWidth) {
                bestWidth = width
                bestHeight = candidate.optInt("height", 0)
                bestUrl = url
            }
        }
        if (bestUrl.isEmpty()) return null
        val ext = extensionOf(bestUrl)
        if (ext !in setOf("jpg", "jpeg", "png", "webp")) return null
        return JSONObject().apply {
            put("url", bestUrl)
            put("ext", if (ext == "jpeg") "jpg" else ext)
            put("width", bestWidth.coerceAtLeast(0))
            put("height", bestHeight.coerceAtLeast(0))
        }
    }

    private fun extensionOf(url: String): String {
        val path = url.substringBefore('?').substringBefore('#')
        val name = path.substringAfterLast('/')
        val dot = name.lastIndexOf('.')
        if (dot <= 0 || dot == name.length - 1) return "jpg"
        return name.substring(dot + 1).lowercase()
    }

    private fun shortcodeOf(link: String): String? {
        val uri = runCatching { Uri.parse(link.trim()) }.getOrNull() ?: return null
        val segments = (uri.path ?: "").split('/').filter { it.isNotBlank() }
        val kinds = setOf("p", "reel", "reels", "tv")
        val index = segments.indexOfFirst { it.lowercase() in kinds }
        val code = when {
            index >= 0 && index + 1 < segments.size -> segments[index + 1]
            segments.isNotEmpty() -> segments.last()
            else -> ""
        }
        val clean = code.substringBefore('?').substringBefore('#').trim()
        return clean.ifEmpty { null }
    }

    /** Instagram shortcodes are base64 of the numeric media id. */
    private fun mediaId(shortcode: String): String {
        var value = BigInteger.ZERO
        for (ch in shortcode) {
            val digit = ALPHABET.indexOf(ch)
            if (digit < 0) {
                throw RuntimeException("Tautan Instagram tidak valid.")
            }
            value = value.multiply(BigInteger.valueOf(64)).add(BigInteger.valueOf(digit.toLong()))
        }
        return value.toString()
    }

    private fun instagramCookies(text: String): String {
        val now = System.currentTimeMillis() / 1000
        val cookies = LinkedHashMap<String, String>()
        for (raw in text.lines()) {
            val line = raw.trim()
            if (line.isEmpty() || line.startsWith("#")) continue
            val fields = line.split('\t')
            if (fields.size < 7) continue
            val domain = fields[0].removePrefix(".").lowercase()
            if (!(domain == "instagram.com" || domain.endsWith(".instagram.com") ||
                    domain == "instagr.am" || domain.endsWith(".instagr.am"))
            ) continue
            val expiry = fields[4].trim().toLongOrNull() ?: 0L
            if (expiry > 0 && expiry < now) continue
            val name = fields[5].trim()
            val value = fields[6].trim()
            if (name.isEmpty() || value.isEmpty()) continue
            cookies[name] = value
        }
        return cookies.entries.joinToString("; ") { "${it.key}=${it.value}" }
    }

    private fun get(url: String, cookieHeader: String): String {
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            instanceFollowRedirects = true
            connectTimeout = 15_000
            readTimeout = 25_000
            setRequestProperty("User-Agent", UA)
            setRequestProperty("Accept", "*/*")
            setRequestProperty("Accept-Language", "en-US,en;q=0.9")
            setRequestProperty("X-IG-App-ID", "936619743392459")
            setRequestProperty("X-ASBD-ID", "198387")
            setRequestProperty("X-IG-WWW-Claim", "0")
            setRequestProperty("X-Requested-With", "XMLHttpRequest")
            setRequestProperty("Referer", "https://www.instagram.com/")
            setRequestProperty("Cookie", cookieHeader)
        }
        try {
            val code = conn.responseCode
            if (code !in 200..299) {
                val error = runCatching {
                    conn.errorStream?.bufferedReader()?.use { it.readText() }.orEmpty()
                }.getOrDefault("")
                throw RuntimeException("HTTP $code ${error.take(100)}".trim())
            }
            return conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
        } finally {
            conn.disconnect()
        }
    }
}
