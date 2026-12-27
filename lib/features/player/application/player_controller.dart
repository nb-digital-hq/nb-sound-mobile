import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;

import '../../../core/di/providers.dart';
import '../../../data/db/daos/catalog_dao.dart';
import '../../../data/db/daos/downloads_dao.dart';
import '../../../data/db/daos/history_dao.dart';
import '../../../data/db/daos/sync_state_dao.dart';
import '../../../data/db/database.dart';
import '../../../core/security/secure_store.dart';
import '../../karaoke/application/karaoke_providers.dart';
import '../../library/application/library_providers.dart';
import '../../offline/application/download_providers.dart';
import '../../offline/data/download_repository.dart';
import '../../offline/data/offline_store.dart';
import '../../radio/domain/vivo.dart';
import '../../sync/application/remote_media_provider.dart';
import '../../sync/application/sync_controller.dart';
import 'actuacion.dart';
import 'nb_audio_handler.dart';
import 'nb_shuffle_order.dart';

/// Modo de repetición (espejo del contrato WS: ninguno|una|todas).
enum RepeatMode { off, one, all }

/// Orden efectivo de reproducción para [length] elementos: usa [order] si es una
/// permutación válida (misma longitud); si no (vacío o desincronizado), cae al
/// orden natural `[0, 1, …, length)`. Función pura (testeable sin reproductor).
List<int> ordenEfectivo(List<int> order, int length) {
  if (order.length == length) {
    return order;
  }
  return <int>[for (int i = 0; i < length; i++) i];
}

/// Nuevo índice de la pista en curso tras mover un elemento de [oldIndex] a
/// [newIndex] (semántica `removeAt`+`insert`). Pura y testeable.
int indiceTrasMover(int current, int oldIndex, int newIndex) {
  if (current == oldIndex) {
    return newIndex;
  }
  int cur = current;
  if (oldIndex < cur) {
    cur -= 1;
  }
  if (newIndex <= cur) {
    cur += 1;
  }
  return cur;
}

/// Índice natural de la pista a la que lleva un salto de [paso] (+1 siguiente,
/// −1 anterior) desde [actual], siguiendo el orden efectivo [order] (barajado o
/// natural) de una cola de [length] pistas. En los extremos da la vuelta solo
/// con "repetir todas" ([darVuelta]); si no, devuelve null (no hay a dónde
/// saltar). Con "repetir una" también se cambia de pista: repetir aplica al
/// terminar la canción, no al botón de saltar. Pura y testeable.
int? indiceSalto({
  required List<int> order,
  required int length,
  required int actual,
  required int paso,
  required bool darVuelta,
}) {
  if (length <= 0 || actual < 0 || actual >= length) {
    return null;
  }
  final List<int> o = ordenEfectivo(order, length);
  final int slot = o.indexOf(actual);
  if (slot < 0) {
    return null;
  }
  int nuevo = slot + paso;
  if (nuevo < 0 || nuevo >= length) {
    if (!darVuelta) {
      return null;
    }
    nuevo %= length;
  }
  return o[nuevo];
}

/// Nuevo índice de la pista en curso tras quitar el elemento en [index]. Pura.
int indiceTrasQuitar(int current, int index) =>
    index < current ? current - 1 : current;

/// Mapea una cola remota del PC (sus [ids] en orden + el [indice] en curso) a
/// pistas de la biblioteca local para traerla al teléfono. Las
/// ids que no existan en el catálogo (no sincronizadas) se omiten; el índice se
/// reubica sobre la lista resultante apuntando a la pista en curso, o —si esa no
/// existe localmente— a la siguiente disponible. Pura y testeable (sin BD ni
/// reproductor).
({List<Pista> pistas, int index}) mapearColaRemota(
  List<int> ids,
  int indice,
  Map<int, Pista> porId,
) {
  final List<Pista> pistas = <Pista>[];
  int nuevoIndice = -1;
  for (int i = 0; i < ids.length; i++) {
    // Posición que ocuparía la pista en curso (o la siguiente, si esta falta).
    if (i == indice) {
      nuevoIndice = pistas.length;
    }
    final Pista? p = porId[ids[i]];
    if (p != null) {
      pistas.add(p);
    }
  }
  if (pistas.isEmpty) {
    return (pistas: pistas, index: 0);
  }
  if (nuevoIndice < 0 || nuevoIndice >= pistas.length) {
    nuevoIndice = pistas.length - 1;
  }
  return (pistas: pistas, index: nuevoIndice);
}

/// Estado observable del reproductor local. El mismo contrato lo cumplirá el
/// controlador remoto en la tanda de control remoto.
class PlayerState {
  const PlayerState({
    required this.queue,
    required this.index,
    required this.playing,
    required this.position,
    required this.duration,
    required this.shuffle,
    required this.repeat,
    this.order = const <int>[],
    this.karaoke = false,
    this.reproduccion = 0,
    this.velocidad = 1.0,
    this.capituloDj = 0,
  });

  factory PlayerState.initial() => const PlayerState(
    queue: <Pista>[],
    index: -1,
    playing: false,
    position: Duration.zero,
    duration: Duration.zero,
    shuffle: false,
    repeat: RepeatMode.off,
  );

  final List<Pista> queue;
  final int index;
  final bool playing;
  final Duration position;
  final Duration duration;
  final bool shuffle;
  final RepeatMode repeat;

  /// Orden efectivo de reproducción (índices de [queue] en el orden en que
  /// sonarán). Vacío = orden natural. Con aleatorio activo, refleja la baraja
  /// real, de modo que la Cola muestre qué sigue de verdad.
  final List<int> order;

  /// Cola en el orden efectivo de reproducción. Si [order] no es válido (vacío o
  /// desincronizado de [queue]), cae al orden natural.
  List<Pista> get colaOrdenada => <Pista>[
    for (final int i in ordenEfectivo(order, queue.length)) queue[i],
  ];

  /// La pista actual suena en modo karaoke (instrumental). Aplica solo a la
  /// pista en curso; se resetea al cambiar de pista.
  final bool karaoke;
  final int reproduccion;

  /// Velocidad de reproducción (1.0 = normal).
  final double velocidad;

