package app.yorin.yorin_extensions.hosted

import app.yorin.yorin_extensions.host.ExtensionRegistry
import app.yorin.yorin_extensions.host.LoadedExtension
import app.yorin.yorin_extensions.host.NotLoadedExtension
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/**
 * The APK extensions plus the hosted formats ([HostedSources]) as one registry: the host lists, searches and opens
 * both the same way, and `uninstall` goes to whoever holds the package.
 */
class CompositeRegistry(
    private val apk: ExtensionRegistry,
    private val hosted: HostedSources,
) : ExtensionRegistry by apk {

    override fun installed(): List<LoadedExtension> = apk.installed() + hosted.installed()

    override fun notLoaded(): List<NotLoadedExtension> = apk.notLoaded() + hosted.notLoaded()

    override fun uninstall(pkgName: String): JsonElement =
        if (hosted.owns(pkgName)) hosted.uninstall(pkgName) else apk.uninstall(pkgName)

    override fun iconPath(pkgName: String): String? = if (hosted.owns(pkgName)) null else apk.iconPath(pkgName)

    override fun install(args: JsonObject): LoadedExtension = apk.install(args)
}
