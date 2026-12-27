import 'package:flutter/foundation.dart';

// Modelo de la sala del Modo fiesta tal como la sirve el PC (`fiesta.rs` y
// `fiesta_sala.rs` de NB Sound). Todo es efímero: vive mientras dura la
// sesión y no se guarda en el teléfono. Los lectores toleran campos ausentes
// porque el contrato del PC es aditivo.

int? _entero(Object? v) => v is num ? v.toInt() : null;
double? _real(Object? v) => v is num ? v.toDouble() : null;
String _texto(Object? v) => v is String ? v : '';
String? _textoONulo(Object? v) => v is String && v.isNotEmpty ? v : null;
List<Map<String, Object?>> _lista(Object? v) => v is List
    ? <Map<String, Object?>>[
        for (final Object? e in v)
          if (e is Map) e.cast<String, Object?>(),
      ]
    : const <Map<String, Object?>>[];

/// Lo que suena en el PC.
@immutable
class SonandoFiesta {
  const SonandoFiesta({
    required this.id,
    required this.titulo,
    required this.artista,
    this.album,
    this.tienePortada = false,
  });

  factory SonandoFiesta.deJson(Map<String, Object?> j) => SonandoFiesta(
    id: _entero(j['id']) ?? 0,
    titulo: _texto(j['titulo']),
    artista: _texto(j['artista']),
    album: _textoONulo(j['album']),
    tienePortada: j['tienePortada'] == true,
  );

  final int id;
  final String titulo;
  final String artista;
  final String? album;
  final bool tienePortada;
}

/// Una petición de la fiesta (de cualquier invitado).
@immutable
class PeticionFiesta {
  const PeticionFiesta({
    required this.titulo,
    required this.artista,
    this.alias,
    this.aceptada = false,
  });

  factory PeticionFiesta.deJson(Map<String, Object?> j) => PeticionFiesta(
    titulo: _texto(j['titulo']),
    artista: _texto(j['artista']),
    alias: _textoONulo(j['alias']),
    aceptada: j['aceptada'] == true,
  );

  final String titulo;
  final String artista;
  final String? alias;
  final bool aceptada;
}

/// `GET /api/estado`.
@immutable
class EstadoFiesta {
  const EstadoFiesta({
    this.sonando,
    this.peticiones = const <PeticionFiesta>[],
  });

  factory EstadoFiesta.deJson(Map<String, Object?> j) => EstadoFiesta(
    sonando: j['sonando'] is Map
        ? SonandoFiesta.deJson((j['sonando']! as Map).cast<String, Object?>())
        : null,
    peticiones: <PeticionFiesta>[
      for (final Map<String, Object?> p in _lista(j['sugerencias']))
        PeticionFiesta.deJson(p),
    ],
  );

  final SonandoFiesta? sonando;
  final List<PeticionFiesta> peticiones;
}

/// Una pista de la biblioteca del PC que se puede pedir o cantar.
@immutable
class PistaFiesta {
  const PistaFiesta({
    required this.id,
    required this.titulo,
    required this.artista,
    this.album,
    this.karaoke = false,
  });

  factory PistaFiesta.deJson(Map<String, Object?> j) => PistaFiesta(
    id: _entero(j['id']) ?? 0,
    titulo: _texto(j['titulo']),
    artista: _texto(j['artista']),
    album: _textoONulo(j['album']),
    karaoke: j['karaoke'] == true,
  );

  final int id;
  final String titulo;
  final String artista;
  final String? album;

  /// Tiene el karaoke preparado en el PC (solo esas se pueden cantar).
  final bool karaoke;
}

/// Quien canta en un turno, con su color de la paleta de la fiesta.
@immutable
class CantanteFiesta {
  const CantanteFiesta({required this.alias, required this.color});

  factory CantanteFiesta.deJson(Map<String, Object?> j) => CantanteFiesta(
    alias: _texto(j['alias']),
    color: _entero(j['color']) ?? 0,
  );

  final String alias;
  final int color;
}

enum EstadoTurnoFiesta { espera, cantando, hecho }

/// Un turno de karaoke.
@immutable
class TurnoFiesta {
  const TurnoFiesta({
    required this.id,
    required this.pistaId,
    required this.titulo,
    required this.artista,
    required this.cantantes,
    required this.estado,
    this.aplausos = const <int>[],
  });

