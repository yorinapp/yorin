package mihon.feature.onboarding

import android.Manifest
import android.annotation.SuppressLint
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.core.content.getSystemService
import androidx.core.net.toUri
import androidx.lifecycle.compose.LifecycleResumeEffect
import eu.kanade.domain.ui.model.ThemeMode
import eu.kanade.domain.ui.model.setAppCompatDelegateThemeMode
import eu.kanade.presentation.components.DropdownMenu
import eu.kanade.presentation.components.DropdownMenuItem
import eu.kanade.presentation.more.settings.screen.SettingsDataScreen
import eu.kanade.presentation.more.settings.widget.AppThemeModePreferenceWidget
import eu.kanade.presentation.more.settings.widget.AppThemePreferenceWidget
import eu.kanade.presentation.util.rememberRequestPackageInstallsPermissionState
import eu.kanade.tachiyomi.data.library.LibraryUpdateWorker
import eu.kanade.tachiyomi.util.system.launchRequestPackageInstallsPermission
import eu.kanade.tachiyomi.util.system.toast
import mihon.app.di.appGraph
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Autorenew
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.CollectionsBookmark
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Explore
import mihon.icons.materialsymbols.rounded.Folder
import mihon.icons.materialsymbols.rounded.History
import mihon.icons.materialsymbols.rounded.Notifications
import mihon.icons.materialsymbols.rounded.Palette
import mihon.icons.materialsymbols.rounded.RocketLaunch
import mihon.icons.materialsymbols.rounded.Security
import mihon.icons.materialsymbols.rounded.Update
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.SettingsIcon
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.util.collectAsState

@Composable
internal fun ThemeStep() {
    val context = LocalContext.current
    val uiPreferences = remember { context.appGraph.uiPreferences }
    val themeMode by uiPreferences.themeMode.collectAsState()
    val appTheme by uiPreferences.appTheme.collectAsState()
    val amoled by uiPreferences.themeDarkAmoled.collectAsState()

    OnboardingPage(
        icon = MaterialSymbols.Rounded.Palette,
        title = stringResource(MR.strings.onboarding_theme_title),
        message = stringResource(MR.strings.onboarding_theme_message),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                listOf(ThemeMode.SYSTEM, ThemeMode.LIGHT, ThemeMode.DARK).forEach { mode ->
                    ModeTile(
                        mode = mode,
                        selected = mode == themeMode,
                        modifier = Modifier.weight(1f),
                    ) {
                        uiPreferences.themeMode.set(mode)
                        setAppCompatDelegateThemeMode(mode)
                    }
                }
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(MaterialTheme.colorScheme.card, RoundedCornerShape(18.dp))
                    .padding(vertical = 12.dp),
            ) {
                AppThemePreferenceWidget(
                    value = appTheme,
                    amoled = amoled,
                    onItemClick = { uiPreferences.appTheme.set(it) },
                )
            }
        }
    }
}

/** One of System, Light and Dark, as a tile with a preview of the mode. */
@Composable
private fun ModeTile(mode: ThemeMode, selected: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val primary = MaterialTheme.colorScheme.primary
    val label = stringResource(
        when (mode) {
            ThemeMode.SYSTEM -> MR.strings.theme_system
            ThemeMode.LIGHT -> MR.strings.theme_light
            ThemeMode.DARK -> MR.strings.theme_dark
        },
    )
    val contentColor = if (selected) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurface
    Surface(
        onClick = onClick,
        modifier = modifier.heightIn(min = 76.dp).semantics { this.selected = selected },
        shape = RoundedCornerShape(16.dp),
        color = if (selected) primary else MaterialTheme.colorScheme.card,
        contentColor = contentColor,
    ) {
        Column(
            modifier = Modifier.padding(vertical = 12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            ModeSwatch(mode)
            Text(text = label, style = MaterialTheme.typography.titleSmall)
        }
    }
}

private val LightSwatch = Color(0xFFF2F2F7)
private val DarkSwatch = Color(0xFF1C1C1E)

@Composable
private fun ModeSwatch(mode: ThemeMode) {
    val left = if (mode == ThemeMode.DARK) DarkSwatch else LightSwatch
    val right = if (mode == ThemeMode.LIGHT) LightSwatch else DarkSwatch
    Row(Modifier.size(28.dp).clip(CircleShape).border(1.dp, Color.Gray.copy(alpha = 0.5f), CircleShape)) {
        Box(Modifier.weight(1f).fillMaxHeight().background(left))
        Box(Modifier.weight(1f).fillMaxHeight().background(right))
    }
}

/** Extensions install as apps, which needs the install permission; the sources themselves come from Browse. */
@Composable
internal fun SourcesStep() {
    val context = LocalContext.current
    val installGranted = rememberRequestPackageInstallsPermissionState()

    OnboardingPage(
        icon = MaterialSymbols.Rounded.Explore,
        title = stringResource(MR.strings.onboarding_sources_title),
        message = stringResource(MR.strings.onboarding_sources_message),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            OnboardingChoice(
                title = stringResource(MR.strings.onboarding_permission_install_apps),
                detail = stringResource(MR.strings.onboarding_permission_install_apps_description),
                icon = MaterialSymbols.Rounded.Download,
                color = IosColors.Indigo,
                accessory = if (installGranted) ChoiceAccessory.Checked else ChoiceAccessory.Unchecked,
            ) {
                if (!installGranted) context.launchRequestPackageInstallsPermission()
            }
            OnboardingFootnote(stringResource(MR.strings.onboarding_sources_footnote))
        }
    }
}