  /// En una actuación del DJ Privado, la canción que manda ahora (su id del
  /// catálogo); 0 fuera de una actuación o si aún no se sabe.
  final int capituloDj;

  Pista? get current =>
      (index >= 0 && index < queue.length) ? queue[index] : null;

  bool get hasTrack => current != null;

  /// Progreso normalizado 0..1.
  double get progress {
    final int ms = duration.inMilliseconds;
    if (ms <= 0) {
      return 0;
    }
    return (position.inMilliseconds / ms).clamp(0.0, 1.0);
  }

  PlayerState copyWith({
    List<Pista>? queue,
    int? index,
    bool? playing,
    Duration? position,
    Duration? duration,
    bool? shuffle,
    RepeatMode? repeat,
    List<int>? order,
    bool? karaoke,
    int? reproduccion,
    double? velocidad,
    int? capituloDj,
  }) {
    final List<Pista> siguienteCola = queue ?? this.queue;
    final int siguienteIndice = index ?? this.index;
    final Pista? siguiente =
        siguienteIndice >= 0 && siguienteIndice < siguienteCola.length
        ? siguienteCola[siguienteIndice]
        : null;
    final Duration duracion = siguiente?.id == current?.id
        ? this.duration
        : Duration(
            milliseconds: ((siguiente?.duracionSeg ?? 0) * 1000).round(),
          );
    return PlayerState(
      queue: siguienteCola,
      index: siguienteIndice,
      playing: playing ?? this.playing,
      position: position ?? this.position,
      duration: duration ?? duracion,
      shuffle: shuffle ?? this.shuffle,
      repeat: repeat ?? this.repeat,
      order: order ?? this.order,
      karaoke: karaoke ?? this.karaoke,
      reproduccion: reproduccion ?? this.reproduccion,
      velocidad: velocidad ?? this.velocidad,
      capituloDj: capituloDj ?? this.capituloDj,
    );
  }
}

/// Provider del handler de audio; se sobreescribe en `main` tras
/// `AudioService.init`.
final Provider<NbAudioHandler> audioHandlerProvider = Provider<NbAudioHandler>((
  Ref ref,
) {
  throw UnimplementedError(
    'audioHandlerProvider debe sobreescribirse en main() tras AudioService.init',
  );
});

/// Aleatorio inicial (preferencia persistida). Se sobreescribe en `main()` tras
/// leer la BD; por defecto, desactivado. Igual patrón que `initialThemeProvider`.
final Provider<bool> initialShuffleProvider = Provider<bool>(
  (Ref ref) => false,
);

/// Repetición inicial (preferencia persistida). Se sobreescribe en `main()`.
final Provider<RepeatMode> initialRepeatProvider = Provider<RepeatMode>(
  (Ref ref) => RepeatMode.off,
);

class PlayerController extends Notifier<PlayerState> {
  late final NbAudioHandler _handler;
  late final HistoryDao _history;
  late final DownloadsDao _downloads;
  late final DownloadRepository _downloadRepo;
  late final OfflineStore _store;
  late final CatalogDao _catalog;
  int? _lastRecordedIndex;
  bool _autoplayCargando = false;

  @override
  PlayerState build() {
    _handler = ref.watch(audioHandlerProvider);
    _history = ref.watch(historyDaoProvider);
    _downloads = ref.watch(downloadsDaoProvider);
    _downloadRepo = ref.watch(downloadRepositoryProvider);
    _store = ref.read(offlineStoreProvider);
    _catalog = ref.read(catalogDaoProvider);
    // Permite al handler resolver el instrumental de karaoke descargado (offline).
    _handler.stemFileFor = _store.stemFile;
    // Portada local para la notificación del sistema: la auth de las portadas
    // `/api/...` no llega al sistema, así que solo sirve un archivo local.
    _handler.localCoverFor = (int albumId) {
      final File f = _store.coverFile(albumId);
      return f.existsSync() ? f : null;
    };
    // Botón de favorito en la notificación/lockscreen: estado y toggle de la pista
    // en curso. Se refresca cuando cambian los favoritos (o la pista).
    // Anterior y siguiente del sistema en una actuación: entre sus canciones.
    _handler.saltoPropio = (int paso) {
      if (!_enActuacion) {
        return false;
      }
      paso > 0 ? siguiente() : anterior();
      return true;
    };
    _handler.esFavoritaActual = () {
      final int? id = state.current?.id;
      if (id == null) {
        return false;
      }
      return (ref.read(favoritasIdsProvider).value ?? const <int>{}).contains(
        id,
      );
    };
    _handler.onToggleFavorita = () {
      final int? id = state.current?.id;
      if (id == null) {
        return;
      }
      final bool esFav = (ref.read(favoritasIdsProvider).value ?? const <int>{})
          .contains(id);
      ref.read(favoritesDaoProvider).setFavorita(id, !esFav);
    };
    ref.listen<AsyncValue<Set<int>>>(
      favoritasIdsProvider,
      (_, _) => _handler.refreshControls(),
    );

    final List<StreamSubscription<Object?>> subs =
        <StreamSubscription<Object?>>[
          _handler.playbackState.listen(_onPlayback),
          _handler.positionStream.listen(_onPosition),
          _handler.durationStream.listen(_onDuration),
          _handler.shuffleStream.listen(_onShuffle),
          _handler.loopStream.listen(_onLoop),
          _handler.effectiveOrderStream.listen(_onOrder),
        ];
    ref.onDispose(() {
      for (final StreamSubscription<Object?> s in subs) {
        s.cancel();
      }
      _saltoTimer?.cancel();
      _confirmacionReproduccion?.cancel();
    });

    // Estado global de aleatorio/repetición (persistido, sobrevive reinicios y
    // aplica a toda reproducción, no por colección). Se fija en el handler ahora
    // (son flags de player, válidos aun sin cola) y se refleja en el estado inicial.
    final bool shuffle0 = ref.read(initialShuffleProvider);
    final RepeatMode repeat0 = ref.read(initialRepeatProvider);
    _handler.setShuffleMode(
      shuffle0 ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
    );
    _handler.setRepeatMode(_repeatToService(repeat0));

    _handler.remote = ref.read(remoteMediaProvider);
    ref.listen(remoteMediaProvider, (anterior, actual) {
      _handler.remote = actual;
      if (anterior == null && actual != null) {
        unawaited(_handler.recuperarCola());
      }
    });

    // Restaura "lo que sonaba" (cola + índice + posición) en pausa.
    // No bloquea el primer estado; se aplica cuando el catálogo resuelve las ids.
    Future<void>(_restaurarSesion);

    return PlayerState.initial().copyWith(shuffle: shuffle0, repeat: repeat0);
  }