  factory TurnoFiesta.deJson(Map<String, Object?> j) => TurnoFiesta(
    id: _entero(j['id']) ?? 0,
    pistaId: _entero(j['pistaId']) ?? 0,
    titulo: _texto(j['titulo']),
    artista: _texto(j['artista']),
    cantantes: <CantanteFiesta>[
      for (final Map<String, Object?> c in _lista(j['cantantes']))
        CantanteFiesta.deJson(c),
    ],
    estado: switch (j['estado']) {
      'cantando' => EstadoTurnoFiesta.cantando,
      'hecho' => EstadoTurnoFiesta.hecho,
      _ => EstadoTurnoFiesta.espera,
    },
    aplausos: <int>[
      if (j['aplausos'] is List)
        for (final Object? n in j['aplausos']! as List) _entero(n) ?? 0,
    ],
  );

  final int id;
  final int pistaId;
  final String titulo;
  final String artista;
  final List<CantanteFiesta> cantantes;
  final EstadoTurnoFiesta estado;

  /// Reacciones recibidas por cada lado mientras canta (Batalla de coros).
  final List<int> aplausos;
}

/// Una línea del marcador de A ciegas.
@immutable
class JugadorFiesta {
  const JugadorFiesta({
    required this.alias,
    required this.color,
    required this.puntos,
  });

  factory JugadorFiesta.deJson(Map<String, Object?> j) => JugadorFiesta(
    alias: _texto(j['alias']),
    color: _entero(j['color']) ?? 0,
    puntos: _entero(j['puntos']) ?? 0,
  );

  final String alias;
  final int color;
  final int puntos;
}

/// `GET /api/sala`: turnos, reacciones, mi color y la posición de lo que suena.
@immutable
class SalaFiesta {
  const SalaFiesta({
    this.turnos = const <TurnoFiesta>[],
    this.miColor = 0,
    this.miTurno,
    this.yoCanto = false,
    this.yoCantoId,
    this.reacciones = const <int>[0, 0, 0, 0],
    this.pistaId,
    this.posicionSeg,
    this.sonando = false,
    this.emisora,
    this.tituloVivo,
  });

  factory SalaFiesta.deJson(Map<String, Object?> j) {
    final Map<String, Object?> radio = j['radio'] is Map
        ? (j['radio']! as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final List<int> r = <int>[
      if (j['reacciones'] is List)
        for (final Object? n in j['reacciones']! as List) _entero(n) ?? 0,
    ];
    return SalaFiesta(
      turnos: <TurnoFiesta>[
        for (final Map<String, Object?> t in _lista(j['turnos']))
          TurnoFiesta.deJson(t),
      ],
      miColor: _entero(j['miColor']) ?? 0,
      miTurno: _entero(j['miTurno']),
      yoCanto: j['yoCanto'] == true,
      yoCantoId: _entero(j['yoCantoId']),
      reacciones: <int>[for (int i = 0; i < 4; i++) i < r.length ? r[i] : 0],
      pistaId: _entero(j['pistaId']),
      posicionSeg: _real(j['posicionSeg']),
      sonando: j['sonando'] == true,
      emisora: _textoONulo(radio['emisora']),
      tituloVivo: _textoONulo(radio['tituloVivo']),
    );
  }

  final List<TurnoFiesta> turnos;
  final int miColor;

  /// Mi puesto en la cola de turnos (1 = el siguiente), o null sin turno.
  final int? miTurno;
  final bool yoCanto;
  final int? yoCantoId;

  /// Aplausos, fuego, corazones y risas a lo que suena.
  final List<int> reacciones;
  final int? pistaId;
  final double? posicionSeg;
  final bool sonando;
  final String? emisora;
  final String? tituloVivo;

  /// El turno que canta la canción que suena ahora, si lo hay.
  TurnoFiesta? get cantando {
    for (final TurnoFiesta t in turnos) {
      if (t.estado == EstadoTurnoFiesta.cantando && t.pistaId == pistaId) {
        return t;
      }
    }
    return null;
  }
}

/// Una palabra de la letra con su inicio en milisegundos (si lo tiene).
@immutable
class PalabraFiesta {
  const PalabraFiesta(this.texto, this.inicioMs);
  final String texto;
  final int? inicioMs;
}

/// Una línea de la letra de la fiesta.
@immutable
class LineaFiesta {
  const LineaFiesta({required this.inicioMs, required this.palabras});
  final int? inicioMs;
  final List<PalabraFiesta> palabras;
}

/// `GET /api/letra`: la letra de lo que suena, repartida entre quienes cantan.
@immutable
class LetraFiesta {
  const LetraFiesta({
    this.lineas = const <LineaFiesta>[],
    this.reparto = const <int>[],
    this.colores = const <int>[],
  });

