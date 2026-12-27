import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/data/db/database.dart';
import 'package:nb_sound_mobile/data/db/seed/dev_seed.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() async {
    await db.close();
  });

  test('CatalogDao: upsert idempotente y el PC gana en metadata', () async {
    await db.catalogDao.upsertArtistas(<ArtistasCompanion>[
      ArtistasCompanion.insert(id: const Value(1), nombre: 'Los Satelites'),
    ]);
    // Mismo id, nuevo nombre → debe sobrescribir, no duplicar.
    await db.catalogDao.upsertArtistas(<ArtistasCompanion>[
      ArtistasCompanion.insert(
        id: const Value(1),
        nombre: 'Los Satelites (PC)',
      ),
    ]);

    final List<Artista> artistas = await db.catalogDao.watchArtistas().first;
    expect(artistas.length, 1);
    expect(artistas.single.nombre, 'Los Satelites (PC)');
  });

  test(
    'una playlist abierta se entera de que su actuación está lista',
    () async {
      PlaylistsCompanion fila({String? audio}) => PlaylistsCompanion.insert(
        id: const Value(5),
        nombre: 'Sesión',
        djSesionId: const Value(1),
        djRevision: const Value(4),
        djAudioUrl: Value(audio),
      );
      await db.catalogDao.upsertPlaylists(<PlaylistsCompanion>[fila()]);
      final Future<void> visto = expectLater(
        db.catalogDao.watchPlaylist(5).map((Playlist? p) => p?.djAudioUrl),
        emitsInOrder(<Object?>[null, '/api/v1/dj/5/audio']),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await db.catalogDao.upsertPlaylists(<PlaylistsCompanion>[
        fila(audio: '/api/v1/dj/5/audio'),
      ]);
      await visto;
    },
  );

  test('HistoryDao: append + recientes distintos por orden temporal', () async {
    await db.catalogDao.upsertPistas(<PistasCompanion>[
      PistasCompanion.insert(
        id: const Value(1),
        titulo: 'A',
        artistaNombre: 'X',
      ),
      PistasCompanion.insert(
        id: const Value(2),
        titulo: 'B',
        artistaNombre: 'X',
      ),
    ]);
    await db.historyDao.registrarReproduccion(1);
    await db.historyDao.registrarReproduccion(2);
    await db.historyDao.registrarReproduccion(1);

    final List<Pista> recientes = await db.historyDao.watchRecientes().first;
    // La más reciente (1) primero, distintas, sin repetir.
    expect(recientes.map((Pista p) => p.id).toList(), <int>[1, 2]);

    final List<HistorialEntry> pendientes = await db.historyDao.noSubidos();
    expect(pendientes.length, 3); // el historial es append, no se deduplica
  });

  test('HistoryDao: más escuchadas y conteo por artista', () async {
    await db.catalogDao.upsertArtistas(<ArtistasCompanion>[
      ArtistasCompanion.insert(id: const Value(10), nombre: 'A'),
      ArtistasCompanion.insert(id: const Value(20), nombre: 'B'),
    ]);
    await db.catalogDao.upsertPistas(<PistasCompanion>[
      PistasCompanion.insert(
        id: const Value(1),
        titulo: 'p1',
        artistaNombre: 'A',
        artistaId: const Value(10),
      ),
      PistasCompanion.insert(
        id: const Value(2),
        titulo: 'p2',
        artistaNombre: 'A',
        artistaId: const Value(10),
      ),
      PistasCompanion.insert(
        id: const Value(3),
        titulo: 'p3',
        artistaNombre: 'B',
        artistaId: const Value(20),
      ),
    ]);
    // Reproducciones: p1×3, p2×1, p3×2.
    for (int i = 0; i < 3; i++) {
      await db.historyDao.registrarReproduccion(1);
    }
    await db.historyDao.registrarReproduccion(2);
    for (int i = 0; i < 2; i++) {
      await db.historyDao.registrarReproduccion(3);
    }

    final List<Pista> mas = await db.historyDao.watchMasEscuchadas().first;
    // Orden por nº de reproducciones desc: p1(3) > p3(2) > p2(1).
    expect(mas.map((Pista p) => p.id).toList(), <int>[1, 3, 2]);

    final Map<int, int> conteo = await db.historyDao
        .watchConteoPorArtista()
        .first;
    expect(conteo[10], 4); // p1(3) + p2(1)
    expect(conteo[20], 2); // p3(2)
  });

  test('FavoritesDao: merge last-write-wins por timestamp', () async {
    final DateTime older = DateTime.utc(2026, 1, 1);
    final DateTime newer = DateTime.utc(2026, 2, 1);

    await db.favoritesDao.setFavorita(1, true, cuando: newer);
    // Escritura más antigua: se ignora (no pisa la más nueva).
    await db.favoritesDao.setFavorita(1, false, cuando: older);
    expect(await db.favoritesDao.esFavorita(1), isTrue);

    // Escritura más nueva: sí aplica.
    await db.favoritesDao.setFavorita(
      1,
      false,
      cuando: DateTime.utc(2026, 3, 1),
    );
    expect(await db.favoritesDao.esFavorita(1), isFalse);
  });

  test('Seed de desarrollo: puebla el catálogo y es idempotente', () async {
    await seedDevData(db);
    expect(await db.catalogDao.contarPistas(), demoPistas.length);

    final List<Album> albums = await db.catalogDao.watchAlbums().first;
    expect(albums.length, demoAlbums.length);

    final List<Pista> favoritas = await db.favoritesDao.watchFavoritas().first;
    expect(favoritas, isNotEmpty); // el seed marca varias pistas como favoritas

    // Segunda invocación no duplica (upserts idempotentes).
    await seedDevData(db);
    expect(await db.catalogDao.contarPistas(), demoPistas.length);
  });

  test('Playlists del seed tienen pistas en orden', () async {
    await seedDevData(db);
    // Playlist 4 = "Lo mejor de Lúa Marino": todas las pistas del artista 1,
    // en el orden declarado.
    final List<Pista> pistas = await db.catalogDao
        .watchPistasDePlaylist(4)
        .first;
    expect(pistas.map((Pista p) => p.id), <int>[1, 4, 2, 5, 3]);
    expect(pistas.every((Pista p) => p.artistaId == 1), isTrue);
  });
}
