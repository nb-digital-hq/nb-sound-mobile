import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/features/lyrics/application/modos.dart';
import 'package:nb_sound_mobile/features/lyrics/data/lyrics_models.dart';
import 'package:nb_sound_mobile/features/lyrics/application/lyrics_providers.dart';
import 'package:nb_sound_mobile/features/lyrics/data/lyrics_repository.dart';

import 'package:nb_sound_mobile/core/di/providers.dart';
import 'package:nb_sound_mobile/data/db/daos/sync_state_dao.dart';
import 'package:nb_sound_mobile/data/db/database.dart';
import 'package:nb_sound_mobile/features/offline/application/download_providers.dart';
import 'package:nb_sound_mobile/features/player/application/nb_audio_handler.dart';
import 'package:nb_sound_mobile/features/player/application/player_controller.dart';
import 'package:nb_sound_mobile/features/sync/application/sync_controller.dart';

class _Preferencias extends Fake implements SyncStateDao {
  final Completer<String?> restauracion = Completer<String?>();

  @override
  Future<String?> getValor(String clave) => restauracion.future;

  @override
  Future<void> setValor(String clave, String valor) async {}
}

class _Sync extends SyncController {
  @override
  SyncState build() => const SyncState();
}

class _Player extends PlayerController {
  static const Pista pista = Pista(
    id: 1,
    titulo: 'Pista de prueba',
    artistaNombre: 'Artista',
    duracionSeg: 60,
    syncVersion: 1,
    origen: 'pc',
    verificada: true,
  );

  Future<bool> Function() disponibilidad = () async => true;
  bool aceptaCarga = true;
  int recargas = 0;
  int saltos = 0;

  @override
  PlayerState build() =>
      PlayerState.initial().copyWith(queue: const <Pista>[pista], index: 0);

  @override
  Future<bool> karaokeDisponible() => disponibilidad();

  @override
  Future<bool> recargarKaraoke(int? karaokeId) async {
    recargas++;
    return aceptaCarga;
  }

  void prepararRepeticion() {
    state = state.copyWith(
      queue: <Pista>[pista, pista.copyWith(id: 2)],
      repeat: RepeatMode.all,
    );
  }

  @override
  void siguiente() {
    saltos++;
    state = state.copyWith(index: (state.index + 1) % state.queue.length);
  }

  void repetir() {
    state = state.copyWith(reproduccion: state.reproduccion + 1);
  }
}

Map<String, dynamic> _respuesta({String granularidad = 'palabra'}) =>
    <String, dynamic>{
      'synced_lyrics': '[00:00.00]vieja',
      'plain_lyrics': 'que mierda de dia',
      'instrumental': false,
      'timed_lyrics': <String, dynamic>{
        'formato': 1,
        'granularidad': granularidad,
        'lineas': <dynamic>[
          <dynamic>[
            1000,
            2000,
            <dynamic>[
              <dynamic>['que', 1000, 1200],
              <dynamic>['mierda', 1300, 1600],
            ],
          ],
          <dynamic>[
            3000,
            4000,
            <dynamic>[
              <dynamic>['de', null, null],
              <dynamic>['dia', 3500, 3800],
            ],
          ],
        ],
        'mascaras': <dynamic>[
          <dynamic>[0, 1],
          <dynamic>[0, 0],
        ],
      },
    };

