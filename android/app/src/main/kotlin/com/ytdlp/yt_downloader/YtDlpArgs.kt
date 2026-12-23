package com.ytdlp.yt_downloader

import java.io.File

/**
 * Shared yt-dlp extractor flags for YouTube.
 *
 * With the default client order yt-dlp first asks the `tv_samsung` client,
 * which forces it to download and run YouTube's player JavaScript (signature
 * and n challenges) before it can list formats, then asks `visionos` for the
 * same video anyway and fetches the HLS/DASH manifests whose formats duplicate
 * the HTTPS ones we download. On a phone that makes paste-link and search
 * analysis take many seconds and sometimes hit the timeout.
 *
 * Excluding `tv_samsung` leaves the `visionos` client, which needs no player
 * JavaScript and no PO token, and `skip=hls,dash` drops the duplicate manifest
 * probe. Both analysis and download send the same value so the format picked
 * on the result screen is still available when the download starts.
 *
 * When the cookies file holds a signed-in YouTube session (LOGIN_INFO plus a
 * SAPISID cookie), yt-dlp switches to cookie-capable clients (`web_embedded`,
 * `web`, ...) and drops `visionos` because it does not send cookies. Those
 * remaining clients need a PO token we cannot provide, so the fast flags are
 * left out and the default behaviour is kept.
 */
object YtDlpArgs {
    const val YOUTUBE_FAST = "youtube:player_client=default,-tv_samsung;skip=hls,dash"

    /** True when [cookies] is a Netscape cookie file with a YouTube login. */
    fun hasYoutubeAuthCookies(cookies: File): Boolean {
        if (!cookies.isFile) return false
        val text = runCatching { cookies.readText() }.getOrNull() ?: return false
        var loginInfo = false
        var sid = false
        for (raw in text.lineSequence()) {
            val line = raw.trim()
            if (line.isEmpty() || line.startsWith("#")) continue
            // Netscape format: domain, flag, path, secure, expiry, name, value
            val fields = line.split('\t')
            if (fields.size < 7) continue
            val domain = fields[0].lowercase()
            if (!domain.endsWith("youtube.com")) continue
            when (fields[5]) {
                "LOGIN_INFO" -> loginInfo = true
                "SAPISID", "__Secure-3PAPISID", "__Secure-1PAPISID" -> sid = true
            }
        }
        return loginInfo && sid
    }
}
