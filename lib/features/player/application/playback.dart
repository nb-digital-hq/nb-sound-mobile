import 'dart:async';
import '../../local_media/application/local_media_mapper.dart';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/security/secure_store.dart';
import '../../../data/db/database.dart';
import '../../local_media/application/local_ids.dart';
import '../../remote_control/application/remote_controller.dart';
import '../../remote_control/data/remote_dtos.dart';
import '../../radio/application/radio_providers.dart';
import '../../radio/domain/vivo.dart';
import '../../../core/i18n/i18n.dart';
import '../domain/modo_reproduccion.dart';
import 'actuacion.dart';
import 'nb_audio_handler.dart';
import 'player_controller.dart';
import 'vigilancia_pc.dart';

/// Destino de reproducción: este teléfono o el PC.
enum PlaybackTarget { local, remote }

class PlaybackTargetController extends Notifier<PlaybackTarget> {
  /// Sonaba en el teléfono al pasar al PC: si el PC nunca llega, sigue aquí.
  bool _sonabaAqui = false;

  /// El destino se lee del handler de audio (fuente única, sobrevive a la
  /// actividad y a los providers). Si el handler sigue en el PC, se reconecta
  /// en vez de volver a local con el PC sonando.
  @override
  PlaybackTarget build() {
    final NbAudioHandler h = ref.watch(audioHandlerProvider);
    if (!h.modoConnect) {
      return PlaybackTarget.local;
    }
    final SecureStore almacen = ref.read(secureStoreProvider);
    Future<void>(() async {
      final PairedPc? pc = await almacen.readPairing();
      if (!ref.mounted || !h.modoConnect) return;
      if (pc == null) {
        // Emparejamiento retirado: no hay PC al que volver.
        h.desactivarConnect();
        state = PlaybackTarget.local;
        return;
      }
      ref.read(remoteControllerProvider.notifier).conectar(pc);
    });
    return PlaybackTarget.remote;
  }

  /// Cambia a control remoto si hay un PC emparejado. Devuelve false si no.
  /// Handoff: pausa el móvil (solo un dispositivo suena) y
  /// **espeja la cola COMPLETA** en el PC —no solo la pista en curso— arrancando
  /// en la pista que sonaba y conservando su posición, de modo que la cola
  /// persista al cambiar de dispositivo.
  Future<bool> usarRemoto() async {
    final PairedPc? pc = await ref.read(secureStoreProvider).readPairing();
    if (pc == null) {
      return false;
    }
    // Captura la cola local COMPLETA (no solo la pista en curso) antes de cambiar
    // de destino: se espeja entera en el PC para que la cola no se pierda.
    final PlayerState local = ref.read(playerControllerProvider);
    final HandoffRemoto plan = planHandoffRemoto(
      local.queue,
      local.index,
      local.position.inMilliseconds / 1000.0,
    );

    _sonabaAqui = local.playing;
    final RemoteController r = ref.read(remoteControllerProvider.notifier);
    r.conectar(pc);
    // El handler pasa al PC ANTES de cualquier otra cosa: pausa el motor local
    // y retira la pista local de la notificación aunque el PC aún no haya
    // publicado su estado.
    ref.read(audioHandlerProvider).restaurarDestinoPc();
    state = PlaybackTarget.remote;

    final Pista? actual = local.current;
    final ({int posicion, double enCancionSeg})? punto = ref
        .read(playerControllerProvider.notifier)
        .puntoDeActuacion();
    final int? sesion = actual != null && esActuacion(actual.id)
        ? (await ref
                  .read(catalogDaoProvider)
                  .getPlaylist(playlistDeActuacion(actual.id)))
              ?.djSesionId
        : null;
    if (sesion != null && punto != null) {
      // Una actuación del DJ: el PC toca su sesión desde la misma canción, por
      // donde iba, con sus mezclas en vivo.
      ref.read(playerControllerProvider.notifier).pausar();
      r.traspasarDj(
        sesionId: sesion,
        posicion: punto.posicion,
        enCancionSeg: punto.enCancionSeg,
        reproducir: local.playing,
      );
    } else if (plan.hayCola) {
      // Pausa el móvil y reemplaza la cola del PC por la del teléfono en UNA
      // difusión (`set_queue`), arrancando en la pista en curso y conservando su
      // posición. La música local (id < 0) ya quedó filtrada (no existe allí).
      // Si el teléfono estaba en pausa, el PC queda en pausa (Connect no
      // arranca la reproducción al transferir). Aleatorio/repetición viajan con
      // la sesión.
      ref.read(playerControllerProvider.notifier).pausar();
      r.traspasar(
        ids: plan.ids,
        indice: plan.indice,
        posicionSeg: plan.posicionSeg,
        reproducir: local.playing,
        aleatorio: local.shuffle,
        modoRepeticion: modoRepeticionPc(local.repeat),
      );
    } else if (local.hasTrack) {
      // Lo que suena es música local (no existe en el PC): solo se pausa el
      // teléfono; el PC conserva su propio estado y su cola.
      ref.read(playerControllerProvider.notifier).pausar();
    }
    return true;
  }

