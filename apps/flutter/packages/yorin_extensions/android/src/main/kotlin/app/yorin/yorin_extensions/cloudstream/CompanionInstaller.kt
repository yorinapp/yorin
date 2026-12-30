package app.yorin.yorin_extensions.cloudstream

import java.io.File

/** Where the companion's own install stands (the stages native shows: Downloading, Installing). */
enum class InstallStage(val wire: String) { DOWNLOADING("downloading"), INSTALLING("installing") }

/** What an install ended in; [error] is a code Dart turns into text. */
data class InstallOutcome(val ok: Boolean, val error: String? = null)

/**
 * Downloads the companion, checks it is signed with Yorin's own key and hands it to Android's installer like an
 * extension (native `CloudStreamCompanion.installCompanion`), then waits for it to appear. Everything the device does
 * is behind a function, so the steps are tested with fakes.
 */
class CompanionInstaller(
    private val download: (url: String, into: File) -> Unit,
    private val archiveSigners: (File) -> List<String>?,
    private val ownSigners: () -> Set<String>,
    private val handToSystem: (apk: File, pkg: String) -> Unit,
    private val isInstalled: (pkg: String) -> Boolean,
    /** The installed add-on's version code; null when unknown (then an installed add-on counts as current). */
    private val versionCode: (pkg: String) -> Long? = { null },
    /** The installed add-on's signing certificates; null when it isn't installed. */
    private val installedSigners: (pkg: String) -> Set<String>? = { null },
    /** What Android's installer reported as the reason the install failed, once it did (`blocked`, `conflict`, ...). */
    private val recordedFailure: (pkg: String) -> String? = { null },
    /** Whether Android lets Yorin install apps ("Install unknown apps"). */
    private val canInstall: () -> Boolean = { true },
    private val pause: (millis: Long) -> Unit = { Thread.sleep(it) },
    private val now: () -> Long = System::currentTimeMillis,
    private val waitMillis: Long = 5 * 60_000L,
    private val pollMillis: Long = 500L,
) {
    /** Installed, and at [required] or newer (a version code the device doesn't tell counts as new enough). */
    private fun current(pkg: String, required: Long): Boolean =
        isInstalled(pkg) && (versionCode(pkg)?.let { it >= required } ?: true)

    /**
     * Installs the add-on, or updates it when it is installed but older than [requiredVersionCode]. An installed add-on
     * signed with another key fails at once (`conflict`): Android would refuse the update, so nothing is downloaded.
     */
    fun install(nightly: Boolean, workDir: File, requiredVersionCode: Long = 0, stage: (InstallStage) -> Unit): InstallOutcome {
        val pkg = CloudStreamContract.packageName(nightly)
        if (current(pkg, requiredVersionCode)) return InstallOutcome(true)
        if (isForeign(installedSigners(pkg), ownSigners())) return InstallOutcome(false, "conflict")
        recordedFailure(pkg)
        workDir.mkdirs()
        val apk = File(workDir, "$pkg.apk")
        try {
            stage(InstallStage.DOWNLOADING)
            try {
                download(CloudStreamContract.apkUrl(nightly), apk)
            } catch (e: Exception) {
                return InstallOutcome(false, "download")
            }
            val signers = archiveSigners(apk)
            if (signers == null) return InstallOutcome(false, "malformed")
            if (!CompanionSigning.accepts(signers, ownSigners())) return InstallOutcome(false, "untrusted")
            stage(InstallStage.INSTALLING)
            try {
                handToSystem(apk, pkg)
            } catch (e: Exception) {
                return InstallOutcome(false, "install")
            }
            val deadline = now() + waitMillis
            while (now() < deadline) {
                if (current(pkg, requiredVersionCode)) return InstallOutcome(true)
                recordedFailure(pkg)?.let { return InstallOutcome(false, it) }
                pause(pollMillis)
            }
            if (current(pkg, requiredVersionCode)) return InstallOutcome(true)
            return InstallOutcome(false, if (canInstall()) "timeout" else "blocked")
        } finally {
            apk.delete()
        }
    }

    companion object {
        /** An installed add-on that none of Yorin's certificates signed, so an update from Yorin would be refused. */
        fun isForeign(installed: Set<String>?, own: Set<String>): Boolean =
            installed != null && installed.isNotEmpty() && own.isNotEmpty() && installed.none { it.lowercase() in own.map(String::lowercase) }
    }
}