/** The storage folder, a backup to restore or a fresh start. */
@Composable
internal fun LibraryStep(storageSet: Boolean, onRestore: () -> Unit, onStartFresh: () -> Unit) {
    val context = LocalContext.current
    val uriHandler = LocalUriHandler.current
    val storagePref = remember { context.appGraph.storagePreferences.baseStorageDirectory }
    val pickStorageLocation = SettingsDataScreen.storageLocationPicker(storagePref)
    val locationText = SettingsDataScreen.storageLocationText(storagePref)

    fun guarded(action: () -> Unit): () -> Unit = {
        if (storageSet) action() else context.toast(MR.strings.onboarding_pick_folder_first)
    }

    OnboardingPage(
        icon = MaterialSymbols.Rounded.CollectionsBookmark,
        title = stringResource(MR.strings.onboarding_library_title),
        message = stringResource(MR.strings.onboarding_library_message),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            OnboardingChoice(
                title = stringResource(MR.strings.pref_storage_location),
                detail = if (storageSet) locationText else stringResource(MR.strings.onboarding_storage_subtitle),
                icon = MaterialSymbols.Rounded.Folder,
                color = IosColors.Orange,
                accessory = if (storageSet) ChoiceAccessory.Checked else ChoiceAccessory.Chevron,
            ) {
                try {
                    pickStorageLocation.launch(null)
                } catch (_: ActivityNotFoundException) {
                    context.toast(MR.strings.file_picker_error)
                }
            }
            OnboardingChoice(
                title = stringResource(MR.strings.onboarding_library_restore_title),
                detail = stringResource(MR.strings.onboarding_library_restore_detail),
                icon = MaterialSymbols.Rounded.History,
                color = IosColors.Purple,
                onClick = guarded(onRestore),
            )
            OnboardingChoice(
                title = stringResource(MR.strings.onboarding_library_fresh_title),
                detail = stringResource(MR.strings.onboarding_library_fresh_detail),
                icon = MaterialSymbols.Rounded.RocketLaunch,
                color = IosColors.Pink,
                accessory = ChoiceAccessory.None,
                onClick = guarded(onStartFresh),
            )
            OnboardingFootnote(
                stringResource(
                    if (storageSet) MR.strings.onboarding_library_footnote else MR.strings.onboarding_pick_folder_first,
                ),
            )
            TextButton(
                onClick = { uriHandler.openUri(SettingsDataScreen.HELP_URL) },
                modifier = Modifier.align(Alignment.CenterHorizontally),
            ) {
                Text(stringResource(MR.strings.onboarding_storage_help_action))
            }
        }
    }
}

private val UpdateIntervals = listOf(
    0 to MR.strings.update_never,
    12 to MR.strings.update_12hour,
    24 to MR.strings.update_24hour,
    48 to MR.strings.update_48hour,
    72 to MR.strings.update_72hour,
    168 to MR.strings.update_weekly,
)

private fun intervalLabel(hours: Int) =
    UpdateIntervals.firstOrNull { it.first == hours }?.second ?: MR.strings.update_never