  /// Vuelve a reproducir en este teléfono. Handoff inverso: si
  /// el PC estaba sonando lo **pausa** (solo un dispositivo suena) y **trae** al
  /// teléfono la **cola COMPLETA** del PC —misma posición y estado— en vez de
  /// dejar el teléfono solo con la pista en curso.
  ///
  /// Con [porAusencia] nadie lo ha pedido: el PC no responde ([VigilanciaPc]).
  /// La cola queda lista y en pausa donde iba, porque el PC pudo seguir sonando;
  /// solo continúa lo que ya sonaba aquí y no llegó a pasar al PC.
  Future<void> usarLocal({bool porAusencia = false}) async {
    final RemoteState remoto = ref.read(remoteControllerProvider);
    final bool sinLlegar =
        porAusencia &&
        _sonabaAqui &&
        !ref.read(remoteControllerProvider.notifier).haLlegado;
    _sonabaAqui = false;
    final RemotePistaDto? pcPista = remoto.estado.pista;
    final TraspasoLocal plan = planTraspasoLocal(
      conectado: remoto.conectado,
      pistaId: pcPista?.id,
      posicionSeg: remoto.estado.posicionSeg,
      reproduciendo: remoto.estado.reproduciendo && !porAusencia,
    );
    // Cola espejada del PC (ids en orden) + índice en curso, capturados ANTES de
    // desconectar (desconectar() vacía el estado remoto).
    final List<int> colaIds = <int>[
      for (final RemotePistaDto p in remoto.cola) p.id,
    ];
    final int indiceCola = remoto.estado.indiceCola;
    final bool aleatorioPc = remoto.estado.aleatorio;
    final RepeatMode repeticionPc = repeatModeDePc(
      remoto.estado.modoRepeticion,
    );
    final bool habiaEstadoPc = pcPista != null;
    // Con el DJ del PC, su actuación en el teléfono desde la misma canción.
    final RemoteDjDto? dj = remoto.conectado && remoto.estado.modo == 'dj'
        ? remoto.estado.dj
        : null;
    final Playlist? actuacion = dj == null
        ? null
        : await ref.read(catalogDaoProvider).getPlaylistDeSesionDj(dj.sesionId);

    // Pausa el PC al tomar el control desde el teléfono (un solo dispositivo).
    if (plan.pausarPc) {
      ref.read(remoteControllerProvider.notifier).playPause();
    }
    ref.read(remoteControllerProvider.notifier).desconectar();
    // Única salida de Connect: la decisión explícita de volver al teléfono.
    ref.read(audioHandlerProvider).desactivarConnect();
    state = PlaybackTarget.local;

    final PlayerController pc = ref.read(playerControllerProvider.notifier);
    if (sinLlegar) {
      if (!ref.read(playerControllerProvider).playing) {
        pc.alternarReproduccion();
      }
      return;
    }
    if (dj != null && actuacion != null && actuacionLista(actuacion)) {
      final int capitulo = capitulosDe(
        actuacion,
      ).indexWhere((CapituloDj c) => c.posicion == dj.posicion);
      await pc.reproducirActuacion(
        actuacion,
        capitulo: capitulo < 0 ? 0 : capitulo,
        enCancion: capitulo < 0
            ? Duration.zero
            : Duration(milliseconds: (dj.enCancionSeg * 1000).round()),
        reproducir: plan.reproducir,
      );
      return;
    }
    if (colaIds.isNotEmpty) {
      // Trae la COLA COMPLETA del PC al teléfono (no solo la pista en curso):
      // misma posición y estado de reproducción.
      await pc.reproducirColaRemota(
        colaIds,
        indiceCola,
        posicionSeg: plan.posicionSeg,
        reproducir: plan.reproducir,
      );
    } else if (plan.hayTraspaso) {
      // Degradación: si el PC no publicó la cola, al menos trae la pista en curso.
      await pc.reproducirIdRemota(
        plan.pistaId!,
        posicionSeg: plan.posicionSeg,
        reproducir: plan.reproducir,
      );
    }
    // Aleatorio/repetición viajan con la sesión (solo si el PC publicó estado).
    if (habiaEstadoPc) {
      await pc.fijarModos(aleatorio: aleatorioPc, repeticion: repeticionPc);
    }
  }
}

