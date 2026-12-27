import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/features/suite/domain/contrato_suite.dart';
import 'package:nb_sound_mobile/features/suite/domain/copias.dart';

void main() {
  group('módulos removibles', () {
    test('vacío = todos; ninguno = ninguno; continuidad implica mesh', () {
      expect(modulosDe(''), ModuloSuite.values.toSet());
      expect(modulosDe('ninguno'), isEmpty);
      expect(
        modulosDe('continuidad'),
        containsAll(<ModuloSuite>[ModuloSuite.continuidad, ModuloSuite.mesh]),
      );
    });

    test('un módulo ausente responde con el código del contrato', () {
      expect(
        () => requerirModulo(ModuloSuite.copias, compilados: <ModuloSuite>{}),
        throwsA(
          isA<ModuloAusente>().having(
            (ModuloAusente e) => e.toString(),
            'codigo',
            contains(codigoModuloAusente),
          ),
        ),
      );
    });
  });

  group('órdenes y rutas', () {
    test('solo acciones anunciadas con argumentos válidos', () {
      expect(
        validarOrden('alternar', <String, Object?>{}),
        isA<OrdenAlternar>(),
      );
      expect(
        validarOrden('buscar', <String, Object?>{'ms': 1000}),
        isA<OrdenBuscar>(),
      );
      expect(validarOrden('buscar', <String, Object?>{'ms': -1}), isNull);
      expect(validarOrden('borrar_todo', <String, Object?>{}), isNull);
    });

    test('rutas de Spotlight', () {
      expect(rutaSuite('/suite/pista/7'), (tipo: 'pista', id: 7));
      expect(rutaSuite('/suite/otro/7'), isNull);
    });
  });

  group('QR', () {
    test('invitación NB Mesh 1.1', () {
      final String cuerpo = base64Url.encode(
        utf8.encode(
          jsonEncode(<String, Object>{
            'version': 1,
            'id': 'a',
            'fingerprint': 'f',
            'address': '192.168.1.2:47000',
            'expires_at': 1,
          }),
        ),
      );
      expect(pareceInvitacionMesh('$prefijoMesh$cuerpo'), isTrue);
      expect(pareceInvitacionMesh('${prefijoMesh}xx'), isFalse);
      expect(pareceInvitacionMesh('nbsound://pair'), isFalse);
    });

    test('enlace del Modo fiesta solo de red local', () {
      expect(enlaceFiesta('http://192.168.1.20:47321/f/abc'), isNotNull);
      expect(enlaceFiesta('http://8.8.8.8:47321/f/abc'), isNull);
      expect(enlaceFiesta('http://192.168.1.20:47321/x/abc'), isNull);
    });
  });

  group('copias', () {
    test('nombre, fecha y rotación', () {
      final DateTime t = DateTime.utc(2026, 12, 21, 8, 5, 3);
      final String n = nombreCopia(appSuite, t);
      expect(n, 'nb.sound-20261221T080503Z.nbexport');
      expect(fechaDeCopia(appSuite, n), t);
      final List<String> todas = <String>[
        for (int d = 1; d <= 6; d++)
          nombreCopia(appSuite, t.add(Duration(days: d))),
      ];
      expect(sobrantes(appSuite, todas, 4).length, 2);
    });

    test('frecuencia', () {
      const PoliticaCopias p = PoliticaCopias();
      final DateTime t = DateTime.utc(2026, 1, 1);
      expect(p.toca(null, t), isTrue);
      expect(p.toca(t, t.add(const Duration(days: 6))), isFalse);
      expect(p.toca(t, t.add(const Duration(days: 7))), isTrue);
      expect(
        const PoliticaCopias(frecuencia: FrecuenciaCopia.nunca).toca(null, t),
        isFalse,
      );
    });
  });
}
