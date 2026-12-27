// Las cuentas del sintonizador, iguales a `sintonia.ts` de NB Sound en el PC:
// la banda de FM, sus marcas, en qué emisora cae una frecuencia y el giro de
// la perilla. Sin estado ni widgets.

/// La banda que se ve: las emisoras van de 88,1 a 107,9 en décimas impares.
const double minimoFm = 87.5;
const double maximoFm = 108.5;

/// El paso de los botones de afinar: un salto de la rejilla de FM.
const double pasoFm = 0.1;

/// Limpia a ±0,025 MHz (la tolerancia de un receptor); estática creciente
/// hasta el borde del canal y nada desde ±0,1 MHz, como la FM de verdad.
const double limpiaFm = 0.025;

/// Hasta dónde se oye una emisora (entre estática) a cada lado.
const double alcanceFm = 0.1;

/// Quieta a ±0,05 MHz de una emisora, la aguja cae en su centro.
const double imanFm = 0.05;

/// Lo que avanza la aguja por cada vuelta completa de la perilla.
const double mhzPorVuelta = 2;

/// Una frecuencia dentro de la banda, en centésimas: la sintonía es continua.
double ajustar(double mhz) =>
    (mhz.clamp(minimoFm, maximoFm) * 100).round() / 100;

/// Una distancia en kHz enteros (para que los bordes no dependan del redondeo).
int _khz(double mhz) => (mhz.abs() * 1000).round();

/// Si la aguja está dentro de la tolerancia del receptor.
bool enTolerancia(double dial, double mhz) => _khz(dial - mhz) <= _khz(imanFm);

/// Dónde cae una frecuencia en la escala, de 0 a 1.
double fraccion(double mhz) =>
    (ajustar(mhz) - minimoFm) / (maximoFm - minimoFm);

/// La emisora que se oye en [mhz], si hay alguna. El borde no cuenta: a
/// 0,1 MHz justos (la décima vecina) ya no se oye.
T? enSenal<T>(
  List<T> emisoras,
  double Function(T) dial,
  double mhz, {
  double alcance = alcanceFm,
}) {
  T? mejor;
  int distancia = _khz(alcance);
  for (final T e in emisoras) {
    final int d = _khz(dial(e) - mhz);
    if (d < distancia) {
      mejor = e;
      distancia = d;
    }
  }
  return mejor;
}

/// La emisora siguiente (`+1`) o anterior (`-1`) en la banda desde [mhz].
T? vecina<T>(
  List<T> emisoras,
  double Function(T) dial,
  double mhz,
  int sentido,
) {
  final List<T> orden = <T>[...emisoras]
    ..sort((T a, T b) => dial(a).compareTo(dial(b)));
  if (sentido > 0) {
    for (final T e in orden) {
      if (dial(e) > mhz + alcanceFm) {
        return e;
      }
    }
    return null;
  }
  for (final T e in orden.reversed) {
    if (dial(e) < mhz - alcanceFm) {
      return e;
    }
  }
  return null;
}

/// Una marca de la escala: cada megahercio es mayor y los pares llevan número.
typedef MarcaFm = ({double mhz, bool mayor, String? etiqueta});

/// Las marcas de la escala, cada 0,25 MHz.
List<MarcaFm> marcasFm() => <MarcaFm>[
  for (int c = (minimoFm * 4).ceil(); c <= (maximoFm * 4).floor(); c++)
    (mhz: c / 4, mayor: c % 4 == 0, etiqueta: c % 8 == 0 ? '${c ~/ 4}' : null),
];

/// El giro de la perilla para una frecuencia, en grados y sin tope.
double giro(double mhz) => (mhz - minimoFm) * 360 / mhzPorVuelta;

/// Lo que avanza la frecuencia al girar la perilla [grados].
double avance(double grados) => grados / 360 * mhzPorVuelta;

/// La señal en [mhz], de 0 (solo estática) a 1 (limpia): la de la emisora más
/// cercana, que se aclara al acercarse con una curva suave.
double senal(List<double> diales, double mhz) {
  double d = double.infinity;
  for (final double x in diales) {
    final double k = _khz(x - mhz) / 1000;
    if (k < d) {
      d = k;
    }
  }
  if (d <= limpiaFm) {
    return 1;
  }
  if (d >= alcanceFm) {
    return 0;
  }
  final double x = 1 - (d - limpiaFm) / (alcanceFm - limpiaFm);
  return x * x * (3 - 2 * x);
}
