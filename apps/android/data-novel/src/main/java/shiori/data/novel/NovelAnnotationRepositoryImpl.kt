package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import app.cash.sqldelight.async.coroutines.awaitAsOne
import app.cash.sqldelight.async.coroutines.awaitAsOneOrNull
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesBinding
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import shiori.domain.novel.model.NovelAnnotation
import shiori.domain.novel.repository.NovelAnnotationRepository

/** The `novel_annotation` table; the same rules as iOS `NovelAnnotations.swift` and desktop `novel_annotations.rs`. */
@Inject
@SingleIn(AppScope::class)
@ContributesBinding(AppScope::class)
class NovelAnnotationRepositoryImpl(
    private val database: NovelDatabase,
) : NovelAnnotationRepository {

    private val queries get() = database.novel_annotationQueries

    override suspend fun getByNovelId(novelId: Long, chapterUrl: String?): List<NovelAnnotation> {
        val rows = if (chapterUrl == null) {
            queries.getByNovelId(novelId).awaitAsList()
        } else {
            queries.getByChapter(novelId, chapterUrl).awaitAsList()
        }
        return rows.map { it.toDomain() }
    }

    override suspend fun getForBackup(novelId: Long): List<NovelAnnotation> =
        queries.getForBackup(novelId).awaitAsList().map { it.toDomain() }

    override suspend fun save(annotation: NovelAnnotation, now: Long): NovelAnnotation =
        database.transactionWithResult {
            val color = annotation.color.coerceIn(0, NovelAnnotation.MAX_COLOR)
            val text = NovelAnnotation.clampText(annotation.text)
            val stored = if (annotation.id >= 0) {
                queries.getById(annotation.id).awaitAsOneOrNull()
            } else {
                queries.getByKey(annotation.novelId, annotation.chapterUrl, annotation.locator, annotation.kind)
                    .awaitAsOneOrNull()
            }
            val id = if (stored != null) {
                queries.update(
                    chapterUrl = annotation.chapterUrl,
                    locator = annotation.locator,
                    kind = annotation.kind,
                    color = color,
                    text = text,
                    note = annotation.note,
                    createdAt = stored.created_at,
                    updatedAt = now,
                    id = stored._id,
                )
                stored._id
            } else {
                queries.insert(
                    novelId = annotation.novelId,
                    chapterUrl = annotation.chapterUrl,
                    locator = annotation.locator,
                    kind = annotation.kind,
                    color = color,
                    text = text,
                    note = annotation.note,
                    createdAt = now,
                    updatedAt = now,
                )
                queries.lastInsertedId().awaitAsOne()
            }
            queries.getById(id).awaitAsOne().toDomain()
        }

    override suspend fun delete(id: Long) {
        queries.delete(id)
    }

    override suspend fun restore(novelId: Long, annotations: List<NovelAnnotation>): Int {
        var added = 0
        for (backup in annotations) {
            if (!NovelAnnotation.isKnownKind(backup.kind) || backup.color !in 0..NovelAnnotation.MAX_COLOR) continue
            if (backup.chapterUrl.isEmpty() || backup.locator.isEmpty()) continue
            val text = NovelAnnotation.clampText(backup.text)
            val stored = queries.getByKey(novelId, backup.chapterUrl, backup.locator, backup.kind).awaitAsOneOrNull()
            if (stored != null) {
                val created = earliest(stored.created_at, backup.createdAt)
                val backupWins = backup.updatedAt > stored.updated_at
                queries.update(
                    chapterUrl = stored.chapter_url,
                    locator = stored.locator,
                    kind = stored.kind,
                    color = if (backupWins) backup.color else stored.color,
                    text = if (backupWins) text else stored.text,
                    note = if (backupWins) backup.note else stored.note,
                    createdAt = created,
                    updatedAt = if (backupWins) backup.updatedAt else stored.updated_at,
                    id = stored._id,
                )
            } else {
                queries.insert(
                    novelId = novelId,
                    chapterUrl = backup.chapterUrl,
                    locator = backup.locator,
                    kind = backup.kind,
                    color = backup.color,
                    text = text,
                    note = backup.note,
                    createdAt = backup.createdAt,
                    updatedAt = backup.updatedAt,
                )
                added++
            }
        }
        return added
    }

    private fun earliest(a: Long, b: Long): Long = when {
        a == 0L -> b
        b == 0L -> a
        else -> minOf(a, b)
    }
}

internal fun Novel_annotation.toDomain() = NovelAnnotation(
    id = _id,
    novelId = novel_id,
    chapterUrl = chapter_url,
    locator = locator,
    kind = kind,
    color = color,
    text = text,
    note = note,
    createdAt = created_at,
    updatedAt = updated_at,
)
