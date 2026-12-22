package eu.kanade.tachiyomi.data.backup

import eu.kanade.tachiyomi.data.backup.models.BackupCloudStreamExtension
import eu.kanade.tachiyomi.data.backup.models.BackupCloudStreamRepo
import mihon.feature.media.cloudstream.CloudStreamExtension
import mihon.feature.media.cloudstream.CloudStreamLinks
import mihon.feature.media.cloudstream.CloudStreamRepo

/**
 * CloudStream repositories in backups (top-level 7705, Android only): the repository URLs added here with the internal
 * names of the extensions installed from them. Restoring writes Yorin's saved list and then reconciles with the add-on
 * at once, which adds the repositories to it and installs the extensions again (`CloudStreamAddonSync.toReinstall`);
 * without the add-on the same reconcile runs when it appears. Yorin itself fetches nothing during a restore. The merge cases are in `contracts/fixtures/backup/cloudstream_cases.json`.
 */
object CloudStreamBackup {

    /** What [repos] (Yorin's saved list) puts in a backup: every repository, with only its installed extensions. */
    fun toBackup(repos: List<CloudStreamRepo>): List<BackupCloudStreamRepo> = repos.map { repo ->
        BackupCloudStreamRepo(
            url = repo.url,
            name = repo.name,
            extensions = repo.extensions.filter { it.installed }.map {
                BackupCloudStreamExtension(internalName = it.internalName, name = it.name)
            },
        )
    }

    /**
     * [local] with [backup] merged in, a union: a repository whose URL is already here keeps its place and name, and
     * the backup's extensions it doesn't have installed are marked installed (listed ones) or added (unlisted ones),
     * so the add-on installs them. Other repositories are appended in backup order. A backup URL is trimmed and
     * skipped when it isn't an http(s) address; an empty internal name is skipped. Nothing is removed.
     */
    fun merge(local: List<CloudStreamRepo>, backup: List<BackupCloudStreamRepo>): List<CloudStreamRepo> {
        val result = local.toMutableList()
        for (entry in backup) {
            val url = entry.url.trim()
            if (CloudStreamLinks.isCloudStreamLink(url) || CloudStreamLinks.httpUrl(url) == null) continue
            val index = result.indexOfFirst { it.url == url }
            val repo = if (index >= 0) result[index] else CloudStreamRepo(url = url, name = entry.name)
            val merged = repo.copy(extensions = withInstalled(repo.extensions, entry.extensions))
            if (index >= 0) result[index] = merged else result += merged
        }
        return result
    }

    private fun withInstalled(
        extensions: List<CloudStreamExtension>,
        backup: List<BackupCloudStreamExtension>,
    ): List<CloudStreamExtension> {
        val result = extensions.toMutableList()
        for (entry in backup) {
            val internalName = entry.internalName.trim()
            if (internalName.isEmpty()) continue
            val index = result.indexOfFirst { it.internalName == internalName }
            when {
                index < 0 -> result += CloudStreamExtension(
                    internalName = internalName,
                    name = entry.name.ifBlank { internalName },
                    installedVersion = RESTORED_VERSION,
                )
                !result[index].installed -> result[index] = result[index].copy(installedVersion = RESTORED_VERSION)
            }
        }
        return result
    }

    /**
     * The installed version a restored extension gets until the add-on reports the real one: any value marks it
     * installed, and 0 never reads as an update.
     */
    const val RESTORED_VERSION = 0
}