  static AudioServiceRepeatMode _repeatToService(RepeatMode m) => switch (m) {
    RepeatMode.off => AudioServiceRepeatMode.none,
    RepeatMode.one => AudioServiceRepeatMode.one,
    RepeatMode.all => AudioServiceRepeatMode.all,
  };

  void _persistir(String clave, String valor) =>
      ref.read(syncStateDaoProvider).setValor(clave, valor);

  // ── Comandos ─────────────────────────────────────────────────────────────
  Future<void> reproducir(
    List<Pista> pistas,
    int index, {
    Duration desde = Duration.zero,
    bool autoPlay = true,
  }) async {
    if (pistas.isEmpty || !esActuacion(pistas[index].id)) {
      _capitulos = const <CapituloDj>[];
    }
    // El handler resuelve las pistas `/api/...` (sincronizadas, no descargadas)
    // a streaming con el PC emparejado activo. Reproducción nueva = sin karaoke.
    _handler.remote = ref.read(remoteMediaProvider);
    // El estado conserva las pistas originales (UI); al handler se le pasan con
    // el audio resuelto al archivo local cuando está descargado.
    final List<Pista> fuentes = await _resolverFuentes(pistas);
    _handler.karaokeId = null;
    state = state.copyWith(
      queue: pistas,
      index: index,
      position: desde,
      karaoke: false,
      reproduccion: state.reproduccion + 1,
    );
    _lastRecordedIndex = null;
    _enCola = 0;
    _cancelarSalto();
    await _handler.loadQueue(
      fuentes,
      index,
      initialPosition: desde,
      autoPlay: autoPlay,
    );
    _registrarHistorial(index);
    guardarSesion();
  }

  /// Alterna el modo karaoke de la pista en curso: reproduce el instrumental
  /// (`/stems`) por streaming conservando la posición, o vuelve al audio normal.
  /// Devuelve false si se pedía activar pero no hay karaoke disponible (sin PC o
  /// la pista no tiene stems) — la UI lo refleja.
  Future<bool> toggleKaraoke() async {
    final PlayerState inicio = state;
    final int? id = inicio.current?.id;
    if (id == null) return false;
    if (!inicio.karaoke && !await karaokeDisponible()) return false;
    if (!_mismaReproduccion(inicio)) return false;
    return recargarKaraoke(inicio.karaoke ? null : id);
  }

  /// Si la pista en curso tiene instrumental: descargado o, con el PC
  /// emparejado, por streaming.
  Future<bool> karaokeDisponible() async {
    final Pista? pista = state.current;
    if (pista == null) {
      return false;
    }
    if (await _downloads.tieneStems(pista.id) &&
        _store.stemFile(pista.id).existsSync()) {
      return true;
    }
    final PairedPc? pc = ref.read(syncControllerProvider).pc;
    return pc != null &&
        await ref.read(stemsRepositoryProvider).disponible(pc, pista.id);
  }

  /// Vuelve a cargar la cola con [karaokeId] como la pista que suena con su
  /// instrumental (o ninguna), en el mismo punto y sin cambiar si sonaba o no.
  /// La pausa interna del motor no llega a la interfaz.
  Future<bool> recargarKaraoke(int? karaokeId) =>
      _recargarFuentes(karaokeId, vozNormal: karaokeId == null);

  Future<bool> recargarFuentes() => _recargarFuentes(_handler.karaokeId);

  bool _mismaReproduccion(PlayerState inicio) =>
      ref.mounted &&
      state.reproduccion == inicio.reproduccion &&
      identical(state.queue, inicio.queue) &&
      state.index == inicio.index;

  Future<bool> _recargarFuentes(
    int? karaokeId, {
    bool vozNormal = false,
  }) async {
    final PlayerState inicio = state;
    final int? id = inicio.current?.id;
    if (id == null || (karaokeId != null && karaokeId != id)) return false;
    final List<Pista> fuentes = await _resolverFuentes(inicio.queue);
    if (!_mismaReproduccion(inicio)) return false;
    final Duration pos = state.position;
    final bool sonaba = state.playing;
    _cancelarSalto();
    _handler.remote = ref.read(remoteMediaProvider);
    _handler.karaokeId = karaokeId;
    _handler.intercambiandoFuente = sonaba;
    try {
      final bool cargada = await _handler.loadQueue(
        fuentes,
        inicio.index,
        initialPosition: pos,
        autoPlay: sonaba,
        conservarOrden: true,
        vozNormalId: vozNormal ? id : null,
      );
      if (!_mismaReproduccion(inicio)) return false;
      final bool instrumental = cargada && _handler.suenaInstrumental(id);
      if (!instrumental && _handler.karaokeId == id) _handler.karaokeId = null;
      state = state.copyWith(karaoke: instrumental && karaokeId != null);
      return cargada && (karaokeId == null || instrumental);
    } finally {
      _handler.intercambiandoFuente = false;
      _handler.refreshControls();
    }
  }

  /// Sustituye `audioPath` por el archivo local en las pistas ya descargadas.
  Future<List<Pista>> _resolverFuentes(List<Pista> pistas) async {
    final Set<int> descargadas = await _downloads.watchDescargadas().first;
    if (descargadas.isEmpty) {
      return pistas;
    }
    return <Pista>[
      for (final Pista p in pistas)
        if (descargadas.contains(p.id))
          p.copyWith(audioPath: Value(_downloadRepo.fileFor(p.id).path))
        else
          p,
    ];
  }

  Future<void> reproducirPista(Pista pista) => reproducir(<Pista>[pista], 0);

