package mihon.feature.sources

/** One source in all its languages. */
data class SourceGroup<T>(val id: String, val name: String, val members: List<T>)

/** What of a group shows: [visible] in menu order, the one it [opens] (null hides the group) and the [hidden] count. */
data class ChosenLanguages<T>(val visible: List<T>, val opens: T?, val hidden: Int)

/** Grouping and language choice, shared with the other apps: `contracts/fixtures/sources/language-groups.json`. */
object LanguageGroups {

    const val ALL = "all"

    private val SUFFIX = Regex("""\s*(?:\(([^()\[\]]*)\)|\[([^()\[\]]*)])$""")

    private val NAMES = mapOf(
        "ar" to listOf("arabic", "العربية"),
        "de" to listOf("german", "deutsch"),
        "en" to listOf("english"),
        "es" to listOf("spanish", "español"),
        "es-419" to listOf("latin american spanish", "español latinoamérica"),
        "fr" to listOf("french", "français"),
        "id" to listOf("indonesian", "bahasa indonesia"),
        "it" to listOf("italian", "italiano"),
        "ja" to listOf("japanese", "日本語"),
        "ko" to listOf("korean", "한국어"),
        "pl" to listOf("polish", "polski"),
        "pt" to listOf("portuguese", "português"),
        "pt-br" to listOf("portuguese (brazil)", "português (brasil)"),
        "ru" to listOf("russian", "русский"),
        "th" to listOf("thai", "ไทย"),
        "tr" to listOf("turkish", "türkçe"),
        "vi" to listOf("vietnamese", "tiếng việt"),
        "zh" to listOf("chinese", "中文"),
        "zh-hans" to listOf("chinese (simplified)", "简体中文"),
        "zh-hant" to listOf("chinese (traditional)", "繁體中文"),
    )

    fun code(lang: String): String {
        val code = lang.trim().lowercase().replace('_', '-')
        return if (code.isEmpty() || code == "multi") ALL else code
    }

    /** [name] without one trailing suffix that only says its own language. */
    fun strip(name: String, lang: String): String {
        val trimmed = name.trim()
        val match = SUFFIX.find(trimmed) ?: return trimmed
        val suffix = match.groupValues[1].ifEmpty { match.groupValues[2] }.trim()
        val own = code(lang).let { listOf(it, it.substringBefore('-')) }
        val says = if (ALL in own) {
            suffix.lowercase() in listOf(ALL, "multi")
        } else {
            (suffix.isNotEmpty() && code(suffix) in own) || own.any { suffix.lowercase() in NAMES[it].orEmpty() }
        }
        return if (says) trimmed.substring(0, match.range.first).trim().ifEmpty { trimmed } else trimmed
    }

    /**
     * A Mihon or Aniyomi source groups by its package, any other by repository and name. A group holds a language
     * once: a second source of one language starts the next group.
     */
    fun <T> group(
        items: List<T>,
        name: (T) -> String,
        lang: (T) -> String,
        repository: (T) -> String?,
        pkg: (T) -> String?,
    ): List<SourceGroup<T>> {
        val seen = HashMap<String, Int>()
        val groups = LinkedHashMap<String, MutableList<T>>()
        for (item in items) {
            val key = pkg(item)?.let { "pkg:$it" }
                ?: "name:${repository(item).orEmpty()}:${strip(name(item), lang(item)).lowercase()}"
            val nth = seen.merge(key + "|" + code(lang(item)), 1, Int::plus)!!
            groups.getOrPut(if (nth == 1) key else "$key#$nth") { mutableListOf() } += item
        }
        return groups.map { (id, members) ->
            SourceGroup(id, strip(name(members.first()), lang(members.first())), members)
        }
    }

    fun shows(lang: String, languages: Collection<String>, showEvery: Boolean): Boolean {
        val code = code(lang)
        return showEvery || languages.isEmpty() || code == ALL || languages.any { code(it) == code }
    }

    /** Yours in your order, then multi-language, then the rest by code. */
    fun <T> choose(
        members: List<T>,
        lang: (T) -> String,
        languages: List<String>,
        showEvery: Boolean,
        lastUsed: String?,
    ): ChosenLanguages<T> {
        val mine = languages.map(::code).filter { it != ALL }
        fun rank(code: String) = mine.indexOf(code).takeIf { it >= 0 } ?: if (code == ALL) mine.size else mine.size + 1
        val visible = members.filter { shows(lang(it), languages, showEvery) }
            .sortedWith(compareBy({ rank(code(lang(it))) }, { code(lang(it)) }))
        val opens = visible.firstOrNull { code(lang(it)) == lastUsed?.let(::code) } ?: visible.firstOrNull()
        return ChosenLanguages(visible, opens, members.size - visible.size)
    }

    /** The languages an Add repo row names: up to two by name, more as a count. */
    fun pickNames(codes: List<String>): List<String>? = codes.takeIf { it.size <= 2 }

    /** [set] in the order another device sent ([order], comma separated); new ones follow, the device's first. */
    fun ordered(set: Set<String>, order: String, device: String): List<String> {
        val known = order.split(',').filter { it in set }
        return known + (set - known.toSet()).sortedWith(compareBy({ it != device }, { it == ALL }, { it }))
    }
}
