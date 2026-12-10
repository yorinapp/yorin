package tachiyomi.domain.source.service

import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.online.HttpSource
import kotlinx.coroutines.flow.Flow
import tachiyomi.domain.source.model.StubSource

interface SourceManager {

    val sources: Flow<List<Source>>

    suspend fun get(sourceKey: Long): Source?

    suspend fun getOrStub(sourceKey: Long): Source

    /**
     * Like [getOrStub], but never waits for the extensions to load: before they have, it answers with the stub
     * that was saved for the source (same id, name and language), so the library can show without them.
     */
    suspend fun getOrStubWithoutWaiting(sourceKey: Long): Source = getOrStub(sourceKey)

    suspend fun getAll(): List<Source>

    suspend fun getOnlineSources(): List<HttpSource>

    suspend fun getStubSources(): List<StubSource>
}
