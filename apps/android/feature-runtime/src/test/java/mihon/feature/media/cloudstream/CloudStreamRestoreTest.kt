package mihon.feature.media.cloudstream

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import com.sun.net.httpserver.HttpServer
import eu.kanade.tachiyomi.data.backup.CloudStreamBackup
import eu.kanade.tachiyomi.data.backup.models.BackupCloudStreamExtension
import eu.kanade.tachiyomi.data.backup.models.BackupCloudStreamRepo
import io.kotest.matchers.shouldBe
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkStatic
import io.mockk.unmockkStatic
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.io.File
import java.net.InetSocketAddress

/** A backup restore reaches the add-on through Bridge v1 at once, against a fake add-on on loopback. */
class CloudStreamRestoreTest {

    @TempDir
    lateinit var directory: File

    private var server: HttpServer? = null
    private val requests = mutableListOf<String>()
    private val repoUrl = "https://r.example.test/repo.json"
    private val backup = listOf(
        BackupCloudStreamRepo(repoUrl, "Example", listOf(BackupCloudStreamExtension("A", "Alpha"))),
    )

    @BeforeEach
    fun uri() {
        mockkStatic(Uri::class)
        every { Uri.parse(any()) } returns mockk(relaxed = true)
    }

    @AfterEach
    fun stop() {
        server?.stop(0)
        unmockkStatic(Uri::class)
    }

    private fun companion(installed: Boolean, port: Int = 0): CloudStreamCompanion {
        val manager = mockk<PackageManager>()
        if (installed) {
            every { manager.getPackageInfo(any<String>(), any<Int>()) } returns
                PackageInfo().apply {
                    // Unit tests run with SDK_INT 0, where the add-on's version is read from the field
                    @Suppress("DEPRECATION")
                    versionCode = 5
                }
        } else {
            every { manager.getPackageInfo(any<String>(), any<Int>()) } throws PackageManager.NameNotFoundException()
        }
        val cursor = mockk<Cursor>(relaxed = true)
        every { cursor.moveToFirst() } returns true
        val columns = listOf("port", "token", "apiVersion", "versionName")
        every { cursor.getColumnIndexOrThrow(any()) } answers { columns.indexOf(firstArg<String>()) }
        every { cursor.getInt(0) } returns port
        every { cursor.getString(1) } returns "tok"
        every { cursor.getInt(2) } returns CloudStreamContract.API_VERSION
        every { cursor.getString(3) } returns "1.0.0"
        val context = mockk<Context>(relaxed = true)
        every { context.packageManager } returns manager
        every { context.contentResolver.query(any(), any(), any(), any(), any()) } returns cursor
        return CloudStreamCompanion(
            context = context,
            client = OkHttpClient(),
            addons = mockk(relaxed = true),
            extensions = mockk(relaxed = true),
            scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined),
            directory = directory,
            nightly = false,
            preferences = tachiyomi.core.common.preference.InMemoryPreferenceStore(),
        )
    }

    private fun fakeAddon(): Int {
        var added = false
        var installedA = false
        val http = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        http.createContext("/") { ex ->
            val path = ex.requestURI.rawPath.removePrefix("/tok/")
            val body = ex.requestBody.readBytes().decodeToString()
            requests += "${ex.requestMethod} $path $body".trim()
            val text = when ("${ex.requestMethod} $path") {
                "GET status" -> """{"apiVersion":1,"versionName":"1.0.0"}"""
                "GET repos" -> if (added) {
                    """[{"url":"$repoUrl","name":"Example","extensions":[{"internalName":"A","name":"Alpha","version":1,
                    "installedVersion":${if (installedA) "1" else "null"}}]}]"""
                } else {
                    "[]"
                }
                "POST repos" -> {
                    added = true
                    """{"url":"$repoUrl","name":"Example"}"""
                }
                "POST extensions/install" -> {
                    installedA = true
                    """{"internalName":"A","version":1,"installedVersion":1}"""
                }
                else -> "[]"
            }
            val bytes = text.toByteArray()
            ex.sendResponseHeaders(200, bytes.size.toLong())
            ex.responseBody.use { it.write(bytes) }
            ex.close()
        }
        http.start()
        server = http
        return http.address.port
    }

    @Test
    fun `a restore adds the repository and installs the extension at once`() = runBlocking<Unit> {
        val companion = companion(installed = true, port = fakeAddon())
        companion.restoreRepositories { CloudStreamBackup.merge(it, backup) }

        requests.contains("""POST repos {"url":"$repoUrl"}""") shouldBe true
        requests.contains(
            """POST extensions/install {"repoUrl":"$repoUrl","internalName":"A"}""",
        ) shouldBe true
        val repo = companion.savedRepositories().single()
        repo.url shouldBe repoUrl
        repo.extensions.single().installed shouldBe true
    }

    @Test
    fun `without the add-on the restored repositories are kept for when it appears`() = runBlocking<Unit> {
        val companion = companion(installed = false)
        companion.restoreRepositories { CloudStreamBackup.merge(it, backup) }

        requests shouldBe emptyList()
        companion.savedRepositories().single().url shouldBe repoUrl
        companion.state.value.repos.single().extensions.single().installed shouldBe true
    }
}
