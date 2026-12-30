import '../../local_media/application/local_media_mapper.dart';
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/network/salidas.dart';
import '../../../data/db/database.dart';
import '../../../shared/util/media_source.dart';
import 'nb_shuffle_order.dart';
import '../domain/modo_reproduccion.dart';
import '../../../core/i18n/i18n.dart';

/// Handler de `audio_service` que envuelve un [AudioPlayer] de `just_audio`.
/// Gestiona la cola, la reproducción en background y los controles del sistema
/// (notificación / pantalla de bloqueo). No depende de la BD: el registro de
/// historial vive en el controlador Riverpod.
///
/// En modo [preview] (escritorio/web, donde just_audio/audio_service no tienen
/// implementación) no se crea el [AudioPlayer]: la cola y el `mediaItem` se
/// actualizan para que la UI se pueda previsualizar, pero no hay audio real.
class NbAudioHandler extends BaseAudioHandler with SeekHandler {
  NbAudioHandler({this.preview = false}) {
    if (preview) {
      return;
    }
    // Ecualizador y normalizador de volumen: solo Android los implementa en
    // just_audio (`AndroidEqualizer`/`AndroidLoudnessEnhancer`). Se insertan en el
    // pipeline del reproductor al crearlo (no se pueden añadir después). En iOS/
    // otros quedan null y el ecualizador se reporta como no soportado.
    final bool android = !kIsWeb && Platform.isAndroid;
    final AndroidEqualizer? eq = android ? AndroidEqualizer() : null;
    final AndroidLoudnessEnhancer? loud = android
        ? AndroidLoudnessEnhancer()
        : null;
    _equalizer = eq;
    _loudness = loud;
    final AudioPipeline pipeline = AudioPipeline(
      androidAudioEffects: <AndroidAudioEffect>[?eq, ?loud],
    );
    final AudioPlayer player = AudioPlayer(audioPipeline: pipeline);
    _player = player;
    if (android) {
      _initAudioSession(player);
    }
    player.playbackEventStream.listen(_broadcastState);
    player.errorStream.listen((_) => _fuenteFallo = true);
    player.currentIndexStream.listen((int? index) {
      final List<MediaItem> q = queue.value;
      if (_destinoPc) {
        return; // la notificación refleja el PC
      }
      if (index != null && index >= 0 && index < q.length) {
        mediaItem.add(q[index]);
        _syncWidget(_suena);
      }
    });
    // Invariante de Connect: mientras el destino sea el PC el teléfono no suena.
    // Cualquier camino que arranque el motor local (interrupciones del sistema,
    // reintentos, cargas tardías) se corta aquí en vez de confiar en que cada
    // llamador lo recuerde.
    player.playingStream.listen((bool sonando) {
      if (sonando && _destinoPc) {
        unawaited(player.pause());
      }
    });
    player.processingStateStream.listen((ProcessingState s) {
      if (s == ProcessingState.completed) {
        _broadcastState(player.playbackEvent);
      }
    });
  }

  final bool preview;
  AudioPlayer? _player;

  /// Efectos de audio Android (null en iOS/otros/preview). El [EqualizerController]
  /// los lee para exponer bandas/ganancias/normalizador en la pantalla de ajustes.
  AndroidEqualizer? _equalizer;
  AndroidLoudnessEnhancer? _loudness;

  AndroidEqualizer? get equalizer => _equalizer;
  AndroidLoudnessEnhancer? get loudness => _loudness;

  /// PC emparejado activo (para resolver pistas en streaming `/api/...`). Lo fija
  /// el [PlayerController] antes de cargar la cola; null si no hay PC.
  RemoteMedia? remote;

  /// Id de la pista que debe sonar en modo karaoke (instrumental `/stems`), o
  /// null. Lo fija el [PlayerController] al alternar karaoke antes de recargar.
  int? karaokeId;

  /// Karaoke "en todas las canciones": las pistas para las que devuelve true
  /// suenan con su instrumental **descargado**. Sin instrumental en el teléfono
  /// suenan con la voz original (no se puede pedir al PC sin saber si lo tiene).
  bool Function(int pistaId)? karaokePara;

  /// Las pistas de la cola cargada que suenan con su instrumental: lo que de
  /// verdad está sonando, no lo que se pidió. Con karaoke "en todas" una pista
  /// lo lleva sin ser [karaokeId].
  final Set<int> _conInstrumental = <int>{};
  bool suenaInstrumental(int pistaId) => _conInstrumental.contains(pistaId);

  /// Mientras se cambia la fuente de lo que suena (karaoke sí o no), el motor
  /// pausa y reanuda: la interfaz no debe verlo, o parpadea entera.
  bool intercambiandoFuente = false;

  // El volumen efectivo es el producto de dos factores independientes: el que
  // pide el sistema (otra app habla) y el del Modo seguro. Antes el sistema
  // ponía 1.0 al acabar y habría pisado una palabra tapada.
  double _atenuacionSistema = 1.0;
  double _gananciaSegura = 1.0;

  void _aplicarVolumen() =>
      _player?.setVolume(_atenuacionSistema * _gananciaSegura);

  /// La ganancia del Modo seguro (0 = silencio). La fija el filtro del
  /// [PlayerController] en cada tramo.
  void fijarGananciaSegura(double g) {
    if (g == _gananciaSegura) {
      return;
    }
    _gananciaSegura = g;
    _aplicarVolumen();
  }

