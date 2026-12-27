import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../data/db/database.dart';
import '../../../core/i18n/i18n.dart';

/// Saludo según la hora del día (0–23), ("Buenos días/tardes/
/// noches"). Pura y testeable.
String saludoPorHora(int hora) {
  if (hora >= 5 && hora < 12) {
    return tr('Buenos días');
  }
  if (hora >= 12 && hora < 20) {
    return tr('Buenas tardes');
  }
  return tr('Buenas noches');
}

/// Semilla de la sesión: un valor estable mientras la app está abierta y distinto
/// en cada arranque. Permite que Inicio **rote** sus selecciones (novedades,
/// clásicos, explora, artistas) en cada apertura sin que cambien al hacer scroll
/// (se calcula una sola vez por sesión). Así la pestaña se siente "viva" aunque no
/// entren canciones nuevas: muestra otras que no se habían mostrado.
final Provider<int> sessionSeedProvider = Provider<int>(
  (Ref ref) => DateTime.now().microsecondsSinceEpoch & 0x7fffffff,
);

/// Devuelve [count] elementos de [items] empezando en `offset` y dando la vuelta
/// (ventana rotada). Pura y testeable. Permite mostrar una porción distinta del
/// mismo pool ordenado en cada sesión.
List<T> rotarVentana<T>(List<T> items, int offset, int count) {
  if (items.isEmpty || count <= 0) {
    return <T>[];
  }
  final int n = items.length;
  final int o = ((offset % n) + n) % n;
  final int k = count < n ? count : n;
  return <T>[for (int i = 0; i < k; i++) items[(o + i) % n]];
}

// Providers de solo lectura sobre la réplica de catálogo (reactivos vía Drift).

final StreamProvider<List<Album>> albumsProvider = StreamProvider<List<Album>>((
  Ref ref,
) {
  return ref.watch(catalogDaoProvider).watchAlbums();
});

final StreamProvider<List<Artista>> artistasProvider =
    StreamProvider<List<Artista>>((Ref ref) {
      return ref.watch(catalogDaoProvider).watchArtistas();
    });

final StreamProvider<List<Pista>> pistasProvider = StreamProvider<List<Pista>>((
  Ref ref,
) {
  return ref.watch(catalogDaoProvider).watchPistas();
});

final StreamProvider<List<Playlist>> playlistsProvider =
    StreamProvider<List<Playlist>>((Ref ref) {
      return ref.watch(catalogDaoProvider).watchPlaylists();
    });

/// Ids de las playlists del PC que el usuario guardó/sigue (reactivo).
final StreamProvider<Set<int>> playlistsGuardadasIdsProvider =
    StreamProvider<Set<int>>((Ref ref) {
      return ref.watch(followedPlaylistsDaoProvider).watchGuardadasIds();
    });

/// Playlists del PC **guardadas** (viven en "Tus playlists"). Conserva el orden
/// de [playlistsProvider] (alfabético).
final Provider<List<Playlist>> playlistsGuardadasProvider =
    Provider<List<Playlist>>((Ref ref) {
      final List<Playlist> todas =
          ref.watch(playlistsProvider).value ?? const <Playlist>[];
      final Set<int> guardadas =
          ref.watch(playlistsGuardadasIdsProvider).value ?? const <int>{};
      return <Playlist>[
        for (final Playlist p in todas)
          if (guardadas.contains(p.id)) p,
      ];
    });

/// Playlists del PC **no guardadas** (sección "Del PC").
final Provider<List<Playlist>> playlistsDelPcNoGuardadasProvider =
    Provider<List<Playlist>>((Ref ref) {
      final List<Playlist> todas =
          ref.watch(playlistsProvider).value ?? const <Playlist>[];
      final Set<int> guardadas =
          ref.watch(playlistsGuardadasIdsProvider).value ?? const <int>{};
      return <Playlist>[
        for (final Playlist p in todas)
          if (!guardadas.contains(p.id)) p,
      ];
    });

/// True si la playlist del PC [id] está guardada (reactivo).
final playlistGuardadaProvider = Provider.family<bool, int>((Ref ref, int id) {
  return (ref.watch(playlistsGuardadasIdsProvider).value ?? const <int>{})
      .contains(id);
});

final StreamProvider<List<Pista>> recientesProvider =
    StreamProvider<List<Pista>>((Ref ref) {
      return ref.watch(historyDaoProvider).watchRecientes();
    });

final StreamProvider<List<Pista>> favoritasProvider =
    StreamProvider<List<Pista>>((Ref ref) {
      return ref.watch(favoritesDaoProvider).watchFavoritas();
    });

final StreamProvider<Set<int>> favoritasIdsProvider = StreamProvider<Set<int>>((
  Ref ref,
) {
  return ref.watch(favoritesDaoProvider).watchFavoritasIds();
});

