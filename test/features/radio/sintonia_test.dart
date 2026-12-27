import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/features/radio/domain/sintonia.dart';

// Los mismos casos que `sintonia.test.ts` del PC: el teléfono sintoniza igual.
const List<double> _emisoras = <double>[98.5, 88.1, 101.3];
double _d(double x) => x;

void main() {
  test('ajusta en centésimas dentro de la banda: la sintonía es continua', () {
    expect(ajustar(98.463), 98.46);
    expect(ajustar(80), minimoFm);
    expect(ajustar(200), maximoFm);
  });

  test('una emisora se oye solo dentro de su canal', () {
    expect(enSenal(_emisoras, _d, 98.5), 98.5);
    expect(enSenal(_emisoras, _d, 98.55), 98.5);
    expect(enSenal(_emisoras, _d, 98.6), isNull);
    expect(enSenal(_emisoras, _d, 98.4), isNull);
    expect(enSenal(<double>[], _d, 98.5), isNull);
  });

  test('la aguja cae en el centro solo dentro de la tolerancia', () {
    expect(enTolerancia(98.5, 98.45), isTrue);
    expect(enTolerancia(98.5, 98.55), isTrue);
    expect(enTolerancia(98.5, 98.44), isFalse);
  });

  test('salta a la emisora vecina en cada sentido', () {
    expect(vecina(_emisoras, _d, 98.5, 1), 101.3);
    expect(vecina(_emisoras, _d, 98.5, -1), 88.1);
    expect(vecina(_emisoras, _d, 95, 1), 98.5);
    expect(vecina(_emisoras, _d, 101.3, 1), isNull);
    expect(vecina(_emisoras, _d, 88.1, -1), isNull);
  });

  test('la escala lleva números en los pares, de 88 a 108', () {
    final List<String?> n = marcasFm()
        .map((MarcaFm m) => m.etiqueta)
        .whereType<String>()
        .toList();
    expect(n.first, '88');
    expect(n.last, '108');
    expect(
      marcasFm().every((MarcaFm m) => m.mhz >= minimoFm && m.mhz <= maximoFm),
      isTrue,
    );
  });

  test('la perilla da vueltas completas y cada vuelta avanza poco', () {
    expect(giro(minimoFm), 0);
    expect(giro(minimoFm + mhzPorVuelta), 360);
    expect(avance(360), mhzPorVuelta);
    expect(giro(minimoFm + 2 * alcanceFm), closeTo(36, 1e-9));
    expect(fraccion(98), closeTo(0.5, 1e-9));
  });

  test('señal limpia en el centro, estática hasta el borde y nada fuera', () {
    expect(senal(_emisoras, 98.5), 1);
    expect(senal(_emisoras, 98.5 + limpiaFm), 1);
    expect(senal(_emisoras, 98.6), 0);
    expect(senal(_emisoras, 95), 0);
    expect(senal(<double>[], 98.5), 0);
    final double borde = senal(_emisoras, 98.58);
    final double medio = senal(_emisoras, 98.55);
    expect(medio, greaterThan(borde));
    expect(medio, lessThan(1));
    expect(borde, greaterThan(0));
  });
}
