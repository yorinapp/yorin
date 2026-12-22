package eu.kanade.tachiyomi.data.backup

import eu.kanade.tachiyomi.data.backup.models.BackupMangaRepo

/**
 * Manga source repos in backups (`ShioriExtras.mangaRepos`, field 7): Yorin JS repos and Aidoku source lists. APK
 * repos aren't here; Mihon's go in top-level 106 as Mihon writes them.
 */
object MangaRepoBackup {
    const val YORIN_JS = "yorin-js"
    const val AIDOKU = "aidoku"

    /** The kinds this app runs: Aidoku lists are skipped (the iPhone and desktop apps run them). */
    val RUNS: Set<String> = setOf(YORIN_JS)

    /**
     * The repos of [backup] to add to a device that has [local] (url to kind) and runs [runs], in backup order, with
     * their url trimmed. A repo is skipped when its kind isn't run here, its url is empty, or its [key] (the
     * normalised url) matches one already there under any kind, or one added before it: one address is one repo.
     * Nothing is removed (`contracts/fixtures/backup/manga_repos_cases.json`).
     */
    fun toRestore(
        backup: List<BackupMangaRepo>,
        local: List<Pair<String, String>>,
        runs: Set<String>,
        key: (String) -> String,
    ): List<BackupMangaRepo> {
        val seen = local.mapTo(mutableSetOf()) { key(it.first) }
        return backup.mapNotNull { repo ->
            val url = repo.url.trim()
            if (repo.kind !in runs || url.isEmpty() || !seen.add(key(url))) return@mapNotNull null
            repo.copy(url = url)
        }
    }
}
