// Integración de NB Sound Mobile con NB Hub 1.1 (contrato
// `integracion-suite.md` de NB Hub). Todo es local: el teléfono no habla
// NB Mesh por su cuenta; publica su estado y acepta órdenes por el puente
// Android que lee NB Hub Mobile (`SuitePuente.kt`), y NB Hub Mobile lo lleva
// al PC con sus ámbitos.

import 'dart:convert';

/// Versión del contrato de la suite (`nb_suite::CONTRATO`).
const String contratoSuite = '1.1';

/// Identificador de la app en el tablero y en NB Mesh.
const String appSuite = 'nb.sound';

/// Ámbitos de NB Mesh que puede pedir NB Sound (`nb_suite::ambitos_de`).
const List<String> ambitosSuite = <String>[
  'nb.hub/mesh.presence',
  'nb.sound/playback.remote',
  'nb.sound/library.sync',
];

/// Acciones del tablero que NB Sound acepta (esquema `nb.sound`).
const List<String> accionesSuite = <String>[
  'alternar',
  'siguiente',
  'anterior',
  'buscar',
  'abrir',
];

/// Un módulo removible de la suite.
enum ModuloSuite {
  mesh,
  copias,
  modelos,
  continuidad;

  static ModuloSuite? desde(String s) {
    for (final ModuloSuite m in values) {
      if (m.name == s.trim()) {
        return m;
      }
    }
    return null;
  }
}

/// Error estable cuando una ruta de código pide un módulo que no se compiló.
const String codigoModuloAusente = 'SUITE_MODULE_ABSENT';

/// Los módulos de esta compilación. Se eligen al compilar con
/// `--dart-define=NB_SUITE_MODULOS=mesh,copias,...`; de fábrica, todos. Una
/// compilación sin un módulo no muestra ni ejecuta nada de él.
Set<ModuloSuite> modulosDe(String definicion) {
  if (definicion.trim().isEmpty) {
    return ModuloSuite.values.toSet();
  }
  if (definicion.trim() == 'ninguno') {
    return <ModuloSuite>{};
  }
  final Set<ModuloSuite> m = <ModuloSuite>{};
  for (final String parte in definicion.split(',')) {
    final ModuloSuite? x = ModuloSuite.desde(parte);
    if (x != null) {
      m.add(x);
    }
  }
  // Continuidad implica mesh, como en `nb-suite`.
  if (m.contains(ModuloSuite.continuidad)) {
    m.add(ModuloSuite.mesh);
  }
  return m;
}

final Set<ModuloSuite> modulosCompilados = modulosDe(
  const String.fromEnvironment('NB_SUITE_MODULOS'),
);

/// Excepción con [codigoModuloAusente].
class ModuloAusente implements Exception {
  const ModuloAusente(this.modulo);
  final ModuloSuite modulo;
  String get codigo => codigoModuloAusente;
  @override
  String toString() => '$codigoModuloAusente(${modulo.name})';
}

/// Lanza [ModuloAusente] si [modulo] no se compiló.
void requerirModulo(ModuloSuite modulo, {Set<ModuloSuite>? compilados}) {
  if (!(compilados ?? modulosCompilados).contains(modulo)) {
    throw ModuloAusente(modulo);
  }
}

/// La última copia, para el widget de copias del tablero.
class CopiaTablero {
  const CopiaTablero({required this.ultima, required this.frecuencia});

  /// Segundos UNIX.
  final int ultima;
  final String frecuencia;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'ultima': ultima,
    'frecuencia': frecuencia,
  };
}

/// La instantánea `nb.sound` del tablero, con el esquema del contrato:
/// `titulo`, `artista`, `reproduciendo`, `posicionMs`, `duracionMs`, `copia`.
/// Además, campos aditivos del teléfono: `destino` (`telefono` o `pc`) y
/// `radio` (emisora que suena).
Map<String, dynamic> instantaneaTablero({
  required int revision,
  required DateTime actualizado,
  String? titulo,
  String? artista,
  bool reproduciendo = false,
  int? posicionMs,
  int? duracionMs,
  CopiaTablero? copia,
  required bool destinoPc,
  String? radio,
  List<String> acciones = accionesSuite,
}) {
  final Map<String, dynamic> datos = <String, dynamic>{
    if (titulo != null && titulo.isNotEmpty) 'titulo': _corta(titulo, 300),
    if (artista != null && artista.isNotEmpty) 'artista': _corta(artista, 300),
    'reproduciendo': reproduciendo,
    if (posicionMs != null && posicionMs >= 0) 'posicionMs': posicionMs,
    if (duracionMs != null && duracionMs > 0) 'duracionMs': duracionMs,
    if (copia != null) 'copia': copia.toJson(),
    'destino': destinoPc ? 'pc' : 'telefono',
    if (radio != null && radio.isNotEmpty) 'radio': _corta(radio, 200),
  };
  return <String, dynamic>{
    'app': appSuite,
    'revision': revision,
    'actualizado': actualizado.toUtc().millisecondsSinceEpoch ~/ 1000,
    'datos': datos,
    'acciones': acciones,
  };
}

