package mihon.feature.media.aniyomi

import eu.kanade.tachiyomi.animesource.AnimeSource
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.string.shouldContain
import io.mockk.coEvery
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.runBlocking
import mihon.feature.media.runtime.MediaOptions
import mihon.feature.media.runtime.SourceError
import org.junit.jupiter.api.Test

class AniyomiSourceHostErrorsTest {

    private fun host(source: AnimeSource): AniyomiSourceHost {
        val extension = AniyomiExtension.Installed(
            name = "Fake",
            pkgName = "fake.pkg",
            versionName = "1",
            versionCode = 1,
            libVersion = 16.0,
            lang = "en",
            isNsfw = false,
            sources = listOf(source),
            signatures = emptyList(),
        )
        return AniyomiSourceHost(source, extension) { it }
    }

    private fun source(error: Throwable): AnimeSource = mockk(relaxed = true) {
        every { id } returns 1L
        every { name } returns "Fake source"
        every { lang } returns "en"
        coEvery { getAnimeEpisodeUpdate(any(), any(), any(), any()) } throws error
    }

    @Test
    fun `a NoSuchMethodError from the extension becomes a source error`() = runBlocking {
        val host = host(source(NoSuchMethodError("No static method get\$default")))
        val error = shouldThrow<SourceError> { host.getDetail("/anime/1", MediaOptions()) }
        error.message!! shouldContain "needs a newer Yorin"
    }

    @Test
    fun `other linkage errors and plain exceptions are source errors too`() = runBlocking {
        for (cause in listOf(NoClassDefFoundError("x"), AbstractMethodError("y"), IllegalStateException("z"))) {
            val host = host(source(cause))
            shouldThrow<SourceError> { host.getEpisodes("/anime/1", MediaOptions()) }
        }
    }
}
