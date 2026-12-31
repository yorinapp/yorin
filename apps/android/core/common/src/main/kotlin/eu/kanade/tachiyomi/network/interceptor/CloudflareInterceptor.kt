package eu.kanade.tachiyomi.network.interceptor

import eu.kanade.tachiyomi.network.resilience.SourceResilienceInterceptor
import okhttp3.Interceptor

/**
 * The app client's bot-check handling under its Mihon name: Keiyoushi extensions refuse to run unless the default
 * client has an interceptor whose class is named `CloudflareInterceptor`.
 */
class CloudflareInterceptor(val resilience: SourceResilienceInterceptor) : Interceptor by resilience
