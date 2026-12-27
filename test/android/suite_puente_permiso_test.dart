import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Android no aplica `android:permission` del proveedor a `ContentResolver.call`:
/// el proveedor `.suite` debe comprobar el permiso de firma dentro de `call` y
/// `openFile` antes de hacer nada.

/// Certificados de la suite que debe admitir el permiso (`knownSigner`, Android 12+):
/// sin uno de ellos, esa app deja de poder usar el puente.
const List<String> _certificadosSuite = <String>[
  '73F3B266F08C764B53A8D27AE4369B459EB46EC1F5D0A9B819DB955C08157022', // NB Books Mobile
  'E47636C46A09684E6BDD78FC1DC7B23D3EFBEC462678C94122BE6D759DD84D50', // NB Hub Mobile
  '2AB8EB929D00EAD33DB853656A180FDF283361897AC99C9AC3D0EDF83F5ADBF0', // NB SelfCare Mobile
  '00590F1020E1E91C3374E3D22211D2480D7332F5F82901AC0E5FBD19493BF72D', // NB Sound Mobile
  'A52C3F4DBB96AABD3D7EA0BE6944B3DE7FCAC85268D1733D26522E25B3F5ABD6', // NB Capital Mobile
  '087D235805BA1A05EF7189E78D81D2621577DA65C360A438AECD52817D80CD57', // NB Vault Mobile
  '029A1D970C145A622AFA61DD0BE130BD4DEF90F001EC4ECE52BF0B933A74E650', // NB Memory Mobile
];

void main() {
  final String fuente = File(
    'android/app/src/main/kotlin/com/nbsound/nb_sound_mobile/SuitePuente.kt',
  ).readAsStringSync();

  String cuerpo(String firma) {
    final int i = fuente.indexOf(firma);
    expect(i, isNonNegative, reason: firma);
    return fuente.substring(i, fuente.indexOf('\n    }', i));
  }

  test('call rechaza con SUITE_FORBIDDEN antes de despachar', () {
    final String c = cuerpo('override fun call(');
    final int guarda = c.indexOf(
      'if (!permitido(c)) return error("SUITE_FORBIDDEN")',
    );
    expect(guarda, isNonNegative);
    expect(guarda, lessThan(c.indexOf('when (method)')));
  });

  test('openFile rechaza antes de abrir nada', () {
    final String c = cuerpo('override fun openFile(');
    final int guarda = c.indexOf('if (!permitido(c)) throw SecurityException');
    expect(guarda, isNonNegative);
    expect(guarda, lessThan(c.indexOf('pathSegments')));
  });

  test('el permiso comprobado es el de firma declarado en el manifiesto', () {
    expect(
      fuente,
      contains(
        'checkCallingOrSelfPermission(PERMISO_SUITE) == PackageManager.PERMISSION_GRANTED',
      ),
    );
    const String permiso = 'com.nbsound.nb_sound_mobile.permission.SUITE';
    expect(fuente, contains('PERMISO_SUITE = "$permiso"'));
    final String manifiesto = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(
      RegExp(
        'android:name="$permiso"[^>]*android:protectionLevel="signature\\|knownSigner"'
        '[^>]*android:knownCerts="@array/nb_suite_certs"',
      ).hasMatch(manifiesto.replaceAll('\n', ' ')),
      isTrue,
    );
  });

  test(
    'el permiso admite los certificados de todas las apps móviles de la suite',
    () {
      final String certs = File(
        'android/app/src/main/res/values/nb_suite_certs.xml',
      ).readAsStringSync();
      for (final String c in _certificadosSuite) {
        expect(certs, contains('<item>$c</item>'));
      }
    },
  );
}
