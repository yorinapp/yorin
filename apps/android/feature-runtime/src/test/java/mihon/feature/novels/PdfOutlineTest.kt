package mihon.feature.novels

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import java.io.ByteArrayOutputStream
import java.util.zip.Deflater

class PdfOutlineTest {

    private val objects = listOf(
        "<< /Type /Catalog /Pages 2 0 R /Outlines 4 0 R /Names << /Dests 9 0 R >> >>",
        "<< /Type /Pages /Kids [3 0 R 8 0 R 10 0 R] /Count 3 >>",
        "<< /Type /Page /Parent 2 0 R >>",
        "<< /Type /Outlines /First 5 0 R /Last 6 0 R >>",
        "<< /Title (Part \\(one\\)) /Parent 4 0 R /Next 6 0 R /First 7 0 R /Dest [3 0 R /XYZ 0 0 0] >>",
        "<< /Title <FEFF0054006500730074> /Parent 4 0 R /A << /S /GoTo /D (late) >> >>",
        "<< /Title (Chapter) /Parent 5 0 R /Dest [8 0 R /Fit] >>",
        "<< /Type /Page /Parent 2 0 R >>",
        "<< /Names [(late) [10 0 R /Fit]] >>",
        "<< /Type /Page /Parent 2 0 R >>",
    )

    @Test
    fun `reads nested bookmarks from a classic table`() {
        val out = ByteArrayOutputStream()
        out.write("%PDF-1.4\n".toByteArray())
        val offsets = objects.mapIndexed { i, body ->
            out.size().also { out.write("${i + 1} 0 obj\n$body\nendobj\n".toByteArray()) }
        }
        val xref = out.size()
        out.write("xref\n0 ${objects.size + 1}\n0000000000 65535 f \n".toByteArray())
        offsets.forEach { out.write(String.format("%010d 00000 n \n", it).toByteArray()) }
        out.write("trailer\n<< /Size ${objects.size + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF".toByteArray())
        PdfOutline.read(out.toByteArray()) shouldBe expected
    }

    @Test
    fun `reads bookmarks from object and cross-reference streams`() {
        val out = ByteArrayOutputStream()
        out.write("%PDF-1.5\n".toByteArray())
        // Objects 1..10 live in object stream 11; the xref stream is object 12.
        val header = StringBuilder()
        val body = StringBuilder()
        objects.forEachIndexed { i, text ->
            header.append("${i + 1} ${body.length} ")
            body.append(text).append('\n')
        }
        val data = deflate((header.toString() + body).toByteArray())
        val streamAt = out.size()
        val dict = "/Type /ObjStm /N ${objects.size} /First ${header.length} /Filter /FlateDecode /Length ${data.size}"
        out.write("11 0 obj\n<< $dict >>\nstream\n".toByteArray())
        out.write(data)
        out.write("\nendstream\nendobj\n".toByteArray())
        val xrefAt = out.size()
        val rows = ByteArrayOutputStream()
        fun row(type: Int, a: Int, b: Int) {
            rows.write(type)
            rows.write(a shr 8)
            rows.write(a and 0xFF)
            rows.write(b)
        }
        row(0, 0, 0)
        objects.indices.forEach { row(2, 11, it) }
        row(1, streamAt, 0)
        row(1, xrefAt, 0)
        val xrefData = deflate(rows.toByteArray())
        val xrefDict = "/Type /XRef /Size 13 /W [1 2 1] /Root 1 0 R /Filter /FlateDecode /Length ${xrefData.size}"
        out.write("12 0 obj\n<< $xrefDict >>\nstream\n".toByteArray())
        out.write(xrefData)
        out.write("\nendstream\nendobj\nstartxref\n$xrefAt\n%%EOF".toByteArray())
        PdfOutline.read(out.toByteArray()) shouldBe expected
    }

    @Test
    fun `a file without an outline or a table gives nothing`() {
        PdfOutline.read("not a pdf".toByteArray()) shouldBe emptyList()
    }

    private val expected = listOf(
        PdfOutlineEntry("Part (one)", 0, 0),
        PdfOutlineEntry("Chapter", 1, 1),
        PdfOutlineEntry("Test", 2, 0),
    )

    private fun deflate(bytes: ByteArray): ByteArray {
        val d = Deflater()
        d.setInput(bytes)
        d.finish()
        val out = ByteArrayOutputStream()
        val buf = ByteArray(1024)
        while (!d.finished()) out.write(buf, 0, d.deflate(buf))
        return out.toByteArray()
    }
}
