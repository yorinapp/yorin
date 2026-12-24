package mihon.llama

/**
 * The JNI surface of `libyorin_llama.so` (llama.cpp, arm64 only). Text crosses as UTF-8 bytes, since JNI strings are
 * modified UTF-8. Not thread-safe: [LlamaModel] serialises calls.
 */
internal object LlamaNative {
    val available: Boolean = try {
        System.loadLibrary("yorin_llama")
        true
    } catch (_: UnsatisfiedLinkError) {
        false
    }

    @JvmStatic external fun nativeLoad(path: ByteArray, nCtx: Int, threads: Int): Long

    @JvmStatic external fun nativeComplete(
        handle: Long,
        roles: Array<ByteArray>,
        texts: Array<ByteArray>,
        maxTokens: Int,
        repeatPenalty: Float,
        penaltyWindow: Int,
    ): ByteArray?

    @JvmStatic external fun nativeReset(handle: Long)

    @JvmStatic external fun nativeCancel(handle: Long)

    @JvmStatic external fun nativeFree(handle: Long)
}
