import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/core/security/secure_store.dart';
import 'package:nb_sound_mobile/data/db/daos/sync_state_dao.dart';
import 'package:nb_sound_mobile/data/db/database.dart';
import 'package:nb_sound_mobile/features/sync/data/sync_repository.dart';

/// Adaptador HTTP programable: enruta por método + path + query.
class _RouteAdapter implements HttpClientAdapter {
  _RouteAdapter(this.handler);
  final (int, Map<String, dynamic>) Function(RequestOptions) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (int status, Map<String, dynamic> body) = handler(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const PairedPc _pc = PairedPc(
  deviceToken: 't',
  fingerprint: 'fp',
  host: '192.168.1.40',
  port: 8731,
  nombre: 'PC',
);

SyncRepository _repoWith(
  AppDatabase db,
  (int, Map<String, dynamic>) Function(RequestOptions) handler,
) {
  final _RouteAdapter adapter = _RouteAdapter(handler);
  return SyncRepository(
    db: db,
    dioFor: (PairedPc pc) {
      final Dio dio = Dio(BaseOptions(baseUrl: pc.baseUrl));
      dio.httpClientAdapter = adapter;
      return dio;
    },
  );
}

Map<String, dynamic> _pista(
  int id,
  String titulo, {
  bool favorita = false,
  String? favTs,
}) => <String, dynamic>{
  'id': id,
  'titulo': titulo,
  'artista_nombre': 'Artista',
  'sync_version': id,
  'favorita': favorita,
  'favorita_actualizada_en': ?favTs,
  'audio_url': '/api/v1/track/$id/audio',
  'cover_url': '/api/v1/asset/cover/$id',
};

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  test('sync aplica altas/cambios + tombstones y avanza la versión', () async {
    // Pista preexistente que el PC borrará vía tombstone.
    await db.catalogDao.upsertPistas(<PistasCompanion>[
      PistasCompanion.insert(
        id: const Value(999),
        titulo: 'Vieja',
        artistaNombre: 'X',
      ),
    ]);

    int sinceOf(RequestOptions o) =>
        int.parse('${o.queryParameters['since'] ?? 0}');

    final SyncRepository repo = _repoWith(db, (RequestOptions o) {
      if (o.path.contains('/history')) {
        return (200, <String, dynamic>{'ok': true});
      }
      // manifest paginado: página 1 (since 0) y página 2 (since 20).
      if (sinceOf(o) == 0) {
        return (
          200,
          <String, dynamic>{
            'has_more': true,
            'next_since': 20,
            'sync_version_actual': 42,
            'artistas': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 1,
                'nombre': 'Los Satelites',
                'sync_version': 1,
              },
            ],
            'albums': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 10,
                'titulo': 'Mareas de cobre',
                'sync_version': 2,
              },
            ],
            'pistas': <Map<String, dynamic>>[_pista(100, 'One More Time')],
          },
        );
      }
      return (
        200,
        <String, dynamic>{
          'has_more': false,
          'next_since': 42,
          'sync_version_actual': 42,
          'pistas': <Map<String, dynamic>>[_pista(101, 'Aerodynamic')],
          'tombstones': <Map<String, dynamic>>[
            <String, dynamic>{'entidad': 'pista', 'entidad_id': 999},
          ],
        },
      );
    });

    final SyncResult r = await repo.sync(_pc);

    expect(r.syncVersion, 42);
    final List<Pista> pistas = await db.catalogDao.watchPistas().first;
    final Set<int> ids = pistas.map((Pista p) => p.id).toSet();
    expect(ids, containsAll(<int>[100, 101]));
    expect(ids.contains(999), isFalse); // borrada por tombstone
    expect((await db.catalogDao.watchAlbums().first).length, 1);
    expect(await db.syncStateDao.getUltimaSyncVersion(), 42);
  });

  test(
    'sync reconcilia favoritos last-write-wins (PC más nuevo gana)',
    () async {
      // Local: pista 100 favorita desde el 1-ene (antiguo).
      await db.catalogDao.upsertPistas(<PistasCompanion>[
        PistasCompanion.insert(
          id: const Value(100),
          titulo: 'X',
          artistaNombre: 'A',
        ),
      ]);
      await db.favoritesDao.setFavorita(
        100,
        true,
        cuando: DateTime.utc(2026, 1, 1),
      );

      final SyncRepository repo = _repoWith(db, (RequestOptions o) {
        if (o.path.contains('/history')) {
          return (200, <String, dynamic>{'ok': true});
        }
        // El PC dice: no favorita, actualizado el 1-feb (más nuevo) → gana.
        return (
          200,
          <String, dynamic>{
            'has_more': false,
            'sync_version_actual': 5,
            'pistas': <Map<String, dynamic>>[
              _pista(
                100,
                'X',
                favorita: false,
                favTs: '2026-02-01T00:00:00.000Z',
              ),
            ],
          },
        );
      });

      await repo.sync(_pc);
      expect(await db.favoritesDao.esFavorita(100), isFalse);
    },
  );

  test(
    'sync sube historial/favoritos no subidos y los marca subidos',
    () async {
      await db.catalogDao.upsertPistas(<PistasCompanion>[
        PistasCompanion.insert(
          id: const Value(7),
          titulo: 'X',
          artistaNombre: 'A',
        ),
      ]);
      await db.historyDao.registrarReproduccion(7);
      await db.favoritesDao.setFavorita(7, true);

      Map<String, dynamic>? sentBody;
      final SyncRepository repo = _repoWith(db, (RequestOptions o) {
        if (o.path.contains('/history')) {
          sentBody = o.data as Map<String, dynamic>;
          return (
            200,
            <String, dynamic>{
              'ok': true,
              'historial_insertado': 1,
              'favoritos_aplicados': 1,
            },
          );
        }
        return (
          200,
          <String, dynamic>{'has_more': false, 'sync_version_actual': 0},
        );
      });

      final SyncResult r = await repo.sync(_pc);

      expect((sentBody?['historial'] as List<dynamic>).length, 1);
      expect((sentBody?['favoritos'] as List<dynamic>).length, 1);
      expect(r.historialSubido, 1);
      expect(await db.historyDao.noSubidos(), isEmpty);
      expect(await db.favoritesDao.noSubidos(), isEmpty);
    },
  );

  test(
    'sync es reanudable: reaplica la página y completa tras un fallo',
    () async {
      int sinceOf(RequestOptions o) =>
          int.parse('${o.queryParameters['since'] ?? 0}');
      bool failedOnce = false;

      final SyncRepository repo = _repoWith(db, (RequestOptions o) {
        if (o.path.contains('/history')) {
          return (200, <String, dynamic>{'ok': true});
        }
        if (sinceOf(o) == 0) {
          return (
            200,
            <String, dynamic>{
              'has_more': true,
              'next_since': 20,
              'sync_version_actual': 30,
              'pistas': <Map<String, dynamic>>[_pista(100, 'Uno')],
            },
          );
        }
        // La 2ª página falla la primera vez (corte de red simulado).
        if (!failedOnce) {
          failedOnce = true;
          return (503, <String, dynamic>{'error': 'corte'});
        }
        return (
          200,
          <String, dynamic>{
            'has_more': false,
            'sync_version_actual': 30,
            'pistas': <Map<String, dynamic>>[_pista(101, 'Dos')],
          },
        );
      });

      // Primer intento falla en la 2ª página; no se avanza la versión.
      await expectLater(repo.sync(_pc), throwsA(isA<DioException>()));
      expect(await db.syncStateDao.getUltimaSyncVersion(), 0);
      expect(
        (await db.catalogDao.watchPistas().first).length,
        1,
      ); // página 1 aplicada

      // Reintento: reaplica página 1 (idempotente) y completa.
      final SyncResult r = await repo.sync(_pc);
      expect(r.syncVersion, 30);
      final List<int> ids =
          (await db.catalogDao.watchPistas().first)
              .map((Pista p) => p.id)
              .toList()
            ..sort();
      expect(ids, <int>[100, 101]); // sin duplicados
      expect(await db.syncStateDao.getUltimaSyncVersion(), 30);
    },
  );

  test(
    'sync incremental (since>0) recolecta ids de delta y de tombstones',
    () async {
      // Hay una sync previa: el delta es incremental, no la primera carga.
      await db.syncStateDao.setUltimaSyncVersion(5);

      final SyncRepository repo = _repoWith(db, (RequestOptions o) {
        if (o.path.contains('/history')) {
          return (200, <String, dynamic>{'ok': true});
        }
        return (
          200,
          <String, dynamic>{
            'has_more': false,
            'sync_version_actual': 9,
            'artistas': <Map<String, dynamic>>[
              <String, dynamic>{'id': 5, 'nombre': 'A', 'sync_version': 6},
            ],
            'albums': <Map<String, dynamic>>[
              <String, dynamic>{'id': 10, 'titulo': 'Disc', 'sync_version': 7},
            ],
            'pistas': <Map<String, dynamic>>[_pista(100, 'Cambiada')],
            'tombstones': <Map<String, dynamic>>[
              <String, dynamic>{'entidad': 'pista', 'entidad_id': 200},
              <String, dynamic>{'entidad': 'album', 'entidad_id': 11},
              <String, dynamic>{'entidad': 'artista', 'entidad_id': 6},
            ],
          },
        );
      });

      final SyncResult r = await repo.sync(_pc);
      expect(r.pistasDelta, <int>[100]);
      expect(r.albumsDelta, <int>[10]);
      expect(r.artistasDelta, <int>[5]);
      expect(r.pistasBorradas, <int>[200]);
      expect(r.albumsBorrados, <int>[11]);
      expect(r.artistasBorrados, <int>[6]);
    },
  );

  test(
    'primera sync (since=0) NO recolecta delta pero sí tombstones',
    () async {
      final SyncRepository repo = _repoWith(db, (RequestOptions o) {
        if (o.path.contains('/history')) {
          return (200, <String, dynamic>{'ok': true});
        }
        return (
          200,
          <String, dynamic>{
            'has_more': false,
            'sync_version_actual': 3,
            'pistas': <Map<String, dynamic>>[_pista(100, 'Nueva')],
            'tombstones': <Map<String, dynamic>>[
              <String, dynamic>{'entidad': 'pista', 'entidad_id': 200},
            ],
          },
        );
      });

      final SyncResult r = await repo.sync(_pc);
      expect(r.pistasDelta, isEmpty); // primera carga: nada que propagar
      expect(r.pistasBorradas, <int>[200]); // los borrados sí viajan siempre
    },
  );

  test(
    'una tumba vieja no borra la entidad que el PC recreó con el mismo id',
    () async {
      // Caso real: el PC borra la pista 2613 (tumba v23677) y la reimporta con
      // el mismo id (v23679); las dos noticias llegan en la misma página.
      await db.syncStateDao.setUltimaSyncVersion(23000);
      await db.syncStateDao.setValor(SyncStateDao.kReparacionTumbas, '1');
      final SyncRepository repo = _repoWith(db, (RequestOptions o) {
        if (o.path.contains('/history')) {
          return (200, <String, dynamic>{'ok': true});
        }
        return (
          200,
          <String, dynamic>{
            'has_more': false,
            'sync_version_actual': 23818,
            'pistas': <Map<String, dynamic>>[
              <String, dynamic>{
                ..._pista(2613, 'Recreada'),
                'sync_version': 23679,
              },
              <String, dynamic>{
                ..._pista(2612, 'Borrada después'),
                'sync_version': 23600,
              },
            ],
            'tombstones': <Map<String, dynamic>>[
              <String, dynamic>{
                'entidad': 'pista',
                'entidad_id': 2613,
                'sync_version': 23677,
              },
              <String, dynamic>{
                'entidad': 'pista',
                'entidad_id': 2612,
                'sync_version': 23686,
              },
            ],
          },
        );
      });

      final SyncResult r = await repo.sync(_pc);
      expect((await db.catalogDao.getPista(2613))?.titulo, 'Recreada');
      expect(await db.catalogDao.getPista(2612), isNull);
      expect(r.pistasBorradas, <int>[2612]);
    },
  );

  test(
    'entre páginas, la recreación posterior a la tumba no cuenta como borrada',
    () async {
      await db.syncStateDao.setUltimaSyncVersion(10);
      await db.syncStateDao.setValor(SyncStateDao.kReparacionTumbas, '1');
      final SyncRepository repo = _repoWith(db, (RequestOptions o) {
        if (o.path.contains('/history')) {
          return (200, <String, dynamic>{'ok': true});
        }
        final int since = int.parse('${o.queryParameters['since']}');
        return (
          200,
          since == 10
              ? <String, dynamic>{
                  'has_more': true,
                  'next_since': 20,
                  'sync_version_actual': 30,
                  'tombstones': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'entidad': 'pista',
                      'entidad_id': 7,
                      'sync_version': 20,
                    },
                  ],
                }
              : <String, dynamic>{
                  'has_more': false,
                  'sync_version_actual': 30,
                  'pistas': <Map<String, dynamic>>[
                    <String, dynamic>{
                      ..._pista(7, 'Otra vez'),
                      'sync_version': 25,
                    },
                  ],
                },
        );
      });

      final SyncResult r = await repo.sync(_pc);
      expect((await db.catalogDao.getPista(7))?.titulo, 'Otra vez');
      expect(r.pistasBorradas, isEmpty);
    },
  );

  test(
    'la reparación única pide el catálogo entero una vez y solo propaga lo nuevo',
    () async {
      await db.syncStateDao.setUltimaSyncVersion(50);
      final List<int> pedidos = <int>[];
      final SyncRepository repo = _repoWith(db, (RequestOptions o) {
        if (o.path.contains('/history')) {
          return (200, <String, dynamic>{'ok': true});
        }
        pedidos.add(int.parse('${o.queryParameters['since']}'));
        return (
          200,
          <String, dynamic>{
            'has_more': false,
            'sync_version_actual': 60,
            'pistas': <Map<String, dynamic>>[
              <String, dynamic>{..._pista(1, 'Antigua'), 'sync_version': 3},
              <String, dynamic>{..._pista(2, 'Nueva'), 'sync_version': 55},
            ],
          },
        );
      });

      final SyncResult r = await repo.sync(_pc);
      expect(r.pistasDelta, <int>[2]);
      await repo.sync(_pc);
      expect(pedidos, <int>[0, 60]);
      expect(
        await db.syncStateDao.getValor(SyncStateDao.kReparacionTumbas),
        '1',
      );
    },
  );
}
