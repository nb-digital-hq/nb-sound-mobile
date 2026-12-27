// Copias automáticas de lo que solo existe en el teléfono, con la misma
// política que `nb_backup::automatico` de NB Hub (frecuencia, nombre con fecha
// UTC y rotación). El catálogo del PC no entra: es del PC (ADR-002) y se
// recupera sincronizando. Lo que sí entra: playlists del teléfono, ajustes de
// la radio y preferencias.
//
// El archivo es una exportación `user_export` en JSON. El cifrado con la Llave
// Soberana es de NB Hub: cuando NB Hub Mobile hace el relevo de copias
// (`nb.hub/backup.relay`) lee el archivo por el puente local y lo guarda ya
// cifrado como `.nbbackup`.

/// Frecuencias admitidas (las del contrato de NB Hub).
enum FrecuenciaCopia {
  diaria(Duration(days: 1)),
  semanal(Duration(days: 7)),
  mensual(Duration(days: 30)),
  nunca(Duration.zero);

  const FrecuenciaCopia(this.intervalo);
  final Duration intervalo;

  static FrecuenciaCopia desde(String? s) => values.firstWhere(
    (FrecuenciaCopia f) => f.name == s,
    orElse: () => FrecuenciaCopia.semanal,
  );
}

/// Política de copias automáticas.
class PoliticaCopias {
  const PoliticaCopias({
    this.frecuencia = FrecuenciaCopia.semanal,
    this.conservar = 4,
  });

  final FrecuenciaCopia frecuencia;

  /// Cuántas copias se guardan como mucho (1 a 30).
  final int conservar;

  /// ¿Toca hacer una copia? Sin copia previa, sí (salvo "nunca").
  bool toca(DateTime? ultima, DateTime ahora) {
    if (frecuencia == FrecuenciaCopia.nunca) {
      return false;
    }
    if (ultima == null) {
      return true;
    }
    return !ahora.toUtc().isBefore(ultima.toUtc().add(frecuencia.intervalo));
  }
}

/// Extensión de las exportaciones del teléfono.
const String extensionCopia = 'nbexport';

String _dos(int n) => n.toString().padLeft(2, '0');

/// `<app>-AAAAMMDDTHHMMSSZ.nbexport`, en UTC.
String nombreCopia(String app, DateTime ahora) {
  final DateTime u = ahora.toUtc();
  return '$app-${u.year.toString().padLeft(4, '0')}${_dos(u.month)}${_dos(u.day)}'
      'T${_dos(u.hour)}${_dos(u.minute)}${_dos(u.second)}Z.$extensionCopia';
}

final RegExp _patron = RegExp(
  r'^([a-z.]+)-(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z\.nbexport$',
);

/// La fecha de una copia por su nombre; `null` si no es de [app].
DateTime? fechaDeCopia(String app, String nombre) {
  final RegExpMatch? m = _patron.firstMatch(nombre);
  if (m == null || m.group(1) != app) {
    return null;
  }
  int g(int i) => int.parse(m.group(i)!);
  return DateTime.utc(g(2), g(3), g(4), g(5), g(6), g(7));
}

/// Qué nombres sobran tras rotar: se conservan las [conservar] más recientes
/// de [app]; los nombres ajenos no se tocan.
List<String> sobrantes(String app, Iterable<String> nombres, int conservar) {
  final List<String> propias =
      nombres.where((String n) => fechaDeCopia(app, n) != null).toList()
        ..sort();
  final int quedan = conservar.clamp(1, 30);
  if (propias.length <= quedan) {
    return const <String>[];
  }
  return propias.sublist(0, propias.length - quedan);
}

/// Versión del formato de exportación del teléfono.
const int versionExportacion = 1;
