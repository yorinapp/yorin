package yorin.sync

import java.io.IOException

/*
 * One sync (iOS SyncEngine.swift; port of apps/desktop/crates/yorin-sync/src/engine.rs): read every other device's
 * files, merge them into the database, publish this device's merged state; the same for media. Safe to run any
 * number of times on any number of devices: merging is idempotent and each device writes only its own files.
 */

/** An unchanged file is still rewritten after this long, so the others see the device is alive (6 h). */
const val HEARTBEAT_MS: Long = 6 * 3600 * 1000L

/** This install, as it appears in the folder. */
data class SyncInstall(
    /** Random, made once per install. */
    val installId: String,
    val name: String,
    /** The app, e.g. "Yorin". */
    val brand: String,
    val model: String,
    val appVersion: String,
) {
    internal fun syncDevice() = SyncDevice(installId, name, brand, model, appVersion)

    internal fun positionDevice() = SyncPositionDevice(installId, name)
}

/** Another device seen in the folder (`SyncPeer`). */
data class RemoteDevice(
    val id: String,
    val name: String,
    val brand: String,
    val model: String,
    val appVersion: String,
    /** When it last wrote its manga file (or its media file, for a device seen only there). */
    val writtenAt: Millis,
    /** Manga in its library. */
    val libraryCount: Int,
)

/** Another device's custom cover (or its reset) for a manga, merged across devices; Android does not use them. */
data class RemoteCover(val source: Long, val url: String, val name: String?, val updatedAt: Millis)

/** What a sync did. */
data class SyncReport(
    val devicesRead: List<RemoteDevice> = emptyList(),
    /** iCloud placeholders (`.<name>.icloud`) skipped, read on a later sync. */
    val pendingPlaceholders: Int = 0,
    /** Their names (`media/` prefixed for media files). */
    val pending: List<String> = emptyList(),
    /** Files with `mr` newer than this reader, each as "name: <iOS message>". */
    val skippedNewer: List<String> = emptyList(),
    val wroteManga: Boolean = false,
    val wroteMedia: Boolean = false,
    val wroteNovels: Boolean = false,
    /** Whether anything here changed from the other devices. */
    val changedLocal: Boolean = false,
    val manga: SyncApplyReport = SyncApplyReport(),
    val media: MediaSyncApplyReport = MediaSyncApplyReport(),
    val novels: NovelSyncApplyReport = NovelSyncApplyReport(),
    val remoteCovers: List<RemoteCover> = emptyList(),
    /** Files that could not be read, "name: reason". */
    val errors: List<String> = emptyList(),
    /** The other devices' settings (`x.st`), merged per key (latest wins). */
    val remoteSettings: Map<String, Stamped<SyncSettingValue>> = emptyMap(),
)

/**
 * One full pass, as iOS `SyncEngine.run` (manga, media, then novels). [picked] is the folder the user picked; `Shiori
 * Sync` is created inside it. Unreadable and newer files are reported, not thrown; a folder or database failure
 * throws. With [novels] off (Novels not enabled on this device) `novels/` is never looked at, read or written.
 */
