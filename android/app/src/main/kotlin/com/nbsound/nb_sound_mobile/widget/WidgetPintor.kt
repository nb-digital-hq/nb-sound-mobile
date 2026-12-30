package com.nbsound.nb_sound_mobile.widget

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.view.View
import android.widget.RemoteViews
import com.nbsound.nb_sound_mobile.R

/**
 * Piezas comunes de los widgets: todos se pintan con la paleta del tema activo
 * de la suite y muestran dónde suena la música (este teléfono o el PC). Las
 * formas traen el color de fábrica y se tiñen aquí, porque las RemoteViews no admiten temas
 * dinámicos propios en todas las versiones de Android.
 */
object WidgetPintor {

    fun tenir(views: RemoteViews, id: Int, color: Int, alfa: Int = 255) {
        views.setInt(id, "setColorFilter", color)
        views.setInt(id, "setImageAlpha", alfa)
    }

    fun fondo(views: RemoteViews, tema: WidgetHelper.Tema) =
        tenir(views, R.id.widget_fondo, tema.fondo)

    /**
     * Fondo con la portada difuminada encima (si hay portada) a baja opacidad.
     * Se pinta con las proporciones reales del widget y la misma esquina que
     * su forma (28 dp): pintada en un lienzo fijo y estirada con `fitXY`, las
     * esquinas se deformaban y la foto quedaba recortada en óvalo.
     */
    fun ambiente(
        context: Context,
        views: RemoteViews,
        portada: Bitmap?,
        manager: AppWidgetManager,
        widgetId: Int
    ) {
        if (portada == null) {
            views.setViewVisibility(R.id.widget_ambiente, View.GONE)
            return
        }
        val (anchoDp, altoDp) = tamanoDp(context, manager, widgetId)
        // Lienzo de como mucho 360 px de ancho: es un desenfoque, no necesita más.
        val escala = minOf(1f, 360f / WidgetHelper.dp(context, anchoDp))
        val ancho = maxOf(1, (WidgetHelper.dp(context, anchoDp) * escala).toInt())
        val alto = maxOf(1, (WidgetHelper.dp(context, altoDp) * escala).toInt())
        val radio = WidgetHelper.dp(context, 28f) * escala
        views.setImageViewBitmap(R.id.widget_ambiente, WidgetHelper.ambiente(portada, ancho, alto, radio))
        views.setInt(R.id.widget_ambiente, "setImageAlpha", 72)
        views.setViewVisibility(R.id.widget_ambiente, View.VISIBLE)
    }

    /**
     * Tamaño del widget en dp según el lanzador: en vertical, ancho mínimo y
     * alto máximo; en horizontal, al revés. Sin datos, el tamaño declarado.
     */
    private fun tamanoDp(context: Context, manager: AppWidgetManager, widgetId: Int): Pair<Float, Float> {
        val o = manager.getAppWidgetOptions(widgetId)
        val vertical = context.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE
        val ancho = o.getInt(if (vertical) AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH)
        val alto = o.getInt(if (vertical) AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
        if (ancho > 0 && alto > 0) return Pair(ancho.toFloat(), alto.toFloat())
        val info = manager.getAppWidgetInfo(widgetId)
        val densidad = context.resources.displayMetrics.density
        return if (info != null && info.minWidth > 0 && info.minHeight > 0) {
            Pair(info.minWidth / densidad, info.minHeight / densidad)
        } else {
            Pair(250f, 110f)
        }
    }

    fun portada(
        context: Context,
        views: RemoteViews,
        id: Int,
        portada: Bitmap?,
        tema: WidgetHelper.Tema,
        ladoPx: Int,
        radioDp: Float
    ) {
        val radio = WidgetHelper.dp(context, radioDp)
        val bmp = if (portada != null) {
            WidgetHelper.redondear(portada, ladoPx, radio)
        } else {
            WidgetHelper.portadaVacia(context, tema, ladoPx, radio)
        }
        views.setImageViewBitmap(id, bmp)
    }

    /** Botón circular de reproducir/pausar en el color de acento del tema. */
    fun play(views: RemoteViews, base: Int, disco: Int, icono: Int, estado: WidgetHelper.TrackState, tema: WidgetHelper.Tema) {
        tenir(views, disco, tema.acento)
        views.setImageViewResource(icono, if (estado.isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play)
        tenir(views, icono, tema.tinta)
    }

    fun destinoIcono(estado: WidgetHelper.TrackState): Int =
        if (estado.enPc) R.drawable.ic_widget_pc else R.drawable.ic_widget_phone

    fun destinoTexto(context: Context, estado: WidgetHelper.TrackState): String =
        context.getString(if (estado.enPc) R.string.widget_en_pc else R.string.widget_en_telefono)

    /** Pastilla de destino: superficie elevada, icono en acento y texto. */
    fun chip(
        context: Context,
        views: RemoteViews,
        fondo: Int,
        icono: Int,
        texto: Int,
        estado: WidgetHelper.TrackState,
        tema: WidgetHelper.Tema
    ) {
        tenir(views, fondo, tema.superficieAlta, 235)
        views.setImageViewResource(icono, destinoIcono(estado))
        tenir(views, icono, tema.acento)
        views.setTextViewText(texto, destinoTexto(context, estado))
        views.setTextColor(texto, tema.texto)
    }

    /** Título, artista y, si cabe, álbum; en espera invita a abrir la música. */
    fun textos(
        context: Context,
        views: RemoteViews,
        titulo: Int,
        artista: Int,
        album: Int?,
        estado: WidgetHelper.TrackState,
        tema: WidgetHelper.Tema
    ) {
        val espera = estado.enEspera
        views.setTextViewText(titulo, if (espera) "NB Sound" else estado.title)
        views.setTextViewText(
            artista,
            if (espera) context.getString(R.string.widget_te_espera) else estado.artist
        )
        views.setTextColor(titulo, tema.texto)
        views.setTextColor(artista, tema.textoSec)
        if (album != null) {
            val texto = if (espera) context.getString(R.string.widget_toca_abrir) else estado.album
            if (texto.isNotEmpty()) {
                views.setTextViewText(album, texto)
                views.setTextColor(album, tema.acento)
                views.setViewVisibility(album, View.VISIBLE)
            } else {
                views.setViewVisibility(album, View.GONE)
            }
        }
    }

    /** Clics comunes: la tarjeta abre la app; los controles van al servicio de audio. */
    fun clics(
        context: Context,
        views: RemoteViews,
        estado: WidgetHelper.TrackState,
        base: Int,
        play: Int,
        anterior: Int?,
        siguiente: Int?
    ) {
        views.setOnClickPendingIntent(R.id.widget_root, WidgetHelper.getPendingIntentForActivity(context, null, base))
        val playIntent = if (estado.enEspera) {
            WidgetHelper.getPendingIntentForActivity(context, "/inicio", base + 1)
        } else {
            WidgetHelper.getPendingIntentForAction(context, WidgetHelper.ACTION_PLAY_PAUSE, base + 1)
        }
        views.setOnClickPendingIntent(play, playIntent)
        if (anterior != null) {
            views.setOnClickPendingIntent(
                anterior,
                WidgetHelper.getPendingIntentForAction(context, WidgetHelper.ACTION_PREV, base + 2)
            )
        }
        if (siguiente != null) {
            views.setOnClickPendingIntent(
                siguiente,
                WidgetHelper.getPendingIntentForAction(context, WidgetHelper.ACTION_NEXT, base + 3)
            )
        }
    }
}