String _corta(String s, int tope) =>
    s.length <= tope ? s : s.substring(0, tope);

/// Tamaño máximo de una instantánea (64 KiB, como el buzón del PC).
const int maxBytesInstantanea = 64 * 1024;

/// Codifica la instantánea; `null` si supera el máximo.
String? codificarInstantanea(Map<String, dynamic> i) {
  final String json = jsonEncode(i);
  return utf8.encode(json).length <= maxBytesInstantanea ? json : null;
}

/// Una orden del tablero validada.
sealed class OrdenSuite {
  const OrdenSuite();
}

class OrdenAlternar extends OrdenSuite {
  const OrdenAlternar();
}

class OrdenSiguiente extends OrdenSuite {
  const OrdenSiguiente();
}

class OrdenAnterior extends OrdenSuite {
  const OrdenAnterior();
}

class OrdenBuscar extends OrdenSuite {
  const OrdenBuscar(this.ms);
  final int ms;
}

class OrdenAbrir extends OrdenSuite {
  const OrdenAbrir(this.ruta);
  final String? ruta;
}

/// Valida una orden: solo acciones anunciadas y con argumentos correctos.
OrdenSuite? validarOrden(
  String accion,
  Map<String, Object?> args, {
  List<String> anunciadas = accionesSuite,
}) {
  if (!anunciadas.contains(accion)) {
    return null;
  }
  switch (accion) {
    case 'alternar':
      return const OrdenAlternar();
    case 'siguiente':
      return const OrdenSiguiente();
    case 'anterior':
      return const OrdenAnterior();
    case 'buscar':
      final Object? ms = args['ms'];
      if (ms is int && ms >= 0 && ms < 24 * 3600 * 1000) {
        return OrdenBuscar(ms);
      }
      return null;
    case 'abrir':
      final Object? r = args['ruta'];
      return OrdenAbrir(r is String ? r : null);
  }
  return null;
}

/// Ruta interna de un resultado de Spotlight o de una orden `abrir`
/// (`/suite/pista/123`) → (tipo, id).
({String tipo, int id})? rutaSuite(String ruta) {
  final RegExpMatch? m = RegExp(
    r'^/suite/(pista|album|artista|playlist)/(-?\d{1,18})$',
  ).firstMatch(ruta);
  if (m == null) {
    return null;
  }
  return (tipo: m.group(1)!, id: int.parse(m.group(2)!));
}

/// Prefijo del QR único de NB Mesh.
const String prefijoMesh = 'nbmesh:v1:';

/// ¿Es [texto] un código de vínculo de NB Mesh 1.1 bien formado? Se comprueba
/// la forma (base64url con JSON de versión 1 y los campos del contrato); la
/// validación completa y el vínculo los hace NB Hub Mobile.
bool pareceInvitacionMesh(String texto) {
  final String uri = texto.trim();
  if (uri.length > 2048 || !uri.startsWith(prefijoMesh)) {
    return false;
  }
  try {
    final Object? json = jsonDecode(
      utf8.decode(
        base64Url.decode(
          base64Url.normalize(uri.substring(prefijoMesh.length)),
        ),
      ),
    );
    return json is Map<String, Object?> &&
        json['version'] == 1 &&
        json['id'] is String &&
        json['fingerprint'] is String &&
        json['address'] is String &&
        json['expires_at'] is int;
  } on FormatException {
    return false;
  }
}

/// ¿Es [texto] el enlace de invitados del Modo fiesta del PC (`/f/<token>`)?
/// Solo direcciones de red local con puerto.
Uri? enlaceFiesta(String texto) {
  final Uri? u = Uri.tryParse(texto.trim());
  if (u == null ||
      !(u.scheme == 'http' || u.scheme == 'https') ||
      u.pathSegments.length != 2 ||
      u.pathSegments.first != 'f' ||
      u.pathSegments.last.isEmpty ||
      u.pathSegments.last.length > 128) {
    return null;
  }
  final List<String> o = u.host.split('.');
  if (o.length != 4) {
    return null;
  }
  final List<int> n = <int>[for (final String x in o) int.tryParse(x) ?? -1];
  if (n.any((int x) => x < 0 || x > 255)) {
    return null;
  }
  final bool local =
      n[0] == 10 ||
      n[0] == 127 ||
      (n[0] == 172 && n[1] >= 16 && n[1] <= 31) ||
      (n[0] == 192 && n[1] == 168) ||
      (n[0] == 169 && n[1] == 254);
  return local ? u : null;
}
