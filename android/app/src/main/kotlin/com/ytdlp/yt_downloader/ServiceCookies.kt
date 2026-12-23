package com.ytdlp.yt_downloader

import android.content.Context
import java.io.File

/**
 * Stores the imported `cookies.txt` content encrypted with [SecretStore].
 *
 * yt-dlp needs a plain Netscape cookies file, so a short-lived temp copy is
 * written before a command runs and deleted right after. The persistent
 * plaintext file from older app versions is migrated on first read.
 */
object ServiceCookies {
    private const val ENC_FILE = "cookies.enc"
    private const val LEGACY_FILE = "cookies.txt"

    fun hasStored(context: Context): Boolean {
        val dir = context.filesDir
        return File(dir, ENC_FILE).isFile || File(dir, LEGACY_FILE).isFile
    }

    /** Returns the plaintext cookie text, or an empty string when none exists. */
    fun readPlaintext(context: Context): String {
        val dir = context.filesDir
        val encryptedFile = File(dir, ENC_FILE)
        if (encryptedFile.isFile) {
            val stored = runCatching { encryptedFile.readText() }.getOrNull().orEmpty()
            if (stored.isBlank()) return ""
            return if (SecretStore.isEncrypted(stored)) SecretStore.decrypt(stored) else stored
        }
        val legacy = File(dir, LEGACY_FILE)
        if (!legacy.isFile) return ""
        val text = runCatching { legacy.readText() }.getOrNull().orEmpty()
        if (text.isNotBlank()) {
            runCatching {
                encryptedFile.writeText(SecretStore.encrypt(text))
                legacy.delete()
            }
        }
        return text
    }

    fun save(context: Context, content: String) {
        val dir = context.filesDir
        File(dir, ENC_FILE).writeText(SecretStore.encrypt(content))
        File(dir, LEGACY_FILE).delete()
    }

    fun clear(context: Context): Boolean {
        val dir = context.filesDir
        val removedEnc = File(dir, ENC_FILE).delete()
        val removedLegacy = File(dir, LEGACY_FILE).delete()
        return removedEnc || removedLegacy
    }

    fun plaintextSize(context: Context): Long =
        runCatching { readPlaintext(context).toByteArray(Charsets.UTF_8).size.toLong() }
            .getOrDefault(0L)

    /**
     * Writes a temporary plaintext cookies file for a yt-dlp command. Returns
     * null when no cookies are stored. Callers must delete the file when the
     * command finishes (use `try/finally`).
     */
    fun materialize(context: Context): File? {
        val text = runCatching { readPlaintext(context) }.getOrNull() ?: return null
        if (text.isBlank()) return null
        return try {
            val temp = File(
                context.cacheDir,
                "cookies-${System.nanoTime()}-${Thread.currentThread().id}.txt",
            )
            temp.writeText(text)
            temp
        } catch (_: Throwable) {
            null
        }
    }
}