/// Modo de repetición local → vocabulario del PC (`ninguno`/`uno`/`todo`).
String modoRepeticionPc(RepeatMode m) => switch (m) {
  RepeatMode.off => ModoRepeticionPc.ninguno,
  RepeatMode.one => ModoRepeticionPc.uno,
  RepeatMode.all => ModoRepeticionPc.todo,
};

/// Modo de repetición del PC → local (valor desconocido ⇒ apagado).
RepeatMode repeatModeDePc(String modo) => switch (modo) {
  ModoRepeticionPc.uno => RepeatMode.one,
  ModoRepeticionPc.todo => RepeatMode.all,
  _ => RepeatMode.off,
};

final NotifierProvider<PlaybackTargetController, PlaybackTarget>
playbackTargetProvider =
    NotifierProvider<PlaybackTargetController, PlaybackTarget>(
      PlaybackTargetController.new,
    );

/// Connect en el sistema: mientras se controla el PC, la
/// notificación/lockscreen muestran lo que suena **en el PC**, sus botones lo
/// controlan y las teclas de volumen del teléfono cambian el volumen del PC.
///
/// Este provider solo **vincula** las acciones del PC y le pasa su estado al
/// handler; no decide el destino (eso lo hace el handler, fuente única). Por
/// eso, al deshacerse (ProviderScope reconstruido, isolate de la UI reciclado)
/// suelta el delegado sin devolver la sesión a local. Se mantiene vivo desde
/// `NbSoundApp`.
/// La notificación, la pantalla de bloqueo y los auriculares siguen el modo
/// que suena: sin saltos ni búsqueda donde la app tampoco los ofrece.
final Provider<void> controlesSistemaProvider = Provider<void>((Ref ref) {
  final NbAudioHandler h = ref.watch(audioHandlerProvider);
  ref.listen<ControlesModo>(
    nowPlayingProvider.select((NowPlaying n) => n.controles),
    (_, ControlesModo c) => h.fijarControles(c),
    fireImmediately: true,
  );
});

final Provider<void> connectSistemaProvider = Provider<void>((Ref ref) {
  final NbAudioHandler h = ref.watch(audioHandlerProvider);

  void aplicar() {
    if (ref.read(playbackTargetProvider) != PlaybackTarget.remote) {
      // El destino local solo lo fija `usarLocal`; aquí no se toca el handler.
      return;
    }
    if (!h.connectVinculado) {
      h.activarConnect(connectRemotoPara(ref));
    }
    final RemoteState s = ref.read(remoteControllerProvider);
    final RemotePistaDto? p = s.pista;
    h.reflejarConnect(
      item: p == null ? null : mediaItemRemoto(p, h.artLocalDeAlbum),
      playing: s.conectado && s.estado.reproduciendo,
      position: Duration(milliseconds: (s.estado.posicionSeg * 1000).round()),
      volumen: s.estado.volumen,
    );
  }

  ref.listen<PlaybackTarget>(playbackTargetProvider, (_, _) => aplicar());
  ref.listen<RemoteState>(remoteControllerProvider, (_, _) => aplicar());
  // Al (re)construirse con el destino ya en el PC, se vincula de inmediato: no
  // espera al próximo frame del PC para que la notificación lo controle.
  aplicar();
  ref.onDispose(h.soltarDelegadoConnect);
});

