package mihon.feature.sources

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class RepoSiblingsTest {

    @Test
    fun `an index file probes the other files in its folder`() {
        val found = RepoSiblings.candidates("https://example.org/repo/media.json")
        assertEquals(
            listOf(
                "https://example.org/repo/index.json",
                "https://example.org/repo/index.pb",
                "https://example.org/repo/index.min.json",
                "https://example.org/repo/plugins.json",
                "https://example.org/repo/plugins.min.json",
            ),
            found,
        )
    }

    @Test
    fun `a raw github file probes its folder`() {
        val found = RepoSiblings.candidates("https://raw.githubusercontent.com/owner/name/repo/index.min.json")
        assertTrue("https://raw.githubusercontent.com/owner/name/repo/media.json" in found)
        assertFalse("https://raw.githubusercontent.com/owner/name/repo/index.min.json" in found)
    }

    @Test
    fun `a github page probes the default branch and the repo branch`() {
        val found = RepoSiblings.candidates("https://github.com/owner/name")
        assertEquals(12, found.size)
        assertTrue("https://raw.githubusercontent.com/owner/name/HEAD/index.json" in found)
        assertTrue("https://raw.githubusercontent.com/owner/name/repo/media.json" in found)
        assertTrue(RepoSiblings.isGithubRepoPage("https://github.com/owner/name"))
    }

    @Test
    fun `a github tree link probes that branch and folder only`() {
        val found = RepoSiblings.candidates("https://github.com/owner/name/tree/dev/lists")
        assertEquals("https://raw.githubusercontent.com/owner/name/dev/lists/index.json", found.first())
        assertEquals(6, found.size)
    }

    @Test
    fun `other addresses have no siblings`() {
        assertTrue(RepoSiblings.candidates("https://example.org/").isEmpty())
        assertTrue(RepoSiblings.candidates("https://example.org/feed/opds").isEmpty())
        assertTrue(RepoSiblings.candidates("not a link").isEmpty())
        assertFalse(RepoSiblings.isGithubRepoPage("https://example.org/owner/name"))
    }

    @Test
    fun `a port is kept`() {
        val found = RepoSiblings.candidates("http://example.org:8080/a/index.json")
        assertTrue("http://example.org:8080/a/media.json" in found)
    }

    @Test
    fun `a github blob link maps to its raw file`() {
        assertEquals(
            "https://raw.githubusercontent.com/o/r/main/dir/index.min.json",
            RepoSiblings.rawUrl("https://github.com/o/r/blob/main/dir/index.min.json"),
        )
        assertEquals(null, RepoSiblings.rawUrl("https://github.com/o/r"))
        assertEquals(null, RepoSiblings.rawUrl("https://github.com/orgs/r/blob/main/index.json"))
        assertEquals(null, RepoSiblings.rawUrl("https://example.org/o/r/blob/main/index.json"))
    }

    @Test
    fun `a github blob link probes the raw folder`() {
        val found = RepoSiblings.candidates("https://github.com/o/r/blob/main/dir/index.min.json")
        assertTrue("https://raw.githubusercontent.com/o/r/main/dir/media.json" in found)
        assertFalse("https://raw.githubusercontent.com/o/r/main/dir/index.min.json" in found)
        assertTrue(found.none { it.startsWith("https://github.com") })
    }

    @Test
    fun `a github raw link maps to its raw file and the protobuf index is probed first`() {
        assertEquals(
            "https://raw.githubusercontent.com/o/r/main/index.pb",
            RepoSiblings.rawUrl("https://github.com/o/r/raw/main/index.pb"),
        )
        val found = RepoSiblings.candidates("https://github.com/o/r/raw/main/index.pb")
        assertTrue("https://raw.githubusercontent.com/o/r/main/index.min.json" in found)
        assertFalse("https://raw.githubusercontent.com/o/r/main/index.pb" in found)
        val page = RepoSiblings.candidates("https://github.com/o/r")
        assertTrue(
            page.indexOf("https://raw.githubusercontent.com/o/r/HEAD/index.pb") <
                page.indexOf("https://raw.githubusercontent.com/o/r/HEAD/index.min.json"),
        )
    }
}
