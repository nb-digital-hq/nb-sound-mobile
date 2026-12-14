import 'package:drift/drift.dart';

import '../../../core/i18n/i18n.dart';
import '../../../data/db/database.dart';
import '../data/local_media_channel.dart';
import 'local_ids.dart';

/// Marcas guardadas en la base de datos cuando el dispositivo no aporta
/// artista o álbum. Son identificadores estables, no texto de interfaz: se
/// traducen al mostrarse con [artistaVisible] y [albumVisible], así cambiar de
/// idioma no obliga a volver a escanear.
const String kArtistaDesconocido = 'Artista desconocido';
const String kAlbumDesconocido = 'Álbum desconocido';

/// Nombre de artista para mostrar (traduce la marca de desconocido).
String artistaVisible(String nombre) =>
    nombre == kArtistaDesconocido ? tr('Artista desconocido') : nombre;

/// Título de álbum para mostrar (traduce la marca de desconocido).
String albumVisible(String titulo) =>
    titulo == kAlbumDesconocido ? tr('Álbum desconocido') : titulo;

/// Companions resultantes de mapear un escaneo de MediaStore al catálogo local.
typedef CatalogoLocal = ({
  List<ArtistasCompanion> artistas,
  List<AlbumsCompanion> albums,
  List<PistasCompanion> pistas,
});

/// Convierte el escaneo de MediaStore en filas de catálogo con `origen='local'`
/// e **ids negativos** (ver local_ids.dart). Crea álbumes/artistas locales para
/// las pistas que sí traen esa metadata; las que no, quedan **flotantes**
/// (`albumId`/`artistaId` null). Función pura (no toca BD ni canales).
CatalogoLocal mapearEscaneo(List<LocalSong> canciones) {
  final Map<int, ArtistasCompanion> artistas = <int, ArtistasCompanion>{};
  final Map<int, AlbumsCompanion> albums = <int, AlbumsCompanion>{};
  final List<PistasCompanion> pistas = <PistasCompanion>[];

  for (final LocalSong s in canciones) {
    final int pistaId = idLocalPista(s.id);
    final int? albumId = idLocalAlbum(s.albumId);
    final int? artistaId = idLocalArtista(s.artistId);

    // Artista local (si MediaStore aporta artistId).
    if (artistaId != null && !artistas.containsKey(artistaId)) {
      artistas[artistaId] = ArtistasCompanion.insert(
        id: Value<int>(artistaId),
        nombre: s.artist ?? kArtistaDesconocido,
        origen: const Value<String>(origenLocal),
      );
    }
    // Álbum local (si MediaStore aporta albumId). La carátula nace null y la
    // rellena después, de forma incremental, la extracción de la carátula
    // embebida (canal nativo `artwork` y esquema `localart://`), porque leerla
    // aquí haría el escaneo tan lento como el número de pistas.
    if (albumId != null && !albums.containsKey(albumId)) {
      albums[albumId] = AlbumsCompanion.insert(
        id: Value<int>(albumId),
        titulo: s.album ?? kAlbumDesconocido,
        artistaId: Value<int?>(artistaId),
        anio: Value<int?>(s.year),
        origen: const Value<String>(origenLocal),
      );
    }

    pistas.add(
      PistasCompanion.insert(
        id: Value<int>(pistaId),
        titulo: s.title,
        artistaNombre: s.artist ?? kArtistaDesconocido,
        albumTitulo: Value<String?>(s.album),
        albumId: Value<int?>(albumId),
        artistaId: Value<int?>(artistaId),
        trackNumber: Value<int?>(s.track),
        duracionSeg: Value<double>(s.durationMs / 1000.0),
        anio: Value<int?>(s.year),
        audioPath: Value<String?>(s.uri),
        origen: const Value<String>(origenLocal),
      ),
    );
  }

  return (
    artistas: artistas.values.toList(growable: false),
    albums: albums.values.toList(growable: false),
    pistas: pistas,
  );
}