  /// Resuelve el archivo local del instrumental de una pista (lo fija el
  /// [PlayerController] desde `OfflineStore`). Si existe se reproduce el karaoke
  /// offline; si no, se hace streaming de `/stems`.
  File Function(int pistaId)? stemFileFor;

  /// Resuelve el archivo local de la portada de un álbum (lo fija el
  /// [PlayerController] desde `OfflineStore`); null si no está descargada. Permite
  /// que la notificación/lockscreen muestren la carátula: el sistema no envía la
  /// auth de las portadas `/api/...`, así que solo sirve un archivo local.
  File? Function(int albumId)? localCoverFor;

  /// Lo que admite el modo que suena (lo fija la app con [fijarControles]):
  /// la notificación y los auriculares no saltan ni buscan donde la app no deja.
  ControlesModo _controles = controlesDe(ModoReproduccion.normal);

  /// El salto propio de un modo, si lo tiene: en una actuación del DJ Privado
  /// se salta entre sus canciones, no de pista. Devuelve si lo hizo.
  bool Function(int paso)? saltoPropio;

  void fijarControles(ControlesModo c) {
    if (c.saltos == _controles.saltos && c.buscar == _controles.buscar) {
      _controles = c;
      return;
    }
    _controles = c;
    if (_destinoPc) {
      final PlaybackState s = playbackState.value;
      _publicarEstadoPc(
        playing: s.playing,
        position: s.updatePosition,
        procesando: s.processingState,
      );
    } else {
      refreshControls();
    }
  }

  /// Los botones de la notificación según el modo: sin anterior ni siguiente
  /// donde no hay saltos.
  List<MediaControl> _botones(bool playing) => <MediaControl>[
    if (_controles.saltos) MediaControl.skipToPrevious,
    if (playing) MediaControl.pause else MediaControl.play,
    if (_controles.saltos) MediaControl.skipToNext,
  ];

  List<int> get _compactos =>
      _controles.saltos ? const <int>[0, 1, 2] : const <int>[0];

  /// Estado de favorito de la pista en curso (lo fija el [PlayerController]).
  /// Permite pintar el botón de favorito en la notificación/lockscreen.
  bool Function()? esFavoritaActual;

  /// Alterna el favorito de la pista en curso (acción desde la notificación).
  void Function()? onToggleFavorita;

  /// La posición en este instante (just_audio la interpola entre eventos): la
  /// lee el filtro del Modo seguro, que necesita más que el flujo de posición.
  Duration get posicionAhora => _player?.position ?? Duration.zero;

  /// Título que anuncia una emisora en vivo (metadatos ICY), si lo da.
  Stream<String?> get tituloEnVivoStream =>
      (_player?.icyMetadataStream ?? const Stream<IcyMetadata?>.empty()).map(
        (IcyMetadata? m) => m?.info?.title?.trim(),
      );

  /// Destino de la sesión: emite al cambiar (puente con NB Hub Mobile).
  final StreamController<bool> _destinoCtrl =
      StreamController<bool>.broadcast();
  Stream<bool> get destinoPcStream => _destinoCtrl.stream;

  Stream<Duration> get positionStream =>
      _player?.positionStream ?? const Stream<Duration>.empty();
  Stream<Duration?> get durationStream =>
      _player?.durationStream ?? const Stream<Duration?>.empty();
  Stream<bool> get shuffleStream =>
      _player?.shuffleModeEnabledStream ?? const Stream<bool>.empty();
  Stream<LoopMode> get loopStream =>
      _player?.loopModeStream ?? const Stream<LoopMode>.empty();

  /// Orden **efectivo** de reproducción (índices originales en el orden en que
  /// sonarán): la identidad `[0,1,2,…]` si el aleatorio está apagado, o el orden
  /// barajado si está encendido. Permite que la Cola refleje qué sigue de verdad.
  Stream<List<int>> get effectiveOrderStream =>
      _player?.sequenceStateStream.map((_) => _player!.effectiveIndices) ??
      const Stream<List<int>>.empty();

  /// Carga una cola de pistas y empieza a reproducir desde [initialIndex].
  /// [initialPosition] permite reanudar en una posición concreta (p. ej. al
  /// alternar karaoke sin perder el punto de la canción). Con [autoPlay] en false
  /// la cola queda cargada **en pausa** (restaurar la sesión al abrir la app).
  Future<bool> loadQueue(
    List<Pista> pistas,
    int initialIndex, {
    Duration? initialPosition,
    bool autoPlay = true,
    bool conservarOrden = false,
    int? vozNormalId,
  }) async {
    final int ordenReproduccion = _ordenReproduccion;
    final int cola = ++_cola;
    if (_reproducirAlCargar) autoPlay = true;
    _reproducirAlCargar = false;
    final List<MediaItem> items = pistas
        .map(_toMediaItem)
        .toList(growable: false);
    queue.add(items);
    // Con el PC como destino la cola local se prepara en silencio: ni la
    // notificación ni el widget dejan de reflejar el PC.
    if (_destinoPc) autoPlay = false;
    if (!_destinoPc && initialIndex >= 0 && initialIndex < items.length) {
      mediaItem.add(items[initialIndex]);
      _syncWidget(autoPlay);
    }
    if (_player == null) return false;
    final int? id = initialIndex >= 0 && initialIndex < pistas.length
        ? pistas[initialIndex].id
        : null;
    final bool pideInstrumental =
        id != null &&
        id != vozNormalId &&
        (id == karaokeId || (karaokePara?.call(id) ?? false));
    final bool cargada = await _cargarFuentes(
      pistas,
      initialIndex,
      initialPosition,
      conservarOrden: conservarOrden,
      vozNormalId: vozNormalId,
    );
    bool lista = cargada;
    if (!cargada &&
        pideInstrumental &&
        cola == _cola &&
        _cargaEnCurso == null) {
      if (karaokeId == id) karaokeId = null;
      lista = await _cargarFuentes(
        pistas,
        initialIndex,
        initialPosition,
        conservarOrden: true,
        vozNormalId: id,
      );
    }
    if (lista &&
        autoPlay &&
        ordenReproduccion == _ordenReproduccion &&
        _cargaPendiente == null &&
        cola == _cola) {
      // play() termina al pausar o acabar la pista. La carga ya está lista.
      unawaited(_reproducir(_ordenReproduccion));
    }
    return cargada;
  }

