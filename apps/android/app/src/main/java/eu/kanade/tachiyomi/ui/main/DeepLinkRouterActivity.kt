package eu.kanade.tachiyomi.ui.main

import android.content.ComponentName
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import tachiyomi.presentation.core.util.isTelevision

class DeepLinkRouterActivity : ComponentActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val target = if (isTelevision()) TvMainActivity::class.java else MainActivity::class.java
        val forward = Intent(intent).apply {
            component = ComponentName(this@DeepLinkRouterActivity, target)
            if (data != null || clipData != null) {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        startActivity(forward)
        finish()
    }
}