  factory LetraFiesta.deJson(Map<String, Object?> j) => LetraFiesta(
    lineas: <LineaFiesta>[
      for (final Map<String, Object?> l in _lista(j['lineas']))
        LineaFiesta(
          inicioMs: _entero(l['inicioMs']),
          palabras: <PalabraFiesta>[
            for (final Map<String, Object?> p in _lista(l['palabras']))
              PalabraFiesta(_texto(p['texto']), _entero(p['inicioMs'])),
          ],
        ),
    ],
    reparto: <int>[
      if (j['reparto'] is List)
        for (final Object? n in j['reparto']! as List) _entero(n) ?? 2,
    ],
    colores: <int>[
      if (j['colores'] is List)
        for (final Object? n in j['colores']! as List) _entero(n) ?? 0,
    ],
  );

  final List<LineaFiesta> lineas;

  /// De quién es cada línea: 0 o 1 en un dúo, 2 = las dos voces.
  final List<int> reparto;
  final List<int> colores;

  /// La línea que toca en [ms] (la última que ya empezó), o -1.
  int lineaEn(double ms) {
    int k = -1;
    for (int i = 0; i < lineas.length; i++) {
      final int? ini = lineas[i].inicioMs;
      if (ini != null && ini <= ms) {
        k = i;
      }
    }
    return k;
  }

  /// Los colores de quien canta la línea [i]: uno, dos (las dos voces) o
  /// ninguno si nadie tiene turno.
  List<int> coloresDe(int i) {
    if (colores.isEmpty) {
      return const <int>[];
    }
    final int lado = i < reparto.length ? reparto[i] : 2;
    if (lado == 2) {
      return colores.length > 1 ? colores.sublist(0, 2) : colores;
    }
    return <int>[colores[lado < colores.length ? lado : 0]];
  }
}

/// `GET /api/ciegas`: la partida de A ciegas para todos.
@immutable
class CiegasFiesta {
  const CiegasFiesta({
    this.activa = false,
    this.indice = 0,
    this.total = 0,
    this.indicios = const <String>[],
    this.marcador = const <JugadorFiesta>[],
  });

  factory CiegasFiesta.deJson(Map<String, Object?> j) {
    final Map<String, Object?> reto = j['reto'] is Map
        ? (j['reto']! as Map).cast<String, Object?>()
        : const <String, Object?>{};
    // Mismo orden que la página web: artista, álbum, indicios y, al final, el
    // título cuando el PC ya lo revela.
    final List<String> pistas = <String>[
      ?_textoONulo(reto['artista']),
      ?_textoONulo(reto['album']),
      for (final Map<String, Object?> i in _lista(reto['indicios']))
        if (_textoONulo(i['valor']) case final String v) v,
      ?_textoONulo(reto['titulo']),
    ];
    return CiegasFiesta(
      activa: j['activa'] == true,
      indice: _entero(j['indice']) ?? 0,
      total: _entero(j['total']) ?? 0,
      indicios: pistas,
      marcador: <JugadorFiesta>[
        for (final Map<String, Object?> m in _lista(j['marcador']))
          JugadorFiesta.deJson(m),
      ],
    );
  }

  final bool activa;
  final int indice;
  final int total;
  final List<String> indicios;
  final List<JugadorFiesta> marcador;
}

/// Las cuatro reacciones, en el orden del PC.
enum ReaccionFiesta {
  aplauso('aplauso'),
  fuego('fuego'),
  corazon('corazon'),
  risa('risa');

  const ReaccionFiesta(this.id);
  final String id;
}
