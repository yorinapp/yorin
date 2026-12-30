package eu.kanade.tachiyomi.data.backup

import android.content.Context
import eu.kanade.tachiyomi.data.backup.models.BackupMangaRepo
import eu.kanade.tachiyomi.data.backup.models.BackupMediaSourceRepo
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

/**
 * Manga source repos in backups (`ShioriExtras.mangaRepos`, field 7): Yorin JS repos, Aidoku source lists, the repos
 * of Paperback, Mana, Suwatte, Seanime and IReader, Kotatsu parser files and Shosetsu repositories, and the rows of
 * kinds this build doesn't run, kept as they came (`docs/media-backup-format.md`, "ShioriExtras"). APK repos aren't
 * here; Mihon's go in top-level 106 as Mihon writes them.
 */
object MangaRepoBackup {
    const val YORIN_JS = "yorin-js"
    const val AIDOKU = "aidoku"

    /** A Kotatsu parser file the user added (`url` is the file's address, not a repository). */
    const val KOTATSU = "kotatsu"
    const val SHOSETSU = "shosetsu"

    /**
     * An IReader repository (a Mihon-style `index.min.json`). One kind for the whole index: its JS entries run through
     * the IReader shim, its APK and JAR entries through `:source-hosts`, so the same address is one row.
     */
    const val IREADER = "ireader"

    /** Repos of the JS formats that run through a shim (`contracts/source-shims`); the kind is the format's id. */
    val SHIMS: Set<String> = setOf("paperback", "mana", "suwatte", "seanime", IREADER)

    /** The kinds this app runs. */
    val RUNS: Set<String> = setOf(YORIN_JS, AIDOKU, KOTATSU, SHOSETSU) + SHIMS

    /** The kinds an older Flutter build wrote in `mediaSourceRepos` (field 4); they are manga repos. */
    val LEGACY_MEDIA_KINDS: Set<String> = setOf("paperback", "mana", "suwatte", "seanime")

    /**
     * An older backup's layout read as today's (`contracts/fixtures/backup/repo_layout_cases.json`, `lift`): field 4
     * rows of [LEGACY_MEDIA_KINDS] follow the field 7 rows as manga repos and are no media repos.
     */
    fun lift(
        mangaRepos: List<BackupMangaRepo>,
        mediaSourceRepos: List<BackupMediaSourceRepo>,
    ): Pair<List<BackupMangaRepo>, List<BackupMediaSourceRepo>> {
        val (shims, media) = mediaSourceRepos.partition { it.kind in LEGACY_MEDIA_KINDS }
        return (mangaRepos + shims.map { BackupMangaRepo(url = it.url, name = it.name, kind = it.kind) }) to media
    }

    /** What a restore does with a backup's repos: [added] go to the lists of their kinds, [kept] are kept unrun. */
    data class Merged(val added: List<BackupMangaRepo>, val kept: List<BackupMangaRepo>)

    /**
     * The repos of [backup] for a device that has [local] (url to kind, kept rows included) and runs [runs], in backup
     * order, with their url trimmed. A repo is skipped when its url is empty or its [key] (the normalised url) matches
     * one already there under any kind, or one before it: one address is one repo, the first row wins. The rest are
     * [Merged.added] when their kind is run here, else [Merged.kept]. Nothing is removed
     * (`contracts/fixtures/backup/manga_repos_cases.json`).
     */
    fun merge(
        backup: List<BackupMangaRepo>,
        local: List<Pair<String, String>>,
        runs: Set<String>,
        key: (String) -> String,
    ): Merged {
        val seen = local.mapTo(mutableSetOf()) { key(it.first) }
        val added = mutableListOf<BackupMangaRepo>()
        val kept = mutableListOf<BackupMangaRepo>()
        for (repo in backup) {
            val url = repo.url.trim()
            if (url.isEmpty() || !seen.add(key(url))) continue
            (if (repo.kind in runs) added else kept) += repo.copy(url = url)
        }
        return Merged(added, kept)
    }

    /** The repos of [backup] to add to the lists this device runs ([merge]'s `added`). */
    fun toRestore(
        backup: List<BackupMangaRepo>,
        local: List<Pair<String, String>>,
        runs: Set<String>,
        key: (String) -> String,
    ): List<BackupMangaRepo> = merge(backup, local, runs, key).added

    /** [repos] with each address once (by [key]), the first row kept: a repo held in two stores is one row. */
    fun distinct(repos: List<BackupMangaRepo>, key: (String) -> String): List<BackupMangaRepo> =
        repos.distinctBy { key(it.url) }

    private const val KEPT_PREFS = "backup_kept_manga_repos"
    private const val KEPT_KEY = "repos"
    private val keptJson = Json { ignoreUnknownKeys = true }

    /** The rows of kinds this build doesn't run, as a backup gave them; written back in every backup. */
    fun kept(context: Context): List<BackupMangaRepo> {
        val text = context.getSharedPreferences(KEPT_PREFS, Context.MODE_PRIVATE).getString(KEPT_KEY, null)
            ?: return emptyList()
        return runCatching { keptJson.decodeFromString(ListSerializer(BackupMangaRepo.serializer()), text) }
            .getOrDefault(emptyList())
    }

    /** Adds [repos] to the kept rows. */
    fun keep(context: Context, repos: List<BackupMangaRepo>) {
        if (repos.isEmpty()) return
        val all = kept(context) + repos
        context.getSharedPreferences(KEPT_PREFS, Context.MODE_PRIVATE).edit()
            .putString(KEPT_KEY, keptJson.encodeToString(ListSerializer(BackupMangaRepo.serializer()), all))
            .apply()
    }
}
