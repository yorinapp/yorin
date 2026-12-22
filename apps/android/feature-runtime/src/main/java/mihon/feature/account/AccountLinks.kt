package mihon.feature.account

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import cafe.adriel.voyager.core.screen.Screen
import eu.kanade.tachiyomi.util.system.toast
import mihon.app.di.appGraph
import tachiyomi.i18n.MR

/**
 * Receives `yorin://` links: the browser's sign-in redirect (finished here, so the Custom Tab closes and the app
 * comes back where it was) and QR login requests forwarded to [DeepLinkRouterActivity].
 */
class AccountLinkActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uri = intent.data
        val account = appGraph.yorinAccount
        val forward = this.appGraph.routerIntentFactory.routerIntent(this)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (uri != null && account.isAuthCallback(uri)) {
            account.finishSignIn(uri.toString())
        } else if (uri != null) {
            forward.setAction(Intent.ACTION_VIEW).setData(uri)
        }
        startActivity(forward)
        finish()
    }
}

object AccountLinks {

    fun handle(activity: Activity, uri: Uri, open: (Screen) -> Unit) {
        val code = activity.appGraph.yorinAccount.loginCode(uri)
        if (code == null) {
            activity.toast(MR.strings.account_scan_invalid)
        } else {
            open(ApproveLoginScreen(code))
        }
    }
}
