package mihon.feature.aidoku

import eu.kanade.tachiyomi.source.model.MangasPage
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.source.model.UpdateStrategy
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement

internal val aidokuJson = Json {
    ignoreUnknownKeys = true
    explicitNulls = false
    encodeDefaults = true
}

/** One source of an Aidoku source list, its paths already resolved against the list's address. */
@Serializable
data class AidokuEntry(
    /** The package id, such as `en.example`. */
    val id: String,
    val name: String,
    val version: Int,
    val lang: String,
    val languages: List<String> = emptyList(),
    val nsfw: Boolean = false,
    val baseUrl: String? = null,
    val packageUrl: String,
    val iconUrl: String? = null,
    /** The source's id in the app. */
    val appId: Long,
)

@Serializable
internal data class AidokuList(val name: String? = null, val sources: List<AidokuEntry>)

/** What the added lists name: one entry per package id, and the lists that name each. */
data class MergedAidokuLists(
    val entries: List<AidokuEntry> = emptyList(),
    val listedIn: Map<String, List<String>> = emptyMap(),
)

/**
 * One entry per package id over [lists] (address → entries, in the order they were added): the newest version, whose
 * list comes first in [MergedAidokuLists.listedIn].
 */
internal fun mergeAidokuLists(lists: Map<String, List<AidokuEntry>>): MergedAidokuLists {
    val named = lists.flatMap { (url, entries) -> entries.map { url to it } }
        .groupBy { (_, entry) -> entry.id }
        .mapValues { (_, found) -> found.sortedByDescending { (_, entry) -> entry.version } }
    return MergedAidokuLists(
        entries = named.values.map { it.first().second },
        listedIn = named.mapValues { (_, found) -> found.map { (url, _) -> url }.distinct() },
    )
}

/** What the engine says about a loaded package. */
@Serializable
internal data class AidokuSourceInfo(
    val id: Long,
    val packageId: String,
    val name: String,
    val lang: String,
    val languages: List<String> = emptyList(),
    val version: Int,
    val baseUrl: String = "",
    val supportsLatest: Boolean,
    val nsfw: Boolean = false,
)

@Serializable
internal data class AidokuManga(
    val url: String = "",
    val title: String = "",
    val artist: String? = null,
    val author: String? = null,
    val description: String? = null,
    val genre: String? = null,
    val status: Int = SManga.UNKNOWN,
    val thumbnailUrl: String? = null,
    val updateStrategy: Int = 0,
) {
    fun toSManga(): SManga = SManga.create().also {
        it.url = url
        it.title = title
        it.artist = artist
        it.author = author
        it.description = description
        it.genre = genre
        it.status = status
        it.thumbnail_url = thumbnailUrl
        it.update_strategy = UpdateStrategy.entries.getOrElse(updateStrategy) { UpdateStrategy.ALWAYS_UPDATE }
    }

    companion object {
        fun from(manga: SManga) = AidokuManga(
            url = manga.url,
            title = manga.title,
            artist = manga.artist,
            author = manga.author,
            description = manga.description,
            genre = manga.genre,
            status = manga.status,
            thumbnailUrl = manga.thumbnail_url,
            updateStrategy = manga.update_strategy.ordinal,
        )
    }
}

@Serializable
internal data class AidokuChapter(
    val url: String = "",
    val name: String = "",
    val dateUpload: Long = 0,
    val chapterNumber: Float = -1f,
    val scanlator: String? = null,
) {
    fun toSChapter(): SChapter = SChapter.create().also {
        it.url = url
        it.name = name
        it.date_upload = dateUpload
        it.chapter_number = chapterNumber
        it.scanlator = scanlator
    }
}

@Serializable
internal data class AidokuPage(val url: String = "", val imageUrl: String? = null)

@Serializable
internal data class AidokuMangasPage(val mangas: List<AidokuManga>, val hasNextPage: Boolean) {
    fun toMangasPage() = MangasPage(mangas.map { it.toSManga() }, hasNextPage)
}

@Serializable
internal data class AidokuMangaUpdate(val manga: AidokuManga? = null, val chapters: List<AidokuChapter>)

/** What is kept next to an installed package. */
@Serializable
internal data class AidokuManifest(
    val entry: AidokuEntry,
    val listUrl: String,
    val sha256: String,
    /** The settings the package declared at run time, as the engine's JSON (`probe`). */
    val dynamicSettings: JsonElement? = null,
)
