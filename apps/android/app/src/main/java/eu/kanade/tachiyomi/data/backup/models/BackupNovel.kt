package eu.kanade.tachiyomi.data.backup.models

import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.Serializable
import kotlinx.serialization.protobuf.ProtoNumber
import eu.kanade.tachiyomi.data.backup.models.MediaBackupFields as F

/**
 * A web novel, light novel or book (`docs/media-backup-format.md`, "Novels"). History, tracks, sources and external
 * ids reuse the anime messages, which have the same layout.
 *
 * @property kind 0 web novel, 1 light novel, 2 book.
 * @property categories the `order` of each novel category, as for manga.
 */
@OptIn(ExperimentalSerializationApi::class)
@Serializable
class BackupNovel(
    @ProtoNumber(F.NOVEL_SOURCE) var source: Long,
    @ProtoNumber(F.NOVEL_URL) var url: String,
    @ProtoNumber(F.NOVEL_TITLE) var title: String = "",
    @ProtoNumber(F.NOVEL_AUTHOR) var author: String? = null,
    @ProtoNumber(F.NOVEL_ARTIST) var artist: String? = null,
    @ProtoNumber(F.NOVEL_DESCRIPTION) var description: String? = null,
    @ProtoNumber(F.NOVEL_GENRES) var genres: List<String> = emptyList(),
    @ProtoNumber(F.NOVEL_STATUS) var status: Int = 0,
    @ProtoNumber(F.NOVEL_COVER_URL) var coverUrl: String? = null,
    @ProtoNumber(F.NOVEL_KIND) var kind: Int = 0,
    @ProtoNumber(F.NOVEL_DATE_ADDED) var dateAdded: Long = 0,
    @EncodeDefault @ProtoNumber(F.NOVEL_FAVORITE) var favorite: Boolean = false,
    @ProtoNumber(F.NOVEL_CATEGORIES) var categories: List<Long> = emptyList(),
    @ProtoNumber(F.NOVEL_CHAPTERS) var chapters: List<BackupNovelChapter> = emptyList(),
    @ProtoNumber(F.NOVEL_HISTORY) var history: List<BackupAnimeHistory> = emptyList(),
    @ProtoNumber(F.NOVEL_TRACKS) var tracks: List<BackupAnimeTracking> = emptyList(),
    @ProtoNumber(F.NOVEL_EXTERNAL_IDS) var externalIds: List<BackupExternalId> = emptyList(),
    @ProtoNumber(F.NOVEL_VIEWER_FLAGS) var viewerFlags: Int = 0,
    @ProtoNumber(F.NOVEL_ANNOTATIONS) var annotations: List<BackupNovelAnnotation> = emptyList(),
    /** When the novel was pinned to the top of the library (ms); 0 = not pinned, not written. */
    @ProtoNumber(F.NOVEL_PINNED_AT) var pinnedAt: Long = 0,
)

/**
 * @property number -1 when unknown.
 * @property volume the volume name, empty when there is none.
 * @property locator opaque, made by the shared reader.
 * @property progress 0..1 through the chapter.
 * @property lastRead when the locator was last set, ms; decides which locator wins on restore.
 */
@Serializable
class BackupNovelChapter(
    @ProtoNumber(F.NOVEL_CHAPTER_URL) var url: String,
    @ProtoNumber(F.NOVEL_CHAPTER_NAME) var name: String,
    @ProtoNumber(F.NOVEL_CHAPTER_NUMBER) var number: Float = -1F,
    @ProtoNumber(F.NOVEL_CHAPTER_VOLUME) var volume: String = "",
    @ProtoNumber(F.NOVEL_CHAPTER_READ) var read: Boolean = false,
    @ProtoNumber(F.NOVEL_CHAPTER_BOOKMARK) var bookmark: Boolean = false,
    @ProtoNumber(F.NOVEL_CHAPTER_LOCATOR) var locator: String? = null,
    @ProtoNumber(F.NOVEL_CHAPTER_PROGRESS) var progress: Double = 0.0,
    @ProtoNumber(F.NOVEL_CHAPTER_DATE_FETCH) var dateFetch: Long = 0,
    @ProtoNumber(F.NOVEL_CHAPTER_DATE_UPLOAD) var dateUpload: Long = 0,
    @ProtoNumber(F.NOVEL_CHAPTER_LAST_READ) var lastRead: Long = 0,
)

/**
 * A bookmark with a location or a highlight (`BackupNovel.19`). Restore merges by (chapterUrl, locator, kind), the
 * later [updatedAt] winning, and skips unknown kinds and colours.
 *
 * @property locator the shared reader's locator JSON.
 * @property kind 0 bookmark, 1 highlight.
 * @property color 0..3.
 */
@Serializable
class BackupNovelAnnotation(
    @ProtoNumber(F.NOVEL_ANNOTATION_CHAPTER_URL) var chapterUrl: String,
    @ProtoNumber(F.NOVEL_ANNOTATION_LOCATOR) var locator: String,
    @ProtoNumber(F.NOVEL_ANNOTATION_KIND) var kind: Long = 0,
    @ProtoNumber(F.NOVEL_ANNOTATION_COLOR) var color: Long = 0,
    @ProtoNumber(F.NOVEL_ANNOTATION_TEXT) var text: String = "",
    @ProtoNumber(F.NOVEL_ANNOTATION_NOTE) var note: String = "",
    @ProtoNumber(F.NOVEL_ANNOTATION_CREATED_AT) var createdAt: Long = 0,
    @ProtoNumber(F.NOVEL_ANNOTATION_UPDATED_AT) var updatedAt: Long = 0,
)