void main() {
  group('Karaoke y restauración de modos', () {
    late ProviderContainer container;
    late _Player player;
    late _Preferencias preferencias;
    late ModosController modos;

    setUp(() {
      preferencias = _Preferencias();
      player = _Player();
      container = ProviderContainer.test(
        overrides: [
          audioHandlerProvider.overrideWithValue(NbAudioHandler(preview: true)),
          playerControllerProvider.overrideWith(() => player),
          syncControllerProvider.overrideWith(_Sync.new),
          syncStateDaoProvider.overrideWithValue(preferencias),
          lyricsProvider.overrideWith(
            (_, _) async => const ResultadoLetra(EstadoLetra.inexistente),
          ),
          stemsDescargadosProvider.overrideWith((_) => Stream.value(<int>{})),
        ],
      );
      modos = container.read(modosProvider.notifier);
    });

    test(
      'un error de disponibilidad no bloquea los toques siguientes',
      () async {
        player.disponibilidad = () async => throw StateError('fallo');
        expect(await modos.ciclarKaraoke(), isFalse);
        player.disponibilidad = () async => true;
        expect(await modos.ciclarKaraoke(), isTrue);
        expect(container.read(modosProvider).karaoke, EstadoModo.cancion);
        player.repetir();
        expect(container.read(modosProvider).karaoke, EstadoModo.desactivado);
      },
    );

    test('repetir la pista invalida una comprobación pendiente', () async {
      final Completer<bool> iniciada = Completer<bool>();
      final Completer<bool> respuesta = Completer<bool>();
      player.disponibilidad = () {
        iniciada.complete(true);
        return respuesta.future;
      };
      final Future<bool> toque = modos.ciclarKaraoke();
      expect(container.read(modosProvider).karaoke, EstadoModo.cancion);
      await iniciada.future;
      player.repetir();
      respuesta.complete(true);
      expect(await toque, isFalse);
      expect(player.recargas, 0);
    });

    test('un toque posterior prevalece sobre una consulta pendiente', () async {
      final Completer<bool> iniciada = Completer<bool>();
      final Completer<bool> respuesta = Completer<bool>();
      player.disponibilidad = () {
        iniciada.complete(true);
        return respuesta.future;
      };
      final Future<bool> primero = modos.ciclarKaraoke();
      await iniciada.future;
      final Future<bool> segundo = modos.ciclarKaraoke();
      expect(container.read(modosProvider).karaoke, EstadoModo.persistente);
      respuesta.complete(false);
      expect(await primero, isTrue);
      expect(await segundo, isTrue);
      expect(container.read(modosProvider).karaoke, EstadoModo.persistente);
      expect(player.recargas, 0);
    });

    test('una carga rechazada conserva el modo previo', () async {
      player.aceptaCarga = false;
      expect(await modos.ciclarKaraoke(), isFalse);
      expect(container.read(modosProvider).karaoke, EstadoModo.desactivado);
    });

    test(
      'el salto de pistas sin preparar se detiene en repetición total',
      () async {
        player.prepararRepeticion();
        modos.fijarAjustes(saltarSinPreparar: true);
        modos.ciclarSeguro();
        modos.ciclarSeguro();
        for (int i = 0; i < 8; i++) {
          await container.pump();
        }
        expect(player.saltos, 1);
        expect(
          container.read(modosProvider).cobertura,
          CoberturaSegura.sinPreparar,
        );
      },
    );

    test('los ajustes recientes prevalecen sobre la restauración', () async {
      modos.fijarAjustes(atenuacionDb: -12, recordar: false);
      preferencias.restauracion.complete('persistente');
      await container.pump();
      final ModosState estado = container.read(modosProvider);
      expect(estado.atenuacionDb, -12);
      expect(estado.recordar, isFalse);
      expect(estado.karaoke, EstadoModo.desactivado);
    });
  });

  test(
    'la letra preparada en el PC sustituye al LRC y conserva las palabras',
    () {
      final Lyrics l = Lyrics.fromJson(_respuesta());
      expect(l.porPalabra, isTrue);
      expect(l.synced.map((LyricsLine x) => x.text), <String>[
        'que mierda',
        'de dia',
      ]);
      expect(
        l.palabras![1][0].inicio,
        isNull,
        reason: 'no se inventa un tiempo',
      );
      expect(l.palabraActiva(0, const Duration(milliseconds: 1400)), 1);
    },
  );

  test('la caché vuelve a dar la misma letra por palabra', () {
    final Lyrics l = Lyrics.fromJson(_respuesta());
    final Lyrics otra = Lyrics.fromJson(l.toCacheJson());
    expect(otra.porPalabra, isTrue);
    expect(otra.palabras![0][1].mascara, 1);
  });

  test('un formato desconocido cae en la letra de siempre', () {
    final Map<String, dynamic> r = _respuesta();
    (r['timed_lyrics'] as Map<String, dynamic>)['formato'] = 99;
    final Lyrics l = Lyrics.fromJson(r);
    expect(l.porPalabra, isFalse);
    expect(l.synced.single.text, 'vieja');
  });

  test('solo se tapan las categorías elegidas, con sus márgenes', () {
    final Lyrics l = Lyrics.fromJson(_respuesta());
    final t = tramosSeguros(l, CategoriaSegura.groserias.bit);
    expect(t.completa, isTrue);
    expect(t.tramos, <(Duration, Duration)>[
      (
        const Duration(milliseconds: 1300) - margenAntes,
        const Duration(milliseconds: 1600) + margenDespues,
      ),
    ]);
    expect(dentroDe(t.tramos, const Duration(milliseconds: 1400)), isTrue);
    expect(dentroDe(t.tramos, const Duration(milliseconds: 2500)), isFalse);
    expect(tramosSeguros(l, CategoriaSegura.drogas.bit).tramos, isEmpty);
  });

  test('las máscaras por línea tapan hasta el fin declarado', () {
    final Lyrics l = Lyrics.fromJson(_respuesta(granularidad: 'linea'));
    final t = tramosSeguros(Lyrics.fromJson(l.toCacheJson()), 127);
    expect(t.completa, isTrue);
    expect(t.tramos.single, (
      const Duration(milliseconds: 1000) - margenAntes,
      const Duration(milliseconds: 2000),
    ));
  });

  test('una palabra sin tiempos usa el fin de la última línea', () {
    final r = _respuesta();
    final timed = r['timed_lyrics'] as Map<String, dynamic>;
    (timed['mascaras'] as List<dynamic>)[1] = <int>[1, 0];
    final t = tramosSeguros(Lyrics.fromJson(r), 1);
    expect(t.completa, isTrue);
    expect(t.tramos.last.$2, const Duration(seconds: 4));
  });

  test(
    'tres pulsaciones vuelven a desactivado y "esta canción" se apaga sola',
    () {
      expect(
        EstadoModo.desactivado.siguiente.siguiente.siguiente,
        EstadoModo.desactivado,
      );
      expect(EstadoModo.cancion.alCambiarDeCancion, EstadoModo.desactivado);
      expect(EstadoModo.persistente.alCambiarDeCancion, EstadoModo.persistente);
    },
  );
}
