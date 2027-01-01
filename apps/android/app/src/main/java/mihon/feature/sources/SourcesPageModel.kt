package mihon.feature.sources

import mihon.feature.managesources.ManageSection
import mihon.feature.managesources.ManagedItem
import mihon.feature.managesources.ManagedRef
import mihon.feature.managesources.RepoMembership
import mihon.feature.sourcehealth.SourceHealthStatus

/** One row of Installed: a source, add-on, plugin or server with its health in words. */
data class InstalledRow(val item: ManagedItem, val health: SourceHealth, val hasUpdate: Boolean)

/** One row of Where they come from: a repository and what it offers. */
data class RepoRow(val item: ManagedItem, val offered: Int, val installed: Int)

data class SourcesPage(
    val installed: List<InstalledRow>,
    val repos: List<RepoRow>,
    val updates: List<SourceUpdate>,
    /** "all working but 1": how many installed rows need a look. */
    val problems: Int,
)

object SourcesPageBuilder {

    fun build(
        items: List<ManagedItem>,
        kind: SourceKind,
        query: String,
        updates: List<SourceUpdate>,
        status: Map<Long, SourceHealthStatus>,
        offeredBy: Map<String, Int>,
    ): SourcesPage {
        val inKind = items.filter { kind == SourceKind.ALL || kind in it.kinds }
        val updateKeys = updates.mapTo(HashSet()) { it.rowKey }
        val installed = inKind.filter { it.section != ManageSection.REPOSITORIES && it.matches(query) }
            .map { item ->
                InstalledRow(
                    item,
                    health(item, item.ref.key in updateKeys, status),
                    item.ref.key in updateKeys,
                )
            }
            .sortedWith(
                compareBy({
                    it.health.tone == HealthTone.OK || it.health.tone == HealthTone.INFO
                }, { it.item.title.lowercase() }),
            )
        val repos = inKind.filter { it.section == ManageSection.REPOSITORIES && it.matches(query) }
            .map { RepoRow(it, offeredBy[repoUrl(it.ref)] ?: 0, RepoMembership.count(it.ref, items)) }
            .sortedBy { it.item.title.lowercase() }
        val inKindUpdates = updates.filter { u -> inKind.any { it.ref.key == u.rowKey } }
        return SourcesPage(
            installed = installed,
            repos = repos,
            updates = inKindUpdates,
            problems = installed.count { it.health.tone == HealthTone.BAD || it.health.tone == HealthTone.WARN },
        )
    }

    /** What the app already knows of [item]; nothing new is measured. */
    fun health(item: ManagedItem, hasUpdate: Boolean, status: Map<Long, SourceHealthStatus>): SourceHealth {
        val worst = item.sourceIds.mapNotNull { status[it] }.maxByOrNull(::rank)
        val broken = item.problem ?: when (worst) {
            SourceHealthStatus.NeedsCloudflare -> "Cloudflare check"
            SourceHealthStatus.Failing, SourceHealthStatus.Dead -> "It stopped answering"
            else -> null
        }
        return SourceHealthWords.of(
            HealthFacts(
                broken = broken,
                untrusted = item.untrusted,
                hasUpdate = hasUpdate,
                unverified = item.unverified,
                slow = worst == SourceHealthStatus.Degraded,
                siteUrl = item.siteUrl,
            ),
        )
    }

    private fun rank(status: SourceHealthStatus) = when (status) {
        SourceHealthStatus.Dead -> 5
        SourceHealthStatus.Failing -> 4
        SourceHealthStatus.NeedsCloudflare -> 3
        SourceHealthStatus.Degraded -> 2
        SourceHealthStatus.Healthy -> 1
        SourceHealthStatus.Unknown -> 0
    }

    fun repoUrl(ref: ManagedRef): String? = when (ref) {
        is ManagedRef.MangaRepo -> ref.indexUrl
        is ManagedRef.JsRepo -> ref.url
        is ManagedRef.AidokuRepo -> ref.url
        is ManagedRef.MediaRepo -> ref.url
        is ManagedRef.PluginRepo -> ref.url
        is ManagedRef.CloudStreamRepo -> ref.url
        is ManagedRef.NovelRepo -> ref.url
        is ManagedRef.ShosetsuRepo -> ref.url
        is ManagedRef.IReaderRepo -> ref.url
        else -> null
    }
}