/// Acciones del PC para la sesión de sistema. Leen el estado en el momento de
/// la orden (no al crearse), así sobreviven a reconexiones del WebSocket.
ConnectRemoto connectRemotoPara(Ref ref) {
  RemoteController r() => ref.read(remoteControllerProvider.notifier);
  bool sonando() => ref.read(remoteControllerProvider).estado.reproduciendo;
  Future<void> play() async {
    if (await ref.read(vigilanciaPcProvider.notifier).asegurar()) {
      if (!sonando()) r().playPause();
    } else if (!ref.read(playerControllerProvider).playing) {
      ref.read(playerControllerProvider.notifier).alternarReproduccion();
    }
  }

  return ConnectRemoto(
    play: () => unawaited(play()),
    pause: () => sonando() ? r().playPause() : null,
    siguiente: () => r().siguiente(),
    anterior: () => r().anterior(),
    buscar: (Duration d) => r().buscarSeg(d.inMilliseconds / 1000.0),
    volumen: (int v) => r().setVolumen(v),
  );
}

/// MediaItem de la notificación para una pista que suena en el PC. La portada
/// solo puede ser un archivo local (el sistema no envía la auth de `/api/...`):
/// se toma la del álbum si está descargada. Pura salvo [artDeAlbum].
MediaItem mediaItemRemoto(
  RemotePistaDto p,
  Uri? Function(int albumId) artDeAlbum,
) {
  final RegExpMatch? m = RegExp(r'/cover/(\d+)').firstMatch(p.coverUrl ?? '');
  final int? albumId = m == null ? null : int.tryParse(m.group(1)!);
  return MediaItem(
    id: 'pc-${p.id}',
    title: p.titulo,
    artist: p.artista,
    album: p.album,
    duration: Duration(milliseconds: (p.duracionSeg * 1000).round()),
    artUri: albumId == null ? null : artDeAlbum(albumId),
    extras: <String, dynamic>{'pistaId': p.id, 'remoto': true},
  );
}

/// Vista unificada de "lo que suena", sea local o remoto.
class NowPlaying {
  const NowPlaying({
    required this.target,
    required this.hasTrack,
    required this.title,
    required this.artist,
    required this.album,
    required this.coverPath,
    required this.playing,
    required this.progress,
    required this.position,
    required this.duration,
    required this.shuffle,
    required this.repeat,
    this.modo = ModoReproduccion.normal,
    this.modoTitulo,
    this.enCola = false,
    this.pistaId,
  });

  /// Lo que suena en el teléfono. [radio] dice si una emisora está al aire y
  /// [nombreEmisora] su nombre con el dial.
  /// En una actuación del DJ, [capitulo] es la canción que manda ahora: es
  /// el título, y la sesión pasa a la etiqueta.
  factory NowPlaying.fromLocal(
    PlayerState s, {
    RadioState radio = const RadioState(),
    String? nombreEmisora,
    Pista? capitulo,
  }) {
    final bool has = s.hasTrack;
    final Pista? p = s.current;
    final ModoReproduccion modo = p == null
        ? ModoReproduccion.normal
        : esIdVivo(p.id)
        ? ModoReproduccion.vivo
        : esActuacion(p.id)
        ? ModoReproduccion.dj
        : radio.clave != null && !radio.enPc
        ? ModoReproduccion.radio
        : p.artistaNombre == artistaMashups
        ? ModoReproduccion.mashup
        : ModoReproduccion.normal;
    // En vivo, el título es lo que la emisora anuncia y su nombre pasa a la
    // etiqueta; debajo, la frecuencia y el país.
    final String? anuncio = modo == ModoReproduccion.vivo
        ? radio.tituloVivo
        : null;
    final Pista? cancion = modo == ModoReproduccion.dj ? capitulo : null;
    return NowPlaying(
      target: PlaybackTarget.local,
      hasTrack: has,
      modo: modo,
      modoTitulo: switch (modo) {
        ModoReproduccion.vivo when anuncio != null => p?.titulo,
        ModoReproduccion.radio => nombreEmisora,
        ModoReproduccion.dj when cancion != null => p?.titulo,
        _ => null,
      },
      enCola: s.queue.length > 1,
      pistaId: p?.id,
      title: anuncio ?? cancion?.titulo ?? p?.titulo ?? '',
      // El DJ y los mashups ya se nombran en la etiqueta: debajo va lo suyo.
      artist: switch (modo) {
        ModoReproduccion.dj when cancion != null => artistaVisible(
          cancion.artistaNombre,
        ),
        ModoReproduccion.dj => tr('Mezcla continua'),
        ModoReproduccion.mashup => subtituloMashup(p?.titulo, p?.albumTitulo),
        _ => artistaVisible(p?.artistaNombre ?? ''),
      },
      album: cancion?.albumTitulo ?? s.current?.albumTitulo ?? '',
      coverPath: cancion?.coverPath ?? s.current?.coverPath,
      playing: s.playing,
      progress: s.progress,
      position: s.position,
      duration: s.duration,
      shuffle: s.shuffle,
      repeat: s.repeat,
    );
  }

