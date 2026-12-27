import 'dart:convert';

import '../../../data/db/database.dart';

/// Las playlists del DJ Privado suenan como su actuación: un solo audio
/// continuo, renderizado en el PC con sus mezclas, y sus canciones como
/// capítulos. Aquí vive lo que el reproductor necesita para tratarla como una
/// pista más sin perder las mezclas ni la navegación por canciones.

/// Las ids de las actuaciones: negativas (no son del catálogo del PC y nunca
/// van al historial del PC) y lejos de las de la música local del teléfono.
const int baseActuacion = -(1 << 40);

int idActuacion(int playlistId) => baseActuacion - playlistId;

/// Por debajo de `-(1 << 41)` están las emisoras en vivo (`baseVivo`).
bool esActuacion(int pistaId) =>
    pistaId <= baseActuacion && pistaId > -(1 << 41);

int playlistDeActuacion(int pistaId) => baseActuacion - pistaId;

/// Una canción dentro de la actuación.
class CapituloDj {
  const CapituloDj({
    required this.pistaId,
    required this.posicion,
    required this.inicio,
    required this.manda,
    this.mapa = const <({Duration audio, Duration cancion})>[],
  });

  final int pistaId;
  final int posicion;

  /// Empieza a oírse.
  final Duration inicio;

  /// Pasa a mandar (la mitad de la mezcla que la trae).
  final Duration manda;

  /// Por dónde va la canción en cada momento del audio (la mezcla cambia un poco
  /// su velocidad). Vacío si el PC aún no lo anotó: entonces no se puede situar
  /// su letra.
  final List<({Duration audio, Duration cancion})> mapa;

  /// El momento de la actuación en que suena [cancion], un momento de la canción:
  /// en línea recta entre dos anotaciones y a velocidad normal fuera de ellas.
  Duration enActuacion(Duration cancion) {
    if (mapa.isEmpty) {
      return inicio + cancion;
    }
    int k = 0;
    while (k < mapa.length && mapa[k].cancion <= cancion) {
      k++;
    }
    if (k == 0) {
      return mapa.first.audio + (cancion - mapa.first.cancion);
    }
    final ({Duration audio, Duration cancion}) a = mapa[k - 1];
    if (k == mapa.length) {
      return a.audio + (cancion - a.cancion);
    }
    final ({Duration audio, Duration cancion}) b = mapa[k];
    final int tramo = (b.cancion - a.cancion).inMicroseconds;
    final double parte = (cancion - a.cancion).inMicroseconds / tramo;
    return a.audio + (b.audio - a.audio) * parte;
  }
}

Duration _seg(Object? v) =>
    Duration(milliseconds: (((v as num?) ?? 0) * 1000).round());

/// Los capítulos guardados de una playlist del DJ, en orden.
List<CapituloDj> capitulosDe(Playlist pl) {
  try {
    final Object? json = jsonDecode(pl.djCapitulos);
    if (json is! List<Object?>) {
      return const <CapituloDj>[];
    }
    return <CapituloDj>[
      for (final Object? c in json)
        if (c is Map<String, dynamic>)
          CapituloDj(
            pistaId: (c['pista_id'] as num?)?.toInt() ?? 0,
            posicion: (c['posicion'] as num?)?.toInt() ?? 0,
            inicio: _seg(c['inicio_seg']),
            manda: _seg(c['manda_seg']),
            mapa: <({Duration audio, Duration cancion})>[
              if (c['mapa'] case final List<Object?> pares)
                for (final Object? par in pares)
                  if (par case <Object?>[final num audio, final num cancion])
                    (audio: _seg(audio), cancion: _seg(cancion)),
            ],
          ),
    ];
  } on FormatException {
    return const <CapituloDj>[];
  }
}

/// El capítulo que manda en [posicion]: el último que ya pasó a mandar.
int capituloEn(List<CapituloDj> capitulos, Duration posicion) {
  int k = 0;
  for (int i = 0; i < capitulos.length; i++) {
    if (capitulos[i].manda <= posicion) {
      k = i;
    } else {
      break;
    }
  }
  return k;
}

/// Dónde saltar para ir a la canción siguiente (`delta = 1`) o a la anterior
/// (`delta = -1`). Saltar a una canción es ir a donde empieza a oírse, así se
/// oye su mezcla de entrada. Como en un reproductor normal, "anterior" con más
/// de tres segundos dentro de la canción vuelve a su principio. `null` si no hay
/// a dónde ir.
Duration? saltoDeCapitulo(
  List<CapituloDj> capitulos,
  Duration posicion,
  int delta,
) {
  if (capitulos.isEmpty) {
    return null;
  }
  final int k = capituloEn(capitulos, posicion);
  if (delta < 0 && posicion - capitulos[k].manda > const Duration(seconds: 3)) {
    return capitulos[k].inicio;
  }
  final int destino = k + delta;
  if (destino < 0 || destino >= capitulos.length) {
    return null;
  }
  return capitulos[destino].inicio;
}

/// Si la actuación de la playlist está lista para sonar (el PC ya la renderizó).
bool actuacionLista(Playlist pl) =>
    pl.djSesionId != null && pl.djAudioUrl != null && pl.djRevision != null;

/// La actuación como pista del reproductor. [archivoLocal] es la descarga de su
/// revisión vigente, si la hay; si no, suena por streaming desde el PC.
Pista pistaDeActuacion(Playlist pl, {String? archivoLocal}) {
  return Pista(
    id: idActuacion(pl.id),
    titulo: pl.nombre,
    artistaNombre: 'DJ Privado',
    albumTitulo: pl.nombre,
    duracionSeg: pl.djDuracionSeg ?? 0,
    hashSha256: pl.djHash,
    audioPath: archivoLocal ?? pl.djAudioUrl,
    syncVersion: 0,
    origen: 'pc',
    verificada: true,
  );
}

/// Para las pruebas: una playlist del DJ con sus capítulos.
Playlist playlistDj({
  required int id,
  required List<CapituloDj> capitulos,
  int revision = 1,
}) => Playlist(
  id: id,
  nombre: 'Sesión',
  tipo: 'manual',
  syncVersion: 1,
  subtipo: 'dj_privado',
  descripcion: '',
  djSesionId: 1,
  djRevision: revision,
  djAudioUrl: '/api/v1/dj/$id/audio',
  djHash: null,
  djBytes: null,
  djDuracionSeg: 600,
  djCapitulos: jsonEncode(<Map<String, Object>>[
    for (final CapituloDj c in capitulos)
      <String, Object>{
        'pista_id': c.pistaId,
        'posicion': c.posicion,
        'inicio_seg': c.inicio.inMilliseconds / 1000,
        'manda_seg': c.manda.inMilliseconds / 1000,
        'mapa': <List<double>>[
          for (final ({Duration audio, Duration cancion}) m in c.mapa)
            <double>[
              m.audio.inMilliseconds / 1000,
              m.cancion.inMilliseconds / 1000,
            ],
        ],
      },
  ]),
  contenidoEditable: false,
);
