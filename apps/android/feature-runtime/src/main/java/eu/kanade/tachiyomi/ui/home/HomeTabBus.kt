package eu.kanade.tachiyomi.ui.home

import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow

sealed interface HomeTabRequest {
    data class Library(val mangaIdToOpen: Long? = null) : HomeTabRequest
    data object Updates : HomeTabRequest
    data object History : HomeTabRequest
    data class Browse(val toExtensions: Boolean = false, val query: String? = null) : HomeTabRequest
    data object Search : HomeTabRequest
    data class More(val toDownloads: Boolean) : HomeTabRequest
}

object HomeTabBus {
    private val librarySearchEvent = Channel<String>()
    private val openTabEvent = Channel<HomeTabRequest>(Channel.CONFLATED)
    private val showBottomNavEvent = Channel<Boolean>()

    val librarySearchFlow = librarySearchEvent.receiveAsFlow()
    val openTabFlow = openTabEvent.receiveAsFlow()
    val showBottomNavFlow = showBottomNavEvent.receiveAsFlow()

    suspend fun showBottomNav(show: Boolean) {
        showBottomNavEvent.send(show)
    }

    suspend fun openTab(tab: HomeTabRequest) {
        openTabEvent.send(tab)
    }

    suspend fun search(query: String) {
        librarySearchEvent.send(query)
    }
}
