package com.nbsound.nb_sound_mobile

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.content.Intent
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.view.KeyEvent
import com.nbsound.nb_sound_mobile.widget.CanalDelWidget
import com.nbsound.nb_sound_mobile.widget.WidgetHelper
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Puente local con NB Hub Mobile (contrato de integración de la suite 1.1).
 *
 * Solo lo abre una app firmada con la misma llave que NB Sound Mobile (permiso
 * `signature`): ninguna app ajena puede leer lo que suena ni dar órdenes. No abre
 * red: NB Hub Mobile es quien lleva estos datos al PC por NB Mesh.
 *
 * Métodos de `ContentResolver.call`:
 * - `contrato`: versión del contrato, módulos compilados, ámbitos y acciones.
 * - `tablero`: la instantánea `nb.sound` del tablero (mismo esquema que el PC).
 * - `destino`: `pc` si la sesión de medios del sistema es el mando del PC
 *   (modo Connect). NB Hub Mobile no debe tratarla como música del teléfono.
 * - `orden`: ejecuta una acción anunciada (`alternar`, `siguiente`, `anterior`,
 *   `buscar` con `ms`, `abrir` con `ruta`). Lo no anunciado se rechaza.
 * - `consulta`: Spotlight; busca en el catálogo local (título y artista).
 * - `copias`: lista de copias automáticas; `openFile` de `copias/<nombre>`
 *   las entrega en solo lectura para el relevo de copias de NB Hub.
 */
class SuitePuente : ContentProvider() {

    // Se crea con el proceso, lo arranque quien lo arranque.
    override fun onCreate(): Boolean {
        context?.let { CanalDelWidget.vigilar(it) }
        return true
    }

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle {
        val c = context ?: return error("SUITE_NO_CONTEXT")
        // `call` no lo cubre android:permission del proveedor: se exige aquí.
        if (!permitido(c)) return error("SUITE_FORBIDDEN")
        return when (method) {
            "contrato" -> ok(prefs(c).getString(CLAVE_CONTRATO, null) ?: contratoMinimo())
            "tablero" -> ok(prefs(c).getString(CLAVE_TABLERO, null) ?: tableroDesdeWidget(c))
            "destino" -> ok(JSONObject().put("destino", if (destinoPc(c)) "pc" else "local").toString())
            "orden" -> orden(c, arg ?: "", extras)
            "consulta" -> consulta(c, arg ?: "", extras?.getInt("limite", 20) ?: 20)
            "copias" -> ok(listarCopias(c).toString())
            "playlists" -> if (appsPermitidas(c)) ok(playlists(c).toString()) else error("SUITE_APPS_OFF")
            "reproducir" -> if (appsPermitidas(c)) reproducir(c, arg ?: "") else error("SUITE_APPS_OFF")
            else -> error("SUITE_UNKNOWN_METHOD")
        }
    }

    // --- Órdenes ---

