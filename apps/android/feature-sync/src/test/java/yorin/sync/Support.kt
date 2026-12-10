package yorin.sync

import kotlinx.coroutines.runBlocking
import java.io.File
import java.nio.file.Files

fun fixture(name: String): ByteArray = File(System.getProperty("yorin.sync.fixtures"), name).readBytes()

/** A fixture as iOS writes it: one line, no trailing newline. */
fun fixtureLine(name: String): ByteArray {
    var data = fixture(name)
    while (data.isNotEmpty() && data.last() == '\n'.code.toByte()) data = data.copyOf(data.size - 1)
    return data
}

class TempFolder : AutoCloseable {
    val root: File = Files.createTempDirectory("yorin-sync-test").toFile()
    val dir = FileSyncDir(root)
    val devices: File get() = File(root, "Shiori Sync/devices")
    val media: File get() = File(root, "Shiori Sync/media")
    val novels: File get() = File(root, "Shiori Sync/novels")

    override fun close() {
        root.deleteRecursively()
    }
}

/** An in-memory stand-in for the app's database: the state is the merged snapshot. */
class FakeStore(
    var manga: SyncSnapshot = SyncSnapshot(),
    var media: MediaSyncSnapshot = MediaSyncSnapshot(),
    var novels: NovelSyncSnapshot = NovelSyncSnapshot(),
) : SyncLocalStore {
    override suspend fun mangaSnapshot(device: SyncPositionDevice?) = manga

    override suspend fun applyManga(remotes: List<SyncSnapshot>, device: SyncPositionDevice?): MangaApplyResult {
        val merged = SyncMerge.merge(listOf(manga) + remotes).snapshot
        val before = manga.manga.associateBy { it.key }
        val report = SyncApplyReport(
            mangaAdded = merged.manga.count { it.key !in before && it.library.value.favorite },
            mangaChanged = merged.manga.count { it.key in before && before[it.key]?.library != it.library },
            chaptersChanged = merged.manga.sumOf { m ->
                val old = before[m.key]?.chapters?.associateBy { it.url }.orEmpty()
                m.chapters.count { old[it.url] != it }
            },
            categoriesChanged = if (merged.categories != manga.categories) 1 else 0,
        )
        manga = merged
        return MangaApplyResult(report, merged)
    }

    override suspend fun mediaSnapshot(device: SyncPositionDevice?) = media

    override suspend fun applyMedia(remotes: List<MediaSyncSnapshot>, device: SyncPositionDevice?): MediaApplyResult {
        val merged = SyncMerge.mergeMedia(listOf(media) + remotes).snapshot
        val before = media.media.associateBy { it.key }
        val report = MediaSyncApplyReport(
            mediaAdded = merged.media.count { it.key !in before && it.library.value.favorite },
            episodesChanged = merged.media.sumOf { m ->
                val old = before[m.key]?.episodes?.associateBy { it.url }.orEmpty()
                m.episodes.count { old[it.url] != it }
            },
        )
        media = merged
        return MediaApplyResult(report, merged)
    }

    override suspend fun novelSnapshot(device: SyncPositionDevice?) = novels

    override suspend fun applyNovels(remotes: List<NovelSyncSnapshot>, device: SyncPositionDevice?): NovelApplyResult {
        val merged = SyncMerge.mergeNovels(listOf(novels) + remotes).snapshot
        val before = novels.novels.associateBy { it.key }
        val report = NovelSyncApplyReport(
            novelsAdded = merged.novels.count { it.key !in before && it.library.value.favorite },
            chaptersChanged = merged.novels.sumOf { n ->
                val old = before[n.key]?.chapters?.associateBy { it.url }.orEmpty()
                n.chapters.count { old[it.url] != it }
            },
        )
        novels = merged
        return NovelApplyResult(report, merged)
    }
}

fun install(id: String, name: String) = SyncInstall(id, name, "Yorin", "Pixel", "0.0.1")

fun theKey() = SyncMangaKey(7, "/m/1")

fun manga(favorite: Boolean, at: Long, change: (SyncManga) -> SyncManga = { it }): SyncManga =
    change(
        SyncManga(
            key = theKey(),
            title = "Title",
            library = Stamped(SyncLibraryState(favorite, 100), at),
        ),
    )

fun chapter(url: String, read: Boolean, at: Long) = SyncChapter(url, read = Stamped(read, at))

fun snap(vararg manga: SyncManga) = SyncSnapshot(emptyList(), manga.toList())

fun runSync(
    picked: SyncDir,
    store: SyncLocalStore,
    install: SyncInstall,
    nowMs: Millis,
    novels: Boolean = false,
): SyncReport = runBlocking { runFolderSync(picked, store, install, nowMs, novels) }
