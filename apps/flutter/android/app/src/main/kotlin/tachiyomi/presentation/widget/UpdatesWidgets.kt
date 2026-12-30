package tachiyomi.presentation.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.net.Uri
import android.os.Bundle
import android.widget.RemoteViews
import app.yorin.flutter.R
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File

/**
 * The Updates home screen widgets of apps/android's `presentation-widget`. The receiver class names are the native
 * app's (`tachiyomi.presentation.widget.UpdatesGridGlanceReceiver`, `...UpdatesGridCoverScreenGlanceReceiver`), so
 * widgets placed before the update keep working: the launcher knows them by component name. They draw with plain
 * RemoteViews from `files/widget/updates.json`, which Dart writes (`UpdatesWidgetSync`, channel `app.yorin/widgets`)
 * whenever the recent updates change: the covers as cached files, the texts in the app's language, and whether app
 * lock hides the widget.
 */
object UpdatesWidgetData {
    private fun file(context: Context) = File(File(context.filesDir, "widget"), "updates.json")

    fun read(context: Context): JSONObject? = try {
        file(context).takeIf { it.isFile }?.readText()?.let { JSONObject(it) }
    } catch (error: Exception) {
        null
    }

    fun write(context: Context, json: String) {
        val target = file(context)
        target.parentFile?.mkdirs()
        val part = File(target.parentFile, "updates.json.part")
        part.writeText(json)
        part.renameTo(target)
    }

    fun refreshAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for (receiver in listOf(UpdatesGridGlanceReceiver::class.java, UpdatesGridCoverScreenGlanceReceiver::class.java)) {
            val ids = manager.getAppWidgetIds(ComponentName(context, receiver))
            if (ids.isNotEmpty()) {
                context.sendBroadcast(
                    Intent(context, receiver)
                        .setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                        .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids),
                )
            }
        }
    }

    fun attach(context: Context, channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    write(context, call.argument<String>("json") ?: "{}")
                    refreshAll(context)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}

abstract class BaseUpdatesWidgetProvider : AppWidgetProvider() {
    protected abstract val layout: Int
    protected abstract val textColorRes: Int

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, build(context, manager.getAppWidgetOptions(id)))
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        manager.updateAppWidget(id, build(context, options))
    }

    private fun dp(context: Context, value: Int) = (value * context.resources.displayMetrics.density).toInt()

    private fun build(context: Context, options: Bundle): RemoteViews {
        val views = RemoteViews(context.packageName, layout)
        val data = UpdatesWidgetData.read(context)
        val message = { text: String ->
            views.setViewVisibility(R.id.widget_message, android.view.View.VISIBLE)
            views.setTextViewText(R.id.widget_message, text)
            views.removeAllViews(R.id.widget_rows)
        }
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        if (data == null) {
            message(context.getString(R.string.loading))
            return views
        }
        if (data.optBoolean("locked")) {
            message(data.optString("lockedText", ""))
            if (launch != null) {
                views.setOnClickPendingIntent(
                    R.id.widget_root,
                    PendingIntent.getActivity(context, 0, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE),
                )
            }
            return views
        }
        val items = data.optJSONArray("items")
        if (items == null || items.length() == 0) {
            message(data.optString("emptyText", ""))
            return views
        }
        views.setViewVisibility(R.id.widget_message, android.view.View.GONE)
        views.removeAllViews(R.id.widget_rows)
        // Native's grid: a cover is about 64dp wide and a row 95dp high, at least one of each, at most ten.
        val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 240)
        val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 110)
        val columns = (width / 64).coerceIn(1, 6)
        val rows = (height / 95).coerceIn(1, 4)
        val scheme = data.optString("scheme")
        val radius = context.resources.getDimension(R.dimen.appwidget_inner_radius)
        var index = 0
        for (row in 0 until rows) {
            val rowViews = RemoteViews(context.packageName, R.layout.appwidget_updates_row)
            var added = 0
            for (column in 0 until columns) {
                if (index >= items.length()) break
                val item = items.getJSONObject(index++)
                val cell = RemoteViews(context.packageName, R.layout.appwidget_updates_cover)
                decode(item.optString("cover"), dp(context, 58), dp(context, 87), radius)?.let {
                    cell.setImageViewBitmap(R.id.widget_cover, it)
                }
                if (scheme.isNotEmpty()) {
                    val open = Intent(Intent.ACTION_VIEW, Uri.parse("$scheme://open?link=" + Uri.encode("manga/" + item.getLong("id"))))
                        .setPackage(context.packageName)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    cell.setOnClickPendingIntent(
                        R.id.widget_cover,
                        PendingIntent.getActivity(context, item.getLong("id").toInt(), open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE),
                    )
                }
                rowViews.addView(R.id.widget_row, cell)
                added++
            }
            if (added > 0) views.addView(R.id.widget_rows, rowViews)
            if (index >= items.length()) break
        }
        return views
    }

    /** A cover file scaled to the cell with rounded corners (the system rounds them on Android 12+, native too). */
    private fun decode(path: String, width: Int, height: Int, radius: Float): Bitmap? {
        if (path.isEmpty()) return null
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            if (bounds.outWidth <= 0) return null
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= width && bounds.outHeight / (sample * 2) >= height) sample *= 2
            val source = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample }) ?: return null
            val scale = maxOf(width.toFloat() / source.width, height.toFloat() / source.height)
            val out = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(out)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            canvas.drawRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), radius, radius, paint)
            paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
            val dw = source.width * scale
            val dh = source.height * scale
            canvas.drawBitmap(source, null, RectF((width - dw) / 2, (height - dh) / 2, (width + dw) / 2, (height + dh) / 2), paint)
            source.recycle()
            out
        } catch (error: Exception) {
            null
        }
    }
}

/** `home_screen` widget; the native receiver's name. */
class UpdatesGridGlanceReceiver : BaseUpdatesWidgetProvider() {
    override val layout = R.layout.appwidget_updates
    override val textColorRes = R.color.appwidget_text
}

/** Cover screen (Samsung) and lock screen widget; the native receiver's name. */
class UpdatesGridCoverScreenGlanceReceiver : BaseUpdatesWidgetProvider() {
    override val layout = R.layout.appwidget_updates_coverscreen
    override val textColorRes = R.color.appwidget_text
}
