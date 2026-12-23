package com.ytdlp.yt_downloader

/**
 * Connects [BrowserActivity] to the running Flutter engine in [MainActivity].
 * Both callbacks are installed by MainActivity and cleared in onDestroy.
 */
object BrowserBridge {
    /**
     * Sends one captured link to Dart. The callback receives `true` when the
     * download was queued (or a failed download got its fresh link).
     */
    var onCapture: ((Map<String, Any?>, (Boolean) -> Unit) -> Unit)? = null

    /** Hands the current page URL to the app (same flow as a shared link). */
    var onSendLink: ((String) -> Unit)? = null
}
