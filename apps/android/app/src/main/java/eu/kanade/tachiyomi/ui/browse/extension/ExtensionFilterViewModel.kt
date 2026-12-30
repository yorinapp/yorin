package eu.kanade.tachiyomi.ui.browse.extension

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import eu.kanade.domain.extension.interactor.GetExtensionLanguages
import eu.kanade.domain.source.interactor.ToggleLanguage
import eu.kanade.domain.source.service.SourcePreferences
import eu.kanade.tachiyomi.extension.ExtensionManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.WhileSubscribed
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import logcat.LogPriority
import mihon.feature.media.aniyomi.AniyomiExtensionManager
import mihon.feature.media.runtime.MediaSourceManager
import mihon.feature.sources.LanguageGroups
import tachiyomi.core.common.util.system.logcat
import java.util.Locale
import kotlin.time.Duration.Companion.seconds

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class ExtensionFilterViewModel(
    private val preferences: SourcePreferences,
    private val getExtensionLanguages: GetExtensionLanguages,
    private val toggleLanguage: ToggleLanguage,
    private val extensionManager: ExtensionManager,
    private val aniyomi: AniyomiExtensionManager,
    private val media: MediaSourceManager,
) : ViewModel() {

    init {
        // Repository lists that haven't loaded yet are fetched in the background; the screen doesn't wait.
        viewModelScope.launch(Dispatchers.IO) {
            if (extensionManager.availableExtensionsFlow.value.isEmpty()) {
                runCatching { extensionManager.findAvailableExtensions() }
            }
        }
        viewModelScope.launch(Dispatchers.IO) {
            if (aniyomi.available.value.isEmpty()) runCatching { media.refresh() }
        }
    }

    private val _events: Channel<ExtensionFilterEvent> = Channel()
    val events: Flow<ExtensionFilterEvent> = _events.receiveAsFlow()

    val state: StateFlow<ExtensionFilterState> = combine(
        getExtensionLanguages.subscribe(),
        preferences.enabledLanguages.changes(),
        preferences.showEveryLanguage.changes(),
        preferences.languageOrder.changes(),
    ) { extensionLanguages, enabledLanguages, showEvery, order ->
        ExtensionFilterState.Success(
            languages = extensionLanguages,
            enabledLanguages = enabledLanguages,
            showEvery = showEvery,
            mine = LanguageGroups.ordered(enabledLanguages, order, Locale.getDefault().language)
                .filter { it != LanguageGroups.ALL },
        )
    }
        .catch { throwable ->
            logcat(LogPriority.ERROR, throwable)
            _events.send(ExtensionFilterEvent.FailedFetchingLanguages)
        }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5.seconds), ExtensionFilterState.Loading)

    fun setShowEvery(showEvery: Boolean) = preferences.showEveryLanguage.set(showEvery)

    fun reorder(languages: List<String>) = preferences.languageOrder.set(languages.joinToString(","))

    fun toggle(language: String) {
        toggleLanguage.await(language)
    }
}

sealed interface ExtensionFilterEvent {
    data object FailedFetchingLanguages : ExtensionFilterEvent
}

sealed interface ExtensionFilterState {

    @Immutable
    data object Loading : ExtensionFilterState

    @Immutable
    data class Success(
        val languages: List<String>,
        val enabledLanguages: Set<String> = setOf(),
        val showEvery: Boolean = false,
        /** The enabled languages in the user's order; the first one opens first. */
        val mine: List<String> = emptyList(),
    ) : ExtensionFilterState {

        val isEmpty: Boolean
            get() = languages.isEmpty()
    }
}
