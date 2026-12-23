package com.ytdlp.yt_downloader

import android.content.Context

/**
 * Checks the stored cookies without talking to the network: validates the
 * Netscape format, looks for the login cookie of each service and checks the
 * expiry date on those cookies. TeraBox is checked for a readable `ndus`.
 */
object CookieTester {
    private data class ServiceRule(
        val name: String,
        val domains: List<String>,
        val anyOf: List<Set<String>>,
    )

    private val RULES = listOf(
        ServiceRule(
            name = "YouTube",
            domains = listOf("youtube.com"),
            anyOf = listOf(
                setOf("LOGIN_INFO"),
                setOf("SAPISID", "__Secure-3PAPISID", "__Secure-1PAPISID"),
            ),
        ),
        ServiceRule(
            name = "Instagram",
            domains = listOf("instagram.com"),
            anyOf = listOf(setOf("sessionid")),
        ),
        ServiceRule(
            name = "Facebook",
            domains = listOf("facebook.com"),
            anyOf = listOf(setOf("c_user"), setOf("xs")),
        ),
        ServiceRule(
            name = "TikTok",
            domains = listOf("tiktok.com"),
            anyOf = listOf(setOf("sessionid", "sessionid_ss")),
        ),
        ServiceRule(
            name = "Reddit",
            domains = listOf("reddit.com"),
            anyOf = listOf(setOf("reddit_session", "token_v2")),
        ),
        ServiceRule(
            name = "X",
            domains = listOf("x.com", "twitter.com"),
            anyOf = listOf(setOf("auth_token"), setOf("ct0")),
        ),
    )

    fun test(context: Context): Map<String, Any?> {
        val plain = runCatching { ServiceCookies.readPlaintext(context) }.getOrDefault("")
        val now = System.currentTimeMillis() / 1000
        val entries = parseNetscape(plain)
        val services = ArrayList<Map<String, Any?>>()
        var serviceValid = 0
        var serviceExpired = 0
        for (rule in RULES) {
            val matching = entries.filter { entry ->
                val domain = entry.domain.removePrefix(".").lowercase()
                rule.domains.any { root -> domain == root || domain.endsWith(".$root") }
            }
            if (matching.isEmpty()) continue
            val authCookieNames = rule.anyOf.flatten().toSet()
            val authCookies = matching.filter { it.name in authCookieNames }
            val liveAuth = authCookies.filter { !it.isExpired(now) }
            val expiredAuth = authCookies.filter { it.isExpired(now) }
            // A rule may need several cookie groups (YouTube needs LOGIN_INFO
            // and a SAPISID cookie). Require one live cookie per group when
            // the groups are present in the file.
            val groupsOk = rule.anyOf.all { group ->
                val inGroup = matching.filter { it.name in group }
                inGroup.isEmpty() || inGroup.any { !it.isExpired(now) }
            }
            val hasAllGroups = rule.anyOf.all { group ->
                matching.any { it.name in group }
            }
            val valid = authCookies.isNotEmpty() && liveAuth.isNotEmpty() && hasAllGroups && groupsOk
            val state = when {
                valid -> "valid"
                expiredAuth.isNotEmpty() -> "expired"
                else -> "missing"
            }
            if (valid) serviceValid++ else if (state == "expired") serviceExpired++
            services.add(
                mapOf(
                    "name" to rule.name,
                    "state" to state,
                    "cookies" to matching.size,
                    "expired" to matching.count { it.isExpired(now) },
                ),
            )
        }

        val teraboxPresent = runCatching { TeraboxResolver.hasCookie(context) }.getOrDefault(false)
        val hasAny = services.isNotEmpty() || teraboxPresent
        val message = when {
            !hasAny -> "Belum ada cookies layanan atau cookies TeraBox yang tersimpan."
            serviceExpired > 0 && serviceValid == 0 && !teraboxPresent ->
                "Cookie login sudah kedaluwarsa. Impor ulang cookies.txt dari browser."
            services.any { it["state"] == "expired" } || (services.isNotEmpty() && serviceValid == 0) ->
                "Sebagian cookie kedaluwarsa. Perbarui cookies.txt, atau tetap coba bila akun masih aktif."
            services.isEmpty() && teraboxPresent ->
                "Cookies TeraBox tersimpan dan bisa dibaca."
            else -> "Cookies login valid: ${services.filter { it["state"] == "valid" }.joinToString(", ") { it["name"].toString() }}."
        }
        return mapOf(
            "hasCookies" to hasAny,
            "valid" to (serviceValid > 0 || teraboxPresent),
            "services" to services,
            "terabox" to teraboxPresent,
            "message" to message,
        )
    }

    private data class CookieEntry(
        val domain: String,
        val name: String,
        val value: String,
        val expiry: Long,
    ) {
        fun isExpired(now: Long): Boolean = expiry > 0 && expiry < now
    }

    private fun parseNetscape(text: String): List<CookieEntry> {
        val entries = ArrayList<CookieEntry>()
        for (raw in text.lines()) {
            val line = raw.trim()
            if (line.isEmpty() || line.startsWith("#")) continue
            val fields = line.split('\t')
            if (fields.size < 7) continue
            val name = fields[5].trim()
            val value = fields[6].trim()
            if (name.isEmpty() || value.isEmpty()) continue
            entries.add(
                CookieEntry(
                    domain = fields[0].trim(),
                    name = name,
                    value = value,
                    expiry = fields[4].trim().toLongOrNull() ?: 0L,
                ),
            )
        }
        return entries
    }
}
