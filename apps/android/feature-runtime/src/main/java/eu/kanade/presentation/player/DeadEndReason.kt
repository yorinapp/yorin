package eu.kanade.presentation.player

import dev.icerock.moko.resources.StringResource
import tachiyomi.i18n.MR

/** Puts a player's raw failure (an ExoPlayer error name, "HTTP 403") in words. */
object DeadEndReason {
    /** The sentence for [raw], or null when it names nothing known (the card then shows [raw] itself). */
    fun describe(raw: String): StringResource? = when {
        raw == "NOT_A_VIDEO" -> MR.strings.player_error_not_video
        raw.startsWith("HTTP ") || raw == "ERROR_CODE_IO_BAD_HTTP_STATUS" -> MR.strings.player_error_refused
        raw.startsWith("ERROR_CODE_PARSING_") -> MR.strings.player_error_format
        raw == "ERROR_CODE_IO_NETWORK_CONNECTION_FAILED" || raw == "ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT" ||
            raw == "ERROR_CODE_IO_UNSPECIFIED" -> MR.strings.player_error_network
        raw.startsWith("ERROR_CODE_DECODER_") || raw.startsWith("ERROR_CODE_DECODING_") ->
            MR.strings.player_error_decoder
        else -> null
    }
}