// ── Inicio dinámico (refleja gustos + selecciones del catálogo) ───────────────
final StreamProvider<List<Pista>> masEscuchadasProvider =
    StreamProvider<List<Pista>>((Ref ref) {
      return ref.watch(historyDaoProvider).watchMasEscuchadas();
    });

final StreamProvider<Map<int, int>> conteoPorArtistaProvider =
    StreamProvider<Map<int, int>>((Ref ref) {
      return ref.watch(historyDaoProvider).watchConteoPorArtista();
    });

/// Nº de reproducciones por pista (pistaId → conteo), para ordenar "Populares".
final StreamProvider<Map<int, int>> conteoPorPistaProvider =
    StreamProvider<Map<int, int>>((Ref ref) {
      return ref.watch(historyDaoProvider).watchConteoPorPista();
    });

/// Pistas de un artista ordenadas por **popularidad** (nº de reproducciones desc,
/// desempate alfabético): la página de artista muestra primero lo más escuchado,
///. Pura sobre las pistas + el mapa de conteos.
List<Pista> pistasPorPopularidad(List<Pista> pistas, Map<int, int> conteo) {
  final List<Pista> out = pistas.toList()
    ..sort((Pista a, Pista b) {
      final int c = (conteo[b.id] ?? 0).compareTo(conteo[a.id] ?? 0);
      return c != 0
          ? c
          : a.titulo.toLowerCase().compareTo(b.titulo.toLowerCase());
    });
  return out;
}

/// "Radio" local para el autoplay: cuando la cola se acaba, genera [n] pistas
/// relacionadas con [semilla] de la biblioteca, sin repetir [excluir] ni la
/// semilla. Prioriza mismo artista → mismo género → resto del catálogo, barajando
/// dentro de cada grupo (estable por [seed]). Pura y testeable.
List<Pista> generarAutoplay({
  required Pista semilla,
  required List<Pista> catalogo,
  required Set<int> excluir,
  int n = 10,
  int? seed,
}) {
  if (n <= 0 || catalogo.isEmpty) {
    return const <Pista>[];
  }
  final Random rnd = Random(seed ?? semilla.id);
  bool elegible(Pista p) => p.id != semilla.id && !excluir.contains(p.id);
  final List<Pista> mismoArtista = <Pista>[
    for (final Pista p in catalogo)
      if (elegible(p) &&
          semilla.artistaId != null &&
          p.artistaId == semilla.artistaId)
        p,
  ]..shuffle(rnd);
  final List<Pista> mismoGenero = <Pista>[
    for (final Pista p in catalogo)
      if (elegible(p) &&
          semilla.genero != null &&
          (semilla.genero?.isNotEmpty ?? false) &&
          p.genero == semilla.genero)
        p,
  ]..shuffle(rnd);
  final List<Pista> resto = <Pista>[
    for (final Pista p in catalogo)
      if (elegible(p)) p,
  ]..shuffle(rnd);

  final List<Pista> out = <Pista>[];
  final Set<int> vistos = <int>{};
  void agregar(List<Pista> src) {
    for (final Pista p in src) {
      if (out.length >= n) {
        return;
      }
      if (vistos.add(p.id)) {
        out.add(p);
      }
    }
  }

  agregar(mismoArtista);
  agregar(mismoGenero);
  agregar(resto);
  return out;
}

/// Artistas más escuchados del usuario, rotando por sesión entre los favoritos
/// (para que "Artistas para ti" varíe en cada apertura). Si aún no hay historial,
/// cae a una muestra del catálogo para que la sección no quede vacía.
final Provider<List<Artista>> topArtistasProvider = Provider<List<Artista>>((
  Ref ref,
) {
  final List<Artista> artistas =
      ref.watch(artistasProvider).value ?? const <Artista>[];
  if (artistas.isEmpty) {
    return const <Artista>[];
  }
  final int seed = ref.watch(sessionSeedProvider);
  final Map<int, int> conteo =
      ref.watch(conteoPorArtistaProvider).value ?? const <int, int>{};
  if (conteo.isEmpty) {
    // Sin historial: muestra del catálogo barajada por sesión.
    final List<Artista> muestra = artistas.toList()..shuffle(Random(seed));
    return muestra.take(24).toList();
  }
  final Map<int, Artista> porId = <int, Artista>{
    for (final Artista a in artistas) a.id: a,
  };
  final List<int> ids = conteo.keys.toList()
    ..sort((int a, int b) => conteo[b]!.compareTo(conteo[a]!));
  final List<Artista> top = <Artista>[
    for (final int id in ids)
      if (porId[id] case final Artista a) a,
  ];
  // Pool de los más escuchados, rotado por sesión.
  return rotarVentana(top.take(36).toList(), seed, 24);
});

