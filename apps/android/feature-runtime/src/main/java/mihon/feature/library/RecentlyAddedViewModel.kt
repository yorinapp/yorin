package mihon.feature.library

import androidx.lifecycle.ViewModel
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import mihon.feature.media.ui.MediaMode
import shiori.domain.media.model.Media
import shiori.domain.media.repository.MediaRepository
import shiori.domain.novel.model.LibraryNovel
import shiori.domain.novel.repository.NovelRepository
import tachiyomi.domain.library.model.LibraryManga
import tachiyomi.domain.manga.interactor.GetLibraryManga

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class RecentlyAddedViewModel(
    private val getLibraryManga: GetLibraryManga,
    private val mediaRepository: MediaRepository,
    private val novelRepository: NovelRepository,
) : ViewModel() {

    val manga: Flow<List<LibraryManga>> = getLibraryManga.subscribe().map { library ->
        RecentlyAdded.pick(library, System.currentTimeMillis()) { it.manga.favoriteAt?.toEpochMilliseconds() ?: 0 }
    }

    fun media(mode: MediaMode): Flow<List<Media>> = mediaRepository.getFavoritesAsFlow().map { favorites ->
        RecentlyAdded.pick(favorites.filter { it.kind in mode.kinds }, System.currentTimeMillis()) { it.dateAdded }
    }

    val novels: Flow<List<LibraryNovel>> = novelRepository.getLibraryAsFlow().map { library ->
        RecentlyAdded.pick(library, System.currentTimeMillis()) { it.novel.dateAdded }
    }
}
