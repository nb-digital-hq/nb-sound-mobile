import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/features/player/application/playback.dart';
import 'package:nb_sound_mobile/features/player/application/vigilancia_pc.dart';
import 'package:nb_sound_mobile/features/remote_control/application/remote_controller.dart';

// Con el destino en un PC que ya no está, la app se quedaba muda.

class _Remoto extends RemoteController {
  int reintentos = 0;
  @override
  void reintentarYa() => reintentos++;
  void pc({required bool esta}) => state = RemoteState(
    connection: esta ? RemoteConnection.connected : RemoteConnection.connecting,
  );
}

class _Destino extends PlaybackTargetController {
  _Destino(this.inicial);
  final PlaybackTarget inicial;
  final List<bool> vueltas = <bool>[];
  @override
  PlaybackTarget build() => inicial;
  @override
  Future<void> usarLocal({bool porAusencia = false}) async {
    vueltas.add(porAusencia);
    state = PlaybackTarget.local;
  }
}

void main() {
  late _Remoto remoto;
  late _Destino destino;
  late ProviderContainer c;

  void montar([PlaybackTarget inicial = PlaybackTarget.remote]) {
    remoto = _Remoto();
    destino = _Destino(inicial);
    c = ProviderContainer(
      overrides: [
        remoteControllerProvider.overrideWith(() => remoto),
        playbackTargetProvider.overrideWith(() => destino),
        esperasPcProvider.overrideWithValue((
          enPantalla: const Duration(milliseconds: 80),
          alPedir: const Duration(milliseconds: 40),
        )),
      ],
    );
    c.listen(vigilanciaPcProvider, (_, _) {});
    addTearDown(c.dispose);
  }

  /// Espera a que vuelva al teléfono, sin depender de lo cargado que esté el equipo.
  Future<void> hastaVolver() async {
    for (int k = 0; k < 300 && destino.vueltas.isEmpty; k++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  Future<void> pasan(int ms) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  test('al abrir con un PC que no está, vuelve al teléfono y avisa', () async {
    montar();
    await hastaVolver();
    expect(destino.vueltas, <bool>[true]);
    expect(c.read(playbackTargetProvider), PlaybackTarget.local);
    expect(c.read(vigilanciaPcProvider), 1);
  });

  test('si el PC responde a tiempo, sigue en el PC', () async {
    montar();
    await pasan(20);
    remoto.pc(esta: true);
    await pasan(140);
    expect(destino.vueltas, isEmpty);
  });

  test('un corte breve no cambia de sitio; uno largo sí', () async {
    montar();
    remoto.pc(esta: true);
    await pasan(10);
    remoto.pc(esta: false);
    await pasan(30);
    remoto.pc(esta: true);
    await pasan(120);
    expect(destino.vueltas, isEmpty);
    remoto.pc(esta: false);
    await hastaVolver();
    expect(destino.vueltas, <bool>[true]);
  });

  test('en segundo plano no decide; al volver, prueba y decide', () async {
    montar();
    remoto.pc(esta: true);
    await pasan(5);
    final VigilanciaPc v = c.read(vigilanciaPcProvider.notifier)..alFondo();
    remoto.pc(esta: false);
    await pasan(140);
    expect(destino.vueltas, isEmpty);
    v.alFrente();
    expect(remoto.reintentos, 1);
    await hastaVolver();
    expect(destino.vueltas, <bool>[true]);
  });

  test('al pedir música: con PC va al PC, sin PC suena aquí', () async {
    montar();
    final VigilanciaPc v = c.read(vigilanciaPcProvider.notifier);
    final Future<bool> tarde = v.asegurar();
    await pasan(10);
    remoto.pc(esta: true);
    expect(await tarde, isTrue);
    remoto.pc(esta: false);
    expect(await v.asegurar(), isFalse);
    expect(c.read(playbackTargetProvider), PlaybackTarget.local);
  });

  test('con el destino aquí no hace nada', () async {
    montar(PlaybackTarget.local);
    await pasan(140);
    expect(await c.read(vigilanciaPcProvider.notifier).asegurar(), isFalse);
    expect(destino.vueltas, isEmpty);
    expect(remoto.reintentos, 0);
  });
}
