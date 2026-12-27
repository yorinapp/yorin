package mihon.feature.media.cloudstream

import eu.kanade.tachiyomi.extension.model.InstallStep
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull

/** What the add-on's install shows for an installer [step]; null for steps that end the run. */
fun companionStage(step: InstallStep): CompanionInstall? = when (step) {
    InstallStep.Pending, InstallStep.Downloading -> CompanionInstall.DOWNLOADING
    InstallStep.Installing -> CompanionInstall.INSTALLING
    InstallStep.Idle, InstallStep.Installed, InstallStep.Error -> null
}

/**
 * Follows the installer's steps until the run ends and returns the last one. The installer's flow is a state flow that
 * never completes, so this stops at the first final step instead of collecting to the end. The download gets
 * [downloadTimeoutMs]: past it the run ends as [InstallStep.Error] so a stalled connection shows an error and Retry.
 * Once Android's installer has the file there is no limit, since the person may take their time to confirm.
 */
suspend fun Flow<InstallStep>.awaitCompanionInstall(
    downloadTimeoutMs: Long,
    onStage: (CompanionInstall) -> Unit,
): InstallStep {
    val reachedInstaller = withTimeoutOrNull(downloadTimeoutMs) {
        first { step ->
            companionStage(step)?.let(onStage)
            step == InstallStep.Installing || step.isCompleted()
        }
    } ?: return InstallStep.Error
    if (reachedInstaller.isCompleted()) return reachedInstaller
    return first { step ->
        companionStage(step)?.let(onStage)
        step.isCompleted()
    }
}

/** A size in the units people read ("19.8 MB"); null when unknown. */
fun addonSizeLabel(bytes: Long?): String? = bytes?.takeIf { it > 0 }?.let {
    when {
        it >= 1_000_000 -> "%.1f MB".format(java.util.Locale.US, it / 1_000_000.0)
        else -> "${maxOf(1L, it / 1000)} KB"
    }
}
