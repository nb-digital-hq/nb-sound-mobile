import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../data/db/database.dart';
import '../../../data/models/manifest_dto.dart';

// Mapea los DTOs del manifest (docs/architecture/pc-contract.md §4.3) a companions de Drift.
// Las `*_url` relativas del PC se guardan en las columnas `*_path`; el resolver
// de medios las trata como "remotas no descargadas" hasta la tanda offline.

ArtistasCompanion toArtistaCompanion(ArtistaDto d) => ArtistasCompanion.insert(
  id: Value(d.id),
  nombre: d.nombre,
  imagenPath: Value(d.imagenUrl),
  syncVersion: Value(d.syncVersion),
);

AlbumsCompanion toAlbumCompanion(AlbumDto d) => AlbumsCompanion.insert(
  id: Value(d.id),
  titulo: d.titulo,
  artistaId: Value(d.artistaId),
  tipo: Value(d.tipo),
  anio: Value(d.anio),
  coverPath: Value(d.coverUrl),
  syncVersion: Value(d.syncVersion),
);

PistasCompanion toPistaCompanion(PistaDto d) => PistasCompanion.insert(
  id: Value(d.id),
  titulo: d.titulo,
  artistaNombre: d.artistaNombre,
  albumTitulo: Value(d.albumTitulo),
  albumId: Value(d.albumId),
  artistaId: Value(d.artistaId),
  trackNumber: Value(d.trackNumber),
  duracionSeg: Value(d.duracionSeg),
  anio: Value(d.anio),
  genero: Value(d.genero),
  isrc: Value(d.isrc),
  hashSha256: Value(d.hashSha256),
  bpm: Value(d.bpm),
  energy: Value(d.energy),
  keyMusical: Value(d.key),
  coverPath: Value(d.coverUrl),
  lyricsPath: Value(d.lyricsUrl),
  audioPath: Value(d.audioUrl),
  syncVersion: Value(d.syncVersion),
  verificada: Value(d.verificada),
);

PlaylistsCompanion toPlaylistCompanion(PlaylistDto d) {
  final ActuacionDjDto? dj = d.dj;
  return PlaylistsCompanion.insert(
    id: Value(d.id),
    nombre: d.nombre,
    tipo: Value(d.tipo),
    autoKey: Value(d.autoKey),
    syncVersion: Value(d.syncVersion),
    subtipo: Value(d.subtipo),
    descripcion: Value(d.descripcion),
    djSesionId: Value(dj?.sesionId),
    djRevision: Value(dj?.revision),
    djAudioUrl: Value(dj?.audioUrl),
    djHash: Value(dj?.hashSha256),
    djBytes: Value(dj?.bytes),
    djDuracionSeg: Value(dj?.duracionSeg),
    djCapitulos: Value(
      jsonEncode(<Map<String, dynamic>>[
        for (final CapituloDjDto c in dj?.capitulos ?? const <CapituloDjDto>[])
          c.toJson(),
      ]),
    ),
    // Sin actuación, lo que diga el contrato de siempre: las del PC no se
    // editan en el teléfono de todos modos.
    contenidoEditable: Value(dj?.contenidoEditable ?? true),
  );
}

/// Filas de pertenencia de una playlist, en el orden de `pistaIds`.
List<PlaylistPistasCompanion> toPlaylistPistas(PlaylistDto d) =>
    <PlaylistPistasCompanion>[
      for (int i = 0; i < d.pistaIds.length; i++)
        PlaylistPistasCompanion.insert(
          playlistId: d.id,
          pistaId: d.pistaIds[i],
          posicion: i,
        ),
    ];
