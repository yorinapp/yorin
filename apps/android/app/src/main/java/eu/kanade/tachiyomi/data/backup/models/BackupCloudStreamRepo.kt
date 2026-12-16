package eu.kanade.tachiyomi.data.backup.models

import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.Serializable
import kotlinx.serialization.protobuf.ProtoNumber

/**
 * Top-level 7705, Android only: a CloudStream repository added here, with the extensions installed from it
 * (docs/media-backup-format.md, "CloudStream repositories (top-level 7705)"). The `.cs3` files and the extensions'
 * settings stay in the CloudStream add-on and aren't backed up; the add-on installs the extensions again. [url] and
 * [name] are always written.
 */
@OptIn(ExperimentalSerializationApi::class)
@Serializable
data class BackupCloudStreamRepo(
    @EncodeDefault @ProtoNumber(1) val url: String = "",
    @EncodeDefault @ProtoNumber(2) val name: String = "",
    @ProtoNumber(3) val extensions: List<BackupCloudStreamExtension> = emptyList(),
)

/** An extension installed from a [BackupCloudStreamRepo]: CloudStream's `internalName` (always written) and name. */
@OptIn(ExperimentalSerializationApi::class)
@Serializable
data class BackupCloudStreamExtension(
    @EncodeDefault @ProtoNumber(1) val internalName: String = "",
    @ProtoNumber(2) val name: String = "",
)
