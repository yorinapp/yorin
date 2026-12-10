package shiori.data.novel

import shiori.domain.novel.model.NovelCategory
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelHistory
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.model.NovelSourceRepo
import shiori.domain.novel.model.NovelTrack
import shiori.domain.novel.model.Novel as DomainNovel

internal fun List<String>.toGenreText(): String? = ifEmpty { null }?.joinToString(", ")

internal fun String?.toGenreList(): List<String> =
    this?.split(',')?.map { it.trim() }?.filter { it.isNotEmpty() }.orEmpty()

internal fun Novel.toDomain() = DomainNovel(
    id = _id,
    sourceId = source_id,
    url = url,
    title = title,
    author = author,
    artist = artist,
    description = description,
    genre = genre.toGenreList(),
    status = status,
    coverUrl = cover_url,
    kind = NovelKind.from(kind),
    favorite = favorite,
    dateAdded = date_added,
    lastUpdate = last_update,
    initialized = initialized,
    viewerFlags = viewer_flags,
    chapterFlags = chapter_flags,
    filePath = file_path,
    fileSha256 = file_sha256,
)

internal fun Novel_chapter.toDomain() = NovelChapter(
    id = _id,
    novelId = novel_id,
    url = url,
    name = name,
    number = number,
    volume = volume,
    sourceOrder = source_order,
    dateUpload = date_upload,
    dateFetch = date_fetch,
    read = read,
    bookmark = bookmark,
    locator = locator,
    progress = progress,
    lastRead = last_read,
    downloaded = downloaded,
)

internal fun Novel_history.toDomain() = NovelHistory(
    id = _id,
    chapterId = chapter_id,
    lastRead = last_read,
    readDurationMs = read_duration_ms,
)

internal fun Novel_category.toDomain() = NovelCategory(
    id = _id,
    name = name,
    order = sort,
    flags = flags,
    syncUuid = sync_uuid,
)

internal fun Novel_track.toDomain() = NovelTrack(
    id = _id,
    novelId = novel_id,
    trackerId = tracker_id,
    remoteId = remote_id,
    libraryId = library_id,
    title = title,
    lastChapterRead = last_chapter_read,
    totalChapters = total_chapters,
    status = status,
    score = score,
    remoteUrl = remote_url,
    startDate = start_date,
    finishDate = finish_date,
    private = private_,
)

internal fun Novel_source_repo.toDomain() = NovelSourceRepo(
    id = _id,
    url = url,
    name = name,
    kind = kind,
    addedAt = added_at,
    position = position,
)
