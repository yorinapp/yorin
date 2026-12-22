package mihon.feature.habits

import android.content.Context
import androidx.core.content.edit
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import mihon.feature.media.runtime.AndroidKeystoreSecretCipher
import java.security.MessageDigest

/**
 * The optional reading lock: the PIN stays in this device's keystore-encrypted preferences, and the unlock and
 * the forgot-PIN time are private preferences, so neither is synced nor backed up.
 */
@Inject
@SingleIn(AppScope::class)
class ReadingLock(
    context: Context,
    private val preferences: HabitsPreferences,
    private val center: ReadingPlanCenter,
) {

    private val secure = context.getSharedPreferences("yorin_habits_lock", Context.MODE_PRIVATE)

    val hasPin: Boolean get() = secure.contains(KEY_PIN)

    fun setPin(pin: String): Boolean {
        if (!ReadingPlan.pinValid(pin)) return false
        secure.edit { putString(KEY_PIN, AndroidKeystoreSecretCipher.encrypt(pin)) }
        return true
    }

    fun verify(pin: String): Boolean {
        val stored = secure.getString(KEY_PIN, null) ?: return false
        val expected = runCatching { AndroidKeystoreSecretCipher.decrypt(stored) }.getOrNull() ?: return false
        return MessageDigest.isEqual(expected.toByteArray(), pin.toByteArray())
    }

    /** Opens reading until local midnight when [pin] is right. */
    fun unlock(pin: String): Boolean {
        if (!verify(pin)) return false
        grantToday()
        return true
    }

    fun grantToday() {
        preferences.lockUnlockedUntil.set(ReadingPlan.unlockUntil(System.currentTimeMillis(), ReadingHabits.zone()))
    }

    /** Whether opening a chapter now shows the lock sheet. */
    suspend fun stateNow(inChapter: Boolean = false): ReadingPlan.Lock {
        applyPendingReset()
        if (!preferences.readingLock.get()) return ReadingPlan.Lock.Open
        return ReadingPlan.lockState(
            now = System.currentTimeMillis(),
            lockOn = true,
            goalMet = center.goalMet(),
            unlockedUntil = preferences.lockUnlockedUntil.get().takeIf { it > 0 },
            inChapter = inChapter,
        )
    }

    /** Turning the lock off or changing the PIN needs the PIN. */
    fun turnOff(pin: String): Boolean {
        if (!verify(pin)) return false
        clear()
        return true
    }

    fun requestReset() {
        if (preferences.lockResetRequestedAt.get() == 0L) {
            preferences.lockResetRequestedAt.set(System.currentTimeMillis())
        }
    }

    fun cancelReset() = preferences.lockResetRequestedAt.set(0L)

    /** The countdown of a requested reset, null when none is waiting. */
    fun reset(now: Long = System.currentTimeMillis()): ReadingPlan.PinReset? =
        preferences.lockResetRequestedAt.get().takeIf { it > 0 }?.let { ReadingPlan.pinReset(it, now) }

    /** Turns the lock off once the 24 hours of a reset have passed. */
    fun applyPendingReset() {
        if (reset()?.ready == true) clear()
    }

    private fun clear() {
        preferences.readingLock.set(false)
        preferences.lockUnlockedUntil.set(0L)
        preferences.lockResetRequestedAt.set(0L)
        secure.edit { remove(KEY_PIN) }
    }

    private companion object {
        const val KEY_PIN = "pin"
    }
}
