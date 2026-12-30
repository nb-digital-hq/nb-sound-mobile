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

/// Un PC de mentira con su catálogo entero y lo que se le sube.
class _Pc implements HttpClientAdapter {
  _Pc(this.version, this.pistas, {this.playlists = const <int, String>{}});

  int version;
  final Map<int, (String, String?)> pistas;
  final Map<int, String> playlists;
  bool falla = false;
  final List<dynamic> subido = <dynamic>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? cuerpo,
    Future<void>? cancelar,
  ) async {
    Map<String, dynamic> r = <String, dynamic>{};
    if (o.path.contains('/history')) {
      subido.add(o.data);
      r = <String, dynamic>{'ok': true};
    } else if (o.path.contains('/manifest')) {
      final int desde = o.queryParameters['since'] as int;
      if (falla && desde == 0) {
        return ResponseBody.fromString('', 500);
      }
      r = <String, dynamic>{
        'has_more': false,
        'next_since': version,
        'sync_version_actual': version,
        'pistas': <dynamic>[
          if (desde < version)
            for (final MapEntry<int, (String, String?)> p in pistas.entries)
              <String, dynamic>{
                'id': p.key,
                'titulo': p.value.$1,
                'artista_nombre': 'Artista',
                'hash_sha256': p.value.$2,
                'sync_version': p.key,
                'favorita': false,
              },
        ],
        'playlists': <dynamic>[
          for (final MapEntry<int, String> p in playlists.entries)
            <String, dynamic>{
              'id': p.key,
              'nombre': p.value,
              'sync_version': 1,
              'pistas': <dynamic>[],
            },
        ],
      };
    }
    return ResponseBody.fromString(
      jsonEncode(r),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  Future<SyncResult> sincronizar(_Pc pc, String huella) =>
      SyncRepository(
        db: db,
        dioFor: (PairedPc p) =>
            Dio(BaseOptions(baseUrl: p.baseUrl))..httpClientAdapter = pc,
      ).sync(
        PairedPc(
          deviceToken: 't',
          fingerprint: huella,
          host: '192.168.1.40',
          port: 8731,
          nombre: 'PC',
        ),
      );

  Future<List<int>> ids(String sql) async =>
      (await db.customSelect(sql).get()).map((f) => f.read<int>('n')).toList();

  /// Lo que el teléfono guarda de tres canciones del PC de antes y una suya.
  Future<void> usarElTelefono() async {
    await sincronizar(
      _Pc(
        900,
        <int, (String, String?)>{
          1: ('Mareas', 'aaa'),
          2: ('Faro', null),
          3: ('Solo allí', 'ccc'),
        },
        playlists: <int, String>{5: 'Viaje', 6: 'Otra'},
      ),
      'uno',
    );
    final DateTime ya = DateTime.utc(2026, 12, 30);
    await db.customStatement(
      "INSERT INTO playlists_locales (id, nombre, creado_en, actualizado_en) "
      "VALUES (1, 'Mía', 0, 0)",
    );
    for (final int id in <int>[1, 2, 3, -7]) {
      await db.customStatement(
        'INSERT INTO playlist_local_pistas VALUES (1, $id, $id)',
      );
      await db
          .into(db.historialLocal)
          .insert(
            HistorialLocalCompanion.insert(pistaId: id, reproducidoEn: ya),
          );
      await db
          .into(db.descargasAudio)
          .insert(
            DescargasAudioCompanion.insert(
              pistaId: Value<int>(id),
              estado: const Value<String>('done'),
              actualizadoEn: ya,
            ),
          );
    }
    await db.favoritesDao.setFavorita(2, true, cuando: ya);
    await db.customStatement(
      'INSERT INTO playlists_guardadas VALUES (5, 0), (6, 0)',
    );
  }

  final Map<int, (String, String?)> nuevo = <int, (String, String?)>{
    1: ('Otra cosa', 'zzz'),
    2: ('Mareas', 'aaa'),
    8: ('FARO', 'nueva copia'),
  };

  Future<void> comprobar(_Pc pc, SyncResult r) async {
    const String mia =
        'SELECT pista_id AS n FROM playlist_local_pistas ORDER BY posicion';
    // 1 → 2 por su huella, 2 → 8 por su nombre, 3 no está, y lo del teléfono no cambia.
    expect(await ids(mia), <int>[-7, 2, 8]);
    expect(
      await ids('SELECT pista_id AS n FROM historial_local ORDER BY id'),
      <int>[2, 8, -7],
    );
    expect(await db.favoritesDao.watchFavoritasIds().first, <int>{8});
    expect(await ids('SELECT playlist_id AS n FROM playlists_guardadas'), <int>[
      4,
    ]);
    expect(await ids('SELECT id AS n FROM pistas ORDER BY id'), <int>[1, 2, 8]);
    expect(r.pistasBorradas.toSet(), <int>{1, 2, 3});
    expect(r.pistasPorBajar.toSet(), <int>{2, 8});
    final Map<String, dynamic> subido =
        jsonDecode(jsonEncode(pc.subido.single)) as Map<String, dynamic>;
    expect(<Object?>[
      for (final dynamic h in subido['historial'] as List<dynamic>)
        (h as Map<String, dynamic>)['pista_id'],
    ], containsAll(<int>[2, 8]));
  }

  _Pc pcNuevo(int version) =>
      _Pc(version, nuevo, playlists: <int, String>{4: 'Viaje'});

  test('con otro PC, lo del teléfono pasa a los números de allí', () async {
    await usarElTelefono();
    final _Pc pc = pcNuevo(5000);
    await comprobar(pc, await sincronizar(pc, 'dos'));
    // La siguiente ya es una sincronización corriente.
    final SyncResult r = await sincronizar(pc, 'dos');
    expect(r.pistas + r.pistasBorradas.length + r.pistasPorBajar.length, 0);
  });

  test('el mismo PC empezado de cero se nota por su versión', () async {
    await usarElTelefono();
    final _Pc pc = pcNuevo(40);
    await comprobar(pc, await sincronizar(pc, 'uno'));
  });

  test('si se corta, la siguiente sigue donde estaba', () async {
    await usarElTelefono();
    final _Pc pc = pcNuevo(5000)..falla = true;
    await expectLater(sincronizar(pc, 'dos'), throwsA(isA<DioException>()));
    expect(pc.subido, isEmpty);
    pc.falla = false;
    await comprobar(pc, await sincronizar(pc, 'dos'));
  });

  test('quien viene de una versión anterior no pierde nada', () async {
    await usarElTelefono();
    await db.syncStateDao.borrarValor(SyncStateDao.kPcDelCatalogo);
    final SyncResult r = await sincronizar(
      _Pc(901, <int, (String, String?)>{1: ('Mareas', 'aaa')}),
      'uno',
    );
    expect(r.pistasBorradas, isEmpty);
    expect(await ids('SELECT id AS n FROM pistas ORDER BY id'), <int>[1, 2, 3]);
  });
}
