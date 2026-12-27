package com.nbsound.nb_sound_mobile.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews
import com.nbsound.nb_sound_mobile.R

class QuickActionsWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        updateWidgets(context, appWidgetManager, appWidgetIds)
    }

    companion object {
        fun updateWidgets(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
            val estado = WidgetHelper.getTrackState(context)
            val tema = WidgetHelper.getTheme(context)

            for (appWidgetId in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.widget_quick_actions)
                WidgetPintor.fondo(views, tema)

                // Reanudar destaca en acento; el resto, superficie elevada.
                WidgetPintor.tenir(views, R.id.rapido_play_fondo, tema.acento)
                views.setImageViewResource(
                    R.id.rapido_play_icono,
                    if (estado.isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play
                )
                WidgetPintor.tenir(views, R.id.rapido_play_icono, tema.tinta)
                for ((fondo, icono) in listOf(
                    R.id.rapido_favoritas_fondo to R.id.rapido_favoritas_icono,
                    R.id.rapido_biblioteca_fondo to R.id.rapido_biblioteca_icono,
                    R.id.rapido_destino_fondo to R.id.rapido_destino_icono
                )) {
                    WidgetPintor.tenir(views, fondo, tema.superficieAlta)
                    WidgetPintor.tenir(views, icono, tema.texto)
                }
                // El último acceso muestra dónde suena (teléfono o PC).
                views.setImageViewResource(R.id.rapido_destino_icono, WidgetPintor.destinoIcono(estado))
                WidgetPintor.tenir(views, R.id.rapido_destino_icono, tema.acento)
                views.setContentDescription(
                    R.id.rapido_destino,
                    context.getString(if (estado.enPc) R.string.widget_destino_pc else R.string.accion_conectar)
                )

                views.setOnClickPendingIntent(
                    R.id.rapido_play,
                    WidgetHelper.getPendingIntentForAction(context, WidgetHelper.ACTION_PLAY_PAUSE, 20)
                )
                views.setOnClickPendingIntent(
                    R.id.rapido_favoritas,
                    WidgetHelper.getPendingIntentForActivity(context, "/favoritas", 21)
                )
                views.setOnClickPendingIntent(
                    R.id.rapido_biblioteca,
                    WidgetHelper.getPendingIntentForActivity(context, "/biblioteca", 22)
                )
                views.setOnClickPendingIntent(
                    R.id.rapido_destino,
                    WidgetHelper.getPendingIntentForActivity(context, "/sync", 23)
                )
                manager.updateAppWidget(appWidgetId, views)
            }
        }
    }
}
