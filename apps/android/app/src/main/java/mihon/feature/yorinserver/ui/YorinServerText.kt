package mihon.feature.yorinserver.ui

import dev.icerock.moko.resources.StringResource
import mihon.feature.yorinserver.YorinServerRules
import tachiyomi.i18n.MR

/** The text of a connection state (`yorinServer.state.<state>`). */
internal fun YorinServerRules.State.message(): StringResource = when (this) {
    YorinServerRules.State.CONNECTED -> MR.strings.yorin_server_state_connected
    YorinServerRules.State.UNREACHABLE -> MR.strings.yorin_server_state_unreachable
    YorinServerRules.State.NOT_YORIN_SERVER -> MR.strings.yorin_server_state_not_yorin_server
    YorinServerRules.State.UPDATE_YORIN -> MR.strings.yorin_server_state_update_yorin
    YorinServerRules.State.DIFFERENT_SERVER -> MR.strings.yorin_server_state_different_server
    YorinServerRules.State.NEEDS_TOKEN -> MR.strings.yorin_server_state_needs_token
    YorinServerRules.State.WRONG_TOKEN -> MR.strings.yorin_server_state_wrong_token
    YorinServerRules.State.ENGINE_OFF -> MR.strings.yorin_server_state_engine_off
    YorinServerRules.State.STARTING -> MR.strings.yorin_server_state_starting
    YorinServerRules.State.SERVER_ERROR -> MR.strings.yorin_server_state_server_error
}

internal fun YorinServerRules.PairingError.message(): StringResource = when (this) {
    YorinServerRules.PairingError.EMPTY -> MR.strings.yorin_server_error_empty
    YorinServerRules.PairingError.NOT_SERVER_LINK -> MR.strings.yorin_server_error_not_server_link
    YorinServerRules.PairingError.MISSING_URL -> MR.strings.yorin_server_error_missing_url
    YorinServerRules.PairingError.MISSING_TOKEN -> MR.strings.yorin_server_error_missing_token
    YorinServerRules.PairingError.BAD_TOKEN -> MR.strings.yorin_server_error_bad_token
    YorinServerRules.PairingError.BAD_SCHEME -> MR.strings.yorin_server_error_bad_scheme
    YorinServerRules.PairingError.BAD_URL -> MR.strings.yorin_server_error_bad_url
    YorinServerRules.PairingError.BAD_PORT -> MR.strings.yorin_server_error_bad_port
}

/** A found server's second line: "192.168.1.20 · Mihon, CloudStream". */
internal fun foundSubtitle(host: String, labels: List<String>): String =
    (listOf(host) + labels.joinToString(", ").takeIf { it.isNotEmpty() }.let { listOfNotNull(it) }).joinToString(" · ")
