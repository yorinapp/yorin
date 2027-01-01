package eu.kanade.presentation.reader.settings

import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import eu.kanade.domain.manga.model.readerOrientation
import eu.kanade.domain.manga.model.readingMode
import eu.kanade.tachiyomi.ui.reader.setting.ReaderOrientation
import eu.kanade.tachiyomi.ui.reader.setting.ReaderPreferences
import eu.kanade.tachiyomi.ui.reader.setting.ReaderSettingsViewModel
import eu.kanade.tachiyomi.ui.reader.setting.ReadingMode
import eu.kanade.tachiyomi.ui.reader.viewer.PageWidth
import eu.kanade.tachiyomi.ui.reader.viewer.webgpu.WebGpuViewerSettings
import eu.kanade.tachiyomi.ui.reader.viewer.webtoon.StripLayout
import mihon.feature.autoscroll.AutoPageSettings
import mihon.feature.autoscroll.AutoScrollSettings
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.CheckboxItem
import tachiyomi.presentation.core.components.FilterPill
import tachiyomi.presentation.core.components.HeadingItem
import tachiyomi.presentation.core.components.IosOptionGroup
import tachiyomi.presentation.core.components.SettingsChipRow
import tachiyomi.presentation.core.components.SliderItem
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import yorin.designsystem.theme.LocalDeviceCapabilities
import java.text.NumberFormat

@Composable
internal fun ColumnScope.ReadingModePage(viewModel: ReaderSettingsViewModel) {
    val isWebGpu by viewModel.isWebGpu.collectAsState()
    if (isWebGpu) {
        WebGpuViewerSettings(viewModel)
        return
    }

    HeadingItem(MR.strings.pref_category_for_this_series)
    val manga by viewModel.mangaFlow.collectAsState()
    val readingMode = remember(manga) { ReadingMode.fromPreference(manga?.readingMode?.toInt()) }
    SettingsChipRow(MR.strings.pref_category_reading_mode) {
        ReadingMode.entries.map {
            FilterPill(
                selected = it == readingMode,
                onClick = { viewModel.setReadingMode(it) },
                label = { Text(stringResource(it.stringRes)) },
            )
        }
    }

    if (LocalDeviceCapabilities.current.supportsOrientationLock) {
        val orientation = remember(manga) { ReaderOrientation.fromPreference(manga?.readerOrientation?.toInt()) }
        SettingsChipRow(MR.strings.rotation_type) {
            ReaderOrientation.entries.map {
                FilterPill(
                    selected = it == orientation,
                    onClick = { viewModel.setOrientation(it) },
                    label = { Text(stringResource(it.stringRes)) },
                )
            }
        }
    }

    PageWidthSetting(viewModel)

    val resolvedReadingMode by viewModel.readingMode.collectAsState()
    if (resolvedReadingMode.type is ReadingMode.ViewerType.Webtoon) {
        WebtoonViewerSettings(viewModel)
    } else {
        PagerViewerSettings(viewModel)
    }
}

@Composable
private fun ColumnScope.PageWidthSetting(viewModel: ReaderSettingsViewModel) {
    val configuration = LocalConfiguration.current
    val metrics = LocalContext.current.resources.displayMetrics
    val isWide = PageWidth.isWide(metrics.widthPixels, metrics.heightPixels, configuration.smallestScreenWidthDp)
    if (!isWide) return
    val numberFormat = remember { NumberFormat.getPercentInstance() }
    val pageWidth by viewModel.preferences.readerPageWidth.collectAsState()
    SettingsChipRow(MR.strings.pref_reader_page_width) {
        PageWidth.choices.map {
            FilterPill(
                selected = it == pageWidth,
                onClick = { viewModel.preferences.readerPageWidth.set(it) },
                label = {
                    Text(
                        if (it == PageWidth.FULL) {
                            stringResource(MR.strings.pref_reader_page_width_full)
                        } else {
                            numberFormat.format(it / 100f)
                        },
                    )
                },
            )
        }
    }
}

