package mihon.feature.onboarding

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class OnboardingStepTest {

    @Test
    fun `steps run welcome, theme, sources, library, updates, done`() {
        OnboardingStep.entries.map { it.name } shouldBe
            listOf("Welcome", "Theme", "Sources", "Library", "Updates", "Done")
    }

    @Test
    fun `next and previous stop at the ends`() {
        OnboardingStep.Welcome.previous() shouldBe null
        OnboardingStep.Welcome.next() shouldBe OnboardingStep.Theme
        OnboardingStep.Done.next() shouldBe null
        OnboardingStep.Done.previous() shouldBe OnboardingStep.Updates
    }

    @Test
    fun `only the middle steps can be skipped`() {
        OnboardingStep.entries.filter { it.isSkippable } shouldBe
            listOf(OnboardingStep.Theme, OnboardingStep.Sources, OnboardingStep.Library, OnboardingStep.Updates)
    }

    @Test
    fun `the library step can't be left without a storage folder`() {
        OnboardingStep.Library.canLeave(storageSet = false) shouldBe false
        OnboardingStep.Library.canLeave(storageSet = true) shouldBe true
        OnboardingStep.entries.filter { it != OnboardingStep.Library }.all { it.canLeave(storageSet = false) } shouldBe
            true
    }
}