  /// Traspaso desde el PC: reproduce localmente la pista
  /// [pistaId] que sonaba en el PC, arrancando en [posicionSeg] y respetando si
  /// estaba [reproducir]ndo o en pausa. Resuelve la id contra el catálogo (a
  /// streaming desde el PC o al archivo descargado); si la pista no existe en la
  /// biblioteca del teléfono, no hace nada (no hay nada que traspasar).
  Future<void> reproducirIdRemota(
    int pistaId, {
    double posicionSeg = 0,
    bool reproducir = true,
  }) async {
    final Map<int, Pista> porId = await _catalog.getPistasPorIds(<int>[
      pistaId,
    ]);
    final Pista? pista = porId[pistaId];
    if (pista == null) {
      return;
    }
    _handler.remote = ref.read(remoteMediaProvider);
    final List<Pista> fuentes = await _resolverFuentes(<Pista>[pista]);
    _handler.karaokeId = null;
    // En pausa el motor no avisa de su posición: la barra la toma de aquí.
    final Duration inicio = Duration(
      milliseconds: (posicionSeg * 1000).round().clamp(0, 1 << 31),
    );
    state = state.copyWith(
      queue: <Pista>[pista],
      index: 0,
      position: inicio,
      karaoke: false,
      reproduccion: state.reproduccion + 1,
    );
    _lastRecordedIndex = null;
    _enCola = 0;
    _cancelarSalto();
    await _handler.loadQueue(
      fuentes,
      0,
      initialPosition: inicio,
      autoPlay: reproducir,
    );
    _registrarHistorial(0);
    guardarSesion();
  }

  /// Traspaso de la COLA del PC al reproductor local: mapea
  /// [ids] (la cola del PC, en orden) a pistas de la biblioteca, reubica el
  /// [indice] en curso y reproduce desde ahí en [posicionSeg] respetando
  /// [reproducir]. Las pistas que no existan localmente se omiten; si ninguna
  /// existe, no hace nada (no había nada que traer). Reemplaza el traspaso de una
  /// sola pista para que la cola entera persista al volver al teléfono.
  Future<void> reproducirColaRemota(
    List<int> ids,
    int indice, {
    double posicionSeg = 0,
    bool reproducir = true,
  }) async {
    if (ids.isEmpty) {
      return;
    }
    final Map<int, Pista> porId = await _catalog.getPistasPorIds(ids);
    final ({List<Pista> pistas, int index}) m = mapearColaRemota(
      ids,
      indice,
      porId,
    );
    if (m.pistas.isEmpty) {
      return;
    }
    _handler.remote = ref.read(remoteMediaProvider);
    final List<Pista> fuentes = await _resolverFuentes(m.pistas);
    _handler.karaokeId = null;
    // En pausa el motor no avisa de su posición: la barra la toma de aquí.
    final Duration inicio = Duration(
      milliseconds: (posicionSeg * 1000).round().clamp(0, 1 << 31),
    );
    state = state.copyWith(
      queue: m.pistas,
      index: m.index,
      position: inicio,
      karaoke: false,
      reproduccion: state.reproduccion + 1,
    );
    _lastRecordedIndex = null;
    _enCola = 0;
    _cancelarSalto();
    await _handler.loadQueue(
      fuentes,
      m.index,
      initialPosition: inicio,
      autoPlay: reproducir,
    );
    _registrarHistorial(m.index);
    guardarSesion();
  }

  /// Radio en vivo: una emisora de internet como única pista de la cola. Su id
  /// es negativo y propio (`idDeReproduccionVivo`): nunca va al PC ni al
  /// historial. La URL ya pasó por la puerta de red (`PermisosRed`).
  Future<void> reproducirEnVivo({
    required String uuid,
    required String nombre,
    required String url,
    required String detalle,
  }) async {
    final Pista pista = Pista(
      id: idDeReproduccionVivo(uuid),
      titulo: nombre,
      artistaNombre: detalle,
      duracionSeg: 0,
      syncVersion: 0,
      origen: 'local',
      verificada: true,
      audioPath: url,
    );
    _capitulos = const <CapituloDj>[];
    _handler.karaokeId = null;
    state = state.copyWith(
      queue: <Pista>[pista],
      index: 0,
      karaoke: false,
      reproduccion: state.reproduccion + 1,
    );
    _lastRecordedIndex = null;
    _enCola = 0;
    _cancelarSalto();
    await _handler.loadQueue(<Pista>[pista], 0);
  }

  // ── Manipulación de cola () ────────────────────────────────
  /// Pistas que el usuario encoló y aún esperan justo detrás de la actual (la
  /// cola de "a continuación", que suena antes que el resto del álbum/playlist).
  int _enCola = 0;

  /// Añade [pista] a la cola: detrás de la actual y de lo ya encolado (FIFO),
  /// antes del resto de la colección — también con aleatorio. Si no hay nada
  /// sonando, arranca esa pista.
  Future<void> addToQueue(Pista pista) =>
      _encolar(<Pista>[pista], alFrente: false);

  /// Añade una colección entera a la cola (en orden, en un solo lote para no
  /// bloquear la UI). Si no hay nada sonando, arranca la colección.
  Future<void> encolarColeccion(List<Pista> pistas) =>
      _encolar(pistas, alFrente: false);

  /// "Reproducir a continuación": justo detrás de la pista en curso (también con
  /// aleatorio). Si no hay nada sonando, arranca esa pista.
  Future<void> reproducirACont(Pista pista) =>
      _encolar(<Pista>[pista], alFrente: true);

  Future<void> _encolar(List<Pista> pistas, {required bool alFrente}) async {
    if (pistas.isEmpty) {
      return;
    }
    if (state.queue.isEmpty) {
      await reproducir(pistas, 0);
      return;
    }
    _handler.remote = ref.read(remoteMediaProvider);
    final List<Pista> resueltas = await _resolverFuentes(pistas);
    final ({int natural, int efectiva}) pos = posicionEnCola(
      actual: state.index < 0 ? 0 : state.index,
      slotActual: _handler.slotEfectivoActual,
      enCola: _enCola,
      largo: state.queue.length,
      alFrente: alFrente,
    );
    await _handler.insertarEnCola(pos.natural, resueltas, pos.efectiva);
    final List<Pista> q = List<Pista>.of(state.queue)
      ..insertAll(pos.natural, pistas);
    _enCola += pistas.length;
    // Se inserta siempre detrás de la actual: su índice no cambia.
    state = state.copyWith(queue: q);
    guardarSesion();
  }