  /// Lo que suena en el PC, con el modo que publica. Una emisora propia
  /// sintonizada desde el teléfono suena en el PC como una cola: [radio] y
  /// [nombreEmisora] la reconocen.
  factory NowPlaying.fromRemote(
    RemoteState s, {
    RadioState radio = const RadioState(),
    String? nombreEmisora,
  }) {
    final RemotePistaDto? p = s.pista;
    final RemoteEstadoDto e = s.estado;
    ModoReproduccion modo = ModoReproduccion.desdePc(e.modo);
    String? modoTitulo = e.modoTitulo;
    if (modo == ModoReproduccion.normal && radio.clave != null && radio.enPc) {
      modo = ModoReproduccion.radio;
      modoTitulo = nombreEmisora;
    }
    // En vivo y a ciegas el PC no manda pista, pero algo suena.
    final bool sinPista = p == null;
    final String title = switch (modo) {
      ModoReproduccion.ciego => tr('A ciegas'),
      ModoReproduccion.vivo =>
        e.tituloVivo ?? modoTitulo ?? tr('Radio en vivo'),
      _ => p?.titulo ?? modoTitulo ?? '',
    };
    final String artist = switch (modo) {
      ModoReproduccion.ciego => tr('¿Qué canción es?'),
      ModoReproduccion.vivo when e.tituloVivo != null => modoTitulo ?? '',
      ModoReproduccion.vivo => tr('En directo'),
      ModoReproduccion.mashup => subtituloMashup(p?.titulo, p?.album),
      _ => p?.artista ?? '',
    };
    return NowPlaying(
      target: PlaybackTarget.remote,
      hasTrack:
          !sinPista ||
          modo == ModoReproduccion.vivo ||
          modo == ModoReproduccion.ciego ||
          (modo == ModoReproduccion.mashup && modoTitulo != null),
      modo: modo,
      modoTitulo: modoTitulo,
      pistaId: modo == ModoReproduccion.ciego ? null : p?.id,
      title: title,
      artist: artist,
      album: p?.album ?? '',
      coverPath: p?.coverUrl,
      playing: s.estado.reproduciendo,
      progress: s.progress,
      position: Duration(seconds: s.estado.posicionSeg.round()),
      duration: Duration(seconds: (p?.duracionSeg ?? 0).round()),
      shuffle: s.estado.aleatorio,
      repeat: repeatModeDePc(s.estado.modoRepeticion),
    );
  }

  final PlaybackTarget target;
  final bool hasTrack;
  final String title;
  final String artist;
  final String album;
  final String? coverPath;
  final bool playing;
  final double progress;
  final Duration position;
  final Duration duration;
  final bool shuffle;
  final RepeatMode repeat;

  /// Qué suena: normal, radio, en vivo, DJ Privado, DJ MashUps o A ciegas.
  final ModoReproduccion modo;

  /// El nombre de lo que suena en ese modo (la emisora, la sesión, el mashup).
  final String? modoTitulo;

  /// Hay más pistas en la cola (un mashup del teléfono suena dentro de una).
  final bool enCola;

  /// La pista que suena, si se puede decir (no a ciegas ni en vivo en el PC).
  final int? pistaId;

