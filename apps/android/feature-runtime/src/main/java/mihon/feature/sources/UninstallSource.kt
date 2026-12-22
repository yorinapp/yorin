package mihon.feature.sources

import androidx.compose.material3.MenuDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import mihon.feature.managesources.ManageSection
import mihon.feature.managesources.ManageSourcesViewModel
import mihon.feature.managesources.ManagedItem
import mihon.feature.managesources.ManagedRef
import mihon.feature.managesources.RemoveDialog
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import yorin.designsystem.components.YorinDropdownMenu
import yorin.designsystem.components.YorinDropdownMenuItem

/** A source Yorin can uninstall from the device or app: APK, JS, Aniyomi, media source or novel plugin. */
val ManagedItem.canUninstall: Boolean
    get() = section == ManageSection.INSTALLED && when (ref) {
        is ManagedRef.MangaExtension,
        is ManagedRef.JsExtension,
        is ManagedRef.AniyomiExtension,
        is ManagedRef.MediaSource,
        is ManagedRef.NovelPlugin,
        -> true
        else -> false
    }

/** An installed extension (APK, Aniyomi, JS), which the source sheet words as "Uninstall extension". */
val ManagedItem.isExtension: Boolean
    get() = canUninstall && (
        ref is ManagedRef.MangaExtension || ref is ManagedRef.JsExtension || ref is ManagedRef.AniyomiExtension
        )

/** The installed row that provides [sourceId], if it can be uninstalled. */
fun uninstallableFor(items: List<ManagedItem>, sourceId: Long): ManagedItem? =
    items.firstOrNull { it.canUninstall && sourceId in it.sourceIds }

/** The installed row with this [key] (a `ManagedRef.key`), if it can be uninstalled. */
fun uninstallableByKey(items: List<ManagedItem>, key: String?): ManagedItem? =
    key?.let { items.firstOrNull { item -> item.canUninstall && item.ref.key == key } }

/** The "Uninstall" entry of a source row's long-press menu. */
@Composable
fun UninstallMenu(expanded: Boolean, onDismiss: () -> Unit, onUninstall: () -> Unit) {
    YorinDropdownMenu(expanded = expanded, onDismissRequest = onDismiss) {
        YorinDropdownMenuItem(
            label = stringResource(MR.strings.ext_uninstall),
            colors = MenuDefaults.itemColors(textColor = IosColors.Red),
            onClick = {
                onDismiss()
                onUninstall()
            },
        )
    }
}

/**
 * Asks before uninstalling [item], then removes it the way Manage sources does: Android's own dialog for an APK,
 * the JS or media store otherwise. Titles in the library stay.
 */
@Composable
fun UninstallDialog(item: ManagedItem, manage: ManageSourcesViewModel, onDismiss: () -> Unit) {
    val navigator = LocalNavigator.currentOrThrow
    val titles by manage.libraryTitles.collectAsStateWithLifecycle()
    val plan = manage.plan(listOf(item))
    RemoveDialog(
        plan = plan,
        titlesBySource = titles,
        onDismiss = onDismiss,
        onConfirm = {
            manage.remove(plan, it)
            onDismiss()
        },
        onMigrate = { id ->
            onDismiss()
            navigator.push(eu.kanade.tachiyomi.ui.browse.migration.manga.MigrateMangaScreen(id))
        },
        uninstall = true,
    )
}
