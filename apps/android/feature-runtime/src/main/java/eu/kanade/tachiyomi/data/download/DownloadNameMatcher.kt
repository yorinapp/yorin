package eu.kanade.tachiyomi.data.download

/**
 * Matches the names Yorin looks for against the names found on disk, for folders and chapter files that another app
 * (or a newer Mihon) saved with a numeric id in brackets after the name: `Title [53]`, `Chapter 39 [169933].cbz`.
 *
 * The exact name always wins; only when it isn't there is the name with that one trailing ` [digits]` removed
 * compared, ignoring case. Nothing is ever renamed: the files keep the name they have.
 */
object DownloadNameMatcher {

    private val idSuffix = Regex("""[ _]*\[\d+](?=(\.[A-Za-z0-9]{1,5})?$)""")

    /** [name] without its trailing ` [id]` (before any extension), or null when it has none. */
    fun stripIdSuffix(name: String): String? {
        val match = idSuffix.find(name) ?: return null
        val stripped = name.removeRange(match.range)
        return stripped.takeIf { it.isNotBlank() && !it.startsWith(".") }
    }

    /** The key a disk [name] is matched by when its exact name isn't wanted: stripped, lower case. */
    fun aliasKey(name: String): String? = stripIdSuffix(name)?.lowercase()

    /** Maps the alias key of every name that has an id suffix to that name. The first one in sort order wins. */
    fun aliases(names: Collection<String>): Map<String, String> {
        val result = HashMap<String, String>()
        for (name in names.sorted()) {
            val key = aliasKey(name) ?: continue
            result.putIfAbsent(key, name)
        }
        return result
    }

    /**
     * Returns the name in [available] for the first of [wanted] that exists, trying every exact name before any
     * alias, or null.
     */
    fun resolve(wanted: List<String>, available: Collection<String>): String? {
        val set = if (available is Set<String>) available else available.toSet()
        wanted.firstOrNull { it in set }?.let { return it }
        val aliases = aliases(available)
        return wanted.firstNotNullOfOrNull { aliases[it.lowercase()] }
    }
}
