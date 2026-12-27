package eu.kanade.tachiyomi.data.download

import android.content.Context
import android.content.SharedPreferences
import eu.kanade.tachiyomi.source.online.HttpSource
import io.kotest.matchers.shouldBe
import io.mockk.coEvery
import io.mockk.mockk
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import org.junit.jupiter.api.Test
import tachiyomi.domain.chapter.interactor.GetChapter
import tachiyomi.domain.chapter.model.Chapter
import tachiyomi.domain.manga.interactor.GetManga
import tachiyomi.domain.manga.model.Manga
import tachiyomi.domain.source.service.SourceManager

class DownloadStoreTest {

    private class FakePreferences(val values: MutableMap<String, Any?> = mutableMapOf()) : SharedPreferences {
        override fun getAll(): MutableMap<String, *> = values
        override fun getString(key: String?, defValue: String?) = values[key] as? String ?: defValue
        override fun getStringSet(key: String?, defValues: MutableSet<String>?) = defValues
        override fun getInt(key: String?, defValue: Int) = defValue
        override fun getLong(key: String?, defValue: Long) = defValue
        override fun getFloat(key: String?, defValue: Float) = defValue
        override fun getBoolean(key: String?, defValue: Boolean) = defValue
        override fun contains(key: String?) = values.containsKey(key)
        override fun registerOnSharedPreferenceChangeListener(
            listener: SharedPreferences.OnSharedPreferenceChangeListener?,
        ) = Unit
        override fun unregisterOnSharedPreferenceChangeListener(
            listener: SharedPreferences.OnSharedPreferenceChangeListener?,
        ) = Unit

        override fun edit(): SharedPreferences.Editor = object : SharedPreferences.Editor {
            override fun putString(key: String?, value: String?) = apply { values[key!!] = value }
            override fun putStringSet(key: String?, values: MutableSet<String>?) = this
            override fun putInt(key: String?, value: Int) = this
            override fun putLong(key: String?, value: Long) = this
            override fun putFloat(key: String?, value: Float) = this
            override fun putBoolean(key: String?, value: Boolean) = this
            override fun remove(key: String?) = apply { values.remove(key) }
            override fun clear() = apply { values.clear() }
            override fun commit() = true
            override fun apply() = Unit
        }
    }

    private val prefs = FakePreferences()
    private val context = mockk<Context> { coEvery { getSharedPreferences(any(), any()) } returns prefs }
    private val sourceManager = mockk<SourceManager>()
    private val getManga = mockk<GetManga>()
    private val getChapter = mockk<GetChapter>()
    private val store = DownloadStore(context, sourceManager, Json, getManga, getChapter)

    private fun entry(mangaId: Long, chapterId: Long, order: Int) {
        prefs.values[chapterId.toString()] = """{"mangaId":$mangaId,"chapterId":$chapterId,"order":$order}"""
    }

    @Test
    fun `a download whose source has not loaded stays in the store`() = runTest {
        entry(mangaId = 1, chapterId = 10, order = 0)
        coEvery { getManga.await(1) } returns Manga.create().copy(id = 1, source = 7)
        coEvery { getChapter.await(10L) } returns Chapter.create().copy(id = 10, mangaId = 1)
        coEvery { sourceManager.get(7) } returns null

        store.restore() shouldBe emptyList()

        prefs.values.keys shouldBe setOf("10")
        store.hasUnresolved shouldBe true
    }

    @Test
    fun `a download of a manga or chapter that no longer exists is dropped`() = runTest {
        entry(mangaId = 1, chapterId = 10, order = 0)
        entry(mangaId = 2, chapterId = 20, order = 1)
        coEvery { getManga.await(1) } returns null
        coEvery { getManga.await(2) } returns Manga.create().copy(id = 2, source = 7)
        coEvery { getChapter.await(20L) } returns null
        coEvery { sourceManager.get(7) } returns mockk<HttpSource>()

        store.restore() shouldBe emptyList()

        prefs.values.isEmpty() shouldBe true
        store.hasUnresolved shouldBe false
    }

    @Test
    fun `a download comes back once its source has loaded`() = runTest {
        entry(mangaId = 1, chapterId = 10, order = 0)
        coEvery { getManga.await(1) } returns Manga.create().copy(id = 1, source = 7)
        coEvery { getChapter.await(10L) } returns Chapter.create().copy(id = 10, mangaId = 1)
        coEvery { sourceManager.get(7) } returns null
        store.restore()

        coEvery { sourceManager.get(7) } returns mockk<HttpSource>()
        val restored = store.restore()

        restored.map { it.chapter.id } shouldBe listOf(10L)
        store.hasUnresolved shouldBe false
    }
}
