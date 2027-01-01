package mihon.feature.translation

import android.content.Context
import androidx.core.content.edit
import mihon.feature.media.runtime.AndroidKeystoreSecretCipher

/**
 * The user's AI keys, one per provider, encrypted with the Android Keystore. Never in backups (the file is app-private
 * and Auto Backup is off), never logged; the UI shows only [last4].
 */
class TranslationKeys(context: Context) {
    private val store = context.getSharedPreferences("translation_keys", Context.MODE_PRIVATE)

    fun get(provider: String): String? = store.getString(provider, null)
        ?.let { runCatching { AndroidKeystoreSecretCipher.decrypt(it) }.getOrNull() }
        ?.takeIf { it.isNotEmpty() }

    fun put(provider: String, key: String) {
        val trimmed = key.trim()
        if (trimmed.isEmpty()) {
            remove(provider)
        } else {
            store.edit {
                putString(provider, AndroidKeystoreSecretCipher.encrypt(trimmed))
            }
        }
    }

    fun remove(provider: String) = store.edit { remove(provider) }

    /** The last four characters, for "••••a91F". */
    fun last4(provider: String): String? = get(provider)?.takeLast(4)
}
