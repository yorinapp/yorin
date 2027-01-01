package mihon.feature.sources

import eu.kanade.tachiyomi.extension.model.Extension
import mihon.feature.aidoku.AidokuEntry
import mihon.feature.hosts.IReaderManager
import mihon.feature.hosts.ShosetsuManager
import mihon.feature.jssources.JsExtensionInfo
import mihon.feature.jssources.ShimFormat
import mihon.feature.managesources.ManagedRef
import mihon.feature.media.aniyomi.AniyomiExtension
import mihon.feature.media.hayase.HayaseSourceManager
import mihon.feature.media.runtime.MediaRepoEntry
import mihon.feature.media.runtime.mediaSourceId
import mihon.feature.media.seanime.SeanimeKind
import mihon.feature.media.seanime.SeanimeListing
import mihon.feature.novels.runtime.NovelRepoEntry

/** What installing an [AvailableSource] runs. */
sealed interface SourceOrigin {
    data class Apk(val extension: Extension.Available) : SourceOrigin
    data class Js(val info: JsExtensionInfo) : SourceOrigin
    data class Aidoku(val entry: AidokuEntry) : SourceOrigin
    data class Aniyomi(val extension: AniyomiExtension.Available) : SourceOrigin
    data class Media(val entry: MediaRepoEntry) : SourceOrigin
    data class Novel(val entry: NovelRepoEntry) : SourceOrigin
    data class Shosetsu(val offer: ShosetsuManager.Offered) : SourceOrigin
    data class IReader(val offer: IReaderManager.Offered) : SourceOrigin
    data class Seanime(val listing: SeanimeListing) : SourceOrigin
}

/** The installed row a marketplace extension becomes, by the same ids its installers give. */
val SeanimeListing.ref: ManagedRef
    get() = when (kind) {
        SeanimeKind.STREAM -> ManagedRef.MediaSource(mediaSourceId(manifestUrl, "seanime"))
        SeanimeKind.TORRENT -> ManagedRef.HayaseSource(HayaseSourceManager.idOf(manifestUrl, id, "seanime"))
        else -> ManagedRef.JsExtension(ShimFormat.SEANIME.pkg(manifestUrl, id))
    }

/** What "Get more" offers of a marketplace: the extensions that run here, with [installed] as row keys. */
fun seanimeOffered(listings: List<SeanimeListing>, installed: Set<String>): List<AvailableSource> =
    listings.filter { it.unsupported == null }.map { listing ->
        AvailableSource(
            id = "seanime:${listing.marketplace}:${listing.key}",
            name = listing.name,
            lang = listing.lang,
            runnable = true,
            installed = listing.ref.key in installed,
            kind = if (listing.kind == SeanimeKind.MANGA) SourceKind.MANGA else SourceKind.ANIME,
            repoUrl = listing.marketplace,
            version = listing.version,
            icon = listing.icon,
            unverified = true,
            nsfw = listing.nsfw,
            origin = SourceOrigin.Seanime(listing),
        )
    }

/** A source a repository offers: one row of Get more, the Add sheet's pick list and the big-repo page. */
data class AvailableSource(
    override val id: String,
    override val name: String,
    override val lang: String,
    override val runnable: Boolean,
    override val installed: Boolean,
    val kind: SourceKind,
    val repoUrl: String,
    val version: String,
    val icon: String?,
    val unverified: Boolean = false,
    val nsfw: Boolean = false,
    override val popular: Boolean = false,
    override val updated: Long = 0,
    val origin: SourceOrigin? = null,
    /** Every language of an extension that has several; empty when [lang] is the only one. */
    val langs: List<String> = emptyList(),
    /** Further repositories that list this same source. */
    val alsoIn: List<String> = emptyList(),
) : Offered {
    fun isListedBy(url: String?): Boolean = repoUrl == url || url in alsoIn
}

/** Where one install is. */
enum class InstallStep { QUEUED, WORKING, DONE, FAILED }

/** A source with a newer version listed. */
data class SourceUpdate(val rowKey: String, val name: String)

/** What the Add sheet shows once a pasted link is read. */
sealed interface AddState {
    data object Closed : AddState

    /** The sheet with its own field, before a link is given. */
    data object Start : AddState

    data class Reading(val link: String) : AddState
    data class Failed(val link: String, val message: String) : AddState
    data class Unknown(val link: String) : AddState

    /** An Aidoku list on a device whose build has no Aidoku engine (an ABI it wasn't built for). */
    data class Aidoku(val link: String) : AddState

