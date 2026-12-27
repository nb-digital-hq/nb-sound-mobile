import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/features/fiesta/application/fiesta_controller.dart';
import 'package:nb_sound_mobile/features/fiesta/domain/sala.dart';
import 'package:nb_sound_mobile/features/fiesta/presentation/fiesta_screen.dart';
import 'package:nb_sound_mobile/features/suite/domain/contrato_suite.dart';

// Respuestas con la forma exacta que sirve `fiesta_sala.rs` en NB Sound del PC.
void main() {
  group('sala de la fiesta', () {
    test('lee la sala del PC y encuentra quién canta', () {
      final SalaFiesta s = SalaFiesta.deJson(<String, Object?>{
        'turnos': <Object?>[
          <String, Object?>{
            'id': 7,
            'pistaId': 42,
            'titulo': 'Canción',
            'artista': 'Grupo',
            'cantantes': <Object?>[
              <String, Object?>{'alias': 'Ana', 'color': 3},
              <String, Object?>{'alias': 'Leo', 'color': 9},
            ],
            'estado': 'cantando',
            'aplausos': <Object?>[4, 6],
          },
          <String, Object?>{'id': 8, 'pistaId': 50, 'estado': 'espera'},
        ],
        'miColor': 5,
        'miTurno': 1,
        'yoCanto': false,
        'reacciones': <Object?>[1, 2, 3, 4],
        'pistaId': 42,
        'posicionSeg': 12.5,
        'sonando': true,
        'radio': <String, Object?>{'emisora': 'Rock', 'tituloVivo': ''},
      });
      expect(s.turnos, hasLength(2));
      expect(s.cantando?.id, 7);
      expect(s.cantando?.cantantes.map((CantanteFiesta c) => c.color), <int>[
        3,
        9,
      ]);
      expect(s.cantando?.aplausos, <int>[4, 6]);
      expect(s.turnos[1].estado, EstadoTurnoFiesta.espera);
      expect(s.miTurno, 1);
      expect(s.reacciones, <int>[1, 2, 3, 4]);
      expect(s.posicionSeg, 12.5);
      expect(s.emisora, 'Rock');
      expect(s.tituloVivo, isNull, reason: 'un texto vacío es "sin título"');
    });

    test('tolera campos ausentes o de otro tipo sin fallar', () {
      final SalaFiesta s = SalaFiesta.deJson(<String, Object?>{
        'turnos': 'no es una lista',
        'reacciones': <Object?>[9],
        'miColor': 'x',
      });
      expect(s.turnos, isEmpty);
      expect(s.reacciones, <int>[9, 0, 0, 0]);
      expect(s.miColor, 0);
      expect(s.cantando, isNull);
    });

    test('la letra sabe qué línea toca y de quién es', () {
      final LetraFiesta l = LetraFiesta.deJson(<String, Object?>{
        'lineas': <Object?>[
          <String, Object?>{
            'inicioMs': 1000,
            'palabras': <Object?>[
              <String, Object?>{'texto': 'Hola', 'inicioMs': 1000},
            ],
          },
          <String, Object?>{'inicioMs': 3000, 'palabras': <Object?>[]},
          <String, Object?>{'inicioMs': 5000, 'palabras': <Object?>[]},
        ],
        'reparto': <Object?>[0, 1, 2],
        'colores': <Object?>[3, 9],
      });
      expect(l.lineaEn(500), -1);
      expect(l.lineaEn(1000), 0);
      expect(l.lineaEn(4999), 1);
      expect(l.lineaEn(9000), 2);
      expect(l.coloresDe(0), <int>[3]);
      expect(l.coloresDe(1), <int>[9]);
      expect(l.coloresDe(2), <int>[3, 9], reason: '2 = las dos voces');
      expect(const LetraFiesta().coloresDe(0), isEmpty);
    });

    test('A ciegas ordena los indicios como la página del PC', () {
      final CiegasFiesta c = CiegasFiesta.deJson(<String, Object?>{
        'activa': true,
        'indice': 2,
        'total': 10,
        'reto': <String, Object?>{
          'estado': 'jugando',
          'artista': 'Grupo',
          'album': null,
          'indicios': <Object?>[
            <String, Object?>{'valor': '1998'},
            <String, Object?>{'valor': ''},
          ],
          'titulo': 'Canción',
        },
        'marcador': <Object?>[
          <String, Object?>{'alias': 'Ana', 'color': 3, 'puntos': 2},
        ],
      });
      expect(c.activa, isTrue);
      expect(c.indicios, <String>['Grupo', '1998', 'Canción']);
      expect(c.marcador.single.puntos, 2);
    });
  });

  group('unirse', () {
    test('solo acepta enlaces de invitados de la red local', () {
      expect(enlaceFiesta('http://192.168.1.20:7878/f/abc'), isNotNull);
      expect(enlaceFiesta(' http://10.0.0.5:7878/f/abc#letra '), isNotNull);
      expect(enlaceFiesta('http://8.8.8.8:7878/f/abc'), isNull);
      expect(enlaceFiesta('http://fiesta.example.com/f/abc'), isNull);
      expect(enlaceFiesta('http://192.168.1.20:7878/otra/abc'), isNull);
      expect(enlaceFiesta('ftp://192.168.1.20/f/abc'), isNull);
    });

    test('cada invitado nuevo es un identificador de 16 hexadecimales', () {
      final String a = nuevoInvitado();
      expect(a, matches(RegExp(r'^[0-9a-f]{16}$')));
      expect(nuevoInvitado(), isNot(a));
    });

    test('las pestañas de la página web abren la misma vista nativa', () {
      expect(vistaDeLaWeb('pedir'), VistaFiesta.pedir);
      expect(vistaDeLaWeb('karaoke'), VistaFiesta.karaoke);
      expect(vistaDeLaWeb('letra'), VistaFiesta.letra);
      expect(vistaDeLaWeb('juego'), VistaFiesta.ciegas);
      expect(vistaDeLaWeb('otra'), isNull);
      expect(vistaDeLaWeb(null), isNull);
    });
  });
}
