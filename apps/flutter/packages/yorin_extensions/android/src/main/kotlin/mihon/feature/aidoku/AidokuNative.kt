package mihon.feature.aidoku

import app.yorin.yorin_extensions.aidoku.AidokuHost

/**
 * The Aidoku engine in `libyorin_aidoku_jni.so` (apps/android/aidoku-core, on the desktop's `yorin-aidoku`): the same
 * library and the same class name as the native Android app, so the library's JNI symbols
 * (`Java_mihon_feature_aidoku_AidokuNative_*`) bind here without a second build. Every call blocks; call them off the
 * main thread. Failures throw [java.io.IOException].
 */
object AidokuNative {

    /** False when the library isn't in this build (`-Pyorin.torrent=false`) or not for this ABI. */
    val available: Boolean by lazy {
        try {
            System.loadLibrary("yorin_aidoku_jni")
            true
        } catch (_: UnsatisfiedLinkError) {
            false
        }
    }

    /** Hands the engine its [AidokuHost] (network, settings, log); later calls keep the first. */
    external fun init(host: AidokuHost)

    /** An Aidoku source list as JSON, its paths resolved against [listUrl]. */
    external fun parseList(data: ByteArray, listUrl: String): String

    /** Loads a package and answers what its source is, as JSON; [extra] is its dynamic settings from [probe]. */
    external fun open(aix: ByteArray, extra: String?): String

    /** Starts the source once so a package this engine can't run is refused; answers its dynamic settings (JSON). */
    external fun probe(id: Long): String

    /** One call of source [id]: popular, latest, search, filters, update, pages, settings or setSetting. */
    external fun call(id: Long, method: String, args: String): String

    /** A page's image through the source. */
    external fun image(id: Long, url: String, imageUrl: String): ByteArray

    external fun close(id: Long)
}
