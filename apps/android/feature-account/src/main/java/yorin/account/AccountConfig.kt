package yorin.account

/**
 * The Yorin account backend (a Supabase project). Nothing is built in: the build passes the project's URL and
 * publishable (anon) key (`yorin.account.url` / `yorin.account.key`, see feature-account/build.gradle.kts and
 * `account.local.properties.example`). Without them the account feature is hidden. The key is public by design,
 * guarded by row-level security; never use a service-role key.
 */
object AccountConfig {
    val URL: String = BuildConfig.YORIN_ACCOUNT_URL
    val KEY: String = BuildConfig.YORIN_ACCOUNT_KEY

    /** This build has a backend; false in a build without the values. */
    val isConfigured: Boolean get() = URL.isNotBlank() && KEY.isNotBlank()

    /** `yorin`, or `yorinnightly` in Yorin Nightly, which installs next to the regular app. */
    val SCHEME: String = BuildConfig.YORIN_LINK_SCHEME

    val REDIRECT = "$SCHEME://auth-callback"
    val LOGIN_LINK = "$SCHEME://login"
}