@Composable
private fun ColumnScope.PagerViewerSettings(viewModel: ReaderSettingsViewModel) {
    HeadingItem(MR.strings.pager_viewer)

    val navigationModePager by viewModel.preferences.navigationModePager.collectAsState()
    val pagerNavInverted by viewModel.preferences.pagerNavInverted.collectAsState()
    TapZonesItems(
        selected = navigationModePager,
        onSelect = viewModel.preferences.navigationModePager::set,
        invertMode = pagerNavInverted,
        onSelectInvertMode = viewModel.preferences.pagerNavInverted::set,
    )

    val imageScaleType by viewModel.preferences.imageScaleType.collectAsState()
    SettingsChipRow(MR.strings.pref_image_scale_type) {
        ReaderPreferences.ImageScaleType.mapIndexed { index, it ->
            FilterPill(
                selected = imageScaleType == index + 1,
                onClick = { viewModel.preferences.imageScaleType.set(index + 1) },
                label = { Text(stringResource(it)) },
            )
        }
    }

    val zoomStart by viewModel.preferences.zoomStart.collectAsState()
    SettingsChipRow(MR.strings.pref_zoom_start) {
        ReaderPreferences.ZoomStart.mapIndexed { index, it ->
            FilterPill(
                selected = zoomStart == index + 1,
                onClick = { viewModel.preferences.zoomStart.set(index + 1) },
                label = { Text(stringResource(it)) },
            )
        }
    }

    IosOptionGroup {
        CheckboxItem(
            label = stringResource(MR.strings.pref_crop_borders),
            pref = viewModel.preferences.cropBorders,
        )

        CheckboxItem(
            label = stringResource(MR.strings.pref_landscape_zoom),
            pref = viewModel.preferences.landscapeZoom,
        )

        CheckboxItem(
            label = stringResource(MR.strings.pref_navigate_pan),
            pref = viewModel.preferences.navigateToPan,
        )

        val readingMode by viewModel.readingMode.collectAsState()
        val dualPageView by viewModel.preferences.dualPageView.collectAsState()
        val isHorizontal = readingMode != ReadingMode.VERTICAL
        if (isHorizontal) DualPageViewChips(viewModel, dualPageView)

        if (!isHorizontal || !dualPageView.showsSpreads(LocalConfiguration.current)) {
            val dualPageSplitPaged by viewModel.preferences.dualPageSplitPaged.collectAsState()
            CheckboxItem(
                label = stringResource(MR.strings.pref_dual_page_split),
                pref = viewModel.preferences.dualPageSplitPaged,
            )

            if (dualPageSplitPaged) {
                CheckboxItem(
                    label = stringResource(MR.strings.pref_dual_page_invert),
                    pref = viewModel.preferences.dualPageInvertPaged,
                )
            }

            val dualPageRotateToFit by viewModel.preferences.dualPageRotateToFit.collectAsState()
            CheckboxItem(
                label = stringResource(MR.strings.pref_page_rotate),
                pref = viewModel.preferences.dualPageRotateToFit,
            )

            if (dualPageRotateToFit) {
                CheckboxItem(
                    label = stringResource(MR.strings.pref_page_rotate_invert),
                    pref = viewModel.preferences.dualPageRotateToFitInvert,
                )
            }
        }
    }

    HeadingItem(MR.strings.auto_page_turn)
    AutoPageSettings(viewModel)
}