  /// Cuál es la última cola cargada. No vale comparar la lista de `queue`: la
  /// portada que llega durante la carga la sustituye por otra con lo mismo, y
  /// entonces la carga creía que otra cola la había reemplazado y no sonaba.
  int _cola = 0;

  ({List<Pista> pistas, int indice, Duration? posicion, int? vozNormalId})?
  _cargaPendiente;
  bool get cargaPendiente => _cargaPendiente != null;

  Future<bool>? _cargaEnCurso;
  bool _fuenteFallo = false;

  Future<bool> _cargarFuentes(
    List<Pista> pistas,
    int indice,
    Duration? posicion, {
    bool conservarOrden = false,
    int? vozNormalId,
  }) {
    final solicitud = (
      pistas: pistas,
      indice: indice < 0 ? 0 : indice,
      posicion: posicion,
      vozNormalId: vozNormalId,
    );
    _cargaPendiente = solicitud;
    final Future<bool> carga = _aplicarCarga(
      solicitud,
      _cargaEnCurso,
      conservarOrden,
    );
    _cargaEnCurso = carga;
    return carga.whenComplete(() {
      if (identical(_cargaEnCurso, carga)) _cargaEnCurso = null;
    });
  }

  Future<bool> _aplicarCarga(
    ({List<Pista> pistas, int indice, Duration? posicion, int? vozNormalId})
    solicitud,
    Future<bool>? previa,
    bool conservarOrden,
  ) async {
    final int? vozNormalId = solicitud.vozNormalId;
    try {
      await previa;
    } catch (_) {
      // El resultado de una carga anterior no condiciona la siguiente.
    }
    if (!identical(_cargaPendiente, solicitud)) return false;
    final AudioPlayer? player = _player;
    if (player == null || solicitud.pistas.isEmpty) {
      _cargaPendiente = null;
      return false;
    }
    final String? ruta = solicitud.pistas[solicitud.indice].audioPath;
    final NbShuffleOrder orden =
        conservarOrden && _orden?.indices.length == solicitud.pistas.length
        ? _orden!
        : NbShuffleOrder();
    final List<int> indices = List<int>.of(orden.indices);
    final Set<int> instrumentales = <int>{};
    try {
      await player.pause();
      if (!identical(_cargaPendiente, solicitud)) return false;
      final Pista pista = solicitud.pistas[solicitud.indice];
      if (remote == null &&
          (ruta == null || ruta.startsWith('/api/')) &&
          !(pista.id != vozNormalId &&
              (pista.id == karaokeId ||
                  (karaokePara?.call(pista.id) ?? false)) &&
              (stemFileFor?.call(pista.id).existsSync() ?? false))) {
        await player.stop();
        return false;
      }
      _fuenteFallo = false;
      orden.conservarEnRecarga(indices);
      await player.setAudioSources(
        solicitud.pistas
            .map((Pista p) => _toAudioSource(p, instrumentales, vozNormalId))
            .toList(growable: false),
        initialIndex: solicitud.indice,
        initialPosition: solicitud.posicion,
        shuffleOrder: orden,
      );
      _orden = orden;
      _conInstrumental
        ..clear()
        ..addAll(instrumentales);
      if (!identical(_cargaPendiente, solicitud)) return false;
      _cargaPendiente = null;
      return true;
    } on PlayerException {
      return false;
    } on PlayerInterruptedException {
      if (identical(_cargaPendiente, solicitud)) _cargaPendiente = null;
      return false;
    } finally {
      orden.conservarEnRecarga(null);
    }
  }

  Future<void> recuperarCola() async {
    final solicitud = _cargaPendiente;
    if (solicitud != null) {
      await _cargarFuentes(
        solicitud.pistas,
        solicitud.indice,
        solicitud.posicion,
        conservarOrden: true,
        vozNormalId: solicitud.vozNormalId,
      );
    }
  }

  int _ordenReproduccion = 0;

  /// Se pidió reproducir sin cola: el widget o los auriculares arrancan la app y
  /// su orden llega antes que la sesión guardada. Suena en cuanto se cargue.
  bool _reproducirAlCargar = false;

  Future<void> _reproducir(int orden) async {
    final AudioPlayer? player = _player;
    if (player == null || _destinoPc) return;
    try {
      if (_fuenteFallo || player.processingState == ProcessingState.idle) {
        if (player.sequence.isEmpty) {
          _reproducirAlCargar = true;
          return;
        }
        await player.load();
        if (orden != _ordenReproduccion) return;
      }
      _fuenteFallo = false;
      // Con la cola terminada, o guardada en su final, reproducir la empieza otra vez.
      final Duration? dura = player.duration;
      final bool alFinal =
          !player.hasNext &&
          dura != null &&
          dura > Duration.zero &&
          player.position >= dura - const Duration(milliseconds: 300);
      if (alFinal || player.processingState == ProcessingState.completed) {
        await player.seek(
          Duration.zero,
          index: player.effectiveIndices.firstOrNull,
        );
        if (orden != _ordenReproduccion) return;
      }
      await player.play();
    } on PlayerException {
      _fuenteFallo = true;
      // Los controles pueden reintentar al volver a estar disponible el audio.
    } on PlayerInterruptedException {
      // El motor fue interrumpido por otra acción.
    }
  }

