import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/features/player/application/actuacion.dart';
import 'package:nb_sound_mobile/features/radio/domain/emisoras.dart';
import 'package:nb_sound_mobile/features/radio/domain/vivo.dart';

List<PistaCatalogo> _catalogo() => <PistaCatalogo>[
  for (int i = 1; i <= 25; i++)
    PistaCatalogo(id: i, duracionSeg: 180.5, genero: 'Salsa', anio: 1985),
  for (int i = 26; i <= 35; i++)
    PistaCatalogo(id: i, duracionSeg: 200, genero: 'Rock', anio: 1999),
];

void main() {
  group('emisoras propias', () {
    test('solo aparecen grupos con 20 canciones o más', () {
      final List<EmisoraPropia> e = calcularEmisoras(
        catalogo: _catalogo(),
        favoritas: <int>{},
      );
      final Set<String> claves = e.map((EmisoraPropia x) => x.clave).toSet();
      expect(claves, contains('genero:salsa'));
      expect(claves, contains('epoca:1980'));
      expect(claves, isNot(contains('genero:rock')));
    });

    test('es determinista y ordenada por dial dentro de 88.1–107.9', () {
      final List<EmisoraPropia> a = calcularEmisoras(
        catalogo: _catalogo(),
        favoritas: <int>{},
      );
      final List<EmisoraPropia> b = calcularEmisoras(
        catalogo: _catalogo().reversed.toList(),
        favoritas: <int>{},
      );
      expect(
        a.map((EmisoraPropia x) => '${x.clave}@${x.dial}'),
        b.map((EmisoraPropia x) => '${x.clave}@${x.dial}'),
      );
      for (int i = 0; i < a.length; i++) {
        expect(a[i].dial, inInclusiveRange(88.1, 107.9));
        // Décima impar, como las emisoras de la FM en América.
        expect((a[i].dial * 10).round() % 2, 1);
        if (i > 0) {
          expect(a[i].dial, greaterThan(a[i - 1].dial));
        }
      }
    });

    test('duración en ms como el PC (truncada)', () {
      expect(
        const PistaCatalogo(id: 1, duracionSeg: 180.5559).duracionMs,
        180555,
      );
      expect(dialDe(0), 88.1);
      expect(dialDe(canalesFm - 1), 107.9);
    });

    test('el dial sigue las reglas de la FM del PC', () {
      // Mismas cuentas que `elegir_dial` del PC: separación de 0,6 MHz y sin
      // la frecuencia imagen (10,6 / 10,8 MHz) mientras quepa.
      final List<double> diales = <double>[];
      for (int i = 0; i < 20; i++) {
        diales.add(elegirDial('genero:prueba$i', diales)!);
      }
      for (int i = 0; i < diales.length; i++) {
        for (int j = i + 1; j < diales.length; j++) {
          final int d = (canalDe(diales[i]) - canalDe(diales[j])).abs();
          expect(d, greaterThanOrEqualTo(3));
          expect(d == 53 || d == 54, isFalse);
        }
      }
      // Con la banda llena baja a 0,4 MHz antes que no poder crear una.
      final List<double> llena = <double>[
        for (int k = 0; k < canalesFm; k += 3) dialDe(k),
      ];
      final double? otra = elegirDial('genero:otra', llena);
      expect(otra, isNotNull);
      expect(canalDe(dialDe(41)), 41);
      expect(canalDe(98.5), 52);
      // Valores de referencia calculados con las cuentas del PC (FNV-1a de la
      // clave): el teléfono pone cada emisora en la misma frecuencia.
      final List<double> pc = <double>[];
      for (int i = 0; i < 6; i++) {
        pc.add(elegirDial('perfil:$i', pc)!);
      }
      expect(pc, <double>[93.1, 90.9, 88.7, 106.5, 101.9, 99.7]);
      expect(canalDe(87.9), -1);
    });
  });

  group('radio en vivo', () {
    test('banda y frecuencia por el nombre', () {
      expect(bandaDe('Radio Uno 98,5 FM', '').frecuencia, 98.5);
      expect(bandaDe('Onda 1010 AM', '').banda, Banda.am);
      expect(bandaDe('Lofi Beats', 'chill').banda, Banda.web);
    });

    test('solo audio cifrado y sin listas de reproducción', () {
      expect(urlDeAudioValida('https://a.example/stream'), isTrue);
      expect(urlDeAudioValida('http://a.example/stream'), isFalse);
      expect(urlDeAudioValida('https://a.example/lista.m3u'), isFalse);
    });

    test('interpreta el directorio y descarta lo inservible', () {
      final List<EmisoraVivo> l = interpretarDirectorio(
        '[{"stationuuid":"u1","name":"Uno FM 101.1","url_resolved":"https://x.example/s","tags":"pop","lastcheckok":1},'
        '{"stationuuid":"u2","name":"Dos","url_resolved":"http://y.example/s","lastcheckok":1}]',
      );
      expect(l.length, 1);
      expect(l.single.uuid, 'u1');
      expect(() => interpretarDirectorio('{}'), throwsFormatException);
    });

    test('ids de reproducción en vivo no chocan con pistas', () {
      final int id = idDeReproduccionVivo('u1');
      expect(esIdVivo(id), isTrue);
      expect(esIdVivo(-5), isFalse);
      expect(idDeReproduccionVivo('u1'), id);
      // No se confunde con una actuación del DJ Privado, ni al revés.
      expect(esActuacion(id), isFalse);
      expect(esIdVivo(idActuacion(1)), isFalse);
      expect(esActuacion(idActuacion(1)), isTrue);
      expect(esIdVivo(idDeReproduccionVivo('ffffffff-ffff')), isTrue);
    });
  });
}
