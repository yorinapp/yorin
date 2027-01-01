package yorin.arch

import com.lemonappdev.konsist.api.Konsist
import com.lemonappdev.konsist.api.declaration.KoFileDeclaration
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.TestInstance
import java.io.File

@TestInstance(TestInstance.Lifecycle.PER_CLASS)
class ArchitectureInvariantsTest {
    private val androidRoot = File(requireNotNull(System.getProperty("yorin.androidRoot")))
    private val mainFiles = androidRoot.walkTopDown()
        .onEnter { it.name != "build" && !it.name.startsWith('.') }
        .filter { it.isDirectory && it.name == "main" && it.parentFile.name == "src" }
        .flatMap { directory ->
            val path = directory.relativeTo(File(Konsist.projectRootPath)).invariantSeparatorsPath
            Konsist.scopeFromDirectory(path).files
        }
        .associateBy { File(it.path).relativeTo(androidRoot).invariantSeparatorsPath }
        .filterKeys { "/build/" !in it && it.endsWith(".kt") }

    private val localIsTv = Regex("""\bLocalIsTv\b""")
    private val isTelevision = Regex("""\bisTelevision\b""")
    private val tvFlag = Regex("""\b(LocalIsTv|isTelevision)\b""")
    private val comments = Regex("""//[^\n]*|/\*[\s\S]*?\*/""")

    @Test
    fun `LocalIsTv is retired across the repo`() {
        val violations = mainFiles.filter { (_, file) ->
            file.imports.any { localIsTv.containsMatchIn(it.name) } || file.references(localIsTv)
        }
        assertViolations(violations.keys)
    }

    @Test
    fun `TV detection stays in design system and app bootstrap`() {
        val allowed = setOf(
            "design-system/src/main/java/tachiyomi/presentation/core/util/Tv.kt",
            "app/src/main/java/eu/kanade/tachiyomi/ui/main/DeepLinkRouterActivity.kt",
            "app/src/main/java/mihon/app/di/AndroidDeviceCapabilitiesFactory.kt",
        )
        val violations = mainFiles.filter { (path, file) ->
            path !in allowed &&
                (file.imports.any { isTelevision.containsMatchIn(it.name) } || file.references(isTelevision))
        }
        assertViolations(violations.keys)
    }

