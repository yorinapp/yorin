@file:OptIn(ExperimentalSerializationApi::class)

package eu.kanade.tachiyomi.data.backup.models

import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.Serializable
import kotlinx.serialization.protobuf.ProtoNumber

@Serializable
data class Backup(
    @EncodeDefault @ProtoNumber(1) val backupManga: List<BackupManga> = emptyList(),
    @ProtoNumber(2) var backupCategories: List<BackupCategory> = emptyList(),
    // @ProtoNumber(100) var backupBrokenSources, legacy source model with non-compliant proto number,
    @ProtoNumber(101) var backupSources: List<BackupSource> = emptyList(),
    @ProtoNumber(104) var backupPreferences: List<BackupPreference> = emptyList(),
    @ProtoNumber(105) var backupSourcePreferences: List<BackupSourcePreferences> = emptyList(),
    @ProtoNumber(106) var backupExtensionStores: List<BackupExtensionStore> = emptyList(),
    // Shiori media, in Aniyomi's fields so Aniyomi restores it; written only when there is media
    @ProtoNumber(500) var isLegacy: Boolean? = null,
    @ProtoNumber(501) var backupAnime: List<BackupAnime> = emptyList(),
    @ProtoNumber(502) var backupAnimeCategories: List<BackupCategory> = emptyList(),
    @ProtoNumber(503) var backupAnimeSources: List<BackupAnimeSource> = emptyList(),
    @ProtoNumber(7700) var shioriExtras: ShioriExtras? = null,
    // Novels: the creator streams the entries, so they are written only from here when a whole Backup is encoded
    @ProtoNumber(7701) var backupNovels: List<BackupNovel> = emptyList(),
    @ProtoNumber(7702) var backupNovelCategories: List<BackupCategory> = emptyList(),
    @ProtoNumber(7703) var backupNovelSources: List<BackupAnimeSource> = emptyList(),
    @ProtoNumber(7704) var backupQueue: List<BackupQueueEntry> = emptyList(),
    // Android only: iOS and desktop skip it on read and never write it
    @ProtoNumber(7705) var backupCloudStreamRepos: List<BackupCloudStreamRepo> = emptyList(),
)
