package mihon.feature.novels.runtime

import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import java.io.File

/** One plugin's own key/value store (`@libs/storage`): JSON text by key. */
interface NovelPluginStorage {
    fun get(key: String): String?

    /** An empty [json] deletes the key. */
    fun set(key: String, json: String)

    fun keys(): List<String>

    fun clear()
}

class InMemoryNovelPluginStorage : NovelPluginStorage {
    private val map = LinkedHashMap<String, String>()

    @Synchronized
    override fun get(key: String): String? = map[key]

    @Synchronized
    override fun set(key: String, json: String) {
        if (json.isEmpty()) map.remove(key) else map[key] = json
    }

    @Synchronized
    override fun keys(): List<String> = map.keys.toList()

    @Synchronized
    override fun clear() = map.clear()
}

/** Kept as a JSON object in [file], rewritten on each change (plugins store a few small values). */
class FileNovelPluginStorage(private val file: File) : NovelPluginStorage {
    private val serializer = MapSerializer(String.serializer(), String.serializer())
    private val map: LinkedHashMap<String, String> by lazy {
        LinkedHashMap(runCatching { novelJson.decodeFromString(serializer, file.readText()) }.getOrDefault(emptyMap()))
    }

    @Synchronized
    override fun get(key: String): String? = map[key]

    @Synchronized
    override fun set(key: String, json: String) {
        if (json.isEmpty()) map.remove(key) else map[key] = json
        save()
    }

    @Synchronized
    override fun keys(): List<String> = map.keys.toList()

    @Synchronized
    override fun clear() {
        map.clear()
        file.delete()
    }

    private fun save() {
        file.parentFile?.mkdirs()
        file.writeText(novelJson.encodeToString(serializer, map))
    }
}
