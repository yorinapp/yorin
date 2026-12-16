package mihon.feature.media.cloudstream

/** The current manifest address of each managed add-on key; the companion's port and token change every start. */
class CloudStreamUrls {
    @Volatile
    private var urls: Map<String, String> = emptyMap()

    fun get(key: String): String? = urls[key]

    fun set(urls: Map<String, String>) {
        this.urls = urls
    }
}
