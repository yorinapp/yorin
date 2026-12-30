package app.yorin.flutter

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * The entry for search and settings intents, as apps/android's `DeepLinkActivity`: Google Assistant and other apps'
 * SEARCH, `eu.kanade.tachiyomi.SEARCH` and shared text (SEND text/plain), and the system's app settings
 * (APPLICATION_PREFERENCES). It only hands the intent to [MainActivity], which turns it into a link for Dart
 * ([DeepLinks]), and finishes.
 */
class DeepLinkActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        startActivity(
            Intent(intent).apply {
                flags = flags or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_NEW_TASK
                setClass(applicationContext, MainActivity::class.java)
            },
        )
        finish()
    }
}
