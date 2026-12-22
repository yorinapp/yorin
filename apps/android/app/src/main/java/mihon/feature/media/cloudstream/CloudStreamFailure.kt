package mihon.feature.media.cloudstream

import dev.icerock.moko.resources.StringResource
import tachiyomi.i18n.MR
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap

/** Why the add-on's install didn't end installed. */
enum class CompanionFailure {
    /** The download failed or stalled. */
    NETWORK,

    /** The file is signed with a key other than this Yorin build's (a wrongly signed add-on was published). */
    SIGNATURE,

    /** The downloaded file has no readable signature (damaged or cut short). */
    UNREADABLE,

    /** Android doesn't let Yorin install apps ("Install unknown apps" is off). */
    INSTALL_BLOCKED,

    /** The person closed the system installer. */
    CANCELLED,

    /** An add-on signed with another key is installed already. */
    OLD_ADDON_CONFLICT,
    OTHER,
}

/** A page the failure's message can lead to. */
enum class FailureAction { NONE, OPEN_INSTALL_SETTINGS, OPEN_ADDON_REMOVAL }

data class FailureText(val message: StringResource, val action: FailureAction, val actionLabel: StringResource?)

/** What each [CompanionFailure] says, and the button it offers. */
fun failureText(failure: CompanionFailure): FailureText = when (failure) {
    CompanionFailure.NETWORK -> FailureText(MR.strings.cs_install_failed, FailureAction.NONE, null)
    CompanionFailure.SIGNATURE -> FailureText(MR.strings.cs_install_failed_signature, FailureAction.NONE, null)
    CompanionFailure.UNREADABLE -> FailureText(MR.strings.cs_install_failed_unreadable, FailureAction.NONE, null)
    CompanionFailure.INSTALL_BLOCKED -> FailureText(
        MR.strings.cs_install_failed_blocked,
        FailureAction.OPEN_INSTALL_SETTINGS,
        MR.strings.cs_install_open_settings,
    )
    CompanionFailure.CANCELLED -> FailureText(MR.strings.cs_install_failed_cancelled, FailureAction.NONE, null)
    CompanionFailure.OLD_ADDON_CONFLICT -> FailureText(
        MR.strings.cs_install_failed_conflict,
        FailureAction.OPEN_ADDON_REMOVAL,
        MR.strings.cs_install_remove_old,
    )
    CompanionFailure.OTHER -> FailureText(MR.strings.cs_install_failed_other, FailureAction.NONE, null)
}

/** A download step failed on purpose with [failure]. */
class CompanionFailureException(val failure: CompanionFailure, message: String) : IOException(message)

/** The failure of an exception thrown while downloading or checking the file. */
fun failureOf(e: Throwable): CompanionFailure = when {
    e is CompanionFailureException -> e.failure
    e is IOException -> CompanionFailure.NETWORK
    else -> CompanionFailure.OTHER
}

/** `PackageInstaller` status codes (its constants, copied so this stays plain Kotlin). */
private const val STATUS_FAILURE_BLOCKED = 2
private const val STATUS_FAILURE_CONFLICT = 5
private const val STATUS_FAILURE_INCOMPATIBLE = 7

/** The failure for a `PackageInstaller` result [status] with its [message]; null when it names nothing specific. */
fun failureOfInstallerStatus(status: Int, message: String?): CompanionFailure? = when {
    status == STATUS_FAILURE_BLOCKED -> CompanionFailure.INSTALL_BLOCKED
    status == STATUS_FAILURE_CONFLICT || status == STATUS_FAILURE_INCOMPATIBLE -> CompanionFailure.OLD_ADDON_CONFLICT
    message != null && (
        "UPDATE_INCOMPATIBLE" in message ||
            "INCONSISTENT_CERTIFICATES" in message ||
            "SIGNATURES_DO_NOT_MATCH" in message
        ) -> CompanionFailure.OLD_ADDON_CONFLICT
    else -> null
}

/**
 * The failure to show once the installer ended without installing: what the installer or the download recorded
 * ([recorded]); otherwise a closed installer is [CompanionFailure.CANCELLED], or [CompanionFailure.INSTALL_BLOCKED]
 * when Android doesn't let Yorin install apps, and anything else [CompanionFailure.OTHER].
 */
fun resolveFailure(recorded: CompanionFailure?, closedByUser: Boolean, canInstall: Boolean): CompanionFailure {
    val failure = recorded ?: if (closedByUser) CompanionFailure.CANCELLED else CompanionFailure.OTHER
    return if (failure == CompanionFailure.CANCELLED && !canInstall) CompanionFailure.INSTALL_BLOCKED else failure
}

/** Failures the installers noted by download id, for [CloudStreamCompanion] to read when the run ends. */
object InstallFailures {
    private val noted = ConcurrentHashMap<Long, CompanionFailure>()

    fun note(downloadId: Long, failure: CompanionFailure) {
        noted[downloadId] = failure
    }

    fun take(downloadId: Long): CompanionFailure? = noted.remove(downloadId)
}

/**
 * Whether the installed add-on, with [installed] signing certificates, can't be updated by a build signed with
 * [own]: it exists and none of its certificates is Yorin's. Android would refuse such an update, so the install
 * fails at once with [CompanionFailure.OLD_ADDON_CONFLICT] instead of downloading first.
 */
fun isForeignAddon(installed: Set<String>?, own: Set<String>): Boolean =
    installed != null && installed.isNotEmpty() && installed.none { it in own }

/**
 * The failure to show when an install run ends while [state] still says it is busy (it was cancelled or threw past
 * its own handling); null when the state is already settled. [cancelled] is a run stopped from outside.
 */
fun failureOfStuckInstall(state: CompanionInstall, cancelled: Boolean): CompanionFailure? = when (state) {
    CompanionInstall.DOWNLOADING, CompanionInstall.INSTALLING ->
        if (cancelled) CompanionFailure.CANCELLED else CompanionFailure.OTHER
    CompanionInstall.IDLE, CompanionInstall.FAILED -> null
}
