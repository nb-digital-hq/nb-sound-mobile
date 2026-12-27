// Las emisoras propias del teléfono, con las mismas reglas que el PC
// (`radio/emisoras.rs` del escritorio): misma clave, misma semilla y mismas
// pistas dan la misma programación en los dos equipos.
//
// El teléfono solo tiene los datos del catálogo que le manda el PC (título,
// artista, género, año, duración, favoritas, playlists). Con ellos reproduce
// las emisoras por género, por época, de favoritas y las convertidas desde
// una playlist o un artista. Las que dependen de rasgos de audio o del
// historial del PC (energía, calma, redescubrimiento y la programación por
// horario) se calculan solo en el PC.

import 'reloj.dart';

/// Mínimo de canciones de una emisora (igual que el PC).
const int minPistasEmisora = 20;

/// Máximo de emisoras automáticas (igual que el PC).
const int maxAutomaticas = 12;

/// De dónde sale una emisora.
enum OrigenEmisora {
  playlist,
  artista,
  genero,
  epoca,
  favoritas,
  energia,
  calma,
  redescubrimiento;

  static OrigenEmisora? desde(String c) {
    for (final OrigenEmisora o in values) {
      if (o.name == c) {
        return o;
      }
    }
    return null;
  }
}

/// Lo que el teléfono sabe de una pista del catálogo del PC.
class PistaCatalogo {
  const PistaCatalogo({
    required this.id,
    required this.duracionSeg,
    this.genero,
    this.anio,
    this.artistaId,
  });

  final int id;
  final double duracionSeg;
  final String? genero;
  final int? anio;
  final int? artistaId;

  /// La duración como la cuenta el PC: `(segundos · 1000) as u64`.
  int get duracionMs {
    final double s = duracionSeg < 0 ? 0 : duracionSeg;
    return (s * 1000).truncate();
  }

  PistaReloj get reloj => PistaReloj(id, duracionMs);
}

/// Una emisora propia.
class EmisoraPropia {
  const EmisoraPropia({
    required this.clave,
    required this.origen,
    required this.tema,
    required this.pistas,
    required this.dial,
    required this.tono,
    required this.forma,
    required this.automatica,
    this.semilla,
    this.franjas = const <String, FranjaEmisora>{},
    this.delPc = false,
  });

  /// Estable entre equipos: de ella sale la semilla del reloj.
  final String clave;
  final OrigenEmisora origen;

  /// El género, la década o el nombre del artista o de la playlist.
  final String tema;
  final List<PistaReloj> pistas;

  /// Posición en el dial ficticio (MHz).
  final double dial;

  /// Tono de su color (0 a 359).
  final int tono;

  /// `circulo`, `rombo`, `hexagono`, `onda` o `estrella`.
  final String forma;
  final bool automatica;

  /// Texto de la semilla; sin él, la clave.
  final String? semilla;

  /// Programación por horario (`madrugada`, `manana`, `tarde`, `noche`).
  final Map<String, FranjaEmisora> franjas;

  /// Resuelta por el PC (`GET /api/v1/radio/stations`).
  final bool delPc;

  bool get porHorario => franjas.isNotEmpty;

  /// El reloj de ahora (con la franja horaria local si la hay).
  Reloj? get reloj => relojEn(DateTime.now());

  Reloj? relojEn(DateTime instante) {
    final FranjaEmisora? f = franjas[franjaDe(instante.toLocal().hour)];
    if (f != null) {
      return Reloj.nuevo(semillaDe(f.semilla), f.pistas);
    }
    return Reloj.nuevo(semillaDe(semilla ?? clave), pistas);
  }
}

/// Una franja de la programación por horario.
class FranjaEmisora {
  const FranjaEmisora(this.semilla, this.pistas);
  final String semilla;
  final List<PistaReloj> pistas;
}

/// La franja de una hora local: madrugada 0–5, mañana 6–11, tarde 12–18, noche 19–23.
String franjaDe(int hora) => hora < 6
    ? 'madrugada'
    : hora < 12
    ? 'manana'
    : hora < 19
    ? 'tarde'
    : 'noche';

