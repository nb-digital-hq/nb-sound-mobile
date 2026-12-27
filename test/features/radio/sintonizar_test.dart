import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/features/player/application/nb_audio_handler.dart';
import 'package:nb_sound_mobile/features/player/application/player_controller.dart';
import 'package:nb_sound_mobile/features/radio/application/radio_providers.dart';
import 'package:nb_sound_mobile/features/radio/domain/emisoras.dart';
import 'package:nb_sound_mobile/features/radio/domain/reloj.dart';
import 'package:nb_sound_mobile/features/remote_control/application/remote_controller.dart';

// Regresión de la prueba en vivo: «Sintonizar» cargaba la emisora y, 260 ms
// después, la aguja al reposar la volvía a pedir porque aún no sonaba. Las dos
// cargas se pisaban y la radio se quedaba en pausa.

class _ReproductorFalso extends PlayerController {
  final List<List<int>> cargas = <List<int>>[];
  final Completer<void> soltar = Completer<void>();

  @override
  PlayerState build() => PlayerState.initial();

  @override
  Future<void> reproducirColaRemota(
    List<int> ids,
    int indice, {
    double posicionSeg = 0,
    bool reproducir = true,
  }) async {
    cargas.add(ids);
    await soltar.future;
    state = state.copyWith(reproduccion: state.reproduccion + 1);
  }
}

class _RemotoFalso extends RemoteController {
  @override
  RemoteState build() => const RemoteState();
}

EmisoraPropia _emisora(String clave) => EmisoraPropia(
  clave: clave,
  origen: OrigenEmisora.genero,
  tema: 'Rock',
  pistas: <PistaReloj>[for (int id = 1; id <= 25; id++) PistaReloj(id, 200000)],
  dial: 98.5,
  tono: 10,
  forma: 'circulo',
  automatica: true,
);

void main() {
  late _ReproductorFalso reproductor;
  late ProviderContainer c;

  setUp(() {
    reproductor = _ReproductorFalso();
    c = ProviderContainer(
      overrides: [
        audioHandlerProvider.overrideWithValue(NbAudioHandler(preview: true)),
        playerControllerProvider.overrideWith(() => reproductor),
        remoteControllerProvider.overrideWith(_RemotoFalso.new),
      ],
    );
    c.read(radioControllerProvider);
  });

  tearDown(() => c.dispose());

  test(
    'dos sintonías seguidas de la misma emisora cargan una sola vez',
    () async {
      final RadioController radio = c.read(radioControllerProvider.notifier);
      final EmisoraPropia e = _emisora('genero:rock');
      final Future<FalloRadio?> boton = radio.sintonizar(e);
      final Future<FalloRadio?> aguja = radio.sintonizar(e);
      reproductor.soltar.complete();
      expect(await boton, isNull);
      expect(await aguja, isNull);
      expect(reproductor.cargas, hasLength(1));
      expect(c.read(radioControllerProvider).clave, 'genero:rock');
    },
  );

  test('al terminar, volver a sintonizar sí vuelve a cargar (vuelta al '
      'directo)', () async {
    final RadioController radio = c.read(radioControllerProvider.notifier);
    final EmisoraPropia e = _emisora('genero:rock');
    reproductor.soltar.complete();
    await radio.sintonizar(e);
    await radio.sintonizar(e);
    expect(reproductor.cargas, hasLength(2));
  });

  test('otra emisora mientras carga la primera sí se pide', () async {
    final RadioController radio = c.read(radioControllerProvider.notifier);
    final Future<FalloRadio?> una = radio.sintonizar(_emisora('genero:rock'));
    final Future<FalloRadio?> otra = radio.sintonizar(_emisora('genero:jazz'));
    reproductor.soltar.complete();
    await Future.wait(<Future<FalloRadio?>>[una, otra]);
    expect(reproductor.cargas, hasLength(2));
    expect(c.read(radioControllerProvider).clave, 'genero:jazz');
  });
}