  bool get isRemote => target == PlaybackTarget.remote;

  /// Los controles que tienen sentido con lo que suena.
  ControlesModo get controles => controlesDe(modo, enCola: !isRemote && enCola);
}

/// "Lo que suena" según el destino activo.
final Provider<NowPlaying> nowPlayingProvider = Provider<NowPlaying>((Ref ref) {
  final RadioState radio = ref.watch(radioControllerProvider);
  final String? emisora = radio.clave == null
      ? null
      : ref.watch(nombreAlAireProvider);
  if (ref.watch(playbackTargetProvider) == PlaybackTarget.remote) {
    return NowPlaying.fromRemote(
      ref.watch(remoteControllerProvider),
      radio: radio,
      nombreEmisora: emisora,
    );
  }
  return NowPlaying.fromLocal(
    ref.watch(playerControllerProvider),
    radio: radio,
    nombreEmisora: emisora,
    capitulo: ref.watch(capituloDjProvider).value,
  );
});

/// Debajo del título de un mashup: su álbum si dice algo más (el mashup del
/// que sale una versión); si se llama igual que el mashup, quién lo firma.
String subtituloMashup(String? titulo, String? album) =>
    album != null && album.isNotEmpty && album != titulo
    ? album
    : artistaMashups;

/// La canción que manda ahora en la actuación del DJ que suena en el teléfono.
final FutureProvider<Pista?> capituloDjProvider = FutureProvider<Pista?>((
  Ref ref,
) {
  final int id = ref.watch(
    playerControllerProvider.select((PlayerState s) => s.capituloDj),
  );
  return id > 0
      ? ref.read(catalogDaoProvider).getPista(id)
      : Future<Pista?>.value();
});

/// Plan de **cola espejada** para el PC: filtra la música local (id < 0, no existe
/// allí) y reubica el índice tocado dentro de la lista filtrada. Si la lista está
/// vacía, el índice es inválido o la pista tocada es local, devuelve `ids` vacío
/// (no se hace nada en remoto). Una sola difusión `set_queue` reemplaza la cola
/// del PC, en vez de mandar pista a pista. Pura y testeable.
({List<int> ids, int indice}) planSetQueueRemota(
  List<Pista> pistas,
  int index,
) {
  if (pistas.isEmpty || index < 0 || index >= pistas.length) {
    return (ids: const <int>[], indice: 0);
  }
  if (esIdLocal(pistas[index].id)) {
    return (ids: const <int>[], indice: 0);
  }
  final int objetivo = pistas[index].id;
  final List<int> ids = <int>[
    for (final Pista p in pistas)
      if (!esIdLocal(p.id)) p.id,
  ];
  return (ids: ids, indice: ids.indexOf(objetivo));
}

/// Plan de handoff al **PC** al pasar el control desde el teléfono
/// (Connect): espeja la cola local COMPLETA filtrando la música local (id < 0, no
/// existe allí) y arranca en la pista en curso conservando su posición. Si no hay
/// cola, el índice es inválido o la pista en curso es local, no hay nada que
/// espejar (`hayCola == false`; el llamador solo pausa el móvil). Pura y testeable.
class HandoffRemoto {
  const HandoffRemoto({
    required this.ids,
    required this.indice,
    required this.posicionSeg,
  });

  final List<int> ids;
  final int indice;
  final double posicionSeg;

  bool get hayCola => ids.isNotEmpty;
}

HandoffRemoto planHandoffRemoto(
  List<Pista> cola,
  int index,
  double posicionSeg,
) {
  if (cola.isEmpty || index < 0 || index >= cola.length) {
    return const HandoffRemoto(ids: <int>[], indice: 0, posicionSeg: 0);
  }
  // La pista en curso es local: no existe en el PC, no se puede espejar
  // arrancando ahí.
  if (esIdLocal(cola[index].id)) {
    return const HandoffRemoto(ids: <int>[], indice: 0, posicionSeg: 0);
  }
  final List<int> ids = <int>[
    for (final Pista p in cola)
      if (!esIdLocal(p.id)) p.id,
  ];
  // Índice de la pista en curso dentro de la lista filtrada: cuenta las no
  // locales anteriores (exacto aun con ids repetidas en la cola).
  int indice = 0;
  for (int i = 0; i < index; i++) {
    if (!esIdLocal(cola[i].id)) {
      indice += 1;
    }
  }
  return HandoffRemoto(
    ids: ids,
    indice: indice,
    posicionSeg: posicionSeg < 0 ? 0 : posicionSeg,
  );
}