  /// Fija la portada (archivo local) del item en curso si coincide con [pistaId].
  /// Se usa para mostrar la carátula en la notificación una vez materializada,
  /// incluso si la pista se está reproduciendo en streaming.
  void setCurrentArt(int pistaId, String filePath) {
    final MediaItem? current = mediaItem.value;
    final String id = pistaId.toString();
    if (current == null || current.id != id || _destinoPc) {
      return;
    }
    final MediaItem updated = current.copyWith(artUri: Uri.file(filePath));
    mediaItem.add(updated);
    // Refleja también la portada en la cola (misma identidad).
    final List<MediaItem> q = queue.value;
    final int idx = q.indexWhere((MediaItem m) => m.id == id);
    if (idx >= 0) {
      final List<MediaItem> nq = List<MediaItem>.of(q);
      nq[idx] = updated;
      queue.add(nq);
    }
    _syncWidget(_suena);
  }

  /// Añade [p] al final de la cola (la fuente ya viene resuelta del controlador).
  /// Mantiene `queue` (audio_service) en sync con la secuencia del player.
  Future<void> addToQueueEnd(Pista p) async {
    queue.add(<MediaItem>[...queue.value, _toMediaItem(p)]);
    await _player?.addAudioSource(_toAudioSource(p));
  }

  /// Añade varias pistas al final de la cola en **una sola operación**: una
  /// difusión de `queue` y una llamada al player (`addAudioSources`), en vez de
  /// N llamadas en bucle. Clave para encolar un álbum/artista sin bloquear el hilo
  /// de UI con decenas de operaciones (cada `addToQueueEnd` copiaba la cola O(n)).
  Future<void> addAllToQueueEnd(List<Pista> ps) async {
    if (ps.isEmpty) {
      return;
    }
    queue.add(<MediaItem>[
      ...queue.value,
      for (final Pista p in ps) _toMediaItem(p),
    ]);
    await _player?.addAudioSources(<AudioSource>[
      for (final Pista p in ps) _toAudioSource(p),
    ]);
  }

  /// Índice (natural) de la pista que el motor tiene cargada ahora mismo; null
  /// sin reproductor (preview) o sin cola.
  int? get indiceActual => _player?.currentIndex;

  /// Duración de la pista cargada (null si aún no se conoce).
  Duration? get duracionActual => _player?.duration;

  /// Orden aleatorio de la cola cargada (permite insertar "a continuación").
  NbShuffleOrder? _orden;

  /// Posición de la pista en curso en el orden EFECTIVO (barajado o natural).
  int get slotEfectivoActual {
    final AudioPlayer? p = _player;
    final int cur = p?.currentIndex ?? 0;
    if (p == null || !p.shuffleModeEnabled) {
      return cur;
    }
    final int slot = _orden?.indices.indexOf(cur) ?? -1;
    return slot < 0 ? cur : slot;
  }

  /// Inserta [ps] en la posición natural [index] y, con aleatorio activo, en la
  /// posición [efectiva] del orden de reproducción (cola "a continuación").
  Future<void> insertarEnCola(int index, List<Pista> ps, int efectiva) async {
    if (ps.isEmpty) {
      return;
    }
    final List<MediaItem> q = List<MediaItem>.of(queue.value);
    final int idx = index.clamp(0, q.length);
    q.insertAll(idx, ps.map(_toMediaItem));
    queue.add(q);
    final AudioPlayer? player = _player;
    if (player == null) {
      return;
    }
    if (player.shuffleModeEnabled) {
      _orden?.posicionSiguienteInsercion = efectiva;
    }
    await player.insertAudioSources(idx, <AudioSource>[
      for (final Pista p in ps) _toAudioSource(p),
    ]);
  }

  /// Inserta [p] en la posición [index] de la cola (p. ej. `index actual + 1`
  /// para "reproducir a continuación").
  Future<void> insertAt(int index, Pista p) async {
    final List<MediaItem> q = List<MediaItem>.of(queue.value);
    final int idx = index.clamp(0, q.length);
    q.insert(idx, _toMediaItem(p));
    queue.add(q);
    await _player?.insertAudioSource(idx, _toAudioSource(p));
  }

  /// Quita la pista en [index] de la cola.
  Future<void> removeFromQueue(int index) async {
    final List<MediaItem> q = List<MediaItem>.of(queue.value);
    if (index < 0 || index >= q.length) {
      return;
    }
    q.removeAt(index);
    queue.add(q);
    await _player?.removeAudioSourceAt(index);
  }

  /// Mueve la pista de [oldIndex] a [newIndex] (semántica `removeAt`+`insert`,
  /// igual que `ReorderableListView.onReorderItem` y `just_audio.moveAudioSource`).
  Future<void> moveInQueue(int oldIndex, int newIndex) async {
    final List<MediaItem> q = List<MediaItem>.of(queue.value);
    if (oldIndex < 0 || oldIndex >= q.length) {
      return;
    }
    final MediaItem m = q.removeAt(oldIndex);
    q.insert(newIndex.clamp(0, q.length), m);
    queue.add(q);
    await _player?.moveAudioSource(oldIndex, newIndex);
  }

