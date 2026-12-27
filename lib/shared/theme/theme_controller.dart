import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/di/providers.dart';
import 'nb_estilo.dart';
import 'nb_theme.dart';

/// Clave de persistencia del tema en la kv de estado (SyncEstado).
const String kTemaPrefKey = 'tema';

/// Clave de tema inicial cargada desde disco. Se sobreescribe en `main()` tras
/// leer la preferencia persistida; por defecto, el primer tema del catálogo.
final Provider<String> initialThemeProvider = Provider<String>(
  (Ref ref) => kNbThemes.first.key,
);

/// Tema activo de la app (por clave). Arranca desde [initialThemeProvider]
/// (preferencia persistida) y guarda cada cambio en la BD para sobrevivir
/// reinicios. La clave es estable (espejo del PC), así que admite los 63 temas.
class ThemeController extends Notifier<String> {
  @override
  String build() => ref.read(initialThemeProvider);

  /// Fija un tema concreto (por clave) y lo persiste.
  void select(String key) {
    state = key;
    ref.read(syncStateDaoProvider).setValor(kTemaPrefKey, key);
  }
}

/// Provider del tema activo (clave).
final NotifierProvider<ThemeController, String> themeControllerProvider =
    NotifierProvider<ThemeController, String>(ThemeController.new);

/// Clave de persistencia del lenguaje de diseño (mismo valor que el escritorio).
const String kLenguajePrefKey = 'lenguaje_diseno';

/// Lenguaje leído de disco en `main()`, para que el primer fotograma ya salga
/// con la geometría elegida (sin parpadeo del predeterminado).
final Provider<NbLenguaje> initialLenguajeProvider = Provider<NbLenguaje>(
  (Ref ref) => NbLenguaje.tonal,
);

/// Lenguaje de diseño activo: Tonal, Suave o Nítido. Se guarda al instante.
class LenguajeController extends Notifier<NbLenguaje> {
  @override
  NbLenguaje build() => ref.read(initialLenguajeProvider);

  void elegir(NbLenguaje l) {
    state = l;
    ref.read(syncStateDaoProvider).setValor(kLenguajePrefKey, l.id);
  }
}

final NotifierProvider<LenguajeController, NbLenguaje> lenguajeProvider =
    NotifierProvider<LenguajeController, NbLenguaje>(LenguajeController.new);