@Throws(IOException::class)
suspend fun runFolderSync(
    picked: SyncDir,
    store: SyncLocalStore,
    install: SyncInstall,
    nowMs: Millis,
    novels: Boolean = false,
): SyncReport {
    val folder = SyncFolder(picked)
    val me = install.syncDevice()
    val position = install.positionDevice()
    val pending = ArrayList<String>()
    val errors = ArrayList<String>()
    val skippedNewer = ArrayList<String>()

    fun problem(name: String, error: FileError) {
        when (error) {
            is FileError.NewerFormat -> skippedNewer.add("$name: ${error.message}")
            is FileError.Invalid -> errors.add("$name: ${error.message}")
        }
    }

    fun <F> readAll(
        listing: Listing,
        ownName: String,
        label: String,
        read: (String) -> ByteArray,
        decode: (ByteArray) -> F,
        installIdOf: (F) -> String,
    ): Pair<F?, List<F>> {
        var own: F? = null
        val remotes = ArrayList<F>()
        for (name in listing.ready) {
            val isOwn = name == ownName
            try {
                val file = decode(
                    try {
                        read(name)
                    } catch (e: FolderAccessLostException) {
                        throw e
                    } catch (e: IOException) {
                        throw FileError.Invalid(e.message.orEmpty())
                    },
                )
                when {
                    isOwn -> own = file
                    installIdOf(file) == install.installId -> {}
                    else -> remotes.add(file)
                }
            } catch (e: FileError) {
                // Our own file unreadable is not a problem: it is about to be rewritten.
                if (!isOwn) problem("$label$name", e)
            }
        }
        return own to remotes
    }

    // Manga.
    val mangaListing = folder.list()
    pending.addAll(mangaListing.pending)
    val (ownManga, mangaRemotes) = readAll(
        mangaListing,
        SyncFolder.fileName(install.installId),
        "",
        folder::read,
        SyncFile::decode,
    ) { it.device.installId }
    val mangaResult = store.applyManga(mangaRemotes.map { it.snapshot }, position)
    val extras = SyncExtras.merge(mangaRemotes.mapNotNull { it.extras })
    val remoteCovers = extras.covers.mapNotNull { (key, stamped) ->
        val k = SyncExtras.mangaKey(key) ?: return@mapNotNull null
        RemoteCover(k.source, k.url, stamped.value, stamped.updatedAt)
    }
    // Android publishes no settings and no covers: no extras, `"x"` left out.
    val mangaFile = SyncFile.create(me, nowMs, mangaResult.snapshot)
    val mangaUnchanged = ownManga != null &&
        ownManga.snapshot == mangaFile.snapshot &&
        ownManga.extras == mangaFile.extras &&
        ownManga.device == mangaFile.device &&
        ownManga.format == mangaFile.format &&
        nowMs - ownManga.writtenAt < HEARTBEAT_MS
    var wroteManga = false
    if (!mangaUnchanged) {
        folder.write(mangaFile.encoded(), install.installId)
        wroteManga = true
    }
    val devices = ArrayList<RemoteDevice>()
    for (f in mangaRemotes) {
        devices.add(
            RemoteDevice(
                f.device.installId,
                f.device.name,
                f.device.brand,
                f.device.model,
                f.device.appVersion,
                f.writtenAt,
                f.snapshot.manga.count { it.library.value.favorite },
            ),
        )
    }

    // Media.
    val mediaListing = folder.listMedia()
    pending.addAll(mediaListing.pending.map { "media/$it" })
    val (ownMedia, mediaRemotes) = readAll(
        mediaListing,
        SyncFolder.mediaFileName(install.installId),
        "media/",
        folder::readMedia,
        MediaSyncFile::decode,
    ) { it.device.installId }
    val mediaResult = store.applyMedia(mediaRemotes.map { it.snapshot }, position)
    val mediaFile = MediaSyncFile.create(me, nowMs, mediaResult.snapshot)
    // A device that has never had any media writes no media file.
    val skipMedia = if (ownMedia != null) {
        ownMedia.snapshot == mediaFile.snapshot &&
            ownMedia.device == mediaFile.device &&
            ownMedia.format == mediaFile.format &&
            nowMs - ownMedia.writtenAt < HEARTBEAT_MS
    } else {
        mediaFile.snapshot.isEmpty()
    }
    var wroteMedia = false
    if (!skipMedia) {
        folder.writeMedia(mediaFile.encoded(), install.installId)
        wroteMedia = true
    }
    for (remote in mediaRemotes) {
        val index = devices.indexOfFirst { it.id == remote.device.installId }
        if (index >= 0) {
            devices[index] = devices[index].copy(writtenAt = maxOf(devices[index].writtenAt, remote.writtenAt))
        } else {
            devices.add(
                RemoteDevice(
                    remote.device.installId,
                    remote.device.name,
                    remote.device.brand,
                    remote.device.model,
                    remote.device.appVersion,
                    remote.writtenAt,
                    0,
                ),
            )
        }
    }

    // Novels. A device that has never had a novel writes no file.
    var novelResult = NovelApplyResult(NovelSyncApplyReport(), NovelSyncSnapshot())
    var wroteNovels = false
    if (novels) {
        val novelListing = folder.listNovels()
        pending.addAll(novelListing.pending.map { "novels/$it" })
        val (ownNovels, novelRemotes) = readAll(
            novelListing,
            SyncFolder.novelFileName(install.installId),
            "novels/",
            folder::readNovels,
            NovelSyncFile::decode,
        ) { it.device.installId }
        novelResult = store.applyNovels(novelRemotes.map { it.snapshot }, position)
        val novelFile = NovelSyncFile.create(me, nowMs, novelResult.snapshot)
        val skipNovels = if (ownNovels != null) {
            ownNovels.snapshot == novelFile.snapshot &&
                ownNovels.device == novelFile.device &&
                ownNovels.format == novelFile.format &&
                nowMs - ownNovels.writtenAt < HEARTBEAT_MS
        } else {
            novelFile.snapshot.isEmpty()
        }
        if (!skipNovels) {
            folder.writeNovels(novelFile.encoded(), install.installId)
            wroteNovels = true
        }
        for (remote in novelRemotes) {
            val index = devices.indexOfFirst { it.id == remote.device.installId }
            if (index >= 0) {
                devices[index] = devices[index].copy(writtenAt = maxOf(devices[index].writtenAt, remote.writtenAt))
            } else {
                devices.add(
                    RemoteDevice(
                        remote.device.installId,
                        remote.device.name,
                        remote.device.brand,
                        remote.device.model,
                        remote.device.appVersion,
                        remote.writtenAt,
                        0,
                    ),
                )
            }
        }
    }

    return SyncReport(
        devicesRead = devices,
        pendingPlaceholders = pending.size,
        pending = pending,
        skippedNewer = skippedNewer,
        wroteManga = wroteManga,
        wroteMedia = wroteMedia,
        wroteNovels = wroteNovels,
        changedLocal = mangaResult.report.total > 0 || mediaResult.report.total > 0 ||
            novelResult.report.total > 0,
        manga = mangaResult.report,
        media = mediaResult.report,
        novels = novelResult.report,
        remoteCovers = remoteCovers,
        errors = errors,
        remoteSettings = extras.settings,
    )
}