    private fun orden(c: Context, accion: String, extras: Bundle?): Bundle {
        val anunciadas = accionesAnunciadas(c)
        if (accion !in anunciadas) return error("SUITE_ACTION_NOT_ANNOUNCED")
        when (accion) {
            "alternar" -> WidgetHelper.forwardMediaKey(c, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)
            "siguiente" -> WidgetHelper.forwardMediaKey(c, KeyEvent.KEYCODE_MEDIA_NEXT)
            "anterior" -> WidgetHelper.forwardMediaKey(c, KeyEvent.KEYCODE_MEDIA_PREVIOUS)
            "buscar" -> {
                val ms = extras?.getLong("ms", -1L) ?: -1L
                if (ms < 0) return error("SUITE_BAD_ARGUMENT")
                if (!aDart("orden", mapOf("accion" to "buscar", "ms" to ms))) {
                    return error("SUITE_APP_NOT_RUNNING")
                }
            }
            "abrir" -> {
                val ruta = extras?.getString("ruta")
                val i = Intent(c, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                rutaSegura(ruta)?.let { i.putExtra("route", it) }
                c.startActivity(i)
            }
            else -> return error("SUITE_ACTION_NOT_ANNOUNCED")
        }
        return ok("{}")
    }

    /**
     * Rutas de `abrir` y de Spotlight según el contrato: `nb-sound://<vista>/<id>`
     * con vista `pista`, `album`, `artista` o `playlist`. Por compatibilidad se
     * acepta también la forma antigua sin prefijo (`pista/<id>`).
     */
    private fun rutaSegura(ruta: String?): String? {
        if (ruta == null || ruta.length > 1024) return null
        val m = RUTA_SUITE.find(ruta) ?: return null
        return "/suite/${m.groupValues[1]}/${m.groupValues[2]}"
    }

    private fun accionesAnunciadas(c: Context): Set<String> {
        val json = prefs(c).getString(CLAVE_TABLERO, null) ?: return ACCIONES.toSet()
        return runCatching {
            val a = JSONObject(json).getJSONArray("acciones")
            (0 until a.length()).map { a.getString(it) }.toSet()
        }.getOrDefault(ACCIONES.toSet())
    }

    // --- Spotlight ---

    private fun consulta(c: Context, texto: String, limite: Int): Bundle {
        val t = texto.trim().take(80)
        val lim = limite.coerceIn(1, 50)
        val salida = JSONArray()
        if (t.isEmpty()) return ok(salida.toString())
        val base = File(c.filesDir.parentFile, "app_flutter/nb_sound.sqlite")
        if (!base.exists()) return ok(salida.toString())
        val patron = "%" + t.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"
        runCatching {
            SQLiteDatabase.openDatabase(base.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                db.rawQuery(
                    "SELECT id, titulo, artista_nombre FROM pistas " +
                        "WHERE titulo LIKE ? ESCAPE '\\' OR artista_nombre LIKE ? ESCAPE '\\' " +
                        "ORDER BY (titulo LIKE ? ESCAPE '\\') DESC, titulo LIMIT ?",
                    arrayOf(patron, patron, "$t%", lim.toString()),
                ).use { cur ->
                    while (cur.moveToNext()) {
                        val titulo = cur.getString(1) ?: continue
                        val artista = cur.getString(2) ?: ""
                        val puntuacion = when {
                            titulo.equals(t, ignoreCase = true) -> 1.0
                            titulo.startsWith(t, ignoreCase = true) -> 0.85
                            titulo.contains(t, ignoreCase = true) -> 0.7
                            else -> 0.5
                        }
                        salida.put(
                            JSONObject()
                                .put("app", "nb.sound")
                                .put("tipo", "pista")
                                .put("titulo", titulo.take(200))
                                .put("detalle", artista.take(200))
                                .put("accion", "${PREFIJO_ACCION}pista/${cur.getLong(0)}")
                                .put("puntuacion", puntuacion),
                        )
                    }
                }
            }
        }
        return ok(salida.toString())
    }

    // --- Funciones entre apps (opt-in: «Compartir con apps de la suite») ---

    /** Playlists para NB SelfCare (rutinas, pausas) o NB Books (música de lectura). */
    private fun playlists(c: Context): JSONArray {
        val a = JSONArray()
        val base = File(c.filesDir.parentFile, "app_flutter/nb_sound.sqlite")
        if (!base.exists()) return a
        runCatching {
            SQLiteDatabase.openDatabase(base.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                db.rawQuery(
                    "SELECT p.id, p.nombre, (SELECT count(*) FROM playlist_pistas x WHERE x.playlist_id = p.id) " +
                        "FROM playlists p ORDER BY p.nombre LIMIT 200", null,
                ).use { cur ->
                    while (cur.moveToNext()) a.put(
                        JSONObject().put("id", "pc:${cur.getLong(0)}").put("nombre", cur.getString(1))
                            .put("canciones", cur.getInt(2)),
                    )
                }
                db.rawQuery(
                    "SELECT p.id, p.nombre, (SELECT count(*) FROM playlist_local_pistas x WHERE x.playlist_id = p.id) " +
                        "FROM playlists_locales p ORDER BY p.nombre LIMIT 200", null,
                ).use { cur ->
                    while (cur.moveToNext()) a.put(
                        JSONObject().put("id", "local:${cur.getLong(0)}").put("nombre", cur.getString(1))
                            .put("canciones", cur.getInt(2)),
                    )
                }
            }
        }
        return a
    }

    /** Reproduce una playlist (`pc:<id>` o `local:<id>`) abriendo NB Sound. */
    private fun reproducir(c: Context, id: String): Bundle {
        val m = Regex("^(pc|local):(\\d{1,18})$").find(id) ?: return error("SUITE_BAD_ARGUMENT")
        val i = Intent(c, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("route", "/suite/reproducir/${m.groupValues[1]}/${m.groupValues[2]}")
        c.startActivity(i)
        return ok("{}")
    }

    // --- Copias automáticas ---

    private fun carpetaCopias(c: Context) = File(c.filesDir.parentFile, "app_flutter/copias")

    private fun nombreValido(n: String) = Regex("^nb\\.sound-\\d{8}T\\d{6}Z\\.nbexport$").matches(n)

    private fun listarCopias(c: Context): JSONArray {
        val a = JSONArray()
        carpetaCopias(c).listFiles()?.filter { nombreValido(it.name) }?.sortedBy { it.name }?.forEach {
            a.put(JSONObject().put("nombre", it.name).put("bytes", it.length()))
        }
        return a
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor? {
        val c = context ?: return null
        // Igual que en `call`: se comprueba antes de abrir nada.
        if (!permitido(c)) throw SecurityException("SUITE_FORBIDDEN")
        if (mode != "r") return null
        val seg = uri.pathSegments
        if (seg.size != 2 || seg[0] != "copias" || !nombreValido(seg[1])) return null
        val f = File(carpetaCopias(c), seg[1])
        if (!f.isFile) return null
        return ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    // --- Sin uso: el puente no expone tablas ---

    override fun query(u: Uri, p: Array<out String>?, s: String?, a: Array<out String>?, o: String?): Cursor? = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, s: String?, a: Array<out String>?): Int = 0
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<out String>?): Int = 0

    companion object {
        private const val PREFS = "nb_suite"
        const val CLAVE_TABLERO = "tablero"
        const val CLAVE_CONTRATO = "contrato"
        const val CLAVE_DESTINO = "destino_pc"
        const val CLAVE_APPS = "apps_suite"
        /** Prefijo de `abrir` y de `Resultado.accion` (contrato de integración). */
        const val PREFIJO_ACCION = "nb-sound://"
        val RUTA_SUITE = Regex("^(?:nb-sound://)?(pista|album|artista|playlist)/(-?\\d{1,18})$")

        const val PERMISO_SUITE = "com.nbsound.nb_sound_mobile.permission.SUITE"

        /** Solo apps con el permiso de firma de la suite (o NB Sound). */
        private fun permitido(c: Context) =
            c.checkCallingOrSelfPermission(PERMISO_SUITE) == PackageManager.PERMISSION_GRANTED

        fun appsPermitidas(c: Context) = prefs(c).getBoolean(CLAVE_APPS, false)
        val ACCIONES = listOf("alternar", "siguiente", "anterior", "buscar", "abrir")

        /** Canal con Dart; lo fija MainActivity mientras hay motor. */
        @Volatile var canal: MethodChannel? = null
        private val principal = Handler(Looper.getMainLooper())

        fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        fun destinoPc(c: Context) = prefs(c).getBoolean(CLAVE_DESTINO, false)

        private fun aDart(metodo: String, args: Map<String, Any?>): Boolean {
            val ch = canal ?: return false
            principal.post { ch.invokeMethod(metodo, args) }
            return true
        }

        private fun ok(json: String) = Bundle().apply { putString("json", json) }
        private fun error(codigo: String) = Bundle().apply { putString("error", codigo) }

        private fun contratoMinimo(): String = JSONObject()
            .put("app", "nb.sound")
            .put("contrato", "1.1")
            .put("modulos", JSONArray())
            .put("ambitos", JSONArray())
            .put("acciones", JSONArray(ACCIONES))
            .toString()

        /** Antes de que Dart publique: lo que el widget ya sabe. */
        private fun tableroDesdeWidget(c: Context): String {
            val e = WidgetHelper.getTrackState(c)
            val datos = JSONObject()
                .put("titulo", e.title)
                .put("artista", e.artist)
                .put("reproduciendo", e.isPlaying)
                .put("destino", if (e.enPc) "pc" else "telefono")
            return JSONObject()
                .put("app", "nb.sound")
                .put("revision", 0)
                .put("actualizado", System.currentTimeMillis() / 1000)
                .put("datos", datos)
                .put("acciones", JSONArray(ACCIONES))
                .toString()
        }
    }
}
