package mihon.feature.novels.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Assisted
import dev.zacsweers.metro.AssistedFactory
import dev.zacsweers.metro.AssistedInject
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactory
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactoryKey
import eu.kanade.domain.source.service.SourcePreferences
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import mihon.feature.novels.NovelPluginSettings
import mihon.feature.novels.NovelSettingDefinition
import mihon.feature.novels.details.NovelCatalogCovers
import mihon.feature.novels.runtime.NovelBrowser
import mihon.feature.novels.runtime.NovelBrowserPolicy
import mihon.feature.novels.runtime.NovelPluginStorage
import mihon.feature.novels.runtime.NovelPluginStore
import mihon.feature.novels.runtime.NovelRepoEntry
import mihon.feature.novels.runtime.NovelSourceManager
import mihon.feature.sources.SourceChoices
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** One plugin's declared settings and their saved values. Every change is written at once, in the plugin's storage. */
@AssistedInject
class NovelPluginSettingsViewModel(
    @Assisted private val sourceId: Long,
    private val manager: NovelSourceManager,
    private val browser: NovelBrowser,
    private val covers: NovelCatalogCovers,
    private val network: NetworkHelper,
    private val sourcePreferences: SourcePreferences,
) : ViewModel() {

    @AssistedFactory
    @ManualViewModelAssistedFactoryKey
    @ContributesIntoMap(AppScope::class)
    interface Factory : ManualViewModelAssistedFactory {
        fun create(sourceId: Long): NovelPluginSettingsViewModel
    }

    data class State(
        val name: String = "",
        val version: String = "",
        val site: String = "",
        val definitions: List<NovelSettingDefinition> = emptyList(),
        val values: Map<String, JsonElement> = emptyMap(),
        /** The hosts the plugin used (and its site) with their "Load through browser" switch. */
        val hosts: List<Pair<String, Boolean>> = emptyList(),
        /** The source's covers are "Catalog first". */
        val catalogFirst: Boolean = false,
        /** The plugin has `getBookFiles`. */
        val bookFiles: Boolean = false,
        /** A newer version in a repository, when there is one. */
        val update: NovelRepoEntry? = null,
        /** "Show in Browse". */
        val shownInBrowse: Boolean = true,
        /** The plugin was uninstalled from here: the screen closes. */
        val removed: Boolean = false,
        val loaded: Boolean = false,
        /** Something was saved or reset: the source it came from reloads when the screen closes. */
        val changed: Boolean = false,
    )

    private val _state = MutableStateFlow(
        State(
            catalogFirst = covers.isCatalogFirst(sourceId),
            shownInBrowse = sourceId.toString() !in sourcePreferences.disabledSources.get(),
        ),
    )
    val state: StateFlow<State> = _state.asStateFlow()

    private var storage: NovelPluginStorage? = null

    init {
        viewModelScope.launch {
            runCatching {
                val plugin = manager.plugin(sourceId)
                val definitions = NovelPluginSettings.definitions(plugin.description.pluginSettings)
                val store = manager.storageOf(plugin.description.id)
                storage = store
                _state.update {
                    it.copy(
                        name = plugin.description.name,
                        version = plugin.description.version,
                        site = plugin.description.site,
                        bookFiles = plugin.description.bookFiles,
                        hosts = hostRows(plugin.description.site, plugin.requestedHosts()),
                        definitions = definitions,
                        values = withContext(Dispatchers.IO) { NovelPluginSettings.values(store, definitions) },
                    )
                }
            }
            _state.update { it.copy(loaded = true) }
            findUpdate()
        }
    }

    private suspend fun findUpdate() {
        runCatching {
            val installed = withContext(Dispatchers.IO) { manager.installed().valid }.filter { it.sourceId == sourceId }
            val (indexes, _) = manager.allIndexes()
            NovelPluginStore.updates(installed, indexes).firstOrNull()?.second
        }.getOrNull()?.let { entry -> _state.update { it.copy(update = entry) } }
    }

    fun updatePlugin() {
        val entry = _state.value.update ?: return
        viewModelScope.launch {
            runCatching { manager.install(entry) }
            _state.update { it.copy(update = null, version = entry.version, changed = true) }
        }
    }

    fun setShownInBrowse(shown: Boolean) {
        sourcePreferences.disabledSources.set(
            SourceChoices.hidden(sourcePreferences.disabledSources.get(), listOf(sourceId), hide = !shown),
        )
        _state.update { it.copy(shownInBrowse = shown) }
    }

    /** Only the cookies of the site's own host. */
    fun clearCookies() {
        val url = _state.value.site.toHttpUrlOrNull() ?: return
        network.cookieJar.remove(url)
    }

    fun uninstall() {
        viewModelScope.launch {
            val plugin =
                withContext(Dispatchers.IO) { manager.installed().valid }.firstOrNull { it.sourceId == sourceId }
                    ?: return@launch
            runCatching { manager.uninstall(plugin) }
            _state.update { it.copy(removed = true) }
        }
    }

    private fun hostRows(site: String, requested: Set<String>): List<Pair<String, Boolean>> {
        val own = site.toHttpUrlOrNull()?.host?.let(NovelBrowserPolicy::normalise)
        return (listOfNotNull(own) + requested).distinct().map { it to browser.policy.useBrowser(it) }
    }

    fun setCatalogFirst(enabled: Boolean) {
        covers.setCatalogFirst(sourceId, enabled)
        _state.update { it.copy(catalogFirst = enabled) }
    }

    fun setBrowserMode(host: String, enabled: Boolean) {
        browser.policy.setEnabled(host, enabled)
        _state.update { state -> state.copy(hosts = state.hosts.map { if (it.first == host) host to enabled else it }) }
    }

    fun set(key: String, value: JsonElement) {
        val store = storage ?: return
        _state.update { it.copy(values = it.values + (key to value), changed = true) }
        viewModelScope.launch(Dispatchers.IO) { NovelPluginSettings.save(store, key, value) }
    }

    fun reset() {
        val store = storage ?: return
        val definitions = _state.value.definitions
        _state.update {
            it.copy(values = definitions.associate { d -> d.key to d.defaultValue }, changed = true)
        }
        viewModelScope.launch(Dispatchers.IO) { NovelPluginSettings.reset(store, definitions) }
    }
}