/// Plan de traspaso al **tomar el control en el teléfono**:
/// dado lo que publica el PC, decide si hay que pausarlo (solo un dispositivo
/// suena) y qué pista/posición/estado traer al reproductor local. Pura y
/// testeable (sin red ni reproductor).
class TraspasoLocal {
  const TraspasoLocal({
    required this.pausarPc,
    required this.pistaId,
    required this.posicionSeg,
    required this.reproducir,
  });

  /// Hay que pausar el PC (estaba conectado y sonando).
  final bool pausarPc;

  /// Pista del PC a traer al teléfono (null/≤0 si no hay nada que traspasar).
  final int? pistaId;
  final double posicionSeg;

  /// Estado a aplicar localmente (sonando o en pausa).
  final bool reproducir;

  /// True si hay una pista válida que traspasar.
  bool get hayTraspaso => pistaId != null && pistaId! > 0;
}

TraspasoLocal planTraspasoLocal({
  required bool conectado,
  required int? pistaId,
  required double posicionSeg,
  required bool reproduciendo,
}) {
  return TraspasoLocal(
    pausarPc: conectado && reproduciendo,
    pistaId: pistaId,
    posicionSeg: posicionSeg,
    reproducir: reproduciendo,
  );
}

/// Fachada de comandos que enruta al controlador local o remoto.
class PlaybackActions {
  PlaybackActions(this._ref);
  final Ref _ref;

  bool get _remote =>
      _ref.read(playbackTargetProvider) == PlaybackTarget.remote;

  /// El destino para algo que tiene que sonar ya: el PC solo si está. Si no
  /// aparece, la sesión pasa al teléfono y suena aquí.
  Future<bool> _alPc() async =>
      _remote && await _ref.read(vigilanciaPcProvider.notifier).asegurar();

  RemoteController get _r => _ref.read(remoteControllerProvider.notifier);
  PlayerController get _l => _ref.read(playerControllerProvider.notifier);

  /// Reproduce una colección desde [index]. Punto único que decide destino: en
  /// local carga la cola en el teléfono; con Connect activo la manda al PC
  /// (reproducir + encolar el resto). Reemplaza los `playerController.reproducir`
  /// directos de los call-sites, que ignoraban el destino.
  Future<void> reproducirColeccion(List<Pista> pistas, int index) async {
    if (pistas.isEmpty) {
      return;
    }
    if (await _alPc()) {
      // Connect: cola ESPEJADA. La música local (id < 0) jamás suena en el PC; se
      // filtra y la colección entera se manda en UNA difusión (`set_queue`),
      // reproduciendo el índice tocado. Si la pista tocada es local, no se hace
      // nada.
      final ({List<int> ids, int indice}) plan = planSetQueueRemota(
        pistas,
        index,
      );
      if (plan.ids.isEmpty) {
        return;
      }
      // Vía `traspasar` para que el PC arranque en la pista TOCADA aunque tenga
      // el aleatorio activo (conserva sus modos actuales).
      final RemoteEstadoDto pc = _ref.read(remoteControllerProvider).estado;
      _r.traspasar(
        ids: plan.ids,
        indice: plan.indice,
        posicionSeg: 0,
        reproducir: true,
        aleatorio: pc.aleatorio,
        modoRepeticion: pc.modoRepeticion,
      );
      return;
    }
    await _l.reproducir(pistas, index);
  }

  /// Reproduce una colección en aleatorio. arranca en una pista
  /// **al azar** (no siempre la primera) y deja el aleatorio encendido, de modo
  /// que cada pulsación empieza distinto. Mismo comportamiento en TODAS las
  /// colecciones (álbum/artista/playlist/"Tus me gusta"). Enruta al destino activo.
  Future<void> reproducirColeccionAleatorio(List<Pista> pistas) async {
    if (pistas.isEmpty) {
      return;
    }
    // Arranca en una pista al azar de la colección (local y PC) y asegura el
    // aleatorio encendido (en local, si estaba apagado, además rebaraja).
    final int inicio = pistas.length <= 1 ? 0 : Random().nextInt(pistas.length);
    if (await _alPc()) {
      await reproducirColeccion(pistas, inicio);
      _r.setAleatorio(true);
      return;
    }
    await reproducirColeccion(pistas, inicio);
    if (!_ref.read(playerControllerProvider).shuffle) {
      await _l.alternarAleatorio();
    }
  }

