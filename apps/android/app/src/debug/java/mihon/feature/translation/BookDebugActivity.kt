package mihon.feature.translation

import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.novels.reader.NovelReaderActivity
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * Debug only: imports a three-paragraph Spanish EPUB made on the spot and opens it in the book reader, to try Translate
 * chapter.
 *
 * adb shell am start -n app.yorin.friends.debug/mihon.feature.translation.BookDebugActivity
 */
class BookDebugActivity : ComponentActivity() {

    private val paragraphs = listOf(
        "Era una mañana tranquila en el pueblo. El sol salía lentamente detrás de las montañas.",
        "María caminaba hacia la biblioteca con un libro viejo bajo el brazo. <em>Nunca</em> había visto un lugar tan hermoso.",
        "—¿Dónde está el río? —preguntó el niño. —Está cerca, detrás de la iglesia —respondió ella.",
        "Al final del día, todos volvieron a casa con una sonrisa. Fue un buen día para todos.",
    )

    private fun epub(file: File) {
        val body = paragraphs.joinToString("\n") { "<p>$it</p>" }
        ZipOutputStream(file.outputStream()).use { zip ->
            fun put(name: String, text: String, store: Boolean = false) {
                val bytes = text.toByteArray()
                val entry = ZipEntry(name)
                if (store) {
                    entry.method = ZipEntry.STORED
                    entry.size = bytes.size.toLong()
                    entry.compressedSize = bytes.size.toLong()
                    entry.crc = java.util.zip.CRC32().also { it.update(bytes) }.value
                }
                zip.putNextEntry(entry)
                zip.write(bytes)
                zip.closeEntry()
            }
            put("mimetype", "application/epub+zip", store = true)
            put(
                "META-INF/container.xml",
                """<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>""",
            )
            put(
                "content.opf",
                """<?xml version="1.0" encoding="UTF-8"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">yorin-debug-book</dc:identifier><dc:title>La mañana en el pueblo</dc:title><dc:language>es</dc:language><dc:creator>Demo</dc:creator></metadata><manifest><item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/></manifest><spine><itemref idref="c1"/></spine></package>""",
            )
            put(
                "nav.xhtml",
                """<?xml version="1.0" encoding="UTF-8"?><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>nav</title></head><body><nav epub:type="toc"><ol><li><a href="c1.xhtml">Capítulo 1</a></li></ol></nav></body></html>""",
            )
            put(
                "c1.xhtml",
                """<?xml version="1.0" encoding="UTF-8"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>Capítulo 1</title></head><body><h1>Capítulo 1</h1>$body</body></html>""",
            )
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val graph = appGraph
        lifecycleScope.launch {
            val file = File(cacheDir, "debug-book.epub").also(::epub)
            val imported = graph.novelImporter.import(Uri.fromFile(file))
            val chapter = graph.novelChapterRepository.getByNovelId(imported.novelId).first()
            startActivity(NovelReaderActivity.intent(this@BookDebugActivity, imported.novelId, chapter.id))
            finish()
        }
    }
}
