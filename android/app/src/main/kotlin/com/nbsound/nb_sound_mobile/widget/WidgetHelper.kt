package com.nbsound.nb_sound_mobile.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.net.Uri
import android.os.Build
import android.view.KeyEvent
import com.nbsound.nb_sound_mobile.MainActivity
import com.nbsound.nb_sound_mobile.R
import java.io.File

object WidgetHelper {
    const val PREFS_NAME = "nb_sound_widget_prefs"
    const val KEY_TITLE = "title"
    const val KEY_ARTIST = "artist"
    const val KEY_ALBUM = "album"
    const val KEY_IS_PLAYING = "is_playing"
    const val KEY_ART_URI = "art_uri"
    const val KEY_EN_PC = "en_pc"

    const val ACTION_PLAY_PAUSE = "com.nbsound.widget.ACTION_PLAY_PAUSE"
    const val ACTION_NEXT = "com.nbsound.widget.ACTION_NEXT"
    const val ACTION_PREV = "com.nbsound.widget.ACTION_PREV"

    fun saveTrackState(
        context: Context,
        title: String,
        artist: String,
        album: String,
        isPlaying: Boolean,
        artUri: String?,
        enPc: Boolean
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putString(KEY_TITLE, title)
            .putString(KEY_ARTIST, artist)
            .putString(KEY_ALBUM, album)
            .putBoolean(KEY_IS_PLAYING, isPlaying)
            .putString(KEY_ART_URI, artUri)
            .putBoolean(KEY_EN_PC, enPc)
            .apply()

        updateAllWidgets(context)
    }

    fun getTrackState(context: Context): TrackState {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return TrackState(
            title = prefs.getString(KEY_TITLE, "NB Sound") ?: "NB Sound",
            artist = prefs.getString(KEY_ARTIST, "") ?: "",
            album = prefs.getString(KEY_ALBUM, "") ?: "",
            isPlaying = prefs.getBoolean(KEY_IS_PLAYING, false),
            artUri = prefs.getString(KEY_ART_URI, null),
            enPc = prefs.getBoolean(KEY_EN_PC, false)
        )
    }

    // ── Tema de la suite ──────────────────────────────────────────────────────
    // La app envía la paleta del tema activo; sin ella se usa el tema
    // predeterminado de NB Sound (el mismo de values/colors.xml).