  /// Quita de la cola la pista en [index] (no se permite quitar la pista en
  /// curso).
  Future<void> quitarDeCola(int index) async {
    if (index < 0 || index >= state.queue.length || index == state.index) {
      return;
    }
    // Si era una pista encolada por el usuario (zona "a continuación"), la zona
    // encoge.
    final int slotActual = _slotDe(state.index);
    final int slot = _slotDe(index);
    if (slot > slotActual && slot <= slotActual + _enCola) {
      _enCola -= 1;
    }
    await _handler.removeFromQueue(index);
    final List<Pista> q = List<Pista>.of(state.queue)..removeAt(index);
    state = state.copyWith(
      queue: q,
      index: indiceTrasQuitar(state.index, index),
    );
    guardarSesion();
  }

  /// Reordena la cola moviendo la pista de [oldIndex] a [newIndex] (semántica
  /// `removeAt`+`insert`, como `ReorderableListView.onReorderItem`).
  Future<void> moverEnCola(int oldIndex, int newIndex) async {
    if (oldIndex < 0 ||
        oldIndex >= state.queue.length ||
        oldIndex == newIndex) {
      return;
    }
    final List<Pista> q = List<Pista>.of(state.queue);
    final Pista moved = q.removeAt(oldIndex);
    final int dest = newIndex.clamp(0, q.length);
    q.insert(dest, moved);
    _enCola = 0;
    await _handler.moveInQueue(oldIndex, dest);
    state = state.copyWith(
      queue: q,
      index: indiceTrasMover(state.index, oldIndex, dest),
    );
    guardarSesion();
  }

  bool? _objetivoSonando;
  Timer? _confirmacionReproduccion;

  void alternarReproduccion() {
    final bool sonando = !state.playing;
    _objetivoSonando = sonando;
    state = state.copyWith(playing: sonando);
    _confirmacionReproduccion?.cancel();
    // Los eventos del motor pueden llegar después de otro toque.
    _confirmacionReproduccion = Timer(const Duration(milliseconds: 250), () {
      _objetivoSonando = null;
      final bool real = _handler.playbackState.value.playing;
      if (state.playing != real) state = state.copyWith(playing: real);
    });
    unawaited(sonando ? _handler.play() : _handler.pause());
  }

  /// Pausa la reproducción local (usado en el handoff al PC).
  void pausar() => _handler.pausarLocal();

  /// Los capítulos de la actuación que suena, si suena una.
  List<CapituloDj> _capitulos = const <CapituloDj>[];
  int _capituloApuntado = -1;

  bool get _enActuacion =>
      state.index >= 0 &&
      state.index < state.queue.length &&
      esActuacion(state.queue[state.index].id) &&
      _capitulos.isNotEmpty;

  /// Reproduce la actuación de una playlist del DJ Privado desde la canción
  /// [capitulo]: su descarga si la revisión vigente está en el teléfono, y si no
  /// por streaming desde el PC. Suena como un solo audio con sus mezclas.
  /// [enCancion] es lo que esa canción ya llevaba oyéndose (la sesión que
  /// sonaba en el PC); sin [reproducir], queda en pausa.
  Future<void> reproducirActuacion(
    Playlist pl, {
    int capitulo = 0,
    Duration enCancion = Duration.zero,
    bool reproducir = true,
  }) async {
    if (!actuacionLista(pl)) {
      return;
    }
    final File local = _store.actuacionFile(pl.id, pl.djRevision!);
    final Pista pista = pistaDeActuacion(
      pl,
      archivoLocal: local.existsSync() ? local.path : null,
    );
    _capitulos = capitulosDe(pl);
    _capituloApuntado = -1;
    state = state.copyWith(capituloDj: 0);
    final Duration inicio = capitulo > 0 && capitulo < _capitulos.length
        ? _capitulos[capitulo].inicio
        : Duration.zero;
    await this.reproducir(
      <Pista>[pista],
      0,
      desde: inicio + enCancion,
      autoPlay: reproducir,
    );
  }

  /// La canción de la actuación que manda ahora; `null` fuera de una actuación.
  CapituloDj? get capituloActual =>
      _enActuacion ? _capitulos[capituloEn(_capitulos, state.position)] : null;

  /// Por dónde va la actuación que suena: la canción que manda (su posición
  /// en la sesión) y cuánto lleva oyéndose. `null` fuera de una actuación.
  ({int posicion, double enCancionSeg})? puntoDeActuacion() {
    if (!_enActuacion) {
      return null;
    }
    final CapituloDj c = _capitulos[capituloEn(_capitulos, state.position)];
    final Duration oida = state.position - c.inicio;
    return (
      posicion: c.posicion,
      enCancionSeg: oida.isNegative ? 0 : oida.inMilliseconds / 1000.0,
    );
  }

  void siguiente() {
    if (_enActuacion) {
      final Duration? d = saltoDeCapitulo(_capitulos, state.position, 1);
      if (d != null) {
        _handler.seek(d);
      }
      return;
    }
    final int? destino = _destinoSalto(1);
    if (destino != null) {
      // Avanzar consume una pista de la cola del usuario ("a continuación").
      _saltarA(destino, enCola: _enCola > 0 ? _enCola - 1 : 0);
    }
  }

  void anterior() {
    if (_enActuacion) {
      _handler.seek(
        saltoDeCapitulo(_capitulos, state.position, -1) ?? Duration.zero,
      );
      return;
    }
    if (state.position.inSeconds > 3) {
      _handler.seek(Duration.zero);
      return;
    }
    final int? destino = _destinoSalto(-1);
    if (destino != null) {
      _saltarA(destino, enCola: 0);
    }
  }

  void irACola(int index) {
    if (index == state.index) {
      return;
    }
    _saltarA(index, enCola: 0);
  }

