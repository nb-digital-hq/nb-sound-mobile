// El reloj virtual de las emisoras propias, réplica bit a bit del de NB Sound
// en el PC (ADR-021 del escritorio, `radio/reloj.rs`). Una emisora no tiene
// cola: su programación es una función pura de (semilla, pistas, hora UTC).
// Con la misma biblioteca, el teléfono y el PC calculan la misma canción y el
// mismo segundo sin hablar entre sí.
//
// Algoritmo (no cambiar sin cambiar el del PC y los vectores de las pruebas):
// 1. Pistas ordenadas por id y sin repetir; duración mínima de 1 s.
// 2. Milisegundos desde 2026-01-01T00:00Z; un ciclo dura la suma de duraciones.
// 3. Orden del ciclo k: Fisher–Yates con SplitMix64 sembrado con
//    mezclar(semilla, k); si empezaría con la última del ciclo anterior, se
//    intercambian las dos primeras.
// 4. Dentro del ciclo se recorren las duraciones hasta caer en el instante.
//
// Dart usa enteros de 64 bits con desbordamiento modular, igual que los
// `wrapping_*` de Rust; los desplazamientos sin signo usan `>>>`.

/// 2026-01-01T00:00:00Z en milisegundos Unix.
const int epocaRadioMs = 1767225600000;

const int _duracionMinimaMs = 1000;

/// Una pista de la emisora con su duración.
class PistaReloj {
  const PistaReloj(this.id, this.duracionMs);
  final int id;
  final int duracionMs;
}

/// Lo que suena (o sonó, o sonará) en un instante.
class Emision {
  const Emision({
    required this.pistaId,
    required this.inicioMs,
    required this.duracionMs,
  });
  final int pistaId;

  /// Cuándo empezó, en milisegundos Unix.
  final int inicioMs;
  final int duracionMs;

  int get finMs => inicioMs + duracionMs;

  @override
  bool operator ==(Object other) =>
      other is Emision &&
      other.pistaId == pistaId &&
      other.inicioMs == inicioMs &&
      other.duracionMs == duracionMs;

  @override
  int get hashCode => Object.hash(pistaId, inicioMs, duracionMs);
}

/// Estado mutable de SplitMix64.
class _Estado {
  _Estado(this.v);
  int v;
}

/// SplitMix64: un paso.
int _splitmix64(_Estado e) {
  e.v = e.v + 0x9E3779B97F4A7C15;
  int z = e.v;
  z = (z ^ (z >>> 30)) * 0xBF58476D1CE4E5B9;
  z = (z ^ (z >>> 27)) * 0x94D049BB133111EB;
  return z ^ (z >>> 31);
}

/// Un paso de SplitMix64 desde un valor, para las pruebas de referencia.
int splitmix64Desde(int estado) => _splitmix64(_Estado(estado));

/// La semilla del ciclo [ciclo] de una emisora.
int mezclar(int semilla, int ciclo) =>
    _splitmix64(_Estado(semilla ^ (ciclo * 0xD1B54A32D192ED03)));

/// La parte alta (64 bits) del producto sin signo de [a] por [b].
int _mulAlto(int a, int b) {
  const int m32 = 0xFFFFFFFF;
  final int aLo = a & m32;
  final int aHi = a >>> 32;
  final int bLo = b & m32;
  final int bHi = b >>> 32;
  final int loLo = aLo * bLo;
  final int hiLo = aHi * bLo;
  final int loHi = aLo * bHi;
  final int hiHi = aHi * bHi;
  final int medio = (loLo >>> 32) + (hiLo & m32) + (loHi & m32);
  return hiHi + (hiLo >>> 32) + (loHi >>> 32) + (medio >>> 32);
}

/// Un entero uniforme en `0..n` (método de Lemire sin rechazo).
int _porDebajo(_Estado e, int n) => _mulAlto(_splitmix64(e), n);

/// FNV-1a de 64 bits sobre los bytes UTF-8 de [texto]: la semilla de una
/// emisora sale de su clave.
int semillaDe(String texto) {
  int h = 0xCBF29CE484222325;
  for (final int b in _utf8(texto)) {
    h ^= b;
    h = h * 0x100000001B3;
  }
  return h;
}

List<int> _utf8(String s) {
  final List<int> out = <int>[];
  for (final int r in s.runes) {
    if (r < 0x80) {
      out.add(r);
    } else if (r < 0x800) {
      out
        ..add(0xC0 | (r >> 6))
        ..add(0x80 | (r & 0x3F));
    } else if (r < 0x10000) {
      out
        ..add(0xE0 | (r >> 12))
        ..add(0x80 | ((r >> 6) & 0x3F))
        ..add(0x80 | (r & 0x3F));
    } else {
      out
        ..add(0xF0 | (r >> 18))
        ..add(0x80 | ((r >> 12) & 0x3F))
        ..add(0x80 | ((r >> 6) & 0x3F))
        ..add(0x80 | (r & 0x3F));
    }
  }
  return out;
}