    fun saveTheme(context: Context, tema: Tema) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
            .putInt("t_bg", tema.fondo)
            .putInt("t_surface", tema.superficie)
            .putInt("t_surface_high", tema.superficieAlta)
            .putInt("t_text", tema.texto)
            .putInt("t_text_sec", tema.textoSec)
            .putInt("t_accent", tema.acento)
            .putInt("t_ink", tema.tinta)
            .apply()
        updateAllWidgets(context)
    }

    fun getTheme(context: Context): Tema {
        val p = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val d = Tema.PREDETERMINADO
        return Tema(
            fondo = p.getInt("t_bg", d.fondo),
            superficie = p.getInt("t_surface", d.superficie),
            superficieAlta = p.getInt("t_surface_high", d.superficieAlta),
            texto = p.getInt("t_text", d.texto),
            textoSec = p.getInt("t_text_sec", d.textoSec),
            acento = p.getInt("t_accent", d.acento),
            tinta = p.getInt("t_ink", d.tinta)
        )
    }

    fun updateAllWidgets(context: Context) {
        val manager = AppWidgetManager.getInstance(context)

        val compactIds = manager.getAppWidgetIds(ComponentName(context, CompactPlayerWidget::class.java))
        if (compactIds.isNotEmpty()) {
            CompactPlayerWidget.updateWidgets(context, manager, compactIds)
        }

        val cardIds = manager.getAppWidgetIds(ComponentName(context, CardPlayerWidget::class.java))
        if (cardIds.isNotEmpty()) {
            CardPlayerWidget.updateWidgets(context, manager, cardIds)
        }

        val largeIds = manager.getAppWidgetIds(ComponentName(context, LargePlayerWidget::class.java))
        if (largeIds.isNotEmpty()) {
            LargePlayerWidget.updateWidgets(context, manager, largeIds)
        }

        val quickIds = manager.getAppWidgetIds(ComponentName(context, QuickActionsWidget::class.java))
        if (quickIds.isNotEmpty()) {
            QuickActionsWidget.updateWidgets(context, manager, quickIds)
        }
    }

    fun getPendingIntentForAction(context: Context, action: String, requestCode: Int): PendingIntent {
        val intent = Intent(context, WidgetActionReceiver::class.java).apply {
            this.action = action
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        return PendingIntent.getBroadcast(context, requestCode, intent, flags)
    }

    fun getPendingIntentForActivity(context: Context, route: String? = null, requestCode: Int = 100): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (!route.isNullOrEmpty()) {
                putExtra("route", route)
            }
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        return PendingIntent.getActivity(context, requestCode, intent, flags)
    }

    fun loadArtworkBitmap(artUriString: String?, maxDim: Int): Bitmap? {
        if (artUriString.isNullOrEmpty()) return null
        return try {
            val uri = Uri.parse(artUriString)
            val path = uri.path ?: return null
            val file = File(path)
            if (!file.exists()) return null

            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.absolutePath, options)
            var sampleSize = 1
            while (options.outWidth / (sampleSize * 2) >= maxDim && options.outHeight / (sampleSize * 2) >= maxDim) {
                sampleSize *= 2
            }
            val decodeOptions = BitmapFactory.Options().apply { inSampleSize = sampleSize }
            BitmapFactory.decodeFile(file.absolutePath, decodeOptions)
        } catch (_: Exception) {
            null
        }
    }

    /** Recorte cuadrado centrado con esquinas redondeadas (las RemoteViews no recortan). */
    fun redondear(src: Bitmap, lado: Int, radioPx: Float): Bitmap {
        val salida = Bitmap.createBitmap(lado, lado, Bitmap.Config.ARGB_8888)
        val corte = minOf(src.width, src.height)
        val x = (src.width - corte) / 2
        val y = (src.height - corte) / 2
        val cuadrado = Bitmap.createBitmap(src, x, y, corte, corte)
        val escalado = Bitmap.createScaledBitmap(cuadrado, lado, lado, true)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = BitmapShader(escalado, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
        }
        Canvas(salida).drawRoundRect(RectF(0f, 0f, lado.toFloat(), lado.toFloat()), radioPx, radioPx, paint)
        return salida
    }

    /** Portada vacía con los colores del tema: superficie y nota en acento. */
    fun portadaVacia(context: Context, tema: Tema, lado: Int, radioPx: Float): Bitmap {
        val salida = Bitmap.createBitmap(lado, lado, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(salida)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = tema.superficieAlta }
        canvas.drawRoundRect(RectF(0f, 0f, lado.toFloat(), lado.toFloat()), radioPx, radioPx, paint)
        val nota = context.getDrawable(R.drawable.ic_widget_note)?.mutate()
        if (nota != null) {
            val m = (lado * 0.3f).toInt()
            nota.setBounds(m, m, lado - m, lado - m)
            nota.setTint(tema.acento)
            nota.draw(canvas)
        }
        return salida
    }

    /**
     * Ambiente: la portada muy reducida y ampliada con filtrado (desenfoque
     * barato y sin dependencias), con las esquinas del widget.
     */
    fun ambiente(src: Bitmap, ancho: Int, alto: Int, radioPx: Float): Bitmap {
        val diminuta = Bitmap.createScaledBitmap(src, 12, 12, true)
        val amplia = Bitmap.createScaledBitmap(diminuta, ancho, alto, true)
        val salida = Bitmap.createBitmap(ancho, alto, Bitmap.Config.ARGB_8888)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = BitmapShader(amplia, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
        }
        Canvas(salida).drawRoundRect(RectF(0f, 0f, ancho.toFloat(), alto.toFloat()), radioPx, radioPx, paint)
        return salida
    }

    fun dp(context: Context, valor: Float): Float = valor * context.resources.displayMetrics.density

    fun forwardMediaKey(context: Context, keyCode: Int) {
        val mediaReceiver = ComponentName(context, "com.ryanheise.audioservice.MediaButtonReceiver")

        val downIntent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
            component = mediaReceiver
            putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
        }
        context.sendBroadcast(downIntent)

        val upIntent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
            component = mediaReceiver
            putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_UP, keyCode))
        }
        context.sendBroadcast(upIntent)
    }

    data class TrackState(
        val title: String,
        val artist: String,
        val album: String,
        val isPlaying: Boolean,
        val artUri: String?,
        val enPc: Boolean
    ) {
        val enEspera: Boolean get() = title == "NB Sound" && artist.isEmpty()
    }

    data class Tema(
        val fondo: Int,
        val superficie: Int,
        val superficieAlta: Int,
        val texto: Int,
        val textoSec: Int,
        val acento: Int,
        val tinta: Int
    ) {
        companion object {
            /** Terciopelo Borgoña, el tema predeterminado de NB Sound. */
            val PREDETERMINADO = Tema(
                fondo = Color.parseColor("#140B0E"),
                superficie = Color.parseColor("#1E1115"),
                superficieAlta = Color.parseColor("#2D1920"),
                texto = Color.parseColor("#F7EEF0"),
                textoSec = Color.parseColor("#CCB5BC"),
                acento = Color.parseColor("#EA6D82"),
                tinta = Color.parseColor("#140B0E")
            )
        }
    }
}
