package com.nbsound.nb_sound_mobile.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.os.Bundle
import android.widget.RemoteViews
import com.nbsound.nb_sound_mobile.R

class CardPlayerWidget : AppWidgetProvider() {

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
            val portada = WidgetHelper.loadArtworkBitmap(estado.artUri, 256)
            val lado = WidgetHelper.dp(context, 64f).toInt()

            for (appWidgetId in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.widget_card_player)
                WidgetPintor.fondo(views, tema)
                WidgetPintor.ambiente(context, views, portada, manager, appWidgetId)
                WidgetPintor.chip(
                    context, views,
                    R.id.tarjeta_chip_fondo, R.id.tarjeta_chip_icono, R.id.tarjeta_chip_texto,
                    estado, tema
                )
                views.setTextColor(R.id.tarjeta_marca, tema.textoSec)
                WidgetPintor.portada(context, views, R.id.tarjeta_portada, portada, tema, lado, 14f)
                WidgetPintor.textos(
                    context, views,
                    R.id.tarjeta_titulo, R.id.tarjeta_artista, R.id.tarjeta_album,
                    estado, tema
                )
                WidgetPintor.play(views, R.id.tarjeta_play, R.id.tarjeta_play_disco, R.id.tarjeta_play_icono, estado, tema)
                WidgetPintor.tenir(views, R.id.tarjeta_anterior, tema.texto)
                WidgetPintor.tenir(views, R.id.tarjeta_siguiente, tema.texto)
                WidgetPintor.clics(
                    context, views, estado, 10,
                    R.id.tarjeta_play, R.id.tarjeta_anterior, R.id.tarjeta_siguiente
                )
                manager.updateAppWidget(appWidgetId, views)
            }
        }
    }
}
