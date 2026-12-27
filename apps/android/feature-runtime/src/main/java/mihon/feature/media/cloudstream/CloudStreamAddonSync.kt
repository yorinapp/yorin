package mihon.feature.media.cloudstream

import mihon.feature.yorinserver.YorinServerRules

/**
 * The add-ons Yorin keeps for the companion's extensions. A managed add-on's row key is `cloudstream-addon://<name>`:
 * stable while the companion's port and token change on every start, and the marker that it can't be edited by hand.
 */
object CloudStreamAddonSync {
    const val SCHEME = "cloudstream-addon://"

    fun key(internalName: String) = SCHEME + internalName

    /** Made by the CloudStream add-on, or by a connected Yorin server (`yorin-server://<serverId>/<internalName>`). */
    fun isManaged(key: String) = key.startsWith(SCHEME) || key.startsWith(YorinServerRules.ADDON_KEY_SCHEME)

    private fun isCompanion(key: String) = key.startsWith(SCHEME)

    fun internalName(key: String) = key.removePrefix(SCHEME)

    /** [add] are new, [keep] are already there (their manifests are read again), [remove] are managed keys that are gone. */
    data class Plan(
        val add: List<CloudStreamAddon>,
        val keep: List<CloudStreamAddon>,
        val remove: List<String>,
    ) {
        val isEmpty: Boolean get() = add.isEmpty() && remove.isEmpty()
    }

    /** The companion's list against the add-on rows [existing]; rows that aren't managed are never touched. */
    fun plan(companion: List<CloudStreamAddon>, existing: Collection<String>): Plan {
        val byKey = companion.distinctBy { it.internalName }.associateBy { key(it.internalName) }
        val managed = existing.filter(::isCompanion).toSet()
        return Plan(
            add = byKey.filterKeys { it !in managed }.values.toList(),
            keep = byKey.filterKeys { it in managed }.values.toList(),
            remove = managed.filter { it !in byKey }.sorted(),
        )
    }

    /**
     * Extensions installed here that the companion has in its list but not installed (its data was wiped by an
     * uninstall, a restore on another phone): `repoUrl to internalName`, to install again. Yorin is where extensions
     * are installed and removed, so its list is the one to follow.
     */
    fun toReinstall(saved: List<CloudStreamRepo>, remote: List<CloudStreamRepo>): List<Pair<String, String>> {
        val remoteByUrl = remote.associateBy { it.url }
        return saved.flatMap { repo ->
            val there = remoteByUrl[repo.url]?.extensions?.associateBy { it.internalName } ?: return@flatMap emptyList()
            repo.extensions
                .filter { it.installed && there[it.internalName]?.installed == false }
                .map { repo.url to it.internalName }
        }
    }
}

/** Whether a downloaded companion APK may be installed: signed with one of Yorin's own certificates. */
object CompanionSigning {
    /** What checking an APK's certificates against Yorin's own found. */
    enum class Verdict {
        ACCEPTED,

        /** No certificate could be read from the file (corrupt, or an APK without a readable signature block). */
        UNREADABLE,

        /** Yorin's own certificates couldn't be read, so nothing can be compared. */
        NO_OWN_KEYS,

        /** The file is signed, but not with Yorin's key. */
        MISMATCH,
    }

    /** Both sets are SHA-256 hex digests. */
    fun verdict(apk: Collection<String>?, own: Collection<String>): Verdict {
        if (own.isEmpty()) return Verdict.NO_OWN_KEYS
        if (apk.isNullOrEmpty()) return Verdict.UNREADABLE
        val trusted = own.mapTo(HashSet()) { it.lowercase() }
        return if (apk.any { it.lowercase() in trusted }) Verdict.ACCEPTED else Verdict.MISMATCH
    }

    /** An empty set on either side accepts nothing. */
    fun accepts(apk: Collection<String>?, own: Collection<String>): Boolean =
        verdict(apk, own) == Verdict.ACCEPTED

    /** The failure for a verdict that isn't [Verdict.ACCEPTED]. */
    fun failure(verdict: Verdict): CompanionFailure = when (verdict) {
        Verdict.MISMATCH -> CompanionFailure.SIGNATURE
        Verdict.UNREADABLE -> CompanionFailure.UNREADABLE
        Verdict.NO_OWN_KEYS, Verdict.ACCEPTED -> CompanionFailure.OTHER
    }
}
