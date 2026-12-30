import 'package:drift/drift.dart';

import '../database.dart';
import '../tables.dart';

part 'sync_state_dao.g.dart';

/// Estado de sincronización (pares clave/valor). Clave canónica:
/// `ultima_sync_version` (high-water mark del último manifest aplicado).
@DriftAccessor(tables: <Type>[SyncEstado])
class SyncStateDao extends DatabaseAccessor<AppDatabase>
    with _$SyncStateDaoMixin {
  SyncStateDao(super.db);

  static const String kUltimaSyncVersion = 'ultima_sync_version';

  /// Cuándo se volvió a pedir por última vez la letra y el karaoke que el PC
  /// no tenía (ISO-8601, UTC).
  static const String kReintentoRecursos = 'reintento_recursos';

  /// Si ya se comparó una vez el audio descargado con la huella del PC (`'1'`).
  static const String kAudioRevisado = 'audio_revisado';

  /// Prefijo de la huella del catálogo con la que se bajó una pista cuyo audio
  /// no coincide con ella (`<prefijo><id>`): evita bajarla en cada pasada.
  static const String kHuellaVista = 'huella_vista:';

  /// Huella del certificado del PC del que es el catálogo guardado.
  static const String kPcDelCatalogo = 'pc_del_catalogo';

  /// Perfil del PC (JSON: nombre + estadísticas), guardado en cada sync.
  static const String kPerfil = 'perfil';

  /// Preferencia "Descargar todo": si es `'1'`, tras cada sync se encola el
  /// catálogo completo para mantener un espejo offline.
  static const String kDescargarTodo = 'descargar_todo';

  /// Marca de tiempo (ISO-8601) de la última sincronización con éxito.
  static const String kUltimaSync = 'ultima_sync';

  /// Modo aleatorio del reproductor (estado global, `'1'`/`'0'`).
  static const String kAleatorio = 'aleatorio';

  /// Modo de repetición del reproductor (estado global: `off`/`one`/`all`).
  static const String kRepeticion = 'repeticion';

  /// Destino de reproducción de la sesión de sistema (`pc` o `telefono`): al
  /// reabrir con el PC como destino, la notificación sigue controlando el PC.
  static const String kDestino = 'destino_reproduccion';

  /// Sesión del reproductor persistida (JSON: ids de la cola + índice + posición
  /// en ms), para restaurar "lo que sonaba" al reabrir la app.
  static const String kSesion = 'sesion_repro';

  /// Búsquedas recientes (JSON: lista de textos, recientes primero).
  static const String kBusquedasRecientes = 'busquedas_recientes';

  /// Resultados recientes de búsqueda (JSON: lista de items reales —
  /// pista/álbum/artista/playlist— recientes primero).
  static const String kBusquedasRecientesItems = 'busquedas_recientes_items';

  /// Nombre del usuario fijado a mano. Si está presente NO se sobrescribe con el
  /// nombre del PC al sincronizar (decisión del usuario).
  static const String kNombreUsuario = 'nombre_usuario';

  /// Ruta local de la foto de perfil elegida por el usuario.
  static const String kFotoPerfil = 'foto_perfil';

  /// Clave del ícono de app activo (uno de los 63 temas, o `''` por defecto).
  static const String kIconoApp = 'icono_app';

  /// Música local: `'1'` oculta TODA la música local de la app (sigue en el
  /// teléfono, pero no se indexa ni aparece). Por defecto `'0'`.
  static const String kMusicaLocalOculta = 'musica_local_oculta';

  /// Música local: `'1'` (por defecto) revisa el dispositivo automáticamente
  /// (al arrancar y en cada resync); `'0'` solo manual (botón "Revisar").
  static const String kMusicaLocalAuto = 'musica_local_auto';

  /// Modos de visualización persistidos de la biblioteca/playlists
  /// (`lista`/`grid_pequena`/`grid_mediana`), uno por sección.
  static const String kVistaAlbumes = 'vista_albumes';
  static const String kVistaArtistas = 'vista_artistas';
  static const String kVistaPistas = 'vista_pistas';
  static const String kVistaPlaylists = 'vista_playlists';

  /// Pestaña principal activa (índice de rama, `'0'`..`'3'`) y sub-sección de
  /// Biblioteca (`albumes`/`artistas`/`pistas`): se restauran al reabrir.
  // v2: desde la 1.1.0 las pestañas son Inicio, Biblioteca, Playlists, Radio y
  // Fiesta; la clave nueva evita reabrir una pestaña equivocada con el índice
  // guardado por el orden anterior.
  static const String kPestanaPrincipal = 'pestana_principal_v2';
  static const String kSubBiblioteca = 'sub_biblioteca';

  /// Posiciones de scroll de las listas principales (JSON: clave → píxeles).
  static const String kPosicionesScroll = 'posiciones_scroll';

  Stream<String?> watchValor(String clave) =>
      (select(syncEstado)..where((t) => t.clave.equals(clave)))
          .watchSingleOrNull()
          .map((SyncEstadoEntry? row) => row?.valor);

  Future<String?> getValor(String clave) async {
    final SyncEstadoEntry? row = await (select(
      syncEstado,
    )..where((t) => t.clave.equals(clave))).getSingleOrNull();
    return row?.valor;
  }

  Future<void> borrarValor(String clave) =>
      (delete(syncEstado)..where((t) => t.clave.equals(clave))).go();

  Future<void> setValor(String clave, String valor) =>
      into(syncEstado).insertOnConflictUpdate(
        SyncEstadoCompanion.insert(clave: clave, valor: valor),
      );

  /// Marca de la reparación única de las tumbas (ver `SyncRepository`).
  static const String kReparacionTumbas = 'reparacion_tumbas_1';

  /// Claves que versiones anteriores guardaban y ya nada lee: la pestaña con
  /// el orden de la barra de 1.0, el barrido del dial (hoy, la estática) y el
  /// enlace de la fiesta (la sesión ya no se guarda).
  static const List<String> kClavesRetiradas = <String>[
    'pestana_principal',
    'radio_barrido',
    'fiesta_url',
  ];

  /// Borra [kClavesRetiradas]; si no existen, no hace nada.
  Future<void> borrarRetiradas() =>
      (delete(syncEstado)..where((t) => t.clave.isIn(kClavesRetiradas))).go();

  Future<int> getUltimaSyncVersion() async =>
      int.tryParse(await getValor(kUltimaSyncVersion) ?? '') ?? 0;

  Future<void> setUltimaSyncVersion(int version) =>
      setValor(kUltimaSyncVersion, '$version');
}
