import 'package:flutter/foundation.dart';

/// Una línea de letra sincronizada: marca de tiempo + texto.
@immutable
class LyricsLine {
  const LyricsLine(this.time, this.text);
  final Duration time;
  final String text;
}

/// Una palabra de una letra preparada en el PC (docs/architecture/pc-contract.md
/// §4.7, `timed_lyrics`). Un tiempo desconocido es null: el PC no lo inventa y
/// aquí tampoco.
@immutable
class PalabraTiempo {
  const PalabraTiempo(this.texto, this.inicio, this.fin, this.mascara);
  final String texto;
  final Duration? inicio;
  final Duration? fin;

  /// Las categorías del Modo seguro a las que pertenece (bits de
  /// [CategoriaSegura]); 0 si ninguna.
  final int mascara;
}

/// La letra preparada en el PC, con tiempos por línea o por palabra.
@immutable
class LetraConTiempos {
  const LetraConTiempos({
    required this.porPalabra,
    required this.lineas,
    required this.inicios,
    this.fines = const <Duration?>[],
    this.tieneMascaras = true,
  });

  /// Lee `timed_lyrics`. Devuelve null si no es del formato conocido: un
  /// formato futuro no rompe la letra, se usa la de siempre.
  static LetraConTiempos? desdeContrato(Object? json) {
    if (json is! Map<String, dynamic> || json['formato'] != 1) {
      return null;
    }
    final Object? lineas = json['lineas'];
    final Object? mascaras = json['mascaras'];
    if (lineas is! List) {
      return null;
    }
    Duration? ms(Object? v) =>
        v is num ? Duration(milliseconds: v.round()) : null;
    final List<List<PalabraTiempo>> salida = <List<PalabraTiempo>>[];
    final List<Duration?> inicios = <Duration?>[];
    final List<Duration?> fines = <Duration?>[];
    for (int i = 0; i < lineas.length; i++) {
      final Object? l = lineas[i];
      if (l is! List || l.length < 3 || l[2] is! List) {
        return null;
      }
      final List<dynamic> ps = l[2] as List<dynamic>;
      final List<dynamic>? m = mascaras is List && i < mascaras.length
          ? mascaras[i] as List<dynamic>?
          : null;
      inicios.add(ms(l[0]));
      fines.add(ms(l[1]));
      salida.add(<PalabraTiempo>[
        for (int j = 0; j < ps.length; j++)
          if (ps[j] is List && (ps[j] as List<dynamic>).length >= 3)
            PalabraTiempo(
              '${(ps[j] as List<dynamic>)[0]}',
              ms((ps[j] as List<dynamic>)[1]),
              ms((ps[j] as List<dynamic>)[2]),
              m != null && j < m.length && m[j] is int ? m[j] as int : 0,
            ),
      ]);
    }
    return LetraConTiempos(
      porPalabra: json['granularidad'] == 'palabra',
      lineas: salida,
      inicios: inicios,
      fines: fines,
      tieneMascaras: mascaras is List && mascaras.length == lineas.length,
    );
  }

  final bool porPalabra;
  final bool tieneMascaras;
  final List<List<PalabraTiempo>> lineas;
  final List<Duration?> inicios;
  final List<Duration?> fines;
}

/// Letra de una pista (docs/architecture/pc-contract.md §4.7): líneas sincronizadas (LRC) y/o
/// texto plano. `synced` vacío ⇒ no hay marcas de tiempo (usar [plain]).
///
/// Con letra preparada en el PC ([tiempos]), `synced` se construye con sus
/// líneas y [palabras] va en paralelo, línea a línea: la vista resalta y salta
/// por palabra, y el Modo seguro sabe qué tapar.
@immutable
class Lyrics {
  const Lyrics({
    this.synced = const <LyricsLine>[],
    this.plain = '',
    this.palabras,
    this.tapables,
    this.fines = const <Duration?>[],
    this.instrumental = false,
    this.crudo,
  });

  /// Construye desde la respuesta del PC, parseando el LRC sincronizado.
  factory Lyrics.fromContract({
    String? syncedLyrics,
    String? plainLyrics,
    Object? timedLyrics,
    bool instrumental = false,
  }) {
    final LetraConTiempos? t = LetraConTiempos.desdeContrato(timedLyrics);
    if (t != null) {
      final List<LyricsLine> lineas = <LyricsLine>[];
      final List<List<PalabraTiempo>> palabras = <List<PalabraTiempo>>[];
      final List<Duration?> fines = <Duration?>[];
      for (int i = 0; i < t.lineas.length; i++) {
        final Duration? inicio = t.inicios[i];
        if (inicio == null) {
          continue;
        }
        lineas.add(
          LyricsLine(
            inicio,
            t.lineas[i].map((PalabraTiempo p) => p.texto).join(' '),
          ),
        );
        palabras.add(t.lineas[i]);
        fines.add(t.fines[i]);
      }
      if (lineas.isNotEmpty) {
        return Lyrics(
          synced: lineas,
          plain: (plainLyrics ?? '').trim(),
          palabras: t.porPalabra ? palabras : null,
          tapables: t.tieneMascaras ? palabras : null,
          fines: fines,
          instrumental: instrumental,
          crudo: timedLyrics as Map<String, dynamic>?,
        );
      }
    }
    return Lyrics(
      synced: parseLrc(syncedLyrics ?? ''),
      plain: (plainLyrics ?? '').trim(),
      instrumental: instrumental,
    );
  }