  // ── Salto de pista optimista ─────────────────────────────────────────────
  // Saltar (siguiente/anterior/tocar la cola) actualiza la UI **al instante** y
  // el motor de audio se pone al día detrás. Esperar al reproductor nativo en
  // cada pulsación perdería saltos rápidos, dejaría la pantalla un momento en
  // la pista anterior (o con la portada de una y el título de otra) y haría
  // cargar el audio de cada pista intermedia. Por eso:
  //  - el primer salto va directo al motor (sin latencia añadida);
  //  - los siguientes dentro de una ráfaga se funden y solo el último se carga;
  //  - mientras el salto está pendiente se ignoran los índices/posiciones viejos
  //    que el motor sigue emitiendo, así la UI nunca retrocede ni parpadea;
  //  - historial, sesión y autoplay se registran una vez, para la pista final.

  /// Índice natural al que la UI ya saltó y el motor aún no confirma (null si no
  /// hay salto pendiente).
  int? _saltoObjetivo;

  /// Último índice pedido al motor dentro de la ráfaga en curso.
  int? _saltoEmitido;
  int _saltoSeq = 0;
  Timer? _saltoTimer;

  /// Ventana en la que saltos consecutivos se consideran una misma ráfaga.
  static const Duration _ventanaRafaga = Duration(milliseconds: 220);

  int? _destinoSalto(int paso) => indiceSalto(
    order: state.order,
    length: state.queue.length,
    actual: state.index,
    paso: paso,
    darVuelta: state.repeat == RepeatMode.all,
  );

  void _saltarA(int destino, {required int enCola}) {
    if (destino < 0 || destino >= state.queue.length) {
      return;
    }
    _enCola = enCola;
    _saltoObjetivo = destino;
    // El karaoke aplica solo a la pista en curso: al cambiar de pista se resetea.
    if (state.karaoke) {
      _handler.karaokeId = null;
    }
    final Pista p = state.queue[destino];
    state = state.copyWith(
      index: destino,
      position: Duration.zero,
      duration: Duration(milliseconds: (p.duracionSeg * 1000).round()),
      karaoke: false,
    );
    final bool enRafaga = _saltoTimer != null;
    _saltoTimer?.cancel();
    _saltoTimer = Timer(_ventanaRafaga, _alVencerRafaga);
    if (!enRafaga) {
      _emitirSalto();
    }
  }

  void _alVencerRafaga() {
    _saltoTimer = null;
    final int? objetivo = _saltoObjetivo;
    if (objetivo == null) {
      return;
    }
    if (objetivo != _saltoEmitido) {
      _emitirSalto();
    } else if ((_handler.indiceActual ?? objetivo) == objetivo) {
      _asentarSalto();
    }
    // Si no, el motor aún no llegó: asienta `_onPlayback` o el fin del seek.
  }

  void _emitirSalto() {
    final int? destino = _saltoObjetivo;
    if (destino == null) {
      return;
    }
    final int seq = ++_saltoSeq;
    _saltoEmitido = destino;
    unawaited(
      _handler.skipToQueueItem(destino).catchError((Object _) {}).whenComplete(
        () {
          // Solo cuenta el último salto pedido y con la ráfaga ya cerrada.
          if (seq == _saltoSeq &&
              _saltoTimer == null &&
              _saltoObjetivo == _saltoEmitido) {
            _asentarSalto();
          }
        },
      ),
    );
  }

  /// El motor ya está (o debería estar) en la pista objetivo: se da el salto por
  /// terminado, se adopta el índice real y se registran sus efectos una vez.
  void _asentarSalto() {
    final int? objetivo = _saltoObjetivo;
    if (objetivo == null) {
      return;
    }
    _saltoObjetivo = null;
    _saltoEmitido = null;
    final int real = _handler.indiceActual ?? objetivo;
    final int idx = real >= 0 && real < state.queue.length ? real : objetivo;
    final Duration? duracion = _handler.duracionActual;
    if (idx != state.index ||
        (duracion != null && duracion != state.duration)) {
      state = state.copyWith(index: idx, duration: duracion);
    }
    _alCambiarPista(idx);
  }

  /// Hay un salto pendiente y el motor todavía está en otra pista: lo que emita
  /// (posición/duración) pertenece a la pista anterior.
  bool get _motorAtrasado =>
      _saltoObjetivo != null && _handler.indiceActual != _saltoObjetivo;

  /// Descarta un salto pendiente (se va a cargar otra cola).
  void _cancelarSalto() {
    _saltoTimer?.cancel();
    _saltoTimer = null;
    _saltoObjetivo = null;
    _saltoEmitido = null;
    _saltoSeq++;
  }

  /// Efectos de quedarse en una pista nueva (una vez por pista "de verdad").
  void _alCambiarPista(int idx) {
    _registrarHistorial(idx);
    guardarSesion();
    _quizaAutoplay(idx);
    _handler.refreshControls();
  }

  void buscar(double progress) {
    final int ms = (state.duration.inMilliseconds * progress).round();
    buscarPosicion(Duration(milliseconds: ms));
  }

  /// Posición pedida que el motor aún no confirma, y hasta cuándo se protege.
  Duration? _busquedaObjetivo;
  DateTime _busquedaCaduca = DateTime.fromMillisecondsSinceEpoch(0);
  static const Duration _esperaBusqueda = Duration(milliseconds: 1200);

  /// Salta a una posición concreta (p. ej. al tocar una línea de la letra). La
  /// posición se publica ya, sin esperar al motor: el resaltado y el scroll de
  /// la letra responden al toque. Mientras el motor confirma, sus avisos con
  /// la posición vieja no hacen retroceder la interfaz (ver [_onPosition]).
  void buscarPosicion(Duration pos) {
    final Duration destino = pos < Duration.zero ? Duration.zero : pos;
    _busquedaObjetivo = destino;
    _busquedaCaduca = DateTime.now().add(_esperaBusqueda);
    if (destino != state.position) {
      state = state.copyWith(position: destino);
    }
    _handler.seek(destino);
  }

  /// `true` si [p] es un aviso atrasado del motor mientras confirma un salto.
  bool _avisoPrevioAlSalto(Duration p) {
    final Duration? objetivo = _busquedaObjetivo;
    if (objetivo == null) {
      return false;
    }
    final bool cerca = (p - objetivo).abs() < const Duration(seconds: 1);
    if (cerca || DateTime.now().isAfter(_busquedaCaduca)) {
      _busquedaObjetivo = null;
      return false;
    }
    return true;
  }

