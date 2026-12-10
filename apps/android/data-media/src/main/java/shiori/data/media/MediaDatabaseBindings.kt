package shiori.data.media

import android.content.Context
import androidx.sqlite.SQLiteConnection
import androidx.sqlite.SQLiteDriver
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import androidx.sqlite.execSQL
import app.cash.sqldelight.db.SqlDriver
import com.eygraber.sqldelight.androidx.driver.AndroidxSqliteConcurrencyModel.MultipleReadersSingleWriter
import com.eygraber.sqldelight.androidx.driver.AndroidxSqliteConfiguration
import com.eygraber.sqldelight.androidx.driver.AndroidxSqliteConnectionFactory
import com.eygraber.sqldelight.androidx.driver.AndroidxSqliteDatabaseType
import com.eygraber.sqldelight.androidx.driver.AndroidxSqliteDriver
import com.eygraber.sqldelight.androidx.driver.FileProvider
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.BindingContainer
import dev.zacsweers.metro.ContributesTo
import dev.zacsweers.metro.Provides
import dev.zacsweers.metro.SingleIn

/** The media database's driver, for code that runs SQL the generated queries don't cover. */
class MediaSqlDriver(val driver: SqlDriver)

@ContributesTo(AppScope::class)
@BindingContainer
object MediaDatabaseBindings {

    // Wrapped, so it never competes with the manga database's SqlDriver binding
    @Provides
    @SingleIn(AppScope::class)
    fun providesMediaSqlDriver(context: Context): MediaSqlDriver {
        val driver = AndroidxSqliteDriver(
            connectionFactory = object : AndroidxSqliteConnectionFactory {
                override val driver: SQLiteDriver = BundledSQLiteDriver()

                override fun createConnection(name: String): SQLiteConnection {
                    return driver.open(name).apply {
                        execSQL("PRAGMA busy_timeout = 3000")
                    }
                }
            },
            databaseType = AndroidxSqliteDatabaseType.FileProvider(context, "media.db"),
            schema = MediaDatabase.Schema,
            configuration = AndroidxSqliteConfiguration(
                isForeignKeyConstraintsEnabled = true,
                concurrencyModel = MultipleReadersSingleWriter(isWal = true, walCount = 1),
            ),
        )
        return MediaSqlDriver(driver)
    }

    @Provides
    @SingleIn(AppScope::class)
    fun providesMediaDatabase(driver: MediaSqlDriver): MediaDatabase = MediaDatabase(driver.driver)
}