/// El reloj de una emisora.
class Reloj {
  Reloj._(this.semilla, this.pistas, this.totalMs);

  /// `null` si no hay pistas.
  static Reloj? nuevo(int semilla, Iterable<PistaReloj> entrada) {
    final List<PistaReloj> ordenadas = entrada.toList()
      ..sort((PistaReloj a, PistaReloj b) => a.id.compareTo(b.id));
    final List<PistaReloj> pistas = <PistaReloj>[];
    for (final PistaReloj p in ordenadas) {
      if (pistas.isNotEmpty && pistas.last.id == p.id) {
        continue;
      }
      pistas.add(
        PistaReloj(
          p.id,
          p.duracionMs < _duracionMinimaMs ? _duracionMinimaMs : p.duracionMs,
        ),
      );
    }
    final int total = pistas.fold<int>(
      0,
      (int a, PistaReloj p) => a + p.duracionMs,
    );
    return total > 0 ? Reloj._(semilla, pistas, total) : null;
  }

  final int semilla;
  final List<PistaReloj> pistas;
  final int totalMs;

  int get cantidad => pistas.length;

  List<int> _permutacion(int ciclo) {
    final List<int> orden = List<int>.generate(pistas.length, (int i) => i);
    final _Estado e = _Estado(mezclar(semilla, ciclo));
    for (int i = orden.length - 1; i >= 1; i--) {
      final int j = _porDebajo(e, i + 1);
      final int t = orden[i];
      orden[i] = orden[j];
      orden[j] = t;
    }
    return orden;
  }

  /// El orden de las pistas (índices en [pistas]) en el ciclo [ciclo].
  List<int> ordenDelCiclo(int ciclo) {
    final List<int> orden = _permutacion(ciclo);
    if (ciclo > 0 && orden.length > 1) {
      final int ultimaAnterior = _permutacion(ciclo - 1).last;
      if (orden[0] == ultimaAnterior) {
        final int t = orden[0];
        orden[0] = orden[1];
        orden[1] = t;
      }
    }
    return orden;
  }

  /// Lo que suena en [ahoraMs] (Unix) y cuántos ms lleva sonando.
  ({Emision emision, int dentroMs}) en(int ahoraMs) {
    final int t = ahoraMs - epocaRadioMs;
    // División euclídea: el ciclo de un instante anterior a la época es negativo.
    int ciclo = t ~/ totalMs;
    int dentro = t - ciclo * totalMs;
    if (dentro < 0) {
      ciclo -= 1;
      dentro += totalMs;
    }
    final int inicioCiclo = epocaRadioMs + ciclo * totalMs;
    // Rust convierte el ciclo negativo a u64 con `unwrap_or(0)`: ciclo 0.
    final List<int> orden = ordenDelCiclo(ciclo < 0 ? 0 : ciclo);
    int inicio = inicioCiclo;
    for (final int i in orden) {
      final PistaReloj p = pistas[i];
      if (dentro < p.duracionMs) {
        return (
          emision: Emision(
            pistaId: p.id,
            inicioMs: inicio,
            duracionMs: p.duracionMs,
          ),
          dentroMs: dentro,
        );
      }
      dentro -= p.duracionMs;
      inicio += p.duracionMs;
    }
    final PistaReloj p = pistas[orden[0]];
    return (
      emision: Emision(
        pistaId: p.id,
        inicioMs: inicioCiclo,
        duracionMs: p.duracionMs,
      ),
      dentroMs: 0,
    );
  }

  /// Las [n] emisiones que siguen a la que suena en [ahoraMs].
  List<Emision> siguientes(int ahoraMs, int n) {
    final List<Emision> v = <Emision>[];
    Emision actual = en(ahoraMs).emision;
    for (int i = 0; i < n; i++) {
      final Emision sig = en(actual.finMs).emision;
      v.add(sig);
      actual = sig;
    }
    return v;
  }

  /// Las [n] emisiones anteriores, de la más reciente a la más antigua:
  /// «¿Qué acaba de sonar?».
  List<Emision> anteriores(int ahoraMs, int n) {
    final List<Emision> v = <Emision>[];
    Emision actual = en(ahoraMs).emision;
    for (int i = 0; i < n; i++) {
      final Emision prev = en(actual.inicioMs - 1).emision;
      v.add(prev);
      actual = prev;
    }
    return v;
  }
}
