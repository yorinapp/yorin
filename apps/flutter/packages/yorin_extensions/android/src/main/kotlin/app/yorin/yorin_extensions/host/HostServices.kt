package app.yorin.yorin_extensions.host

import android.app.Application
import android.content.Context
import eu.kanade.tachiyomi.AppInfo
import eu.kanade.tachiyomi.network.JavaScriptEngine
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.serialization.json.Json
import kotlinx.serialization.protobuf.ProtoBuf
import uy.kohesive.injekt.Injekt
import uy.kohesive.injekt.api.addSingleton
import uy.kohesive.injekt.api.addSingletonFactory

/**
 * What extensions take from Injekt, as Mihon's `MetroInjektRegistrar` exposes it: the Application (also as Context),
 * Json, ProtoBuf, NetworkHelper and JavaScriptEngine. Registered once per process.
 */
object HostServices {
    /** The app's Json (Mihon's AppModule), also the host's. */
    val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
    }

    @Volatile
    private var network: NetworkHelper? = null

    @Synchronized
    fun install(application: Application): NetworkHelper {
        network?.let { return it }
        val helper = NetworkHelper(application)
        Injekt.addSingleton<Application>(application)
        Injekt.addSingleton<Context>(application)
        Injekt.addSingleton<Json>(json)
        Injekt.addSingleton<ProtoBuf>(ProtoBuf)
        Injekt.addSingleton<NetworkHelper>(helper)
        Injekt.addSingletonFactory<JavaScriptEngine> { JavaScriptEngine(application) }
        val info = application.packageManager.getPackageInfo(application.packageName, 0)
        @Suppress("DEPRECATION")
        AppInfo.versionCode = info.versionCode
        AppInfo.versionName = info.versionName.orEmpty()
        network = helper
        return helper
    }
}
