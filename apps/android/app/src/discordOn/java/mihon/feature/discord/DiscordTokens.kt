package mihon.feature.discord

import mihon.feature.media.runtime.AndroidKeystoreSecretCipher
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore

/** The Discord sign-in: encrypted with the Android Keystore, private to this device (not in a backup). */
internal class DiscordTokens(preferenceStore: PreferenceStore) {

    class Tokens(val access: String, val refresh: String, val expiresAtMs: Long)

    private val blob = preferenceStore.getString(Preference.privateKey("discord_tokens"), "")
    private val user = preferenceStore.getString(Preference.privateKey("discord_user"), "")

    val name: String? get() = user.get().takeIf { it.isNotEmpty() }

    fun read(): Tokens? {
        val text = blob.get().takeIf { it.isNotEmpty() } ?: return null
        val parts = runCatching { AndroidKeystoreSecretCipher.decrypt(text).split('\n') }.getOrNull() ?: return null
        val expires = parts.getOrNull(2)?.toLongOrNull() ?: return null
        return Tokens(parts[0], parts[1], expires)
    }

    fun write(tokens: Tokens) {
        blob.set(AndroidKeystoreSecretCipher.encrypt("${tokens.access}\n${tokens.refresh}\n${tokens.expiresAtMs}"))
    }

    fun writeName(name: String) = user.set(name)

    fun clear() {
        blob.delete()
        user.delete()
    }
}
