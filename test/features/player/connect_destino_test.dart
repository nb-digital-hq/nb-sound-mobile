import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/core/di/providers.dart';
import 'package:nb_sound_mobile/core/security/secure_store.dart';
import 'package:nb_sound_mobile/features/player/application/nb_audio_handler.dart';
import 'package:nb_sound_mobile/features/player/application/playback.dart';
import 'package:nb_sound_mobile/features/player/application/player_controller.dart';
import 'package:nb_sound_mobile/features/remote_control/application/remote_controller.dart';
import 'package:nb_sound_mobile/features/remote_control/data/remote_dtos.dart';

// Regresión del fallo de la 1.0.0: con el PC como destino, la notificación
// mostraba la música local en pausa y al quitar la pausa sonaba el teléfono.

const PairedPc _pc = PairedPc(
  deviceToken: 't',
  fingerprint: null,
  host: '127.0.0.1',
  port: 1,
  nombre: 'PC de prueba',
);

class _AlmacenFalso extends SecureStore {
  _AlmacenFalso(this.pc);
  final PairedPc? pc;
  @override
  Future<PairedPc?> readPairing() async => pc;
}

class _RemotoFalso extends RemoteController {
  final List<String> ordenes = <String>[];
  PairedPc? conectadoA;

  @override
  void conectar(PairedPc pc) => conectadoA = pc;
  @override
  void desconectar() => state = const RemoteState();
  @override
  void playPause() => ordenes.add('play_pause');
  @override
  void siguiente() => ordenes.add('siguiente');

  void publicar(RemoteState s) => state = s;
}

class _Delegado {
  final List<String> ordenes = <String>[];
  ConnectRemoto get remoto => ConnectRemoto(
    play: () => ordenes.add('play'),
    pause: () => ordenes.add('pause'),
    siguiente: () => ordenes.add('siguiente'),
    anterior: () => ordenes.add('anterior'),
    buscar: (_) => ordenes.add('buscar'),
    volumen: (_) => ordenes.add('volumen'),
  );
}

const MediaItem _local = MediaItem(id: '-5', title: 'Canción del teléfono');

ProviderContainer _contenedor(
  NbAudioHandler h,
  _RemotoFalso remoto, {
  PairedPc? pc = _pc,
}) {
  final ProviderContainer c = ProviderContainer(
    overrides: [
      audioHandlerProvider.overrideWithValue(h),
      secureStoreProvider.overrideWithValue(_AlmacenFalso(pc)),
      remoteControllerProvider.overrideWith(() => remoto),
    ],
  );
  c.listen(connectSistemaProvider, (_, _) {});
  return c;
}