  /// Fija la velocidad de reproducción (0.5–2.0).
  Future<void> setVelocidad(double v) async {
    final double speed = v.clamp(0.25, 3.0);
    await _handler.setSpeed(speed);
    state = state.copyWith(velocidad: speed);
  }

  /// Vacía la cola dejando solo la pista en curso ("borrar cola"):
  /// conserva la posición y el estado de reproducción.
  Future<void> limpiarCola() async {
    final Pista? actual = state.current;
    if (actual == null || state.queue.length <= 1) {
      return;
    }
    final Duration pos = state.position;
    final bool sonaba = state.playing;
    _handler.remote = ref.read(remoteMediaProvider);
    final List<Pista> fuentes = await _resolverFuentes(<Pista>[actual]);
    state = state.copyWith(queue: <Pista>[actual], index: 0);
    _lastRecordedIndex = 0;
    _enCola = 0;
    _cancelarSalto();
    await _handler.loadQueue(
      fuentes,
      0,
      initialPosition: pos,
      autoPlay: sonaba,
    );
    guardarSesion();
  }

  Future<void> alternarAleatorio() async {
    final bool next = !state.shuffle;
    // La baraja cambia: la cola "a continuación" se integra en el orden nuevo.
    _enCola = 0;
    // Al ACTIVAR, regenera una baraja nueva (si no, just_audio reutiliza el mismo
    // orden barajado y "aleatorio" quedaba como una segunda cola fija). La pista en
    // curso se conserva como inicio de la nueva baraja.
    if (next) {
      await _handler.reshuffle();
    }
    await _handler.setShuffleMode(
      next ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
    );
    _persistir(SyncStateDao.kAleatorio, next ? '1' : '0');
  }

  /// Fija aleatorio/repetición a valores concretos (traspaso Connect: el teléfono
  /// adopta los modos del PC). Solo actúa si cambian.
  Future<void> fijarModos({
    required bool aleatorio,
    required RepeatMode repeticion,
  }) async {
    if (aleatorio != state.shuffle) {
      await alternarAleatorio();
    }
    if (repeticion != state.repeat) {
      _handler.setRepeatMode(_repeatToService(repeticion));
      _persistir(SyncStateDao.kRepeticion, repeticion.name);
    }
  }

  void cicloRepeticion() {
    final RepeatMode next = switch (state.repeat) {
      RepeatMode.off => RepeatMode.all,
      RepeatMode.all => RepeatMode.one,
      RepeatMode.one => RepeatMode.off,
    };
    _handler.setRepeatMode(_repeatToService(next));
    _persistir(SyncStateDao.kRepeticion, next.name);
  }

  // ── Reacción a los streams del handler ────────────────────────────────────
  void _onPlayback(PlaybackState ps) {
    final bool sonando = _objetivoSonando ?? ps.playing;
    final int? objetivo = _saltoObjetivo;
    if (objetivo != null) {
      // Salto optimista en curso: la UI ya está en la pista objetivo. Los eventos
      // del motor con índices anteriores se ignoran (no hacen retroceder la UI);
      // cuando confirma el objetivo y la ráfaga terminó, se asienta.
      if (state.playing != sonando) {
        state = state.copyWith(playing: sonando);
      }
      if (_saltoTimer == null &&
          objetivo == _saltoEmitido &&
          ps.queueIndex == objetivo) {
        _asentarSalto();
      }
      return;
    }
    final int idx = ps.queueIndex ?? state.index;
    final bool cambioPista =
        idx >= 0 && idx < state.queue.length && idx != state.index;
    if (cambioPista) {
      // Avanzar a la siguiente consume una pista de la cola del usuario; saltar a
      // otro punto (anterior, tocar otra pista) la descarta como zona aparte.
      _enCola = _slotDe(idx) == _slotDe(state.index) + 1 && _enCola > 0
          ? _enCola - 1
          : 0;
    }
    // El karaoke aplica solo a la pista en curso: al cambiar de pista se resetea
    // (la cola ya trae las demás como audio normal).
    if (cambioPista && state.karaoke) {
      _handler.karaokeId = null;
      state = state.copyWith(playing: sonando, index: idx, karaoke: false);
    } else if (cambioPista || state.playing != sonando) {
      state = state.copyWith(playing: sonando, index: idx);
    }
    if (cambioPista) {
      _alCambiarPista(idx);
    }
  }

  /// Autoplay: al llegar a la última pista de la cola sin repetición, la extiende
  /// con "radio" local (temas relacionados) para no quedarse en silencio.
  void _quizaAutoplay(int idx) {
    if (state.repeat == RepeatMode.off && idx >= state.queue.length - 1) {
      unawaited(_extenderAutoplay());
    }
  }

  Future<void> _extenderAutoplay() async {
    if (_autoplayCargando) {
      return;
    }
    final Pista? semilla = state.current;
    if (semilla == null) {
      return;
    }
    final List<Pista> catalogo =
        ref.read(pistasProvider).value ?? const <Pista>[];
    if (catalogo.length <= state.queue.length) {
      return;
    }
    _autoplayCargando = true;
    try {
      final Set<int> excluir = <int>{for (final Pista p in state.queue) p.id};
      final List<Pista> extra = generarAutoplay(
        semilla: semilla,
        catalogo: catalogo,
        excluir: excluir,
      );
      // Encola la tanda de "radio" al FINAL en un solo lote (no pista a pista,
      // y fuera de la cola del usuario).
      if (extra.isNotEmpty) {
        _handler.remote = ref.read(remoteMediaProvider);
        await _handler.addAllToQueueEnd(await _resolverFuentes(extra));
        state = state.copyWith(queue: <Pista>[...state.queue, ...extra]);
        guardarSesion();
      }
    } finally {
      _autoplayCargando = false;
    }
  }

  /// Posición de un índice natural en el orden efectivo (barajado o natural).
  int _slotDe(int natural) {
    final List<int> o = state.order;
    if (o.isEmpty) {
      return natural;
    }
    final int s = o.indexOf(natural);
    return s < 0 ? natural : s;
  }

