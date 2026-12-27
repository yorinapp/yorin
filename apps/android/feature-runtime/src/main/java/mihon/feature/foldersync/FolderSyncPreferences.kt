package mihon.feature.foldersync

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore

/** Settings › Data and storage › Folder sync. Independent of the Yorin account. */
@Inject
@SingleIn(AppScope::class)
class FolderSyncPreferences(preferenceStore: PreferenceStore) {

    val enabled: Preference<Boolean> = preferenceStore.getBoolean("folder_sync_enabled", false)

    /** The picked folder's tree URI (`ACTION_OPEN_DOCUMENT_TREE`), empty before one is picked. */
    val treeUri: Preference<String> = preferenceStore.getString("folder_sync_tree_uri", "")

    /** The picked folder's name, for the settings row. */
    val folderName: Preference<String> = preferenceStore.getString("folder_sync_folder_name", "")

    /** When the last sync finished, in milliseconds; 0 for never. */
    val lastSync: Preference<Long> = preferenceStore.getLong("folder_sync_last_sync", 0L)

    /** The last run's summary as JSON ([StoredReport]), so the devices seen survive a restart. */
    val report: Preference<String> = preferenceStore.getString("folder_sync_report", "")
}
