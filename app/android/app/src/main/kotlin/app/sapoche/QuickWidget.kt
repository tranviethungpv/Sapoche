package app.sapoche

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import androidx.media3.common.util.UnstableApi
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/** The two shapes of the widget that plays a list with one touch; each is a widget of its own in the launcher's list. */
enum class QuickSize(val defaultWidthDp: Int, val defaultHeightDp: Int) {
    WIDE(320, 80),
    GRID(150, 150),
}

/** Four tiles that play a list with one touch, without opening the app: liked songs, a mix for you, downloads and the latest playlist. */
@UnstableApi
open class QuickProvider(private val size: QuickSize) : AppWidgetProvider() {

    override fun onEnabled(context: Context) = EventLog.k("widget", "a quick widget (${size.name.lowercase()}) was placed")

    override fun onDisabled(context: Context) = EventLog.k("widget", "the last quick widget (${size.name.lowercase()}) was removed")

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        EventLog.v("widget", "quick ${size.name.lowercase()}: ${ids.size} drawn")
        val pending = goAsync()
        val app = context.applicationContext
        scope.launch {
            try {
                // The playlist touched last; the library is the app's own, in this process
                val playlist = runCatching { SapocheApp.library.playlists().firstOrNull() }
                    .onFailure { EventLog.w("widget", "the latest playlist could not be read for the quick widget: ${it.javaClass.simpleName}") }
                    .getOrNull()
                for (id in ids) {
                    val (width, height) = Widgets.cellSize(app, manager.getAppWidgetOptions(id), size.defaultWidthDp, size.defaultHeightDp)
                    manager.updateAppWidget(id, views(app, width, height, playlist, square = size == QuickSize.GRID))
                }
            } finally {
                pending.finish()
            }
        }
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, newOptions: android.os.Bundle) {
        onUpdate(context, manager, intArrayOf(id))
    }

    companion object {
        private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

        /**
         * One widget of [widthDp] by [heightDp]: the tiles in a row in a strip, else as a grid. The fourth tile is the latest
         * [playlist], and is left out when there is none. With [square] the grid is a square card in the middle of the cell.
         */
        fun views(context: Context, widthDp: Int, heightDp: Int, playlist: LibraryStore.Playlist?, square: Boolean = false): RemoteViews {
            val strip = Widgets.isStrip(widthDp, heightDp)
            val views = RemoteViews(context.packageName, if (strip) R.layout.widget_quick_wide else R.layout.widget_quick_grid)
            val tiny = Widgets.picture(context, Widgets.BLUR)
            val card = square && !strip
            views.setImageViewBitmap(R.id.widget_bg, WidgetArt.background(widthDp, heightDp, tiny, WidgetArt.accent(tiny), card))
            if (card) Widgets.insetToSquare(context, views, R.id.widget_content, widthDp, heightDp, 6)
            val tiles = listOf(
                Triple(R.id.widget_tile1, R.id.widget_tile1_label, Widgets.text("Bài thích", "Liked") to WidgetActions.quick(context, WidgetActions.LIKED)),
                Triple(R.id.widget_tile2, R.id.widget_tile2_label, Widgets.text("Mix gợi ý", "Mix") to WidgetActions.quick(context, WidgetActions.MIX)),
                Triple(R.id.widget_tile3, R.id.widget_tile3_label, Widgets.text("Tải về", "Downloads") to WidgetActions.quick(context, WidgetActions.DOWNLOADS)),
            )
            for ((tile, label, shown) in tiles) {
                Widgets.fixedSize(views, label, 10f)
                views.setTextViewText(label, shown.first)
                views.setOnClickPendingIntent(tile, shown.second)
            }
            // With no playlist yet the fourth tile has nothing to play, and the others take its room instead of leaving a hole
            views.setViewVisibility(R.id.widget_tile4, if (playlist == null) View.GONE else View.VISIBLE)
            if (playlist != null) {
                Widgets.fixedSize(views, R.id.widget_tile4_label, 10f)
                views.setTextViewText(R.id.widget_tile4_label, playlist.name)
                views.setOnClickPendingIntent(R.id.widget_tile4, WidgetActions.quick(context, WidgetActions.PLAYLIST, playlist.id))
            }
            return views
        }
    }
}

/** 4×1. */
@UnstableApi
class QuickWidget : QuickProvider(QuickSize.WIDE)

/** 2×2: the four tiles as a grid. */
@UnstableApi
class QuickGridWidget : QuickProvider(QuickSize.GRID)
