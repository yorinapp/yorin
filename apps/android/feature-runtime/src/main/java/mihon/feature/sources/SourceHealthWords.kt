package mihon.feature.sources

enum class HealthTone { OK, INFO, WARN, BAD }

enum class HealthAction { UPDATE, TRUST, REINSTALL, OPEN_SITE, RETRY, ADD_LINK, SIGN_IN }

/** What the app already knows about a source: nothing new is measured (`docs/sources-page.md`). */
data class HealthFacts(
    /** An installed script or extension that can't load, with the reason. */
    val broken: String? = null,
    /** Installed but not trusted yet; Trust fixes it. */
    val untrusted: Boolean = false,
    val hasUpdate: Boolean = false,
    /** From a repo Yorin does not check. */
    val unverified: Boolean = false,
    val unreachable: Boolean = false,
    val signedOut: Boolean = false,
    /** An add-on restored without its private link. */
    val needsLink: Boolean = false,
    val slow: Boolean = false,
    val siteUrl: String? = null,
)

/** [label] is one of the health words (Working, Update ready, ...); [detail] is the reason in a few words. */
data class SourceHealth(
    val tone: HealthTone,
    val label: HealthLabel,
    val detail: String? = null,
    val action: HealthAction? = null,
)

enum class HealthLabel { WORKING, UPDATE_READY, NOT_LOADING, SLOW, CANT_REACH, NEEDS_LINK, UNVERIFIED, SIGNED_OUT }

object SourceHealthWords {

    private val challenge = Regex("check|challenge|cloudflare|captcha|verify|403|blocked", RegexOption.IGNORE_CASE)

    /** The most pressing fact wins. */
    fun of(f: HealthFacts): SourceHealth = when {
        f.signedOut -> SourceHealth(HealthTone.WARN, HealthLabel.SIGNED_OUT, action = HealthAction.SIGN_IN)
        f.unreachable -> SourceHealth(HealthTone.BAD, HealthLabel.CANT_REACH, action = HealthAction.RETRY)
        f.needsLink -> SourceHealth(HealthTone.WARN, HealthLabel.NEEDS_LINK, action = HealthAction.ADD_LINK)
        f.untrusted -> SourceHealth(
            HealthTone.WARN,
            HealthLabel.NOT_LOADING,
            f.broken?.let(::short),
            HealthAction.TRUST,
        )
        f.broken != null -> {
            val site = !f.siteUrl.isNullOrEmpty() && challenge.containsMatchIn(f.broken)
            SourceHealth(
                HealthTone.BAD,
                HealthLabel.NOT_LOADING,
                detail = if (site) "site asked for a check" else short(f.broken),
                action = if (site) HealthAction.OPEN_SITE else HealthAction.REINSTALL,
            )
        }
        f.hasUpdate -> SourceHealth(HealthTone.INFO, HealthLabel.UPDATE_READY, action = HealthAction.UPDATE)
        f.unverified -> SourceHealth(HealthTone.WARN, HealthLabel.UNVERIFIED)
        f.slow -> SourceHealth(HealthTone.WARN, HealthLabel.SLOW)
        else -> SourceHealth(HealthTone.OK, HealthLabel.WORKING)
    }

    private fun short(reason: String): String {
        val first = reason.split('.', ':', '\n').firstOrNull()?.trim().orEmpty().ifEmpty { reason }
        return if (first.length > 48) first.take(45) + "…" else first
    }
}
