package mihon.feature.jssources

import android.content.Context
import androidx.compose.material3.SnackbarHostState
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import mihon.feature.browse.repos.RepositoryLinkError
import tachiyomi.i18n.MR

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class JsReposViewModel(
    private val context: Context,
    private val manager: JsExtensionManager,
) : ViewModel() {
    val snackbar = SnackbarHostState()
    val repositories = manager.repositories

    fun add(url: String, onDone: (Boolean) -> Unit) {
        viewModelScope.launch {
            try {
                manager.addRepository(url)
                onDone(true)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                snackbar.showSnackbar(RepositoryLinkError.message(context, e, MR.strings.repo_link_hint_js))
                onDone(false)
            }
        }
    }

    fun remove(url: String) {
        viewModelScope.launch { manager.removeRepository(url) }
    }
}