List<PistaReloj>? _pistasPc(Object? v) {
  if (v is! List) {
    return null;
  }
  final List<PistaReloj> out = <PistaReloj>[];
  for (final Object? x in v) {
    if (x is List && x.length >= 2 && x[0] is int && x[1] is int) {
      out.add(PistaReloj(x[0] as int, x[1] as int));
    }
  }
  return out;
}

/// Lee `GET /api/v1/radio/stations` (formato 1); null si no es ese formato.
List<EmisoraPropia>? emisorasDelPc(Object? json) {
  if (json is! Map<String, dynamic> ||
      json['formato'] != 1 ||
      json['epoca_ms'] != epocaRadioMs ||
      json['emisoras'] is! List) {
    return null;
  }
  final List<EmisoraPropia> out = <EmisoraPropia>[];
  for (final Object? e in json['emisoras'] as List<dynamic>) {
    if (e is! Map<String, dynamic>) {
      continue;
    }
    final String clave = e['clave'] is String ? e['clave'] as String : '';
    final OrigenEmisora? origen = e['origen'] is String
        ? OrigenEmisora.desde(e['origen'] as String)
        : null;
    final List<PistaReloj>? pistas = _pistasPc(e['pistas']);
    if (clave.isEmpty || origen == null || pistas == null || pistas.isEmpty) {
      continue;
    }
    final Map<String, FranjaEmisora> franjas = <String, FranjaEmisora>{};
    final Object? fr = e['franjas'];
    if (e['por_horario'] == true && fr is Map<String, dynamic>) {
      for (final MapEntry<String, dynamic> f in fr.entries) {
        final Object? v = f.value;
        if (v is Map<String, dynamic> && v['semilla'] is String) {
          final List<PistaReloj>? ps = _pistasPc(v['pistas']);
          if (ps != null && ps.isNotEmpty) {
            franjas[f.key] = FranjaEmisora(v['semilla'] as String, ps);
          }
        }
      }
    }
    final String nombre = e['nombre'] is String ? e['nombre'] as String : '';
    final String tema = e['tema'] is String ? e['tema'] as String : '';
    final ({int tono, String forma}) id = identidadDe(clave);
    out.add(
      EmisoraPropia(
        clave: clave,
        origen: origen,
        tema: nombre.isNotEmpty ? nombre : tema,
        pistas: pistas,
        dial: (e['dial'] as num?)?.toDouble() ?? dialDe(0),
        tono: id.tono,
        forma: id.forma,
        automatica: e['automatica'] == true,
        semilla: e['semilla'] is String ? e['semilla'] as String : clave,
        franjas: franjas,
        delPc: true,
      ),
    );
  }
  out.sort((EmisoraPropia a, EmisoraPropia b) => a.dial.compareTo(b.dial));
  return out;
}

const List<String> _formas = <String>[
  'circulo',
  'rombo',
  'hexagono',
  'onda',
  'estrella',
];

/// Los canales de la FM en América: de 88,1 a 107,9 MHz en décimas impares,
/// uno cada 200 kHz, para que ninguna emisora caiga «entre» dos (como el PC).
const int canalesFm = 100;

/// La separación entre emisoras, en canales de 200 kHz, de mejor a peor: el
/// tercer adyacente (0,6 MHz) es lo recomendado en una misma ciudad; si no
/// caben, el segundo (0,4 MHz); el primero (0,2 MHz) solo con la banda llena.
const List<int> _separaciones = <int>[3, 2, 1];

/// La frecuencia imagen de los receptores (frecuencia intermedia de 10,7 MHz):
/// dos emisoras separadas 10,6 o 10,8 MHz se mezclan en radios sencillas.
const List<int> _imagen = <int>[53, 54];

/// Canal `k` del dial: de 88,1 a 107,9 MHz cada 0,2 MHz.
double dialDe(int k) => (881 + 2 * k) / 10.0;

/// El canal de una frecuencia (puede caer fuera de la banda en diales antiguos).
int canalDe(double dial) {
  final int d = (dial * 10).round() - 881;
  return d >= 0 ? d ~/ 2 : -((-d + 1) ~/ 2);
}

/// Si una emisora en el canal `k` convive con las de [ocupados] a [separacion].
bool _cabe(int k, List<int> ocupados, int separacion, bool sinImagen) =>
    ocupados.every((int o) {
      final int d = (k - o).abs();
      return d >= separacion && !(sinImagen && _imagen.contains(d));
    });

