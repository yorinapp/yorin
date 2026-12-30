package mihon.feature.sources

import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.unit.DpOffset
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.components.DropdownMenu
import eu.kanade.presentation.components.DropdownMenuItem
import mihon.feature.managesources.ManageSection
import mihon.feature.managesources.ManageSourcesViewModel
import mihon.feature.managesources.ManagedItem
import mihon.feature.managesources.ManagedRef
import mihon.feature.managesources.RemoveDialog
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors

/** An installed source Yorin can take off the device or out of the app: APK, JS, Aidoku, Aniyomi, media source or novel plugin. */
val ManagedItem.canUninstall: Boolean
    get() = section == ManageSection.INSTALLED && when (ref) {
        is ManagedRef.MangaExtension,
        is ManagedRef.JsExtension,
        is ManagedRef.AidokuExtension,
        is ManagedRef.AniyomiExtension,
        is ManagedRef.MediaSource,
        is ManagedRef.NovelPlugin,
        -> true
        else -> false
    }

/** An installed extension (APK, Aniyomi, JS), which the source sheet words as "Uninstall extension". */
val ManagedItem.isExtension: Boolean
    get() = canUninstall && (
        ref is ManagedRef.MangaExtension || ref is ManagedRef.JsExtension || ref is ManagedRef.AidokuExtension ||
            ref is ManagedRef.AniyomiExtension
        )

/** The installed row that provides [sourceId], if it can be uninstalled. */
fun uninstallableFor(items: List<ManagedItem>, sourceId: Long): ManagedItem? =
    items.firstOrNull { it.canUninstall && sourceId in it.sourceIds }

/** The installed row with this [key] (a `ManagedRef.key`), if it can be uninstalled. */
fun uninstallableByKey(items: List<ManagedItem>, key: String?): ManagedItem? =
    key?.let { items.firstOrNull { item -> item.canUninstall && item.ref.key == key } }

/** The "Uninstall" entry of a source row's long-press menu in Manage sources. */
@Composable
fun UninstallMenu(expanded: Boolean, onDismiss: () -> Unit, onUninstall: () -> Unit) {
    DropdownMenu(expanded = expanded, offset = DpOffset.Zero, onDismissRequest = onDismiss) {
        DropdownMenuItem(
            text = { Text(stringResource(MR.strings.ext_uninstall), color = IosColors.Red) },
            isDestructive = true,
            onClick = {
                onDismiss()
                onUninstall()
            },
        )
    }
}

/** A source row's long-press menu: Pin, Hide from Browse and, for an installed source, Uninstall. */
@Composable
fun SourceMenu(
    expanded: Boolean,
    onDismiss: () -> Unit,
    pinned: Boolean,
    onPin: () -> Unit,
    onHide: () -> Unit,
    onUninstall: (() -> Unit)?,
) {
    DropdownMenu(expanded = expanded, onDismissRequest = onDismiss) {
        DropdownMenuItem(
            text = { Text(stringResource(if (pinned) MR.strings.action_unpin else MR.strings.action_pin)) },
            onClick = {
                onDismiss()
                onPin()
            },
        )
        DropdownMenuItem(
            text = { Text(stringResource(MR.strings.src_menu_hide)) },
            onClick = {
                onDismiss()
                onHide()
            },
        )
        if (onUninstall != null) {
            DropdownMenuItem(
                text = { Text(stringResource(MR.strings.ext_uninstall), color = IosColors.Red) },
                onClick = {
                    onDismiss()
                    onUninstall()
                },
            )
        }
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