  MediaItem _toMediaItem(Pista p) {
    final String? cover = p.coverPath;
    Uri? artUri;
    // Preferencia: archivo local de portada (sirve a la notificación con auth ya
    // resuelta). Si no está descargada, se materializa luego (setCurrentArt).
    final File? localCover = p.albumId != null
        ? localCoverFor?.call(p.albumId!)
        : null;
    if (localCover != null && localCover.existsSync()) {
      artUri = Uri.file(localCover.path);
    } else if (cover != null && cover.isNotEmpty && cover.startsWith('http')) {
      // Portadas http absolutas (seed). Las `/api/...` requieren auth y la
      // notificación del sistema no la envía: se omiten aquí (se materializan).
      artUri = Uri.tryParse(cover);
    }
    return MediaItem(
      id: p.id.toString(),
      title: p.titulo,
      artist: artistaVisible(p.artistaNombre),
      album: p.albumTitulo,
      duration: Duration(milliseconds: (p.duracionSeg * 1000).round()),
      artUri: artUri,
      extras: <String, dynamic>{'pistaId': p.id, 'coverPath': cover},
    );
  }

  AudioSource _toAudioSource(
    Pista p, [
    Set<int>? instrumentales,
    int? vozNormalId,
  ]) {
    // Resolución de la fuente: karaoke (instrumental `/stems`) · descargada
    // (file) · sincronizada del PC (`/api/...` → streaming) · música local del
    // teléfono (content://).
    final MediaItem tag = _toMediaItem(p);
    final RemoteMedia? r = remote;
    final bool porEsta = p.id == karaokeId;
    if (p.id != vozNormalId &&
        (porEsta || (karaokePara?.call(p.id) ?? false))) {
      // Karaoke: instrumental local si está descargado (offline); si no, y solo
      // para la que se pidió una a una, streaming de `/stems` con el PC. Sin
      // ninguno, cae al audio normal.
      final File? local = stemFileFor?.call(p.id);
      if (local != null && local.existsSync()) {
        (instrumentales ?? _conInstrumental).add(p.id);
        return AudioSource.file(local.path, tag: tag);
      }
      if (porEsta && r != null) {
        (instrumentales ?? _conInstrumental).add(p.id);
        return audioDelPc(
          r.urlFor('/api/v1/track/${p.id}/stems'),
          cabeceras: r.authHeaders,
          tag: tag,
        );
      }
    }
    final String? path = p.audioPath;
    // Radio en vivo: la única fuente `https://` absoluta. La puerta de red
    // comprueba que el servicio esté activado y la URL admitida.
    if (path != null && path.startsWith('https://')) {
      return audioDeEmisora(path, tag: tag);
    }
    // Música local del teléfono: content-URI de MediaStore (reproducible por
    // just_audio en Android). Nunca pasa por el PC/Connect (id < 0).
    if (path != null && path.startsWith('content://')) {
      return AudioSource.uri(Uri.parse(path), tag: tag); // red: no (content://)
    }
    if (path == null || path.startsWith('/api/')) {
      // Sincronizada del PC: streaming con auth. Sin ruta explícita se deriva
      // del id. La pista de entrada se difiere si el PC no está disponible.
      // Las demás conservan su lugar en la cola junto con las pistas locales.
      final String rel = path ?? '/api/v1/track/${p.id}/audio';
      return r != null
          ? audioDelPc(r.urlFor(rel), cabeceras: r.authHeaders, tag: tag)
          : AudioSource.uri(Uri.parse(rel), tag: tag); // red: no (relativa)
    }
    // Ruta de archivo local de una descarga (la fija el PlayerController).
    return AudioSource.file(path, tag: tag);
  }

  // ── Controles (móvil + sistema) ─────────────────────────────────────────
  // En modo Connect los botones de la notificación/lockscreen/auriculares mandan
  // sobre el PC; los llamadores internos (PlayerController) solo actúan en local.
  @override
  Future<void> play() async {
    if (_destinoPc) {
      // Sin delegado (la app aún no reconectó) la orden se descarta: nunca cae
      // al reproductor local.
      _connect?.play();
      return;
    }
    final int orden = ++_ordenReproduccion;
    if (_cargaPendiente != null) await recuperarCola();
    if (orden == _ordenReproduccion && _cargaPendiente == null) {
      unawaited(_reproducir(orden));
    }
  }

  @override
  Future<void> pause() async {
    _reproducirAlCargar = false;
    if (_destinoPc) {
      _connect?.pause();
    } else {
      await pausarLocal();
    }
  }

  @override
  Future<void> seek(Duration position) async {
    if (_destinoPc) {
      _connect?.buscar(position);
    } else {
      await _player?.seek(position);
    }
  }

