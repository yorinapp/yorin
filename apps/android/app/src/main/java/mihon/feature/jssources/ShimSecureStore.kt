package mihon.feature.jssources

import mihon.feature.media.runtime.MediaSecretCipher

/**
 * A source's preferences where the shims' secret state is encrypted at rest. The shims keep their state as JSON text
 * under `shim.<key>`; the keys that hold secrets (`contracts/source-shims/README.md`, "Manga context") start with one
 * of [SECURE_PREFIXES] and go through [cipher] (the Android Keystore in the app). A value that no longer decrypts, for
 * example after a restore on another device, reads as missing.
 */
internal class ShimSecureStore(
    private val inner: JsPreferenceStore,
    private val cipher: MediaSecretCipher,
) : JsPreferenceStore {

    override fun get(key: String): Any? {
        val value = inner.get(key)
        if (!isSecure(key) || value !is String) return value
        return runCatching { cipher.decrypt(value) }.getOrNull()
    }

    override fun set(key: String, value: Any?) {
        inner.set(key, if (isSecure(key) && value is String) cipher.encrypt(value) else value)
    }

    companion object {
        val SECURE_PREFIXES = listOf("shim.pbsecure.", "shim.pb8secure.", "shim.manasecure.", "shim.sttsecure.")

        fun isSecure(key: String) = SECURE_PREFIXES.any { key.startsWith(it) }
    }
}
