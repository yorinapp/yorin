package eu.kanade.domain.ui

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import tachiyomi.core.common.preference.InMemoryPreferenceStore

class RecentlyAddedPreferenceTest {

    @Test
    fun `the Recently added row is off by default and can be turned on`() {
        val preference = UiPreferences(InMemoryPreferenceStore()).showRecentlyAdded
        preference.get() shouldBe false
        preference.set(true)
        preference.get() shouldBe true
    }
}
