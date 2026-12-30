package app.yorin.yorin_extensions.host

import eu.kanade.tachiyomi.animesource.AnimeSource
import eu.kanade.tachiyomi.animesource.AnimeSourceFactory
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.SourceFactory

/** An extension's sources from its `tachiyomi.extension.class` metadata, as Mihon's `ExtensionLoader` creates them. */
object SourceClasses {

    /**
     * [classNames] is `;`-separated; a name starting with `.` is relative to [pkgName]. Each class is a [Source] or a
     * [SourceFactory] with a no-argument constructor.
     */
    fun instantiate(pkgName: String, classNames: String, loader: ClassLoader): List<Source> =
        classNames.split(";").map { it.trim() }.filter { it.isNotEmpty() }.flatMap { name ->
            val fullName = if (name.startsWith(".")) pkgName + name else name
            when (val obj = Class.forName(fullName, false, loader).getDeclaredConstructor().newInstance()) {
                is Source -> listOf(obj)
                is SourceFactory -> obj.createSources()
                else -> throw IllegalStateException("unknown source class type ${obj.javaClass}")
            }
        }

    /** The same for an Aniyomi extension's `tachiyomi.animeextension.class`: an [AnimeSource] or an [AnimeSourceFactory]. */
    fun instantiateAnime(pkgName: String, classNames: String, loader: ClassLoader): List<AnimeSource> =
        classNames.split(";").map { it.trim() }.filter { it.isNotEmpty() }.flatMap { name ->
            val fullName = if (name.startsWith(".")) pkgName + name else name
            when (val obj = Class.forName(fullName, false, loader).getDeclaredConstructor().newInstance()) {
                is AnimeSource -> listOf(obj)
                is AnimeSourceFactory -> obj.createSources()
                else -> throw IllegalStateException("unknown source class type ${obj.javaClass}")
            }
        }
}