  factory Lyrics.fromJson(Map<String, dynamic> json) => Lyrics.fromContract(
    syncedLyrics: json['synced_lyrics'] as String?,
    plainLyrics: json['plain_lyrics'] as String?,
    timedLyrics: json['timed_lyrics'],
    instrumental: json['instrumental'] == true,
  );

  final List<LyricsLine> synced;
  final String plain;

  /// Por línea de [synced], sus palabras con tiempo; null sin letra por palabra.
  final List<List<PalabraTiempo>>? palabras;

  /// Por línea de [synced], sus palabras con la máscara del Modo seguro,
  /// también cuando los tiempos son solo por línea; null sin letra preparada.
  final List<List<PalabraTiempo>>? tapables;
  final List<Duration?> fines;

  /// El PC la preparó y no tiene voz.
  final bool instrumental;

  /// `timed_lyrics` tal como llegó, para la caché.
  final Map<String, dynamic>? crudo;

  bool get hasSynced => synced.isNotEmpty;
  bool get porPalabra => palabras != null;
  bool get isEmpty => synced.isEmpty && plain.isEmpty && !instrumental;

  /// JSON estable para cachear en disco (re-parseable por [fromJson]).
  Map<String, dynamic> toCacheJson() => <String, dynamic>{
    'synced_lyrics': <String>[
      for (final LyricsLine l in synced) '[${_fmt(l.time)}]${l.text}',
    ].join('\n'),
    'plain_lyrics': plain,
    if (crudo != null) 'timed_lyrics': crudo,
    'instrumental': instrumental,
  };

  /// La palabra que suena en la línea [linea] en [position], o -1.
  int palabraActiva(int linea, Duration position) {
    final List<PalabraTiempo>? ps = palabras != null && linea >= 0
        ? palabras![linea]
        : null;
    if (ps == null) {
      return -1;
    }
    int j = -1;
    for (int k = 0; k < ps.length; k++) {
      final Duration? i = ps[k].inicio;
      if (i == null) {
        continue;
      }
      if (i <= position) {
        j = k;
      } else {
        break;
      }
    }
    return j;
  }

  /// Índice de la línea activa para [position] (la última con time ≤ position),
  /// o -1 si aún no empieza ninguna. Requiere [synced] ordenado.
  int activeIndex(Duration position) {
    int idx = -1;
    for (int i = 0; i < synced.length; i++) {
      if (synced[i].time <= position) {
        idx = i;
      } else {
        break;
      }
    }
    return idx;
  }

  static String _fmt(Duration d) {
    final int cs = (d.inMilliseconds % 1000) ~/ 10;
    final String mm = d.inMinutes.toString().padLeft(2, '0');
    final String ss = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mm:$ss.${cs.toString().padLeft(2, '0')}';
  }
}

final RegExp _lrcTag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');

/// Parsea LRC a líneas ordenadas por tiempo. Soporta múltiples marcas por línea
/// (`[t1][t2] texto`) e ignora etiquetas de metadatos (`[ar:...]`, `[ti:...]`).
List<LyricsLine> parseLrc(String lrc) {
  if (lrc.trim().isEmpty) {
    return const <LyricsLine>[];
  }
  final List<LyricsLine> out = <LyricsLine>[];
  for (final String raw in lrc.split('\n')) {
    final Iterable<RegExpMatch> tags = _lrcTag.allMatches(raw);
    if (tags.isEmpty) {
      continue;
    }
    final String text = raw.replaceAll(_lrcTag, '').trim();
    for (final RegExpMatch m in tags) {
      final int min = int.parse(m.group(1)!);
      final int sec = int.parse(m.group(2)!);
      final String? frac = m.group(3);
      int ms = 0;
      if (frac != null) {
        // 2 dígitos = centésimas, 3 = milésimas.
        ms = frac.length >= 3
            ? int.parse(frac.substring(0, 3))
            : int.parse(frac) * (frac.length == 1 ? 100 : 10);
      }
      out.add(
        LyricsLine(
          Duration(minutes: min, seconds: sec, milliseconds: ms),
          text,
        ),
      );
    }
  }
  out.sort((LyricsLine a, LyricsLine b) => a.time.compareTo(b.time));
  return out;
}
