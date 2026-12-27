package com.nbsound.nb_sound_mobile

import android.content.ComponentName
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Size
import com.nbsound.nb_sound_mobile.widget.WidgetHelper
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {

    private val channelName = "com.nbsound/app_icon"
    private val localMediaChannel = "com.nbsound/local_media"
    private val widgetChannel = "com.nbsound/widget"
    private val pkg = "com.nbsound.nb_sound_mobile"
    private var initialRoute: String? = null

    // Las consultas a MediaStore y la decodificación de carátulas pueden tardar
    // (miles de pistas); se hacen fuera del hilo de UI para no bloquear/ANR. La
    // respuesta del MethodChannel se entrega en el hilo principal.
    private val ioExecutor = Executors.newSingleThreadExecutor()
    // Carátulas locales en su propio pool: al abrir la app una lista pide decenas
    // a la vez y, en el hilo único compartido, salían de una en una y retrasaban
    // las actualizaciones del widget al cambiar de canción.
    private val artworkExecutor = Executors.newFixedThreadPool(3)
    private val mainHandler = Handler(Looper.getMainLooper())

    // Cambio de ícono PENDIENTE de aplicar. Conmutar el activity-alias del
    // lanzador mientras la app está en primer plano cierra la app de golpe (al
    // deshabilitarse el alias por el que se lanzó la tarea), sin que el usuario
    // alcance a leer el aviso. Por eso se difiere a `onStop` (cuando el usuario
    // ya salió de la app): el ícono nuevo aparece al volver a abrir.
    private var pendingIconKey: String? = null
    // Alias realmente habilitado cuando empezó el lote de cambios; se conserva
    // (no se pisa con cada cambio) para deshabilitar el correcto al aplicar.
    private var pendingIconPrevious: String? = null

    private var updater: AppUpdater? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val u = AppUpdater(this)
        updater = u
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.nbsound/updater")
            .setMethodCallHandler(u)
        val suite = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.nbsound/suite")
        SuitePuente.canal = suite
        suite.setMethodCallHandler { call, result ->
            val prefs = SuitePuente.prefs(applicationContext)
            when (call.method) {
                "publicar" -> {
                    prefs.edit().putString(SuitePuente.CLAVE_TABLERO, call.argument<String>("json")).apply()
                    result.success(true)
                }
                "contrato" -> {
                    prefs.edit().putString(SuitePuente.CLAVE_CONTRATO, call.argument<String>("json")).apply()
                    result.success(true)
                }
                "destino" -> {
                    prefs.edit().putBoolean(SuitePuente.CLAVE_DESTINO, call.argument<Boolean>("pc") == true).apply()
                    result.success(true)
                }
                "apps" -> {
                    prefs.edit().putBoolean(SuitePuente.CLAVE_APPS, call.argument<Boolean>("activo") == true).apply()
                    result.success(true)
                }
                "instalada" -> result.success(instalada(call.argument<String>("paquete") ?: ""))
                "hubInstalado" -> result.success(hubInstalado())
                "abrirHub" -> result.success(abrirHub(call.argument<String>("mesh")))
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setIcon" -> {
                        val key = call.argument<String>("key") ?: ""
                        val previous = call.argument<String>("previous") ?: ""
                        scheduleIcon(key, previous)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, localMediaChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scan" -> {
                        val minDurationMs =
                            (call.argument<Number>("minDurationMs"))?.toLong() ?: 30000L
                        ioExecutor.execute {
                            try {
                                val songs = scanLocalAudio(minDurationMs)
                                mainHandler.post { result.success(songs) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("scan_error", e.message, null)
                                }
                            }
                        }
                    }
                    "artwork" -> {
                        val id = (call.argument<Number>("id"))?.toLong() ?: -1L
                        val size = (call.argument<Number>("size"))?.toInt() ?: 256
                        artworkExecutor.execute {
                            val bytes = if (id > 0) loadArtworkCached(id, size) else null
                            mainHandler.post { result.success(bytes) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, widgetChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateWidget" -> {
                        val title = call.argument<String>("title") ?: "NB Sound"
                        val artist = call.argument<String>("artist") ?: ""
                        val album = call.argument<String>("album") ?: ""
                        val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                        val artUri = call.argument<String>("artUri")
                        val enPc = call.argument<Boolean>("enPc") ?: false
                        ioExecutor.execute {
                            WidgetHelper.saveTrackState(
                                applicationContext,
                                title,
                                artist,
                                album,
                                isPlaying,
                                artUri,
                                enPc
                            )
                            mainHandler.post { result.success(true) }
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
                        ioExecutor.execute {
                            WidgetHelper.saveTheme(applicationContext, tema)
                            mainHandler.post { result.success(true) }
                        }
                    }
                    "getInitialRoute" -> {
                        val r = initialRoute
                        initialRoute = null
                        result.success(r)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        SuitePuente.canal = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private val paqueteHub = "com.nbhub.nb_hub_mobile"

    private fun instalada(paquete: String): Boolean =
        paquete in setOf("com.nbbooks.nb_books_mobile", "com.nb.selfcare") && runCatching {
            packageManager.getPackageInfo(paquete, 0)
            true
        }.getOrDefault(false)

    /** Enlace del Modo fiesta (`http://<pc>/f/<token>` o `nbsound://fiesta?url=…`) → ruta interna. */
    private fun rutaDeEnlace(i: Intent?): String? {
        val d = i?.data ?: return null
        if (i.action != Intent.ACTION_VIEW) return null
        val url = when (d.scheme) {
            "nbsound" -> d.getQueryParameter("url") ?: d.getQueryParameter("u")
            "http", "https" -> d.toString()
            else -> null
        } ?: return null
        if (url.length > 2048) return null
        // La página del PC manda la pestaña que estaba abierta (`vista`, o el
        // fragmento `#letra` de su propio enlace) para abrir la app en el mismo sitio.
        val vista = (d.getQueryParameter("vista") ?: Uri.parse(url).fragment)
            ?.takeIf { it in setOf("pedir", "karaoke", "letra", "juego") }
        return "/fiesta?u=" + Uri.encode(url) + (vista?.let { "&v=$it" } ?: "")
    }

    private fun hubInstalado(): Boolean = runCatching {
        packageManager.getPackageInfo(paqueteHub, 0)
        true
    }.getOrDefault(false)

    /**
     * Abre NB Hub Mobile. Con [mesh] (un código `nbmesh:v1:` leído en el lector de
     * NB Sound) se lo pasa como extra `nb.mesh.uri`: un único QR vincula el
     * teléfono con toda la suite y quien lo gestiona es NB Hub.
     */
    private fun abrirHub(mesh: String?): Boolean {
        val i = packageManager.getLaunchIntentForPackage(paqueteHub) ?: return false
        if (mesh != null && mesh.startsWith("nbmesh:v1:") && mesh.length <= 4096) {
            i.putExtra("nb.mesh.uri", mesh)
        }
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return runCatching { startActivity(i); true }.getOrDefault(false)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        intent?.getStringExtra("route")?.let {
            initialRoute = it
        }
        rutaDeEnlace(intent)?.let { initialRoute = it }
    }

    /**
     * Los enlaces los traduce [rutaDeEnlace]; si Flutter también los recibe, busca la
     * dirección entera como ruta y no la encuentra. Se dice aquí y no en el manifiesto
     * porque la app se abre por el alias de su icono, que no hereda los `meta-data`.
     */
    override fun shouldHandleDeeplinking(): Boolean = false

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        rutaDeEnlace(intent)?.let { route ->
            flutterEngine?.dartExecutor?.binaryMessenger?.let { messenger ->
                MethodChannel(messenger, widgetChannel).invokeMethod("onNavigateToRoute", route)
            }
        }
        intent.getStringExtra("route")?.let { route ->
            initialRoute = route
            flutterEngine?.dartExecutor?.binaryMessenger?.let { messenger ->
                MethodChannel(messenger, widgetChannel).invokeMethod("onNavigateToRoute", route)
            }
        }
    }

    /**
     * Consulta MediaStore por todo el audio marcado como música (`IS_MUSIC`) de
     * duración suficiente ([minDurationMs], 30 s por defecto): así se queda solo
     * con música e ignora notas de voz/sonidos de apps (WhatsApp, etc.), tonos y
     * notificaciones (que MediaStore marca con `IS_MUSIC=0`). No pide carpeta:
     * usa el índice del sistema. Devuelve una lista de mapas con la metadata.
     */
    private fun scanLocalAudio(minDurationMs: Long): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val collection =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
            } else {
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            }
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ARTIST_ID,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.ALBUM_ID,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.TRACK,
            MediaStore.Audio.Media.YEAR,
            MediaStore.Audio.Media.MIME_TYPE,
            MediaStore.Audio.Media.DATE_ADDED,
        )
        // En Android 12 y anteriores el índice deja DURATION vacío (NULL o 0) en
        // algunos formatos y fabricantes: filtrar solo por duración escondía
        // toda esa música. Sin duración conocida se exige un tamaño propio de
        // una canción (≥ 1 MB), que sigue dejando fuera las notas de voz.
        val selection =
            "${MediaStore.Audio.Media.IS_MUSIC} != 0 AND (" +
                "${MediaStore.Audio.Media.DURATION} >= ? OR (" +
                "(${MediaStore.Audio.Media.DURATION} IS NULL OR " +
                "${MediaStore.Audio.Media.DURATION} = 0) AND " +
                "${MediaStore.Audio.Media.SIZE} >= ?))"
        val args = arrayOf(minDurationMs.toString(), "1000000")
        contentResolver.query(
            collection,
            projection,
            selection,
            args,
            "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC",
        )?.use { c ->
            val idCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val artistIdCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST_ID)
            val albumCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
            val albumIdCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID)
            val durationCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val trackCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.TRACK)
            val yearCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.YEAR)
            val mimeCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.MIME_TYPE)
            val dateCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_ADDED)
            while (c.moveToNext()) {
                val id = c.getLong(idCol)
                val uri = ContentUris.withAppendedId(collection, id).toString()
                // TRACK puede venir como disco*1000+pista (p. ej. 1003 = disco 1, pista 3).
                val rawTrack = if (c.isNull(trackCol)) null else c.getInt(trackCol)
                val track = rawTrack?.let { if (it > 1000) it % 1000 else it }
                val artistName = if (c.isNull(artistCol)) null else c.getString(artistCol)
                val albumName = if (c.isNull(albumCol)) null else c.getString(albumCol)
                out.add(
                    mapOf(
                        "id" to id,
                        "uri" to uri,
                        "title" to (c.getString(titleCol) ?: getString(R.string.desconocido)),
                        "artist" to normalizeUnknown(artistName),
                        "artistId" to (if (c.isNull(artistIdCol)) null else c.getLong(artistIdCol)),
                        "album" to normalizeUnknown(albumName),
                        "albumId" to (if (c.isNull(albumIdCol)) null else c.getLong(albumIdCol)),
                        "durationMs" to (if (c.isNull(durationCol)) 0L else c.getLong(durationCol)),
                        "track" to track,
                        "year" to (if (c.isNull(yearCol)) null else c.getInt(yearCol)),
                        "mime" to (if (c.isNull(mimeCol)) null else c.getString(mimeCol)),
                        "dateAddedSec" to (if (c.isNull(dateCol)) null else c.getLong(dateCol)),
                    ),
                )
            }
        }
        return out
    }

    /** `<unknown>` de MediaStore o vacío ⇒ null (pista "flotante", sin agrupar). */
    private fun normalizeUnknown(value: String?): String? {
        if (value == null) return null
        val v = value.trim()
        return if (v.isEmpty() || v == "<unknown>") null else v
    }

    /**
     * Carátula de una pista local por su id de MediaStore. En API 29+ usa
     * `loadThumbnail` (rápido, lo cachea el sistema); por debajo cae a la imagen
     * embebida vía [MediaMetadataRetriever]. Devuelve PNG en bytes, o null.
     */
    /**
     * Carátula con caché en disco (cacheDir/artwork): en arranques siguientes es
     * una lectura de archivo en vez de extraer y recomprimir la miniatura. Las
     * pistas sin carátula se recuerdan con un archivo vacío.
     */
    private fun loadArtworkCached(id: Long, size: Int): ByteArray? {
        val dir = java.io.File(cacheDir, "artwork").apply { mkdirs() }
        val file = java.io.File(dir, "${id}_$size.jpg")
        try {
            if (file.exists()) {
                val cached = file.readBytes()
                return if (cached.isEmpty()) null else cached
            }
        } catch (_: Exception) {}
        val bytes = loadArtwork(id, size)
        try {
            val tmp = java.io.File(dir, "${id}_$size.tmp")
            tmp.writeBytes(bytes ?: ByteArray(0))
            tmp.renameTo(file)
        } catch (_: Exception) {}
        return bytes
    }

    private fun loadArtwork(id: Long, size: Int): ByteArray? {
        val collection =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
            } else {
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            }
        val uri: Uri = ContentUris.withAppendedId(collection, id)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val bmp = contentResolver.loadThumbnail(uri, Size(size, size), null)
                return bitmapToPng(bmp)
            }
            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(this, uri)
                return retriever.embeddedPicture
            } finally {
                retriever.release()
            }
        } catch (_: Exception) {
            return null
        }
    }

    private fun bitmapToPng(bmp: Bitmap): ByteArray {
        val stream = ByteArrayOutputStream()
        // JPEG: varias veces más rápido de codificar que PNG y bastante más ligero.
        bmp.compress(Bitmap.CompressFormat.JPEG, 90, stream)
        return stream.toByteArray()
    }

    /**
     * Programa el cambio de ícono al alias [key] (cadena vacía = AppIconDefault).
     * No toca el lanzador todavía: solo registra la intención. [previous] es el
     * alias activo según el lado Dart; se guarda únicamente la primera vez del
     * lote para deshabilitar en `onStop` el alias que de verdad estaba habilitado.
     */
    private fun scheduleIcon(key: String, previous: String) {
        if (pendingIconPrevious == null) {
            pendingIconPrevious = previous
        }
        pendingIconKey = key
    }

    override fun onDestroy() {
        updater?.dispose()
        updater = null
        super.onDestroy()
    }

    override fun onStop() {
        applyPendingIcon()
        super.onStop()
    }

    /**
     * Aplica el cambio de ícono pendiente (si lo hay) habilitando el alias
     * elegido y deshabilitando el que estaba activo. Se ejecuta con la app en
     * segundo plano, así que si el sistema recicla la tarea es invisible para el
     * usuario; el ícono nuevo ya está al reabrir. DONT_KILL_APP evita matar el
     * proceso de forma inmediata.
     */
    private fun applyPendingIcon() {
        val key = pendingIconKey ?: return
        val previous = pendingIconPrevious ?: ""
        pendingIconKey = null
        pendingIconPrevious = null
        if (key == previous) return
        val pm = packageManager
        pm.setComponentEnabledSetting(
            componentFor(previous),
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            PackageManager.DONT_KILL_APP,
        )
        pm.setComponentEnabledSetting(
            componentFor(key),
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
            PackageManager.DONT_KILL_APP,
        )
    }

    private fun componentFor(key: String): ComponentName {
        val name = if (key.isEmpty()) "$pkg.AppIconDefault" else "$pkg.AppIcon_$key"
        return ComponentName(pkg, name)
    }
}