    @Test
    fun `feature-runtime does not branch on input profile outside allowlisted low-level files`() {
        val bannedProfile = Regex("""\b(LocalInputProfile|InputProfile|isTouch)\b""")
        val dpadRef = Regex("""\bisDpad\b""")
        val dpadAllowlist = setOf(
            "feature-runtime/src/main/java/eu/kanade/domain/base/ExtensionInstallerPreference.kt",
            "feature-runtime/src/main/java/eu/kanade/presentation/components/AppBar.kt",
            "feature-runtime/src/main/java/eu/kanade/presentation/more/settings/screen/SettingsMainScreen.kt",
            "feature-runtime/src/main/java/eu/kanade/presentation/more/settings/screen/SettingsReaderScreen.kt",
            "feature-runtime/src/main/java/eu/kanade/presentation/more/settings/screen/SettingsWatchingScreen.kt",
            "feature-runtime/src/main/java/eu/kanade/presentation/reader/ReadingModeSelectDialog.kt",
            "feature-runtime/src/main/java/eu/kanade/presentation/reader/appbars/ReaderMinimalBars.kt",
            "feature-runtime/src/main/java/eu/kanade/presentation/reader/components/ChapterNavigator.kt",
            "feature-runtime/src/main/java/eu/kanade/presentation/reader/settings/InterfacePage.kt",
            "feature-runtime/src/main/java/eu/kanade/presentation/track/TrackerSearch.kt",
            "feature-runtime/src/main/java/eu/kanade/presentation/webview/WebViewScreenContent.kt",
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/ui/base/activity/BaseActivity.kt",
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/ui/manga/MangaViewModel.kt",
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/ui/player/PlayerActivity.kt",
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/ui/reader/ReaderActivity.kt",
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/ui/reader/setting/ReaderPreferences.kt",
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/ui/reader/viewer/pager/PagerViewer.kt",
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/util/system/ContextExtensions.kt",
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/util/system/DisplayExtensions.kt",
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/util/view/ViewExtensions.kt",
            "feature-runtime/src/main/java/mihon/feature/account/AccountSettingsScreen.kt",
            "feature-runtime/src/main/java/mihon/feature/account/YorinAccount.kt",
            "feature-runtime/src/main/java/mihon/feature/account/setup/SetupUi.kt",
            "feature-runtime/src/main/java/mihon/feature/contributors/ContributorsScreen.kt",
            "feature-runtime/src/main/java/mihon/feature/media/discover/DiscoverViewModel.kt",
            "feature-runtime/src/main/java/mihon/feature/media/ui/library/MediaLibraryViewModel.kt",
            "feature-runtime/src/main/java/mihon/feature/novels/reader/NovelPdfScreen.kt",
            "feature-runtime/src/main/java/mihon/feature/novels/reader/NovelReaderActivity.kt",
            "feature-runtime/src/main/java/mihon/feature/novels/reader/NovelReaderChrome.kt",
        )
        val runtimeFiles = mainFiles.filterKeys { it.startsWith("feature-runtime/") }
        val violations = mutableSetOf<String>()
        val usedAllowlist = mutableSetOf<String>()
        for ((path, file) in runtimeFiles) {
            if (file.imports.any { bannedProfile.containsMatchIn(it.name) } || file.references(bannedProfile)) {
                violations.add(path)
            }
            if (file.references(dpadRef)) {
                if (path in dpadAllowlist) usedAllowlist.add(path) else violations.add(path)
            }
        }
        val stale = dpadAllowlist - usedAllowlist
        assertTrue(stale.isEmpty()) { "Remove stale allowlist entries: ${stale.sorted()}" }
        assertViolations(violations)
    }