  @override
  Future<void> skipToNext() async {
    if (!_controles.saltos) {
      return;
    }
    if (!_destinoPc && (saltoPropio?.call(1) ?? false)) {
      return;
    }
    if (_destinoPc) {
      _connect?.siguiente();
    } else {
      await _saltoRelativo(1);
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (!_controles.saltos) {
      return;
    }
    if (!_destinoPc && (saltoPropio?.call(-1) ?? false)) {
      return;
    }
    if (_destinoPc) {
      _connect?.anterior();
    } else {
      await _saltoRelativo(-1);
    }
  }

  /// Siguiente/anterior del sistema (notificación, auriculares). Con "repetir
  /// una", just_audio "salta" a la misma pista; aquí el botón cambia de pista de
  /// verdad (repetir aplica al terminar la canción), igual que en la app.
  Future<void> _saltoRelativo(int paso) async {
    final AudioPlayer? p = _player;
    if (p == null) {
      return;
    }
    if (p.loopMode != LoopMode.one) {
      await (paso > 0 ? p.seekToNext() : p.seekToPrevious());
      return;
    }
    final int? actual = p.currentIndex;
    final List<int> orden = p.effectiveIndices;
    final int slot = actual == null ? -1 : orden.indexOf(actual);
    final int nuevo = slot + paso;
    if (slot >= 0 && nuevo >= 0 && nuevo < orden.length) {
      await p.seek(Duration.zero, index: orden[nuevo]);
    }
  }

  /// Pausa SOLO el reproductor local (handoff al PC): no pasa por [pause], que en
  /// modo Connect se enruta al PC.
  Future<void> pausarLocal() async {
    _ordenReproduccion++;
    await _player?.pause();
  }

  // ── Connect: espejo del PC en el sistema ────────────────────────────────
  // El handler es la ÚNICA fuente de verdad del destino. Vive en el servicio de
  // audio, que sobrevive a la actividad y al árbol de widgets: si el destino
  // viviera solo en Riverpod, reconstruir el ProviderScope o recrear la
  // actividad devolvía la sesión a local con el PC sonando, y la notificación
  // volvía a mostrar (y a reanudar) la música del teléfono.

  /// Destino de la sesión de sistema: true mientras se controla el PC.
  bool _destinoPc = false;

  /// Acciones sobre el PC. Puede faltar con el destino en el PC (arranque en
  /// frío antes de reconectar): entonces las órdenes se descartan, no caen a
  /// local.
  ConnectRemoto? _connect;
  int _volumenRemoto = -1;

  /// Se llama con el destino nuevo cada vez que cambia (persistencia).
  void Function(bool pc)? alCambiarDestino;

  /// Item de espera mientras el PC no publica qué suena: la notificación nunca
  /// se queda con la pista local, que invitaba a reanudarla en el teléfono.
  static MediaItem itemEsperaPc() => MediaItem(
    id: _idEsperaPc,
    title: tr('NB Sound en el PC'),
    artist: tr('Conectando con el PC…'),
    extras: const <String, dynamic>{'remoto': true},
  );
  static const String _idEsperaPc = 'pc-espera';

  bool get modoConnect => _destinoPc;

  /// Hay acciones de PC vinculadas (la app ya reconectó con el PC).
  bool get connectVinculado => _connect != null;

  /// Restaura el destino persistido al arrancar el proceso, antes de que la
  /// app reconecte: así un botón de medios temprano no suena en local.
  void restaurarDestinoPc() => _entrarDestinoPc();

  /// Pasa la sesión al PC con [delegado]. Idempotente: con el destino ya en el
  /// PC solo renueva el delegado (p. ej. tras reconstruirse los providers).
  void activarConnect(ConnectRemoto delegado) {
    _connect = delegado;
    _entrarDestinoPc();
  }

  void _entrarDestinoPc() {
    final bool nuevo = !_destinoPc;
    _destinoPc = true;
    _ordenReproduccion++;
    unawaited(_player?.pause());
    final MediaItem? actual = mediaItem.value;
    if (actual == null || actual.extras?['remoto'] != true) {
      mediaItem.add(itemEsperaPc());
    }
    if (nuevo) {
      _publicarEstadoPc(
        playing: false,
        position: Duration.zero,
        procesando: AudioProcessingState.ready,
      );
      alCambiarDestino?.call(true);
      _destinoCtrl.add(true);
    }
  }

  /// Refleja el estado del PC en la notificación. [item] null (el PC no publicó
  /// pista o no hay conexión) muestra el item de espera, nunca la pista local.
  void reflejarConnect({
    MediaItem? item,
    required bool playing,
    required Duration position,
    required int volumen,
  }) {
    if (!_destinoPc) {
      return;
    }
    final MediaItem nuevo = item ?? itemEsperaPc();
    final MediaItem? actual = mediaItem.value;
    if (actual?.id != nuevo.id ||
        actual?.artUri != nuevo.artUri ||
        actual?.artist != nuevo.artist) {
      mediaItem.add(nuevo);
    }
    _publicarEstadoPc(
      playing: playing,
      position: position,
      procesando: AudioProcessingState.ready,
    );
    final int vol = volumen.clamp(0, 100);
    if (vol != _volumenRemoto) {
      _volumenRemoto = vol;
      androidPlaybackInfo.add(
        RemoteAndroidPlaybackInfo(
          volumeControlType: AndroidVolumeControlType.absolute,
          maxVolume: 100,
          volume: vol,
        ),
      );
    }
  }

  void _publicarEstadoPc({
    required bool playing,
    required Duration position,
    required AudioProcessingState procesando,
  }) {
    playbackState.add(
      playbackState.value.copyWith(
        controls: _botones(playing),
        systemActions: <MediaAction>{if (_controles.buscar) MediaAction.seek},
        androidCompactActionIndices: _compactos,
        processingState: procesando,
        playing: playing,
        updatePosition: position,
        bufferedPosition: position,
        speed: playing ? 1.0 : 0.0,
      ),
    );
    _syncWidget(playing);
  }

  /// Suelta las acciones del PC SIN cambiar de destino (el WebSocket o los
  /// providers se están rehaciendo): las órdenes se descartan hasta el próximo
  /// [activarConnect].
  void soltarDelegadoConnect() => _connect = null;

  /// Sale de Connect por decisión explícita de la persona («Este teléfono»):
  /// vuelve la sesión local (volumen del teléfono) y la notificación vuelve a
  /// reflejar el reproductor local.
  void desactivarConnect() {
    if (!_destinoPc) {
      return;
    }
    _destinoPc = false;
    _connect = null;
    _volumenRemoto = -1;
    alCambiarDestino?.call(false);
    _destinoCtrl.add(false);
    androidPlaybackInfo.add(LocalAndroidPlaybackInfo());
    final AudioPlayer? player = _player;
    final List<MediaItem> q = queue.value;
    final int? idx = player?.currentIndex;
    if (idx != null && idx >= 0 && idx < q.length) {
      mediaItem.add(q[idx]);
    } else if (mediaItem.value?.extras?['remoto'] == true) {
      mediaItem.add(null);
    }
    if (player != null) {
      _broadcastState(player.playbackEvent);
    } else {
      playbackState.add(
        playbackState.value.copyWith(
          controls: const <MediaControl>[
            MediaControl.skipToPrevious,
            MediaControl.play,
            MediaControl.skipToNext,
          ],
          playing: false,
          speed: 0,
        ),
      );
      _syncWidget(false);
    }
  }

  /// Portada local de un álbum para la notificación (null si no está en disco).
  Uri? artLocalDeAlbum(int albumId) {
    final File? f = localCoverFor?.call(albumId);
    return f != null && f.existsSync() ? Uri.file(f.path) : null;
  }

  @override
  Future<void> androidSetRemoteVolume(int volumeIndex) async {
    if (_destinoPc) _connect?.volumen(volumeIndex.clamp(0, 100));
  }

  @override
  Future<void> androidAdjustRemoteVolume(
    AndroidVolumeDirection direction,
  ) async {
    final ConnectRemoto? c = _connect;
    if (!_destinoPc || c == null || _volumenRemoto < 0) {
      return;
    }
    // Paso de ~1/16 del rango, como las teclas de volumen del sistema.
    final int paso = direction == AndroidVolumeDirection.raise
        ? 6
        : direction == AndroidVolumeDirection.lower
        ? -6
        : 0;
    if (paso == 0) {
      return;
    }
    final int vol = (_volumenRemoto + paso).clamp(0, 100);
    // Optimista: el siguiente frame del PC lo confirma.
    _volumenRemoto = vol;
    androidPlaybackInfo.add(
      RemoteAndroidPlaybackInfo(
        volumeControlType: AndroidVolumeControlType.absolute,
        maxVolume: 100,
        volume: vol,
      ),
    );
    c.volumen(vol);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (!_destinoPc) await _player?.seek(Duration.zero, index: index);
  }

  @override
  Future<void> stop() async {
    _ordenReproduccion++;
    await _player?.stop();
    await super.stop();
  }

  /// El usuario cerró la app (la quitó de recientes / cerró la ventana en
  /// ChromeOS): se detiene la reproducción y se retira el servicio en primer
  /// plano, en vez de seguir sonando con la app "cerrada". Es la señal canónica
  /// de Android para "app cerrada" (distinta de ir a segundo plano, donde la
  /// música SÍ debe seguir). Sin esto, en Chromebook el audio seguía tras cerrar.
  @override
  Future<void> onTaskRemoved() async {
    await stop();
    await super.onTaskRemoved();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async =>
      _player?.setShuffleModeEnabled(
        shuffleMode == AudioServiceShuffleMode.all,
      );

  /// Regenera el orden aleatorio (baraja nueva, conservando la pista actual al
  /// inicio). just_audio mantiene **el mismo** orden barajado entre activaciones de
  /// shuffle (genera la baraja una sola vez al cargar la cola), por lo que
  /// "aleatorio" parecía una segunda cola fija. Llamar a `shuffle()` produce una
  /// permutación fresca cada vez que se activa el modo aleatorio.
  Future<void> reshuffle() async => _player?.shuffle();

  /// Omitir silencios entre/within pistas (efecto del propio reproductor; Android).
  Future<void> setSkipSilence(bool enabled) async =>
      _player?.setSkipSilenceEnabled(enabled);

  /// Velocidad de reproducción (1.0 = normal). Afecta también al tono salvo en
  /// plataformas que lo compensan; just_audio mantiene el tono en Android/iOS.
  @override
  Future<void> setSpeed(double speed) async => _player?.setSpeed(speed);

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    final AudioPlayer? player = _player;
    if (player == null) {
      return;
    }
    switch (repeatMode) {
      case AudioServiceRepeatMode.none:
        await player.setLoopMode(LoopMode.off);
      case AudioServiceRepeatMode.one:
        await player.setLoopMode(LoopMode.one);
      case AudioServiceRepeatMode.all:
      case AudioServiceRepeatMode.group:
        await player.setLoopMode(LoopMode.all);
    }
  }

  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    if (name == 'favorito') {
      onToggleFavorita?.call();
      return null;
    }
    return super.customAction(name, extras);
  }

