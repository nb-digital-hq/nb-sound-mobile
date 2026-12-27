import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `abrir` y Spotlight usan `nb-sound://<vista>/<id>` (contrato de integración de
/// la suite); la forma antigua sin prefijo sigue valiendo. La expresión se lee
/// del propio `SuitePuente.kt` para probar exactamente la que se compila.
void main() {
  final String fuente = File(
    'android/app/src/main/kotlin/com/nbsound/nb_sound_mobile/SuitePuente.kt',
  ).readAsStringSync();
  final RegExpMatch? m = RegExp(
    r'val RUTA_SUITE = Regex\("(.*)"\)',
  ).firstMatch(fuente);
  final RegExp ruta = RegExp(m!.group(1)!.replaceAll(r'\\', r'\'));

  ({String vista, String id})? leer(String r) {
    final RegExpMatch? x = ruta.firstMatch(r);
    return x == null ? null : (vista: x.group(1)!, id: x.group(2)!);
  }

  test('acepta el formato del contrato', () {
    expect(leer('nb-sound://pista/42'), (vista: 'pista', id: '42'));
    expect(leer('nb-sound://album/7'), (vista: 'album', id: '7'));
    expect(leer('nb-sound://playlist/-3'), (vista: 'playlist', id: '-3'));
  });

  test('mantiene la forma antigua por compatibilidad', () {
    expect(leer('pista/42'), (vista: 'pista', id: '42'));
  });

  test('rechaza otras apps, vistas o basura', () {
    expect(leer('nb-books://pista/42'), isNull);
    expect(leer('nb-sound://ajustes/1'), isNull);
    expect(leer('nb-sound://pista/42/x'), isNull);
    expect(leer('nb-sound://pista/abc'), isNull);
    expect(leer(' nb-sound://pista/1'), isNull);
  });

  test('Spotlight anuncia la acción con el prefijo del contrato', () {
    expect(fuente, contains('const val PREFIJO_ACCION = "nb-sound://"'));
    expect(fuente, contains(r'.put("accion", "${PREFIJO_ACCION}pista/'));
  });
}
