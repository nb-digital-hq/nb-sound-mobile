import 'package:flutter/foundation.dart';

/// Una línea de letra sincronizada: marca de tiempo + texto.
@immutable
class LyricsLine {
  const LyricsLine(this.time, this.text, [this.segunda = '']);
  final Duration time;
  final String text;

  /// Lo que va debajo en el modo bilingüe: la traducción o, si no hay, la
  /// romanización que preparó el PC. Vacía si no hay nada.
  final String segunda;
}

/// Las segundas líneas del modo bilingüe (`bilingual_source`,
/// `translated_lines`, `romanized_lines`): la traducción manda sobre la
/// romanización, como en el PC. Null si no hay ninguna.
List<String>? segundasLineas(Object? traducidas, Object? romanizadas) {
  List<String>? lista(Object? v) => v is List
      ? <String>[for (final Object? x in v) x is String ? x.trim() : '']
      : null;
  final List<String>? t = lista(traducidas);
  final List<String>? r = lista(romanizadas);
  if (t == null && r == null) {
    return null;
  }
  final int n = t != null && r != null
      ? (t.length > r.length ? t.length : r.length)
      : (t ?? r)!.length;
  final List<String> out = <String>[
    for (int i = 0; i < n; i++)
      t != null && i < t.length && t[i].isNotEmpty
          ? t[i]
          : (r != null && i < r.length ? r[i] : ''),
  ];
  return out.any((String x) => x.isNotEmpty) ? out : null;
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
    String? bilingualSource,
    Object? translatedLines,
    Object? romanizedLines,
  }) {
    final List<String>? segundas = segundasLineas(
      translatedLines,
      romanizedLines,
    );
    String seg(int i) =>
        segundas != null && i >= 0 && i < segundas.length ? segundas[i] : '';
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
            bilingualSource == 'timed' ? seg(i) : '',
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
      synced: parseLrc(
        syncedLyrics ?? '',
        segundas: bilingualSource == 'synced' ? segundas : null,
      ),
      plain: (plainLyrics ?? '').trim(),
      instrumental: instrumental,
    );
  }

  factory Lyrics.fromJson(Map<String, dynamic> json) => Lyrics.fromContract(
    syncedLyrics: json['synced_lyrics'] as String?,
    plainLyrics: json['plain_lyrics'] as String?,
    timedLyrics: json['timed_lyrics'],
    instrumental: json['instrumental'] == true,
    bilingualSource: json['bilingual_source'] as String?,
    translatedLines: json['translated_lines'],
    romanizedLines: json['romanized_lines'],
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

  /// La misma letra con sus tiempos en otro reloj: dentro de la actuación del DJ,
  /// el de la actuación. No es para guardar: [crudo] sigue en el de la canción.
  Lyrics conReloj(Duration Function(Duration) en) {
    Duration? quiza(Duration? d) => d == null ? null : en(d);
    List<List<PalabraTiempo>>? todas(List<List<PalabraTiempo>>? ls) =>
        ls == null
        ? null
        : <List<PalabraTiempo>>[
            for (final List<PalabraTiempo> l in ls)
              <PalabraTiempo>[
                for (final PalabraTiempo p in l)
                  PalabraTiempo(
                    p.texto,
                    quiza(p.inicio),
                    quiza(p.fin),
                    p.mascara,
                  ),
              ],
          ];
    return Lyrics(
      synced: <LyricsLine>[
        for (final LyricsLine l in synced)
          LyricsLine(en(l.time), l.text, l.segunda),
      ],
      plain: plain,
      palabras: todas(palabras),
      tapables: todas(tapables),
      fines: <Duration?>[for (final Duration? f in fines) quiza(f)],
      instrumental: instrumental,
      crudo: crudo,
    );
  }

  /// Hay algo que mostrar en el modo bilingüe.
  bool get bilingue => synced.any((LyricsLine l) => l.segunda.isNotEmpty);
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
    // Las segundas líneas viajan alineadas con las líneas guardadas.
    if (bilingue) ...<String, dynamic>{
      'bilingual_source': crudo != null ? 'timed' : 'synced',
      'translated_lines': _segundasCache(),
    },
  };

  List<String> _segundasCache() {
    if (crudo == null) {
      return <String>[
        for (final LyricsLine l in synced)
          if (l.text.isNotEmpty) l.segunda,
      ];
    }
    // Con letra preparada, por índice de `timed_lyrics.lineas` (las líneas sin
    // inicio no están en [synced]).
    final LetraConTiempos? t = LetraConTiempos.desdeContrato(crudo);
    final List<String> out = <String>[];
    int k = 0;
    for (int i = 0; i < (t?.lineas.length ?? 0); i++) {
      if (t!.inicios[i] == null) {
        out.add('');
      } else {
        out.add(k < synced.length ? synced[k].segunda : '');
        k++;
      }
    }
    return out;
  }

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
///
/// [segundas] (modo bilingüe) va alineada con las líneas con texto, en el
/// orden del archivo.
List<LyricsLine> parseLrc(String lrc, {List<String>? segundas}) {
  if (lrc.trim().isEmpty) {
    return const <LyricsLine>[];
  }
  final List<LyricsLine> out = <LyricsLine>[];
  int conTexto = 0;
  for (final String raw in lrc.split('\n')) {
    final Iterable<RegExpMatch> tags = _lrcTag.allMatches(raw);
    if (tags.isEmpty) {
      continue;
    }
    final String text = raw.replaceAll(_lrcTag, '').trim();
    String segunda = '';
    if (text.isNotEmpty) {
      if (segundas != null && conTexto < segundas.length) {
        segunda = segundas[conTexto];
      }
      conTexto++;
    }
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
          segunda,
        ),
      );
    }
  }
  out.sort((LyricsLine a, LyricsLine b) => a.time.compareTo(b.time));
  return out;
}
