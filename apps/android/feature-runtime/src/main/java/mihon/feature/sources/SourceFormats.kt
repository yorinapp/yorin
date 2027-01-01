package mihon.feature.sources

/** What this app does with a source format: the `android` column of `contracts/fixtures/sources/format-links.json`. */
enum class FormatStatus { WORKS, SERVER, MISSING, NEVER }

/**
 * The formats the Add sheet knows and whether they run on this device. A format that is not [FormatStatus.WORKS] adds
 * nothing and the sheet shows its [message]. A test compares this table with the shared one, so each format is
 * flipped in the change that lands it.
 */
object SourceFormats {

    class Format(val id: String, val status: FormatStatus, val message: String)

    private val table = listOf(
        Format("mihon", FormatStatus.WORKS, "Mihon extensions don't run on this device yet"),
        Format("aniyomi", FormatStatus.WORKS, "Aniyomi extensions don't run on this device yet"),
        Format("cloudstream", FormatStatus.WORKS, "CloudStream repositories don't run on this device yet"),
        Format("yorin-js", FormatStatus.WORKS, "Yorin JS repositories don't run on this device yet"),
        Format("stremio", FormatStatus.WORKS, "Stremio add-ons don't run on this device yet"),
        Format("nuvio", FormatStatus.WORKS, "Nuvio providers don't run on this device yet"),
        Format("lnreader", FormatStatus.WORKS, "LNReader plugins don't run on this device yet"),
        Format("aidoku", FormatStatus.WORKS, "Aidoku sources don't run on this device yet"),
        Format("tsundoku", FormatStatus.WORKS, "Tsundoku extensions don't run on this device yet"),
        Format("sora", FormatStatus.WORKS, "Sora modules don't run on this device yet"),
        Format("hayase", FormatStatus.WORKS, "Hayase extensions don't run on this device yet"),
        Format("paperback", FormatStatus.WORKS, "Paperback repositories don't run on this device yet"),
        Format("mana", FormatStatus.WORKS, "Mana sources don't run on this device yet"),
        Format("seanime", FormatStatus.WORKS, "Seanime extensions don't run on this device yet"),
        Format("ireader", FormatStatus.WORKS, "IReader repositories don't run on this device yet"),
        Format("kotatsu", FormatStatus.WORKS, "Kotatsu parsers don't run on this device yet"),
        Format("shosetsu", FormatStatus.WORKS, "Shosetsu repositories don't run on this device yet"),
        Format("suwatte", FormatStatus.WORKS, "Suwatte runners don't run on this device yet"),
        Format("echo", FormatStatus.NEVER, "Needs a music player, not in Yorin yet"),
    ).associateBy { it.id }

    val all: Collection<Format> get() = table.values

    fun of(id: String?): Format? = id?.let(table::get)

    /** The words the Add sheet shows for [id], or null when the format runs here (or is not a source format). */
    fun refusal(id: String?): String? = of(id)?.takeIf { it.status != FormatStatus.WORKS }?.message
}
