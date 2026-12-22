package mihon.feature.sources

import eu.kanade.tachiyomi.extension.model.Extension
import mihon.feature.jssources.JsExtensionInfo
import mihon.feature.media.aniyomi.AniyomiExtension
import mihon.feature.media.runtime.MediaRepoEntry
import mihon.feature.novels.runtime.NovelRepoEntry

/** What installing an [AvailableSource] runs. */
sealed interface SourceOrigin {
    data class Apk(val extension: Extension.Available) : SourceOrigin
    data class Js(val info: JsExtensionInfo) : SourceOrigin
    data class Aniyomi(val extension: AniyomiExtension.Available) : SourceOrigin
    data class Media(val entry: MediaRepoEntry) : SourceOrigin
    data class Novel(val entry: NovelRepoEntry) : SourceOrigin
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
) : Offered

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

    /** Aidoku lists run on iPhone and desktop, not here. */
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
    data class AniyomiRepo(val link: String, val busy: Boolean = false, val error: String? = null) : AddState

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

enum class RepoFlavor { APK, JS, MEDIA, NOVEL }