/// El canal de una emisora nueva: parte de uno que sale de su clave (siempre el
/// mismo) y busca el primero que respete la mejor separación posible. Es la
/// misma cuenta que `elegir_dial` del PC.
double? elegirDial(String clave, List<double> ocupados) {
  final List<int> canales = ocupados.map(canalDe).toList();
  final int inicio = _modSinSigno(semillaDe(clave), canalesFm);
  for (final int separacion in _separaciones) {
    for (final bool sinImagen in <bool>[true, false]) {
      for (int paso = 0; paso < canalesFm; paso++) {
        final int k = (inicio + paso) % canalesFm;
        if (_cabe(k, canales, separacion, sinImagen)) {
          return dialDe(k);
        }
      }
    }
  }
  return null;
}

/// El tono y la forma de una clave, como en el PC.
({int tono, String forma}) identidadDe(String clave) {
  final int h = semillaDe(clave);
  return (tono: _modSinSigno(h, 360), forma: _formas[_modSinSigno(h >>> 9, 5)]);
}

/// `h % n` tratando `h` como entero sin signo de 64 bits.
int _modSinSigno(int h, int n) {
  if (h >= 0) {
    return h % n;
  }
  // 2^64 = (2^63) · 2: se reparte en dos mitades que sí caben.
  final int alto = (h >>> 1) % n;
  return ((alto * 2) % n + (h & 1)) % n;
}

/// Las letras minúsculas de ASCII: SQLite `lower()` solo baja ASCII, y el PC
/// agrupa los géneros con `lower(trim(genero))`.
String _minusculasAscii(String s) {
  final StringBuffer b = StringBuffer();
  for (final int c in s.codeUnits) {
    b.writeCharCode(c >= 0x41 && c <= 0x5A ? c + 32 : c);
  }
  return b.toString();
}

/// Asigna el dial a cada emisora en orden, con la separación de la FM, como
/// hace el PC al guardarlas.
List<double> _asignarDiales(List<String> claves) {
  final List<double> diales = <double>[];
  for (final String clave in claves) {
    diales.add(elegirDial(clave, diales) ?? dialDe(0));
  }
  return diales;
}

/// Una conversión pedida por la persona («Convertir en emisora»).
class Conversion {
  const Conversion(this.origen, this.id, this.tema);
  final OrigenEmisora origen;
  final int id;
  final String tema;

  String get clave => '${origen.name}:$id';
}