  /// Re-emite el estado para refrescar los controles de la notificación (p. ej.
  /// cuando cambia el favorito de la pista en curso).
  void refreshControls() {
    final AudioPlayer? player = _player;
    if (player != null) {
      _broadcastState(player.playbackEvent);
    }
  }

  Future<void> dispose() async => _player?.dispose();

  /// Si el teléfono suena de verdad. Al acabar la cola el motor sigue «en marcha»,
  /// pero ya no suena nada.
  bool get _suena {
    final AudioPlayer? player = _player;
    return intercambiandoFuente ||
        (player != null &&
            player.playing &&
            player.processingState != ProcessingState.completed);
  }

  void _broadcastState(PlaybackEvent event) {
    final AudioPlayer? player = _player;
    if (player == null || _destinoPc) {
      return;
    }
    final bool playing = _suena;
    playbackState.add(
      playbackState.value.copyWith(
        controls: <MediaControl>[
          ..._botones(playing),
          if (esFavoritaActual != null)
            MediaControl.custom(
              androidIcon: esFavoritaActual!()
                  ? 'drawable/ic_fav_filled'
                  : 'drawable/ic_fav',
              label: tr('Me gusta'),
              name: 'favorito',
            ),
        ],
        systemActions: <MediaAction>{
          if (_controles.buscar) ...<MediaAction>{
            MediaAction.seek,
            MediaAction.seekForward,
            MediaAction.seekBackward,
          },
        },
        androidCompactActionIndices: _compactos,
        processingState: _mapProcessingState(player.processingState),
        playing: playing,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
        queueIndex: event.currentIndex,
      ),
    );
    _syncWidget(playing);
  }