  void _onPosition(Duration p) {
    // Con un salto pendiente el motor aún informa la posición de la pista
    // anterior: se ignora (la UI ya marca 0:00 de la nueva).
    if (_handler.cargaPendiente ||
        _motorAtrasado ||
        _avisoPrevioAlSalto(p) ||
        p == state.position) {
      return;
    }
    state = state.copyWith(position: p);
    // En una actuación, cada canción que pasa a mandar cuenta en el historial
    // como si sonara sola: es la que la persona está escuchando.
    if (_enActuacion) {
      final int k = capituloEn(_capitulos, p);
      if (k != _capituloApuntado) {
        _capituloApuntado = k;
        final int pista = _capitulos[k].pistaId;
        state = state.copyWith(capituloDj: pista);
        if (pista > 0) {
          unawaited(_history.registrarReproduccion(pista));
        }
      }
    }
  }

  void _onDuration(Duration? d) {
    if (d == null || _motorAtrasado) {
      return; // sería la duración de la pista anterior
    }
    state = state.copyWith(duration: d);
  }

  void _onShuffle(bool v) => state = state.copyWith(shuffle: v);

  void _onOrder(List<int> o) => state = state.copyWith(order: o);

  void _onLoop(LoopMode mode) => state = state.copyWith(
    repeat: switch (mode) {
      LoopMode.off => RepeatMode.off,
      LoopMode.one => RepeatMode.one,
      LoopMode.all => RepeatMode.all,
    },
  );

  void _registrarHistorial(int index) {
    if (_lastRecordedIndex == index) {
      return;
    }
    if (index < 0 || index >= state.queue.length) {
      return;
    }
    _lastRecordedIndex = index;
    final Pista p = state.queue[index];
    // Una actuación no es una canción del catálogo: cuentan sus capítulos. Una
    // emisora en vivo tampoco.
    if (esActuacion(p.id) || esIdVivo(p.id)) {
      return;
    }
    unawaited(_history.registrarReproduccion(p.id));
    unawaited(_ensureArtwork(p));
  }

  /// Asegura una portada local para la pista en curso y la fija en la notificación
  /// del sistema. Si está descargada, se usa directamente; si se reproduce en
  /// streaming, se materializa la portada (descarga ligera del asset) y se aplica.
  /// Best-effort: cualquier fallo se ignora (la notificación queda sin carátula).
  Future<void> _ensureArtwork(Pista pista) async {
    final int? albumId = pista.albumId;
    if (albumId == null) {
      return;
    }
    final File local = _store.coverFile(albumId);
    if (local.existsSync()) {
      _handler.setCurrentArt(pista.id, local.path);
      return;
    }
    final PairedPc? pc = ref.read(syncControllerProvider).pc;
    if (pc == null) {
      return;
    }
    try {
      final File? file = await _downloadRepo.ensureCover(pc, albumId);
      if (file != null && state.current?.id == pista.id) {
        _handler.setCurrentArt(pista.id, file.path);
      }
    } catch (_) {
      // Materialización oportunista: si falla, la notificación queda sin portada.
    }
  }

  // ── Persistencia de sesión (restaurar lo que sonaba al reabrir) ────────────
  /// Serializa la cola (ids), el índice y la posición a kv. Se llama al cambiar
  /// de pista/cola y al pasar a segundo plano (captura la posición real). No
  /// persiste en cada tick de posición (evita escrituras constantes a SQLite).
  void guardarSesion() {
    final List<Pista> q = state.queue;
    if (q.isEmpty) {
      // Sin cola: limpia la sesión para no restaurar algo vacío.
      _persistir(SyncStateDao.kSesion, '');
      return;
    }
    _persistir(
      SyncStateDao.kSesion,
      jsonEncode(<String, dynamic>{
        'ids': <int>[for (final Pista p in q) p.id],
        'index': state.index,
        'posMs': state.position.inMilliseconds,
      }),
    );
  }

  /// Restaura la sesión guardada **en pausa**. Resuelve las ids contra el catálogo
  /// en una sola consulta; las pistas que ya no existan se omiten. Best-effort.
  Future<void> _restaurarSesion() async {
    if (!ref.mounted || state.queue.isNotEmpty) {
      return;
    }
    final String? raw = await ref
        .read(syncStateDaoProvider)
        .getValor(SyncStateDao.kSesion);
    if (!ref.mounted || raw == null || raw.isEmpty) {
      return;
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return;
      }
      final List<int> ids = <int>[
        for (final Object? x in (decoded['ids'] as List? ?? const <Object?>[]))
          if (x is num) x.toInt(),
      ];
      if (ids.isEmpty) {
        return;
      }
      final int index = (decoded['index'] as num?)?.toInt() ?? 0;
      final int posMs = (decoded['posMs'] as num?)?.toInt() ?? 0;
      final Map<int, Pista> porId = await _catalog.getPistasPorIds(ids);
      final List<Pista> pistas = <Pista>[
        for (final int id in ids)
          if (porId[id] case final Pista p) p,
      ];
      if (!ref.mounted || pistas.isEmpty || state.queue.isNotEmpty) {
        return;
      }
      final int idx = index.clamp(0, pistas.length - 1);
      _handler.remote = ref.read(remoteMediaProvider);
      _handler.karaokeId = null;
      final List<Pista> fuentes = await _resolverFuentes(pistas);
      if (!ref.mounted || state.queue.isNotEmpty) return;
      final Duration posicion = Duration(milliseconds: posMs < 0 ? 0 : posMs);
      state = state.copyWith(
        queue: pistas,
        index: idx,
        karaoke: false,
        position: posicion,
      );
      // No registrar historial al restaurar (no es una reproducción nueva).
      _lastRecordedIndex = idx;
      await _handler.loadQueue(
        fuentes,
        idx,
        initialPosition: posicion,
        autoPlay: false,
      );
    } catch (_) {
      // Sesión corrupta o incompatible: se ignora (arranca sin nada sonando).
    }
  }
}

final NotifierProvider<PlayerController, PlayerState> playerControllerProvider =
    NotifierProvider<PlayerController, PlayerState>(PlayerController.new);
