import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nb_sound_mobile/core/router/app_router.dart';

void main() {
  test('solo MainActivity traduce los enlaces, no Flutter', () {
    // En el manifiesto no basta: la app se abre por el alias de su icono.
    final String actividad = File(
      'android/app/src/main/kotlin/com/nbsound/nb_sound_mobile/MainActivity.kt',
    ).readAsStringSync();
    expect(
      actividad,
      contains('override fun shouldHandleDeeplinking(): Boolean = false'),
    );
  });

  test('el enlace de la fiesta tiene ruta y uno desconocido no', () {
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    final GoRouter router = c.read(appRouterProvider);
    bool existe(String ruta) =>
        !router.configuration.findMatch(Uri.parse(ruta)).isError;
    expect(
      existe('/fiesta?u=http%3A%2F%2F192.168.1.2%2Ff%2Fabc&v=letra'),
      isTrue,
    );
    expect(existe('nbsound://fiesta/?url=x'), isFalse);
  });
}