/// Álbumes recientes por año (novedades), rotando por sesión dentro del pool de
/// los más recientes: cada apertura puede mostrar otras novedades aún no vistas.
final Provider<List<Album>> novedadesAlbumsProvider = Provider<List<Album>>((
  Ref ref,
) {
  final List<Album> albums = ref.watch(albumsProvider).value ?? const <Album>[];
  final int seed = ref.watch(sessionSeedProvider);
  final List<Album> conAnio = <Album>[
    for (final Album a in albums)
      if (a.anio != null) a,
  ]..sort((Album a, Album b) => b.anio!.compareTo(a.anio!));
  return rotarVentana(conAnio.take(40).toList(), seed, 24);
});

/// Álbumes más antiguos por año (clásicos), rotando por sesión.
final Provider<List<Album>> clasicosAlbumsProvider = Provider<List<Album>>((
  Ref ref,
) {
  final List<Album> albums = ref.watch(albumsProvider).value ?? const <Album>[];
  final int seed = ref.watch(sessionSeedProvider);
  final List<Album> conAnio = <Album>[
    for (final Album a in albums)
      if (a.anio != null) a,
  ]..sort((Album a, Album b) => a.anio!.compareTo(b.anio!));
  return rotarVentana(conAnio.take(40).toList(), seed, 24);
});

/// Muestra del catálogo para "Explora", barajada de forma **estable por sesión**
/// (no cambia al hacer scroll, sí en cada apertura). Cap generoso; la pantalla
/// recorta según el ancho.
final Provider<List<Album>> exploraAlbumsProvider = Provider<List<Album>>((
  Ref ref,
) {
  final List<Album> albums =
      (ref.watch(albumsProvider).value ?? const <Album>[]).toList();
  if (albums.isEmpty) {
    return const <Album>[];
  }
  albums.shuffle(Random(ref.watch(sessionSeedProvider)));
  return albums.take(36).toList();
});

// ── Detalle ────────────────────────────────────────────────────────────────
final albumProvider = StreamProvider.family<Album?, int>((Ref ref, int id) {
  return ref.watch(catalogDaoProvider).watchAlbum(id);
});

final artistaProvider = StreamProvider.family<Artista?, int>((Ref ref, int id) {
  return ref.watch(catalogDaoProvider).watchArtista(id);
});

final playlistProvider = StreamProvider.family<Playlist?, int>((
  Ref ref,
  int id,
) {
  return ref.watch(catalogDaoProvider).watchPlaylist(id);
});

final pistasDeAlbumProvider = StreamProvider.family<List<Pista>, int>((
  Ref ref,
  int albumId,
) {
  return ref.watch(catalogDaoProvider).watchPistasDeAlbum(albumId);
});

final pistasDeArtistaProvider = StreamProvider.family<List<Pista>, int>((
  Ref ref,
  int artistaId,
) {
  return ref.watch(catalogDaoProvider).watchPistasDeArtista(artistaId);
});

final albumsDeArtistaProvider = StreamProvider.family<List<Album>, int>((
  Ref ref,
  int artistaId,
) {
  return ref.watch(catalogDaoProvider).watchAlbumsDeArtista(artistaId);
});

final pistasDePlaylistProvider = StreamProvider.family<List<Pista>, int>((
  Ref ref,
  int playlistId,
) {
  return ref.watch(catalogDaoProvider).watchPistasDePlaylist(playlistId);
});

// ── Playlists locales (del teléfono, editables) ──────────────────────────────
final StreamProvider<List<PlaylistLocal>> playlistsLocalesProvider =
    StreamProvider<List<PlaylistLocal>>((Ref ref) {
      return ref.watch(localPlaylistsDaoProvider).watchPlaylists();
    });

final StreamProvider<Map<int, int>> conteosPlaylistsLocalesProvider =
    StreamProvider<Map<int, int>>((Ref ref) {
      return ref.watch(localPlaylistsDaoProvider).watchConteos();
    });

final playlistLocalProvider = StreamProvider.family<PlaylistLocal?, int>((
  Ref ref,
  int id,
) {
  return ref.watch(localPlaylistsDaoProvider).watchPlaylist(id);
});

final pistasDePlaylistLocalProvider = StreamProvider.family<List<Pista>, int>((
  Ref ref,
  int playlistId,
) {
  return ref.watch(localPlaylistsDaoProvider).watchPistas(playlistId);
});

// ── Búsqueda ─────────────────────────────────────────────────────────────
class BusquedaQuery extends Notifier<String> {
  @override
  String build() => '';

  void set(String query) => state = query;
}

final NotifierProvider<BusquedaQuery, String> busquedaQueryProvider =
    NotifierProvider<BusquedaQuery, String>(BusquedaQuery.new);

// La búsqueda principal (difusa, multi-tipo) vive en `search_providers.dart`
// (`resultadosBusquedaProvider`). Aquí solo queda el estado de la query.