    /** A repository with a pick list. */
    data class Repo(
        val link: String,
        val flavor: RepoFlavor,
        val name: String,
        val signed: Boolean,
        val picks: List<AvailableSource>,
        val alreadyAdded: Boolean,
        val busy: Boolean = false,
        val error: String? = null,
        /** Other kinds of sources the same repository serves next to this index; added along with it. */
        val siblings: List<Repo> = emptyList(),
    ) : AddState

    /** Aniyomi: its sources install from Anime › Sources. */
    data class AniyomiRepo(
        val link: String,
        val picks: List<AvailableSource> = emptyList(),
        val busy: Boolean = false,
        val error: String? = null,
    ) : AddState

    data class Addon(
        val link: String,
        val name: String,
        val version: String,
        val provides: List<AddonPart>,
        val replaces: Boolean,
        val preview: mihon.feature.media.stremio.AddonPreview,
        val busy: Boolean = false,
        val error: String? = null,
    ) : AddState

    data class Plugins(
        val link: String,
        val repos: List<Pair<String, Int>>,
        val busy: Boolean = false,
        val error: String? = null,
    ) : AddState

    /** A CloudStream repository while the add-on that runs its extensions isn't installed. */
    data class CloudStream(
        val link: String,
        val info: mihon.feature.media.cloudstream.CloudStreamRepoInfo,
        val install: mihon.feature.media.cloudstream.CompanionInstall =
            mihon.feature.media.cloudstream.CompanionInstall.IDLE,
        val error: String? = null,
    ) : AddState

    /** A CloudStream repository (kept) while the installed add-on must be updated first. */
    data class CloudStreamUpdate(val link: String) : AddState

    data class Server(val link: String, val kind: SourceLinkKind) : AddState

    /** A Sora module (its JSON, read from [link]); installing fetches its script and loads it through the shim. */
    data class Sora(
        val link: String,
        val module: mihon.feature.media.runtime.SoraModule,
        val text: String,
        val busy: Boolean = false,
        val error: String? = null,
        val added: Boolean = false,
    ) : AddState

    /**
     * A Kotatsu parser file (a JAR or APK with `classes.dex`) at [link]: adding downloads it and loads its parsers as
     * manga sources. [added] holds the sources' names once done; [notLoaded] the parsers that could not run.
     */
    data class Kotatsu(
        val link: String,
        val busy: Boolean = false,
        val error: String? = null,
        val added: List<String>? = null,
        val notLoaded: List<String> = emptyList(),
    ) : AddState

    /** A Hayase manifest: [extensions] as the shim read them, unsupported ones with their reason. */
    data class Hayase(
        val link: String,
        val name: String,
        val extensions: List<mihon.feature.media.hayase.HayaseExtension>,
        val busy: Boolean = false,
        val error: String? = null,
        val added: Int? = null,
    ) : AddState

    /** A Paperback, Mana or Suwatte repository: its sources, the unsupported ones (trackers) with their reason. */
    data class Shim(
        val link: String,
        val repo: mihon.feature.jssources.ShimRepo,
        val busy: Boolean = false,
        val error: String? = null,
        val added: Int? = null,
    ) : AddState

    /** A Seanime extension (a manga, streaming or torrent provider; plugins and Go are refused with their reason). */
    data class Seanime(
        val link: String,
        val manifest: mihon.feature.media.seanime.SeanimeManifest,
        val busy: Boolean = false,
        val error: String? = null,
        val added: Boolean = false,
    ) : AddState

    /** A Seanime marketplace: a list of manifests, each added by its own manifest. */
    data class SeanimeMarketplace(
        val link: String,
        val items: List<SeanimeListing>,
        val busy: Boolean = false,
        val error: String? = null,
        val added: Int? = null,
    ) : AddState

    /** An IReader repository: [entries] that have a JavaScript bundle run here, the rest say they need the JVM host. */
    data class IReader(
        val link: String,
        val entries: List<mihon.feature.novels.ireader.IReaderEntry>,
        val busy: Boolean = false,
        val error: String? = null,
        val added: Int? = null,
    ) : AddState

    /** A Mihon or CloudStream repository while a Yorin server that can run it is connected. */
    data class YorinRepo(
        val link: String,
        val servers: List<Pair<Long, String>>,
        val busy: Boolean = false,
        val error: String? = null,
        val addedTo: String? = null,
    ) : AddState
}

enum class AddonPart { STREAMS, CATALOGS, SUBTITLES, META }

enum class RepoFlavor { APK, JS, AIDOKU, MEDIA, NOVEL, SHOSETSU, IREADER }
