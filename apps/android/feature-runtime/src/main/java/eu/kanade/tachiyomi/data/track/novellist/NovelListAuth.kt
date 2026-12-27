package eu.kanade.tachiyomi.data.track.novellist

import java.net.URLDecoder
import java.util.Base64

/**
 * NovelList keeps its session in a cookie named `novellist` (or `novellist.0`, `novellist.1`, ... when it is too long
 * for one cookie): `base64-` and the base64 of a JSON session whose `access_token` is the JWT the api wants. The
 * cookie formats follow the open-source Tsundoku app (Apache-2.0, https://github.com/tsundoku-otaku/tsundoku).
 */
object NovelListAuth {
    private val accessToken = Regex("\"access_token\"\\s*:\\s*\"([^\"]+)\"")
    private val jwt = Regex("eyJ[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+")
    private val single = Regex("(?:^|;\\s*)novellist=([^;]*)")
    private val chunk = Regex("(?:^|;\\s*)novellist\\.(\\d+)=([^;]*)")
    private val exp = Regex("\"exp\"\\s*:\\s*(\\d+)")

    /** The JWT in a cookie header (`a=b; novellist.0=...`), or null when there is no NovelList session in it. */
    fun tokenFromCookies(header: String?): String? {
        if (header.isNullOrBlank()) return null
        val whole = single.find(header)?.groupValues?.get(1)?.takeIf { it.isNotEmpty() }
        val joined = whole ?: chunk.findAll(header)
            .sortedBy { it.groupValues[1].toInt() }
            .joinToString("") { it.groupValues[2] }
            .takeIf { it.isNotEmpty() }
        return joined?.let(::tokenFromSession)
    }

    /** The JWT in one cookie value, the session JSON or a bare token (with or without `Bearer `). */
    fun tokenFromSession(value: String): String? {
        val raw = percentDecode(value.trim().trim('"'))
        if (raw.isEmpty()) return null
        Regex("base64-([A-Za-z0-9+/=_-]+)").find(raw)?.groupValues?.get(1)?.let { blob ->
            decode(blob)?.let { json -> accessToken.find(json)?.groupValues?.get(1)?.let { return it } }
        }
        accessToken.find(raw)?.groupValues?.get(1)?.let { return it }
        return jwt.find(raw)?.value
    }

    private fun percentDecode(text: String): String =
        if ('%' in
            text
        ) {
            runCatching { URLDecoder.decode(text.replace("+", "%2B"), "UTF-8") }.getOrDefault(text)
        } else {
            text
        }

    /**
     * Decodes base64 or base64url, tolerating a cut-off end: the access token is at the start of the session, so a
     * first chunk alone decodes far enough to hold it.
     */
    private fun decode(blob: String): String? {
        val clean = blob.replace('-', '+').replace('_', '/').trimEnd('=')
        // One character over a whole group can't be decoded; two or three are the end of the data
        val whole = if (clean.length % 4 == 1) clean.dropLast(1) else clean
        return runCatching { String(Base64.getDecoder().decode(whole), Charsets.UTF_8) }.getOrNull()
    }

    /** The token's `exp` in epoch seconds, or null when it can't be read. */
    fun expiresAt(token: String): Long? {
        val payload = token.split('.').getOrNull(1) ?: return null
        val pad = payload.padEnd((payload.length + 3) / 4 * 4, '=')
        val json = runCatching { String(Base64.getUrlDecoder().decode(pad), Charsets.UTF_8) }.getOrNull() ?: return null
        return exp.find(json)?.groupValues?.get(1)?.toLongOrNull()
    }

    /** Expired, or about to be (a minute's margin). A token whose end can't be read counts as valid. */
    fun isExpired(token: String, nowSeconds: Long = System.currentTimeMillis() / 1000): Boolean =
        expiresAt(token)?.let { it <= nowSeconds + 60 } ?: false
}