    @Test
    fun `feature-runtime navigates to shell-owned screens via Route`() {
        val routedScreens = setOf(
            "eu.kanade.tachiyomi.ui.browse.source.globalsearch.GlobalSearchScreen",
            "eu.kanade.tachiyomi.ui.download.DownloadQueueScreen",
            "eu.kanade.tachiyomi.ui.home.HomeScreen",
            "eu.kanade.tachiyomi.ui.manga.MangaScreen",
            "mihon.feature.media.ui.detail.MediaDetailScreen",
            "eu.kanade.tachiyomi.ui.webview.WebViewScreen",
            "mihon.feature.novels.ui.NovelDetailScreen",
        )
        val samePackageCalls = mapOf(
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/ui/webview/" to Regex("""\bWebViewScreen\s*\("""),
            "feature-runtime/src/main/java/mihon/feature/novels/ui/" to Regex("""\bNovelDetailScreen\s*\("""),
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/ui/browse/source/globalsearch/" to
                Regex("""\bGlobalSearchScreen\s*\("""),
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/ui/download/" to Regex("""\bDownloadQueueScreen\b"""),
        )
        val definingFiles = setOf(
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/ui/webview/WebViewScreen.kt",
            "feature-runtime/src/main/java/mihon/feature/novels/ui/NovelDetailScreen.kt",
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/ui/browse/source/globalsearch/GlobalSearchScreen.kt",
            "feature-runtime/src/main/java/eu/kanade/tachiyomi/ui/download/DownloadQueueScreen.kt",
        )
        val violations = mainFiles.filter { (path, file) ->
            if (!path.startsWith("feature-runtime/")) return@filter false
            if (file.imports.any { it.name in routedScreens }) return@filter true
            if (path in definingFiles) return@filter false
            samePackageCalls.any { (prefix, pattern) -> path.startsWith(prefix) && file.references(pattern) }
        }
        assertViolations(violations.keys)
    }

    @Test
    fun `raw Material 3 overlays and inputs stay in design system`() {
        val banned = setOf(
            "androidx.compose.material3.AlertDialog",
            "androidx.compose.material3.ModalBottomSheet",
            "androidx.compose.material3.ExposedDropdownMenuBox",
            "androidx.compose.material3.DropdownMenu",
            "androidx.compose.material3.TextField",
            "androidx.compose.material3.OutlinedTextField",
            "androidx.compose.material3.Slider",
        )
        val violations = mainFiles.filter { (path, file) ->
            !path.startsWith("design-system/") && file.imports.any { it.name in banned }
        }
        assertViolations(violations.keys)
    }

    @Test
    fun `shells and shared UI stay isolated`() {
        val phoneScreens = setOf(
            "eu.kanade.tachiyomi.ui.browse.source.globalsearch.GlobalSearchScreen",
            "eu.kanade.tachiyomi.ui.download.DownloadQueueScreen",
            "eu.kanade.tachiyomi.ui.home.HomeScreen",
            "eu.kanade.tachiyomi.ui.manga.MangaScreen",
            "mihon.feature.media.ui.detail.MediaDetailScreen",
            "mihon.feature.media.ui.search.MediaSearchScreen",
        )
        val violations = mainFiles.filter { (path, file) ->
            file.imports.any { import ->
                val name = import.name
                when (path.substringBefore('/')) {
                    "shell-mobile" -> name.inPackage("androidx.tv") || name.inPackage("yorin.shell.tv") ||
                        name.inPackage("mihon.feature.tv")
                    "shell-tv" -> name.inPackage("yorin.shell.mobile") || name in phoneScreens
                    "feature-runtime" -> name.inPackage("androidx.tv") || name.inPackage("yorin.shell.tv") ||
                        name.inPackage("yorin.shell.mobile") || name.inPackage("mihon.feature.tv")
                    "app" -> name.inPackage("androidx.tv")
                    else -> false
                }
            }
        }.keys.toMutableSet()
        val bannedDependencies = mapOf(
            "shell-mobile/build.gradle.kts" to
                Regex("""\b(shellTv|tvMaterial|shell-tv|tv\.material)\b|androidx\.tv:tv-material"""),
            "shell-tv/build.gradle.kts" to Regex("""\b(shellMobile|shell-mobile)\b"""),
            "feature-runtime/build.gradle.kts" to
                Regex("""\b(shellTv|shellMobile|tvMaterial|shell-tv|shell-mobile)\b|androidx\.tv:tv-material"""),
            "app/build.gradle.kts" to Regex("""\btvMaterial\b|androidx\.tv:tv-material"""),
        )
        for ((path, banned) in bannedDependencies) {
            val script = androidRoot.resolve(path)
            if (script.exists() && banned.containsMatchIn(script.readText().replace(comments, ""))) {
                violations.add(path)
            }
        }
        assertViolations(violations)
    }

    @Test
    fun `ViewModels do not import UI or TV detection`() {
        val violations = mainFiles.filter { (_, file) ->
            val impure = file.imports.any {
                it.name.inPackage("androidx.compose.ui") || it.name.inPackage("android.view") ||
                    tvFlag.containsMatchIn(it.name)
            }
            impure && file.hasClass { declaration ->
                declaration.name.endsWith("ViewModel") ||
                    declaration.hasParent { it.name.substringAfterLast('.') == "ViewModel" }
            }
        }
        assertViolations(violations.keys)
    }

    @Test
    fun `TV does not wrap phone screens or pages`() {
        val wrapper = Regex("""\b(TvPhoneScreen|TvPhonePage)\b""")
        val violations = mainFiles.filterValues { it.references(wrapper) }
        assertViolations(violations.keys)
    }

    private fun String.inPackage(name: String) = this == name || startsWith("$name.")

    private fun KoFileDeclaration.references(symbol: Regex) =
        symbol.containsMatchIn(text) && symbol.containsMatchIn(text.replace(comments, " "))

    private fun assertViolations(actual: Set<String>) {
        assertTrue(actual.isEmpty()) {
            "Architecture violations found: ${actual.sorted()}"
        }
    }
}