/// Calcula las emisoras del teléfono: las automáticas (géneros, épocas y
/// favoritas) y las convertidas por la persona.
List<EmisoraPropia> calcularEmisoras({
  required List<PistaCatalogo> catalogo,
  required Set<int> favoritas,
  List<Conversion> convertidas = const <Conversion>[],
  Map<int, List<int>> pistasDePlaylist = const <int, List<int>>{},
}) {
  final Map<int, PistaCatalogo> porId = <int, PistaCatalogo>{
    for (final PistaCatalogo p in catalogo)
      if (p.id > 0) p.id: p,
  };
  final List<(String, OrigenEmisora, String, List<PistaCatalogo>, bool)>
  grupos = <(String, OrigenEmisora, String, List<PistaCatalogo>, bool)>[];

  // Géneros con más canciones (cinco como mucho).
  final Map<String, List<PistaCatalogo>> porGenero =
      <String, List<PistaCatalogo>>{};
  final Map<String, String> nombreGenero = <String, String>{};
  for (final PistaCatalogo p in porId.values) {
    final String g = (p.genero ?? '').trim();
    if (g.isEmpty) {
      continue;
    }
    final String k = _minusculasAscii(g);
    porGenero.putIfAbsent(k, () => <PistaCatalogo>[]).add(p);
    nombreGenero.putIfAbsent(k, () => g);
  }
  final List<MapEntry<String, List<PistaCatalogo>>> generos =
      porGenero.entries
          .where(
            (MapEntry<String, List<PistaCatalogo>> e) =>
                e.value.length >= minPistasEmisora,
          )
          .toList()
        ..sort((
          MapEntry<String, List<PistaCatalogo>> a,
          MapEntry<String, List<PistaCatalogo>> b,
        ) {
          final int c = b.value.length.compareTo(a.value.length);
          return c != 0 ? c : a.key.compareTo(b.key);
        });
  for (final MapEntry<String, List<PistaCatalogo>> e in generos.take(5)) {
    final String nombre = nombreGenero[e.key]!;
    grupos.add((
      'genero:${nombre.toLowerCase()}',
      OrigenEmisora.genero,
      nombre,
      e.value,
      true,
    ));
  }

  // Décadas (tres como mucho).
  final Map<int, List<PistaCatalogo>> porDecada = <int, List<PistaCatalogo>>{};
  for (final PistaCatalogo p in porId.values) {
    final int? a = p.anio;
    if (a == null) {
      continue;
    }
    porDecada.putIfAbsent((a ~/ 10) * 10, () => <PistaCatalogo>[]).add(p);
  }
  final List<MapEntry<int, List<PistaCatalogo>>> decadas =
      porDecada.entries
          .where(
            (MapEntry<int, List<PistaCatalogo>> e) =>
                e.value.length >= minPistasEmisora,
          )
          .toList()
        ..sort((
          MapEntry<int, List<PistaCatalogo>> a,
          MapEntry<int, List<PistaCatalogo>> b,
        ) {
          final int c = b.value.length.compareTo(a.value.length);
          return c != 0 ? c : a.key.compareTo(b.key);
        });
  for (final MapEntry<int, List<PistaCatalogo>> e in decadas.take(3)) {
    grupos.add((
      'epoca:${e.key}',
      OrigenEmisora.epoca,
      '${e.key}',
      e.value,
      true,
    ));
  }

  final List<PistaCatalogo> favs = <PistaCatalogo>[
    for (final int id in favoritas)
      if (porId[id] != null) porId[id]!,
  ];
  grupos.add(('favoritas', OrigenEmisora.favoritas, '', favs, true));

  final List<(String, OrigenEmisora, String, List<PistaCatalogo>, bool)>
  automaticas = grupos
      .where(
        ((String, OrigenEmisora, String, List<PistaCatalogo>, bool) g) =>
            g.$4.length >= minPistasEmisora,
      )
      .take(maxAutomaticas)
      .toList();

  final List<(String, OrigenEmisora, String, List<PistaCatalogo>, bool)> todas =
      <(String, OrigenEmisora, String, List<PistaCatalogo>, bool)>[
        ...automaticas,
      ];
  for (final Conversion c in convertidas) {
    final List<PistaCatalogo> ps = switch (c.origen) {
      OrigenEmisora.playlist => <PistaCatalogo>[
        for (final int id in pistasDePlaylist[c.id] ?? const <int>[])
          if (porId[id] != null) porId[id]!,
      ],
      OrigenEmisora.artista =>
        porId.values.where((PistaCatalogo p) => p.artistaId == c.id).toList(),
      _ => const <PistaCatalogo>[],
    };
    if (ps.length >= minPistasEmisora &&
        !todas.any(
          ((String, OrigenEmisora, String, List<PistaCatalogo>, bool) g) =>
              g.$1 == c.clave,
        )) {
      todas.add((c.clave, c.origen, c.tema, ps, false));
    }
  }

  final List<double> diales = _asignarDiales(
    todas
        .map(
          ((String, OrigenEmisora, String, List<PistaCatalogo>, bool) g) =>
              g.$1,
        )
        .toList(),
  );
  final List<EmisoraPropia> salida = <EmisoraPropia>[];
  for (int i = 0; i < todas.length; i++) {
    final (String, OrigenEmisora, String, List<PistaCatalogo>, bool) g =
        todas[i];
    final ({int tono, String forma}) id = identidadDe(g.$1);
    salida.add(
      EmisoraPropia(
        clave: g.$1,
        origen: g.$2,
        tema: g.$3,
        pistas: g.$4.map((PistaCatalogo p) => p.reloj).toList(),
        dial: diales[i],
        tono: id.tono,
        forma: id.forma,
        automatica: g.$5,
      ),
    );
  }
  salida.sort((EmisoraPropia a, EmisoraPropia b) => a.dial.compareTo(b.dial));
  return salida;
}
