package com.nbsound.nb_sound_mobile.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.os.Bundle
import android.widget.RemoteViews
import com.nbsound.nb_sound_mobile.R

/** Portada grande: la carátula ocupa el widget y los controles van debajo. */
class LargePlayerWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        updateWidgets(context, appWidgetManager, appWidgetIds)
    }

    // Al redimensionarlo, el ambiente se vuelve a pintar con su nuevo tamaño.
    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        updateWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
    }

    companion object {
        fun updateWidgets(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
            val estado = WidgetHelper.getTrackState(context)
            val tema = WidgetHelper.getTheme(context)
            val portada = WidgetHelper.loadArtworkBitmap(estado.artUri, 512)
            // Lado fijo razonable: la vista la ajusta (fitCenter) al tamaño real
            // sin pasar del límite de memoria de las RemoteViews.
            val lado = WidgetHelper.dp(context, 220f).toInt().coerceAtMost(640)

            for (appWidgetId in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.widget_large_player)
                WidgetPintor.fondo(views, tema)
                WidgetPintor.ambiente(context, views, portada, manager, appWidgetId)
                WidgetPintor.portada(context, views, R.id.grande_portada, portada, tema, lado, 20f)
                WidgetPintor.chip(
                    context, views,
                    R.id.grande_chip_fondo, R.id.grande_chip_icono, R.id.grande_chip_texto,
                    estado, tema
                )
                WidgetPintor.textos(
                    context, views,
                    R.id.grande_titulo, R.id.grande_artista, R.id.grande_album,
                    estado, tema
                )
                WidgetPintor.play(views, R.id.grande_play, R.id.grande_play_disco, R.id.grande_play_icono, estado, tema)
                WidgetPintor.tenir(views, R.id.grande_anterior, tema.texto)
                WidgetPintor.tenir(views, R.id.grande_siguiente, tema.texto)
                WidgetPintor.clics(
                    context, views, estado, 30,
                    R.id.grande_play, R.id.grande_anterior, R.id.grande_siguiente
                )
                manager.updateAppWidget(appWidgetId, views)
            }
        }
    }
}