  static const MethodChannel _widgetChannel = MethodChannel(
    'com.nbsound/widget',
  );

  (String, String, String, bool, String?, bool)? _estadoWidget;
  int _reintentosWidget = 0;

  Future<void> _syncWidget(bool isPlaying) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final MediaItem? item = mediaItem.value;
    final datos = (
      item?.title ?? tr('NB Sound'),
      item?.artist ?? '',
      item?.album ?? '',
      isPlaying,
      item?.artUri?.toString(),
      _destinoPc,
    );
    if (datos == _estadoWidget) return;
    _estadoWidget = datos;
    try {
      await _widgetChannel.invokeMethod<void>('updateWidget', <String, dynamic>{
        'title': datos.$1,
        'artist': datos.$2,
        'album': datos.$3,
        'isPlaying': datos.$4,
        'artUri': datos.$5,
        'enPc': datos.$6,
      });
    } catch (_) {
      if (_estadoWidget != datos) return;
      _estadoWidget = null;
      // Recién arrancado sin pantalla, el canal tarda un momento en estar.
      if (_reintentosWidget >= 5) return;
      _reintentosWidget++;
      Timer(
        const Duration(seconds: 2),
        () => _syncWidget(playbackState.value.playing),
      );
    }
  }

  (int, int, int, int, int, int, int)? _temaWidget;

  /// Paleta del tema activo de la suite para los widgets de la pantalla de
  /// inicio (ARGB). Los widgets se pintan con el mismo tema que la app.
  Future<void> sincronizarTemaWidget({
    required int fondo,
    required int superficie,
    required int superficieAlta,
    required int texto,
    required int textoSec,
    required int acento,
    required int tinta,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final tema = (
      fondo,
      superficie,
      superficieAlta,
      texto,
      textoSec,
      acento,
      tinta,
    );
    if (tema == _temaWidget) return;
    _temaWidget = tema;
    try {
      await _widgetChannel
          .invokeMethod<void>('updateWidgetTheme', <String, int>{
            'bg': fondo,
            'surface': superficie,
            'surfaceHigh': superficieAlta,
            'text': texto,
            'textSec': textoSec,
            'accent': acento,
            'ink': tinta,
          });
    } catch (_) {
      if (_temaWidget == tema) _temaWidget = null;
    }
  }

  Future<void> _initAudioSession(AudioPlayer player) async {
    try {
      final AudioSession session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      // Solo se reanuda tras una interrupción lo que esta interrupción pausó:
      // antes el fin de cualquier interrupción (una llamada, otra app) hacía
      // sonar el teléfono aunque estuviera en pausa por el traspaso al PC.
      bool reanudarAlTerminar = false;
      session.interruptionEventStream.listen((AudioInterruptionEvent event) {
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _atenuacionSistema = 0.5;
              _aplicarVolumen();
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              reanudarAlTerminar =
                  reanudarAlTerminar || (player.playing && !_destinoPc);
              player.pause();
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _atenuacionSistema = 1.0;
              _aplicarVolumen();
            case AudioInterruptionType.pause:
              if (reanudarAlTerminar && !_destinoPc) player.play();
              reanudarAlTerminar = false;
            case AudioInterruptionType.unknown:
              reanudarAlTerminar = false;
          }
        }
      });
      session.becomingNoisyEventStream.listen((_) {
        player.pause();
      });
    } catch (_) {}
  }

  static AudioProcessingState _mapProcessingState(ProcessingState s) {
    switch (s) {
      case ProcessingState.idle:
        return AudioProcessingState.idle;
      case ProcessingState.loading:
        return AudioProcessingState.loading;
      case ProcessingState.buffering:
        return AudioProcessingState.buffering;
      case ProcessingState.ready:
        return AudioProcessingState.ready;
      case ProcessingState.completed:
        return AudioProcessingState.completed;
    }
  }
}

/// Acciones sobre el PC que la sesión de sistema dispara en modo Connect.
class ConnectRemoto {
  const ConnectRemoto({
    required this.play,
    required this.pause,
    required this.siguiente,
    required this.anterior,
    required this.buscar,
    required this.volumen,
  });

  final void Function() play;
  final void Function() pause;
  final void Function() siguiente;
  final void Function() anterior;
  final void Function(Duration posicion) buscar;
  final void Function(int volumen) volumen;
}
