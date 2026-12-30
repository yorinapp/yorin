/// Puts a player's raw failure (an ExoPlayer error name, "HTTP 403") in words. A port of Android's `DeadEndReason`
/// (`presentation/player/DeadEndReason.kt`); the card shows the sentence, with the raw text as a small line beneath.
enum DeadEndReason {
  /// The probe found a web page, not a video.
  notVideo,

  /// The host refused (`HTTP 403`, bad status).
  refused,

  /// The container or manifest could not be parsed.
  format,

  /// The host could not be reached.
  network,

  /// This device has no decoder for it.
  decoder;

  /// The reason [raw] names, or null when it names none known (the card then shows [raw] itself).
  static DeadEndReason? describe(String raw) {
    if (raw == 'NOT_A_VIDEO') return notVideo;
    if (raw.startsWith('HTTP ') || raw == 'ERROR_CODE_IO_BAD_HTTP_STATUS') return refused;
    if (raw.startsWith('ERROR_CODE_PARSING_')) return format;
    if (raw == 'ERROR_CODE_IO_NETWORK_CONNECTION_FAILED' ||
        raw == 'ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT' ||
        raw == 'ERROR_CODE_IO_UNSPECIFIED') {
      return network;
    }
    if (raw.startsWith('ERROR_CODE_DECODER_') || raw.startsWith('ERROR_CODE_DECODING_')) return decoder;
    return null;
  }
}
