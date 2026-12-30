package mihon.feature.sources

/** One row of the Add repo screen: something a repository offers, in all its languages. */
data class PickItem(
    val id: String,
    val name: String,
    val langs: List<String> = emptyList(),
    val version: String = "",
    val icon: String? = null,
    val popular: Boolean = false,
    val nsfw: Boolean = false,
    val installed: Boolean = false,
    /** In words, when it can't run here: listed, never picked. */
    val unsupported: String? = null,
)

/** The picks of a repository as the Add repo screen lists them: one row per group of languages. */
fun pickItems(picks: List<AvailableSource>, byPackage: Boolean): List<Pair<PickItem, List<AvailableSource>>> =
    LanguageGroups.group(
        picks,
        name = { it.name },
        lang = { it.lang },
        repository = { it.repoUrl },
        pkg = { if (byPackage) it.id.substringAfter(':') else null },
    ).map { group ->
        val first = group.members.first()
        PickItem(
            id = group.id,
            name = group.name,
            langs = group.members.flatMap { it.langs.ifEmpty { listOf(it.lang) } }.distinct(),
            version = first.version,
            icon = first.icon,
            popular = group.members.any { it.popular },
            nsfw = group.members.any { it.nsfw },
            installed = group.members.all { it.installed },
        ) to group.members
    }

/** The visible languages of an item, in menu order; empty hides it. */
fun PickItem.visibleLanguages(languages: List<String>, showEvery: Boolean): List<String> =
    LanguageGroups.choose(langs.ifEmpty { listOf(LanguageGroups.ALL) }, { it }, languages, showEvery, null)
        .visible.map(LanguageGroups::code)
