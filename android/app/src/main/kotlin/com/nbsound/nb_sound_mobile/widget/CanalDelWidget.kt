package com.nbsound.nb_sound_mobile.widget

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * El canal `com.nbsound/widget`, unido al motor de Flutter y no a la pantalla.
 *
 * Un widget o unos auriculares arrancan la música con la app cerrada: hay motor pero no
 * actividad. Cuando el canal lo ponía `MainActivity`, la canción sonaba y el widget seguía
 * ofreciendo «reproducir».
 */
object CanalDelWidget {
    const val NOMBRE = "com.nbsound/widget"

    /** A dónde ir al abrirse, si la app se abrió desde un widget. */
    var rutaInicial: String? = null

    private var motor: FlutterEngine? = null
    private val hilo = Executors.newSingleThreadExecutor()
    private val principal = Handler(Looper.getMainLooper())

    /** Si a este proceso lo arrancó el servicio de audio, se une a su motor en cuanto exista. */
    fun vigilar(contexto: Context) {
        for (ms in longArrayOf(250, 1_000, 3_000, 8_000)) {
            principal.postDelayed({
                FlutterEngineCache.getInstance().get(AudioServicePlugin.getFlutterEngineId())
                    ?.let { conectar(contexto, it) }
            }, ms)
        }
    }

    fun conectar(contexto: Context, nuevo: FlutterEngine) {
        if (motor === nuevo) return
        val c = contexto.applicationContext
        motor = nuevo
        nuevo.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
            override fun onPreEngineRestart() = Unit

            override fun onEngineWillDestroy() {
                if (motor === nuevo) motor = null
            }
        })
        MethodChannel(nuevo.dartExecutor.binaryMessenger, NOMBRE)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateWidget" -> {
                        val title = call.argument<String>("title") ?: "NB Sound"
                        val artist = call.argument<String>("artist") ?: ""
                        val album = call.argument<String>("album") ?: ""
                        val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                        val artUri = call.argument<String>("artUri")
                        val enPc = call.argument<Boolean>("enPc") ?: false
                        hilo.execute {
                            WidgetHelper.saveTrackState(
                                c,
                                title,
                                artist,
                                album,
                                isPlaying,
                                artUri,
                                enPc
                            )
                            principal.post { result.success(true) }
                        }
                    }
                    "updateWidgetTheme" -> {
                        val d = WidgetHelper.Tema.PREDETERMINADO
                        fun color(clave: String, defecto: Int): Int =
                            (call.argument<Number>(clave))?.toInt() ?: defecto
                        val tema = WidgetHelper.Tema(
                            fondo = color("bg", d.fondo),
                            superficie = color("surface", d.superficie),
                            superficieAlta = color("surfaceHigh", d.superficieAlta),
                            texto = color("text", d.texto),
                            textoSec = color("textSec", d.textoSec),
                            acento = color("accent", d.acento),
                            tinta = color("ink", d.tinta)
                        )
                        hilo.execute {
                            WidgetHelper.saveTheme(c, tema)
                            principal.post { result.success(true) }
                        }
                    }
                    "getInitialRoute" -> {
                        val r = rutaInicial
                        rutaInicial = null
                        result.success(r)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
