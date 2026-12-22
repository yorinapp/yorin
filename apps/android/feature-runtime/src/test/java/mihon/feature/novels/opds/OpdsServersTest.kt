package mihon.feature.novels.opds

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.NovelIds

class OpdsServersTest {

    private class Fixture {
        var stored = "[]"
        val passwords = mutableMapOf<Long, String>()
        val servers = OpdsServers(
            object : OpdsServers.Storage {
                override var servers: String
                    get() = stored
                    set(value) {
                        stored = value
                    }
            },
            object : OpdsServers.Passwords {
                override fun get(sourceId: Long) = passwords[sourceId]
                override fun put(sourceId: Long, password: String) {
                    passwords[sourceId] = password
                }
                override fun remove(sourceId: Long) {
                    passwords.remove(sourceId)
                }
            },
        )
    }

    @Test
    fun `the source id is the md5 of the address and the user`() {
        val f = Fixture()
        val record = f.servers.save(null, "", " https://books.example/opds/ ", " reader ", "secret")
        record.url shouldBe "https://books.example/opds"
        record.user shouldBe "reader"
        record.name shouldBe "books.example"
        record.sourceId shouldBe NovelIds.opdsSourceId("https://books.example/opds", "reader")
        f.passwords[record.sourceId] shouldBe "secret"
        f.stored.contains("secret") shouldBe false
    }

    @Test
    fun `editing keeps the password unless a new one is typed or it is forgotten`() {
        val f = Fixture()
        val first = f.servers.save(null, "Home", "https://books.example/opds", "reader", "secret")
        val renamed = f.servers.save(first.sourceId, "Library", "https://books.example/opds", "reader", "")
        f.passwords[renamed.sourceId] shouldBe "secret"
        f.servers.servers.value.map { it.name } shouldBe listOf("Library")
        // A new address makes a new source id; the password goes with it and the old one is gone.
        val moved = f.servers.save(renamed.sourceId, "Library", "https://books.example/catalog", "reader", "")
        moved.sourceId shouldBe NovelIds.opdsSourceId("https://books.example/catalog", "reader")
        f.passwords[moved.sourceId] shouldBe "secret"
        f.passwords.containsKey(renamed.sourceId) shouldBe false
        f.servers.servers.value.size shouldBe 1
        f.servers.save(moved.sourceId, "Library", moved.url, "reader", "", clearPassword = true)
        f.servers.hasPassword(moved.sourceId) shouldBe false
    }

    @Test
    fun `removing forgets the password`() {
        val f = Fixture()
        val record = f.servers.save(null, "Home", "https://books.example/opds", "reader", "secret")
        f.servers.remove(record.sourceId)
        f.servers.servers.value shouldBe emptyList()
        f.passwords shouldBe emptyMap()
    }

    @Test
    fun `presets make the catalog address`() {
        OpdsPreset.CALIBRE.url("https://books.example/") shouldBe "https://books.example/opds"
        OpdsPreset.KOMGA.url("http://192.168.1.20:25600") shouldBe "http://192.168.1.20:25600/opds/v1.2/catalog"
        OpdsPreset.KAVITA.url("https://kavita.example", " /KEY123/ ") shouldBe "https://kavita.example/api/opds/KEY123"
        OpdsPreset.KAVITA.url("https://kavita.example", "") shouldBe null
        OpdsPreset.STANDARD_EBOOKS.url("") shouldBe "https://standardebooks.org/feeds/opds"
        OpdsPreset.CUSTOM.url("  ") shouldBe null
        normalizeOpdsUrl("ftp://x") shouldBe null
        normalizeOpdsUrl("not a url") shouldBe null
    }
}
