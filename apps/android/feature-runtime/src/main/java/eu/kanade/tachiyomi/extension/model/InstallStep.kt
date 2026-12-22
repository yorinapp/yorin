package eu.kanade.tachiyomi.extension.model

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.firstOrNull

sealed interface InstallStep {
    data object Idle : InstallStep
    data object Pending : InstallStep
    data object Downloading : InstallStep
    data object Installing : InstallStep
    data object Installed : InstallStep
    data object Error : InstallStep

    fun isCompleted(): Boolean {
        return this == Installed || this == Error || this == Idle
    }
}

/**
 * Waits for an install flow to reach a final step and returns it. The installer's flow is a state flow, which never
 * completes by itself, so collecting it to the end hangs; callers that queue several installs one after another
 * (Update all) must stop at the first final step. [InstallStep.Idle] when the flow is empty (nothing to update).
 */
suspend fun Flow<InstallStep>.awaitFinished(): InstallStep = firstOrNull { it.isCompleted() } ?: InstallStep.Idle
