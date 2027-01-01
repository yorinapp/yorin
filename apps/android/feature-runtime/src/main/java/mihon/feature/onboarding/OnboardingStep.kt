package mihon.feature.onboarding

import dev.icerock.moko.resources.StringResource
import tachiyomi.i18n.MR

/** The steps of the first-run flow, in the order the iOS app shows them. */
enum class OnboardingStep(val continueTitle: StringResource, val isSkippable: Boolean) {
    Welcome(MR.strings.onboarding_action_finish, isSkippable = false),
    Theme(MR.strings.onboarding_action_continue, isSkippable = true),
    Sources(MR.strings.onboarding_action_continue, isSkippable = true),
    Library(MR.strings.onboarding_action_continue, isSkippable = true),
    Updates(MR.strings.onboarding_action_continue, isSkippable = true),
    Done(MR.strings.onboarding_action_start_reading, isSkippable = false),
    ;

    fun next(): OnboardingStep? = entries.getOrNull(ordinal + 1)

    fun previous(): OnboardingStep? = entries.getOrNull(ordinal - 1)
}

/**
 * The Library step sets up the storage folder, which downloads, backups and local series need: the step can't be
 * passed over (Continue, Skip, Start fresh, restore) until one is chosen.
 */
fun OnboardingStep.canLeave(storageSet: Boolean): Boolean = this != OnboardingStep.Library || storageSet
