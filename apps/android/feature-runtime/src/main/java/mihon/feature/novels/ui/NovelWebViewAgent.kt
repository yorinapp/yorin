package mihon.feature.novels.ui

import android.content.Context
import mihon.app.di.appGraph

/**
 * The User-Agent the app's web view runs with (`WebViewScreen`): the one a check passed there was issued to, and the
 * one the plugin's later requests to that host must carry. Not the platform's own `WebSettings` default, which the
 * web view does not use.
 */
fun Context.webViewUserAgent(): String? = runCatching { appGraph.networkHelper.defaultUserAgentProvider() }.getOrNull()