/** Notifications for new chapters, the battery exemption for long jobs and how often the library checks. */
@Composable
internal fun UpdatesStep() {
    val context = LocalContext.current
    val libraryPreferences = remember { context.appGraph.libraryPreferences }
    val interval by libraryPreferences.autoUpdateInterval.collectAsState()

    var notificationGranted by remember { mutableStateOf(true) }
    var batteryGranted by remember { mutableStateOf(false) }
    LifecycleResumeEffect(Unit) {
        notificationGranted = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        batteryGranted =
            context.getSystemService<PowerManager>()?.isIgnoringBatteryOptimizations(context.packageName) == true
        onPauseOrDispose {}
    }
    val notificationRequester =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            notificationGranted = granted
            if (!granted) {
                context.startActivity(
                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName),
                )
            }
        }

    OnboardingPage(
        icon = MaterialSymbols.Rounded.Notifications,
        title = stringResource(MR.strings.onboarding_updates_title),
        message = stringResource(MR.strings.onboarding_updates_message),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            OnboardingChoice(
                title = stringResource(
                    if (notificationGranted) {
                        MR.strings.onboarding_notifications_on
                    } else {
                        MR.strings.onboarding_notifications_allow
                    },
                ),
                detail = stringResource(
                    if (notificationGranted) {
                        MR.strings.onboarding_notifications_on_detail
                    } else {
                        MR.strings.onboarding_permission_notifications_description
                    },
                ),
                icon = MaterialSymbols.Rounded.Notifications,
                color = IosColors.Red,
                accessory = if (notificationGranted) ChoiceAccessory.Checked else ChoiceAccessory.Unchecked,
            ) {
                if (!notificationGranted) notificationRequester.launch(Manifest.permission.POST_NOTIFICATIONS)
            }
            OnboardingChoice(
                title = stringResource(MR.strings.onboarding_permission_ignore_battery_opts),
                detail = stringResource(MR.strings.onboarding_permission_ignore_battery_opts_description),
                icon = MaterialSymbols.Rounded.Security,
                color = IosColors.Teal,
                accessory = if (batteryGranted) ChoiceAccessory.Checked else ChoiceAccessory.Unchecked,
            ) {
                if (!batteryGranted) {
                    @SuppressLint("BatteryLife")
                    val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                        .setData("package:${context.packageName}".toUri())
                    context.startActivity(intent)
                }
            }
            Surface(shape = RoundedCornerShape(18.dp), color = MaterialTheme.colorScheme.card) {
                Row(
                    modifier = Modifier.padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    SettingsIcon(icon = MaterialSymbols.Rounded.Autorenew, color = IosColors.Green, size = 40.dp)
                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Text(
                            stringResource(MR.strings.pref_library_update_interval),
                            style = MaterialTheme.typography.titleMedium,
                        )
                        Text(
                            text = stringResource(MR.strings.onboarding_updates_auto_detail),
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    IntervalMenu(interval) {
                        libraryPreferences.autoUpdateInterval.set(it)
                        LibraryUpdateWorker.setupTask(context, it)
                    }
                }
            }
            OnboardingFootnote(stringResource(MR.strings.onboarding_updates_footnote))
        }
    }
}

@Composable
private fun IntervalMenu(current: Int, onSelect: (Int) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        Box(
            modifier = Modifier.heightIn(min = 48.dp).clickable { expanded = true }.padding(horizontal = 8.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = stringResource(intervalLabel(current)),
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.primary,
                fontWeight = FontWeight.Medium,
            )
        }
        DropdownMenu(expanded = expanded, offset = DpOffset.Zero, onDismissRequest = { expanded = false }) {
            UpdateIntervals.forEach { (hours, label) ->
                DropdownMenuItem(
                    text = { Text(stringResource(label)) },
                    onClick = {
                        expanded = false
                        onSelect(hours)
                    },
                )
            }
        }
    }
}

/** The last step: what was set up, and the way into the app. */
@Composable
internal fun DoneStep() {
    val context = LocalContext.current
    val uiPreferences = remember { context.appGraph.uiPreferences }
    val appTheme by uiPreferences.appTheme.collectAsState()
    val interval by remember { context.appGraph.libraryPreferences.autoUpdateInterval }.collectAsState()
    val storagePref = remember { context.appGraph.storagePreferences.baseStorageDirectory }

    OnboardingPage(
        icon = MaterialSymbols.Rounded.Check,
        title = stringResource(MR.strings.onboarding_done_title),
        message = stringResource(MR.strings.onboarding_done_message),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(MaterialTheme.colorScheme.card, RoundedCornerShape(18.dp))
                    .padding(vertical = 4.dp),
            ) {
                SummaryRow(
                    title = stringResource(MR.strings.onboarding_done_theme),
                    value = appTheme.titleRes?.let { stringResource(it) } ?: stringResource(MR.strings.label_default),
                    icon = MaterialSymbols.Rounded.Palette,
                    color = IosColors.Blue,
                )
                SummaryRow(
                    title = stringResource(MR.strings.pref_storage_location),
                    value = SettingsDataScreen.storageLocationText(storagePref),
                    icon = MaterialSymbols.Rounded.Folder,
                    color = IosColors.Orange,
                )
                SummaryRow(
                    title = stringResource(MR.strings.pref_library_update_interval),
                    value = stringResource(intervalLabel(interval)),
                    icon = MaterialSymbols.Rounded.Update,
                    color = IosColors.Red,
                )
            }
            OnboardingFootnote(stringResource(MR.strings.onboarding_done_footnote))
        }
    }
}

@Composable
private fun SummaryRow(
    title: String,
    value: String,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    color: Color,
) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        SettingsIcon(icon = icon, color = color, size = 28.dp)
        Text(title, style = MaterialTheme.typography.bodyLarge)
        Text(
            text = value,
            style = MaterialTheme.typography.bodyLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.weight(1f),
            textAlign = androidx.compose.ui.text.style.TextAlign.End,
            maxLines = 2,
        )
    }
}
