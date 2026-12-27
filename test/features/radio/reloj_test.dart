import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/features/radio/domain/reloj.dart';

// Vectores calculados con la implementación del PC (`radio/reloj.rs`): si una
// de estas pruebas falla, el teléfono y el PC ya no oyen lo mismo.
List<PistaReloj> _pistas() => <PistaReloj>[
  for (int id = 1; id <= 25; id++) PistaReloj(id * 3 + 100, 120000 + id * 7013),
];

void main() {
  test('generador y semilla documentados', () {
    expect(splitmix64Desde(0), 0xE220A8397B1DCDAF);
    expect(semillaDe(''), 0xCBF29CE484222325);
    expect(semillaDe('a'), 0xAF63DC4C8601EC8C);
    expect(semillaDe('genero:salsa'), 7996847968904502193);
  });

  test('el orden de los ciclos coincide con el del PC', () {
    final Reloj r = Reloj.nuevo(semillaDe('genero:salsa'), _pistas())!;
    expect(r.ordenDelCiclo(0), <int>[
      7,
      5,
      4,
      13,
      19,
      21,
      23,
      24,
      9,
      18,
      11,
      3,
      17,
      0,
      1,
      6,
      10,
      2,
      16,
      14,
      15,
      8,
      12,
      22,
      20,
    ]);
    expect(r.ordenDelCiclo(1), <int>[
      12,
      11,
      19,
      14,
      7,
      6,
      5,
      10,
      1,
      16,
      24,
      9,
      22,
      17,
      21,
      4,
      8,
      20,
      0,
      13,
      18,
      15,
      3,
      2,
      23,
    ]);
    expect(r.ordenDelCiclo(2), <int>[
      17,
      2,
      20,
      1,
      16,
      5,
      6,
      15,
      8,
      4,
      14,
      24,
      7,
      0,
      12,
      3,
      21,
      11,
      19,
      9,
      13,
      18,
      22,
      23,
      10,
    ]);
  });

  test('lo que suena en cada instante coincide con el PC', () {
    final Reloj r = Reloj.nuevo(semillaDe('genero:salsa'), _pistas().reversed)!;
    void comprobar(int t, int id, int inicio, int dur, int dentro) {
      final ({Emision emision, int dentroMs}) e = r.en(t);
      expect(
        e.emision,
        Emision(pistaId: id, inicioMs: inicio, duracionMs: dur),
      );
      expect(e.dentroMs, dentro);
    }

    comprobar(1767225600000, 124, 1767225600000, 176104, 0);
    comprobar(1767225599990, 163, 1767225332727, 267273, 267263);
    comprobar(1800000000000, 109, 1799999937372, 141039, 62628);
    comprobar(1900123456789, 109, 1900123324175, 141039, 132614);
    comprobar(1766000000000, 127, 1765999876942, 183117, 123058);
    expect(r.siguientes(1800000000000, 3).map((Emision e) => e.pistaId), <int>[
      118,
      163,
      148,
    ]);
    expect(r.anteriores(1800000000000, 3).map((Emision e) => e.pistaId), <int>[
      112,
      175,
      127,
    ]);
  });

  test('siguientes y anteriores son contiguos y sin repetir seguidas', () {
    final Reloj r = Reloj.nuevo(5, _pistas())!;
    const int t = 1850000000000;
    final Emision actual = r.en(t).emision;
    final List<Emision> sig = r.siguientes(t, 60);
    expect(sig.first.inicioMs, actual.finMs);
    for (int i = 1; i < sig.length; i++) {
      expect(sig[i - 1].finMs, sig[i].inicioMs);
      expect(sig[i - 1].pistaId, isNot(sig[i].pistaId));
    }
    final List<Emision> ant = r.anteriores(t, 30);
    expect(ant.first.finMs, actual.inicioMs);
  });

  test('sin pistas no hay reloj', () {
    expect(Reloj.nuevo(1, const <PistaReloj>[]), isNull);
  });
}
