package mihon.feature.novels.opds

/** One catalog page, every URL absolute (`contracts/fixtures/novels/opds`). */
data class OpdsFeed(
    val title: String,
    val navigation: List<OpdsNavLink> = emptyList(),
    val publications: List<OpdsPublication> = emptyList(),
    /** OPDS 2 groups (a titled shelf of publications or links); OPDS 1 has none. */
    val groups: List<OpdsGroup> = emptyList(),
    val next: String? = null,
    val previous: String? = null,
    val search: OpdsSearch? = null,
)

data class OpdsNavLink(
    val title: String,
    val href: String,
    /** The entry's `summary` or `content` as plain text (OPDS 1 only). */
    val summary: String?,
)

data class OpdsGroup(
    val title: String,
    /** The group's `self` link ("more"). */
    val href: String?,
    val navigation: List<OpdsNavLink>,
    val publications: List<OpdsPublication>,
)

data class OpdsPublication(
    /** The Atom `id`, or OPDS 2 `metadata.identifier`, else its `self` link; null when none. */
    val id: String?,
    val title: String,
    val authors: List<String>,
    val summary: String?,
    val language: String?,
    val cover: String?,
    val thumbnail: String?,
    val acquisitions: List<OpdsAcquisition>,
) {
    /** The key a library entry is stored under: the id, else the first download's address. */
    val key: String get() = id ?: acquisitions.first().href
}

data class OpdsAcquisition(val href: String, val type: String)

/** Where a catalog can be searched: an OpenSearch description to fetch, a ready template, or both. */
data class OpdsSearch(val description: String?, val template: String?)

enum class OpdsBookFormat(val extension: String) { EPUB("epub"), PDF("pdf") }

sealed class OpdsException(message: String) : java.io.IOException(message) {
    /** The address answered, but not with an OPDS catalog (a web page, say). */
    class NotAFeed : OpdsException("This address did not return an OPDS catalog.")

    class Invalid(detail: String) : OpdsException("The catalog could not be read: $detail")

    /** 401 or 403: the server wants a username and password, or did not accept the saved ones. */
    class Unauthorized(
        val host: String,
    ) : OpdsException("$host asked for a username and password, or did not accept the ones saved.")

    class NotFound(val host: String) : OpdsException("$host has no catalog at this address.")

    class Http(val host: String, val status: Int) : OpdsException("$host answered with HTTP $status.")

    /** The server could not be reached (no network, no such host, a timeout). */
    class Offline(val host: String, cause: Throwable? = null) : OpdsException("$host could not be reached.") {
        init {
            cause?.let(::initCause)
        }
    }

    class TooLarge : OpdsException("That file is larger than 1 GB.")
}