void main() {
  test('al pasar al PC sin estado publicado la notificación no muestra la '
      'pista local', () {
    final NbAudioHandler h = NbAudioHandler(preview: true);
    h.mediaItem.add(_local);
    h.restaurarDestinoPc();
    expect(h.modoConnect, isTrue);
    expect(h.mediaItem.value?.id, isNot(_local.id));
    expect(h.mediaItem.value?.extras?['remoto'], isTrue);
    expect(h.playbackState.value.playing, isFalse);
  });

  test('play/pause/siguiente desde el sistema en modo PC van al PC', () async {
    final NbAudioHandler h = NbAudioHandler(preview: true);
    final _Delegado d = _Delegado();
    h.activarConnect(d.remoto);
    await h.play();
    await h.pause();
    await h.skipToNext();
    await h.androidSetRemoteVolume(40);
    expect(d.ordenes, <String>['play', 'pause', 'siguiente', 'volumen']);
  });

  test('sin delegado y con destino PC las órdenes se descartan, no caen a '
      'local', () async {
    final NbAudioHandler h = NbAudioHandler(preview: true);
    h.mediaItem.add(_local);
    h.restaurarDestinoPc();
    await h.play();
    expect(h.modoConnect, isTrue);
    expect(h.playbackState.value.playing, isFalse);
    expect(h.mediaItem.value?.id, isNot(_local.id));
  });

  test('reconstruir el ProviderScope no devuelve la sesión a local', () async {
    final NbAudioHandler h = NbAudioHandler(preview: true);
    h.mediaItem.add(_local);
    h.restaurarDestinoPc();

    final _RemotoFalso r1 = _RemotoFalso();
    final ProviderContainer c1 = _contenedor(h, r1);
    expect(c1.read(playbackTargetProvider), PlaybackTarget.remote);
    await Future<void>.delayed(Duration.zero);
    expect(r1.conectadoA, isNotNull, reason: 'reconecta con el PC');
    expect(h.connectVinculado, isTrue);

    // La UI muere con el servicio de audio vivo (antes: onDispose desactivaba
    // Connect y la notificación volvía a la pista local).
    c1.dispose();
    expect(h.modoConnect, isTrue);
    expect(h.connectVinculado, isFalse);
    await h.play();
    expect(h.playbackState.value.playing, isFalse);

    final _RemotoFalso r2 = _RemotoFalso();
    final ProviderContainer c2 = _contenedor(h, r2);
    addTearDown(c2.dispose);
    expect(c2.read(playbackTargetProvider), PlaybackTarget.remote);
    await Future<void>.delayed(Duration.zero);
    expect(h.connectVinculado, isTrue);
    r2.publicar(const RemoteState(connection: RemoteConnection.connected));
    await h.play();
    expect(r2.ordenes, <String>['play_pause']);
    expect(r1.ordenes, isEmpty);
  });

  test('el estado del PC llega a la notificación y, sin pista, se muestra la '
      'espera', () async {
    final NbAudioHandler h = NbAudioHandler(preview: true);
    h.mediaItem.add(_local);
    h.restaurarDestinoPc();
    final _RemotoFalso r = _RemotoFalso();
    final ProviderContainer c = _contenedor(h, r);
    addTearDown(c.dispose);
    c.read(playbackTargetProvider);

    r.publicar(
      const RemoteState(
        connection: RemoteConnection.connected,
        estado: RemoteEstadoDto(
          reproduciendo: true,
          volumen: 70,
          pista: RemotePistaDto(id: 9, titulo: 'Tema del PC'),
        ),
      ),
    );
    expect(h.mediaItem.value?.id, 'pc-9');
    expect(h.playbackState.value.playing, isTrue);

    // Caída del WebSocket: no hay pista ni reproducción confirmada, pero la
    // sesión sigue siendo del PC.
    r.publicar(const RemoteState(connection: RemoteConnection.error));
    expect(h.modoConnect, isTrue);
    expect(h.mediaItem.value?.extras?['remoto'], isTrue);
    expect(h.playbackState.value.playing, isFalse);
  });

  test(
    'sin emparejamiento al arrancar en el PC, vuelve a este teléfono',
    () async {
      final NbAudioHandler h = NbAudioHandler(preview: true);
      h.restaurarDestinoPc();
      final ProviderContainer c = _contenedor(h, _RemotoFalso(), pc: null);
      addTearDown(c.dispose);
      expect(c.read(playbackTargetProvider), PlaybackTarget.remote);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(playbackTargetProvider), PlaybackTarget.local);
      expect(h.modoConnect, isFalse);
    },
  );

  test('solo «Este teléfono» sale del PC y el cambio se persiste', () {
    final NbAudioHandler h = NbAudioHandler(preview: true);
    final List<bool> persistido = <bool>[];
    h.alCambiarDestino = persistido.add;
    h.activarConnect(_Delegado().remoto);
    h.activarConnect(_Delegado().remoto); // idempotente
    h.soltarDelegadoConnect();
    expect(h.modoConnect, isTrue);
    h.desactivarConnect();
    expect(h.modoConnect, isFalse);
    expect(h.mediaItem.value?.extras?['remoto'], isNot(true));
    expect(persistido, <bool>[true, false]);
  });
}
