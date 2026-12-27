import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../remote_control/application/remote_controller.dart';
import 'playback.dart';

/// Tiempos de [VigilanciaPc] (inyectables en las pruebas).
typedef EsperasPc = ({Duration enPantalla, Duration alPedir});

final Provider<EsperasPc> esperasPcProvider = Provider<EsperasPc>(
  (Ref ref) => (
    // Cubre un corte breve de la red: la reconexión prueba a los 1, 3 y 7 s.
    enPantalla: const Duration(seconds: 8),
    // Quien toca «reproducir» no espera más que esto.
    alPedir: const Duration(milliseconds: 2500),
  ),
);

/// Si la música iba a sonar en el PC y el PC no está (apagado, NB Sound cerrado,
/// otra red), la sesión vuelve sola a este teléfono en vez de quedarse muda.
///
/// Solo decide con la app en pantalla: en segundo plano el sistema corta la red
/// a ratos y el PC puede seguir sonando. Su estado cuenta las veces que ha
/// pasado; la interfaz lo escucha para avisar.
class VigilanciaPc extends Notifier<int> {
  Timer? _espera;
  bool _visible = true;

  @override
  int build() {
    ref.listen<PlaybackTarget>(playbackTargetProvider, (_, _) => _revisar());
    ref.listen<bool>(
      remoteControllerProvider.select((RemoteState s) => s.conectado),
      (_, _) => _revisar(),
    );
    ref.onDispose(() => _espera?.cancel());
    // El destino puede venir ya en el PC de la sesión anterior.
    Future<void>.microtask(() {
      if (ref.mounted) _revisar();
    });
    return 0;
  }

  bool get _falta =>
      ref.read(playbackTargetProvider) == PlaybackTarget.remote &&
      !ref.read(remoteControllerProvider).conectado;

  /// La app vuelve a la pantalla: se prueba ya, sin agotar la espera anterior.
  void alFrente() {
    _visible = true;
    if (_falta) {
      ref.read(remoteControllerProvider.notifier).reintentarYa();
    }
    _revisar();
  }

  void alFondo() {
    _visible = false;
    _revisar();
  }

  void _revisar() {
    if (!_visible || !_falta) {
      _espera?.cancel();
      _espera = null;
      return;
    }
    _espera ??= Timer(ref.read(esperasPcProvider).enPantalla, () {
      _espera = null;
      if (_falta) unawaited(_volverAqui());
    });
  }

  /// Antes de mandar algo al PC: true si está. Si no aparece enseguida, la
  /// sesión pasa a este teléfono y la orden se cumple aquí.
  Future<bool> asegurar() async {
    if (!_falta) {
      return ref.read(playbackTargetProvider) == PlaybackTarget.remote;
    }
    ref.read(remoteControllerProvider.notifier).reintentarYa();
    final Completer<void> llega = Completer<void>();
    final ProviderSubscription<bool> oye = ref.listen<bool>(
      remoteControllerProvider.select((RemoteState s) => s.conectado),
      (_, bool si) {
        if (si && !llega.isCompleted) llega.complete();
      },
    );
    await llega.future.timeout(
      ref.read(esperasPcProvider).alPedir,
      onTimeout: () {},
    );
    oye.close();
    if (!ref.mounted) return false;
    if (_falta) await _volverAqui();
    return ref.read(playbackTargetProvider) == PlaybackTarget.remote;
  }

  Future<void> _volverAqui() async {
    await ref
        .read(playbackTargetProvider.notifier)
        .usarLocal(porAusencia: true);
    if (ref.mounted) state++;
  }
}

final NotifierProvider<VigilanciaPc, int> vigilanciaPcProvider =
    NotifierProvider<VigilanciaPc, int>(VigilanciaPc.new);
