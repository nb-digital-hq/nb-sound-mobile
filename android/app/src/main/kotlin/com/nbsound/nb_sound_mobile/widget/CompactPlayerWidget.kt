package com.nbsound.nb_sound_mobile.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews
import com.nbsound.nb_sound_mobile.R

class CompactPlayerWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        updateWidgets(context, appWidgetManager, appWidgetIds)
    }

    companion object {
        fun updateWidgets(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
            val estado = WidgetHelper.getTrackState(context)
            val tema = WidgetHelper.getTheme(context)
            val portada = WidgetHelper.loadArtworkBitmap(estado.artUri, 160)
            val lado = WidgetHelper.dp(context, 44f).toInt()

            for (appWidgetId in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.widget_compact_player)
                WidgetPintor.fondo(views, tema)
                WidgetPintor.portada(context, views, R.id.compacto_portada, portada, tema, lado, 12f)
                WidgetPintor.textos(context, views, R.id.compacto_titulo, R.id.compacto_artista, null, estado, tema)
                views.setImageViewResource(R.id.compacto_destino_icono, WidgetPintor.destinoIcono(estado))
                WidgetPintor.tenir(views, R.id.compacto_destino_icono, tema.acento)
                views.setTextViewText(R.id.compacto_destino, WidgetPintor.destinoTexto(context, estado))
                views.setTextColor(R.id.compacto_destino, tema.acento)
                WidgetPintor.play(views, R.id.compacto_play, R.id.compacto_play_disco, R.id.compacto_play_icono, estado, tema)
                WidgetPintor.tenir(views, R.id.compacto_siguiente, tema.texto)
                WidgetPintor.clics(context, views, estado, 1, R.id.compacto_play, null, R.id.compacto_siguiente)
                manager.updateAppWidget(appWidgetId, views)
            }
        }
    }
}