@Composable
private fun ColumnScope.WebtoonViewerSettings(viewModel: ReaderSettingsViewModel) {
    val numberFormat = remember { NumberFormat.getPercentInstance() }

    HeadingItem(MR.strings.webtoon_viewer)

    val navigationModeWebtoon by viewModel.preferences.navigationModeWebtoon.collectAsState()
    val webtoonNavInverted by viewModel.preferences.webtoonNavInverted.collectAsState()
    TapZonesItems(
        selected = navigationModeWebtoon,
        onSelect = viewModel.preferences.navigationModeWebtoon::set,
        invertMode = webtoonNavInverted,
        onSelectInvertMode = viewModel.preferences.webtoonNavInverted::set,
    )

    val webtoonSidePadding by viewModel.preferences.webtoonSidePadding.collectAsState()
    SliderItem(
        value = webtoonSidePadding,
        valueRange = ReaderPreferences.let { it.WEBTOON_PADDING_MIN..it.WEBTOON_PADDING_MAX },
        label = stringResource(MR.strings.pref_webtoon_side_padding),
        valueString = numberFormat.format(webtoonSidePadding / 100f),
        onChange = {
            viewModel.preferences.webtoonSidePadding.set(it)
        },
        pillColor = MaterialTheme.colorScheme.surfaceContainerHighest,
    )

    val readingMode by viewModel.readingMode.collectAsState()
    if (readingMode == ReadingMode.WEBTOON) {
        val pageGap by viewModel.preferences.webtoonPageGap.collectAsState()
        SettingsChipRow(MR.strings.pref_webtoon_page_gap) {
            StripLayout.gaps.map {
                FilterPill(
                    selected = it == pageGap,
                    onClick = { viewModel.preferences.webtoonPageGap.set(it) },
                    label = { Text(if (it == 0) stringResource(MR.strings.off) else "$it dp") },
                )
            }
        }
    }

    IosOptionGroup {
        CheckboxItem(
            label = stringResource(MR.strings.pref_crop_borders),
            pref = viewModel.preferences.cropBordersWebtoon,
        )

        val dualPageSplitWebtoon by viewModel.preferences.dualPageSplitWebtoon.collectAsState()
        CheckboxItem(
            label = stringResource(MR.strings.pref_dual_page_split),
            pref = viewModel.preferences.dualPageSplitWebtoon,
        )

        if (dualPageSplitWebtoon) {
            CheckboxItem(
                label = stringResource(MR.strings.pref_dual_page_invert),
                pref = viewModel.preferences.dualPageInvertWebtoon,
            )
        }

        val dualPageRotateToFitWebtoon by viewModel.preferences.dualPageRotateToFitWebtoon.collectAsState()
        CheckboxItem(
            label = stringResource(MR.strings.pref_page_rotate),
            pref = viewModel.preferences.dualPageRotateToFitWebtoon,
        )

        if (dualPageRotateToFitWebtoon) {
            CheckboxItem(
                label = stringResource(MR.strings.pref_page_rotate_invert),
                pref = viewModel.preferences.dualPageRotateToFitInvertWebtoon,
            )
        }

        if (LocalDeviceCapabilities.current.supportsTouchGestures) {
            CheckboxItem(
                label = stringResource(MR.strings.pref_double_tap_zoom),
                pref = viewModel.preferences.webtoonDoubleTapZoomEnabled,
            )
        }
        CheckboxItem(
            label = stringResource(MR.strings.pref_webtoon_disable_zoom_out),
            pref = viewModel.preferences.webtoonDisableZoomOut,
        )
    }

    HeadingItem(MR.strings.auto_scroll)
    AutoScrollSettings(viewModel)
}

@Composable
internal fun TapZonesItems(
    selected: Int,
    onSelect: (Int) -> Unit,
    invertMode: ReaderPreferences.TappingInvertMode,
    onSelectInvertMode: (ReaderPreferences.TappingInvertMode) -> Unit,
) {
    // A remote has no taps, and its arrows don't go by the zones
    if (!LocalDeviceCapabilities.current.supportsTouchGestures) return

    SettingsChipRow(MR.strings.pref_viewer_nav) {
        ReaderPreferences.TapZones.mapIndexed { index, it ->
            FilterPill(
                selected = selected == index,
                onClick = { onSelect(index) },
                label = { Text(stringResource(it)) },
            )
        }
    }

    if (selected != 5) {
        SettingsChipRow(MR.strings.pref_read_with_tapping_inverted) {
            ReaderPreferences.TappingInvertMode.entries.map {
                FilterPill(
                    selected = it == invertMode,
                    onClick = { onSelectInvertMode(it) },
                    label = { Text(stringResource(it.titleRes)) },
                )
            }
        }
    }
}

@Composable
internal fun DualPageViewChips(viewModel: ReaderSettingsViewModel, selected: ReaderPreferences.DualPageView) {
    SettingsChipRow(MR.strings.pref_dual_page_view) {
        ReaderPreferences.DualPageView.entries.forEach {
            FilterPill(
                selected = it == selected,
                onClick = { viewModel.preferences.dualPageView.set(it) },
                label = { Text(stringResource(it.titleRes)) },
            )
        }
    }
}