  /// Añade una colección entera a la cola del destino activo.
  Future<void> encolarColeccion(List<Pista> pistas) async {
    if (pistas.isEmpty) {
      return;
    }
    if (_remote) {
      for (final Pista p in pistas) {
        if (!esIdLocal(p.id)) {
          _r.encolarPista(p.id);
        }
      }
      return;
    }
    await _l.encolarColeccion(pistas);
  }

  /// Reproduce una sola pista (listas sueltas, `comoColeccion:false`). En remoto
  /// la manda al PC; en local arranca una cola de una pista.
  Future<void> reproducirPistaUnica(Pista pista) async {
    if (await _alPc()) {
      // La música local (id < 0) no puede sonar en el PC: no se hace nada.
      if (!esIdLocal(pista.id)) {
        _r.reproducirPista(pista.id);
      }
      return;
    }
    await _l.reproducirPista(pista);
  }

  /// Reanudar una emisora propia vuelve al directo, como en el PC: lo que
  /// suena ahora en la emisora, no donde se pausó.
  void togglePlay() {
    final NowPlaying np = _ref.read(nowPlayingProvider);
    if (np.modo == ModoReproduccion.radio && !np.playing) {
      unawaited(_reanudarRadio());
      return;
    }
    if (_remote && !_ref.read(remoteControllerProvider).conectado) {
      unawaited(_alternarSinPc());
      return;
    }
    _remote ? _r.playPause() : _l.alternarReproduccion();
  }

  /// El PC no responde: si vuelve enseguida, manda él; si no, suena aquí.
  Future<void> _alternarSinPc() async {
    if (await _alPc()) {
      _r.playPause();
    } else if (!_ref.read(playerControllerProvider).playing) {
      _l.alternarReproduccion();
    }
  }

  Future<void> _reanudarRadio() async {
    final bool ok = await _ref
        .read(radioControllerProvider.notifier)
        .volverAlDirecto();
    if (!ok) {
      _remote ? _r.playPause() : _l.alternarReproduccion();
    }
  }

  // Los saltos y la búsqueda solo donde el modo los admite (la radio propia
  // es un reloj; un flujo en vivo no tiene duración).
  void next() {
    if (!_ref.read(nowPlayingProvider).controles.saltos) {
      return;
    }
    _remote ? _r.siguiente() : _l.siguiente();
  }

  void prev() {
    if (!_ref.read(nowPlayingProvider).controles.saltos) {
      return;
    }
    _remote ? _r.anterior() : _l.anterior();
  }

  void seekProgress(double p) {
    if (!_ref.read(nowPlayingProvider).controles.buscar) {
      return;
    }
    _remote ? _r.buscarProgreso(p) : _l.buscar(p);
  }

  /// Salta [segundos] (positivo o negativo) relativo a la posición actual,
  /// acotado a la duración. Para atajos de teclado (flechas). Enruta al destino
  /// activo reusando la posición/duración de "lo que suena".
  void seekRelativo(int segundos) {
    final NowPlaying np = _ref.read(nowPlayingProvider);
    final int total = np.duration.inSeconds;
    if (!np.hasTrack || total <= 0) {
      return;
    }
    final int destino = (np.position.inSeconds + segundos).clamp(0, total);
    seekProgress(destino / total);
  }

  void toggleShuffle() => _remote
      ? _r.setAleatorio(!_ref.read(remoteControllerProvider).estado.aleatorio)
      : _l.alternarAleatorio();
  void cycleRepeat() => _remote ? _r.cicloRepeticion() : _l.cicloRepeticion();
}

final Provider<PlaybackActions> playbackActionsProvider =
    Provider<PlaybackActions>((Ref ref) => PlaybackActions(ref));
