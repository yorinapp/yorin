package mihon.feature.cleanup

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.hippo.unifile.UniFile
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import eu.kanade.tachiyomi.data.download.DownloadManager
import eu.kanade.tachiyomi.data.download.DownloadProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import tachiyomi.domain.manga.interactor.GetFavorites
import tachiyomi.domain.manga.model.Manga
import tachiyomi.domain.source.service.SourceManager

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class StorageViewModel(
    private val getFavorites: GetFavorites,
    private val downloadManager: DownloadManager,
    private val downloadProvider: DownloadProvider,
    private val sourceManager: SourceManager,
) : ViewModel() {

    @Immutable
    data class Item(val manga: Manga, val chapters: Int, val bytes: Long)

    private val mutableItems = MutableStateFlow<List<Item>?>(null)
    val items: StateFlow<List<Item>?> = mutableItems.asStateFlow()

    init {
        load()
    }

    private fun load() {
        viewModelScope.launch {
            mutableItems.value = withContext(Dispatchers.IO) {
                getFavorites.await()
                    .mapNotNull { manga ->
                        val chapters = downloadManager.getDownloadCount(manga)
                        if (chapters == 0) return@mapNotNull null
                        val dir = downloadProvider.findMangaDir(manga.title, sourceManager.getOrStub(manga.source))
                        Item(manga, chapters, dir?.size() ?: 0)
                    }
                    .sortedByDescending { it.bytes }
            }
        }
    }

    fun delete(item: Item) {
        viewModelScope.launch {
            downloadManager.deleteManga(item.manga, sourceManager.getOrStub(item.manga.source))
            mutableItems.value = mutableItems.value?.minus(item)
        }
    }

    private fun UniFile.size(): Long = if (isDirectory) listFiles().orEmpty().sumOf { it.size() } else length()
}
