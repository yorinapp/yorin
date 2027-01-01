package mihon.feature.media.stremio.importer

import android.content.SharedPreferences
import androidx.core.content.edit
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * The linked Stremio account: the session key (encrypted with the Keystore in its own private file, so backups never
 * carry it), the account's email, when the last import ran and the change time it reached.
 */
class StremioAccount(
    private val keys: KeyStore,
    private val settings: SharedPreferences,
    private val now: () -> Long = System::currentTimeMillis,
) {
    /** Where the key lives; nothing else ever holds it. */
    interface KeyStore {
        fun get(): String?
        fun put(key: String)
        fun remove()
    }

    private val _connected = MutableStateFlow(keys.get() != null)
    val connected: StateFlow<Boolean> = _connected.asStateFlow()

    private val _email = MutableStateFlow(settings.getString(EMAIL, null))
    val email: StateFlow<String?> = _email.asStateFlow()

    private val _lastImportAt = MutableStateFlow(settings.getLong(LAST_AT, 0).takeIf { it > 0 })
    val lastImportAt: StateFlow<Long?> = _lastImportAt.asStateFlow()

    val authKey: String? get() = keys.get()

    /** Milliseconds of the newest Stremio change the last import read; null before the first import. */
    val lastMtime: Long? get() = if (settings.contains(LAST_MTIME)) settings.getLong(LAST_MTIME, 0) else null

    fun connect(authKey: String, email: String) {
        keys.put(authKey)
        settings.edit { putString(EMAIL, email) }
        _connected.value = true
        _email.value = email
    }

    fun imported(mtime: Long?) {
        val at = now()
        settings.edit {
            mtime?.let { putLong(LAST_MTIME, it) }
            putLong(LAST_AT, at)
        }
        _lastImportAt.value = at
    }

    /** Forgets the session and what the last import reached, so another account starts from scratch. */
    fun forget() {
        keys.remove()
        settings.edit {
            remove(EMAIL)
            remove(LAST_MTIME)
            remove(LAST_AT)
        }
        _connected.value = false
        _email.value = null
        _lastImportAt.value = null
    }

    private companion object {
        const val EMAIL = "stremio_import_email"
        const val LAST_MTIME = "stremio_import_last_mtime"
        const val LAST_AT = "stremio_import_last_at"
    }
}
