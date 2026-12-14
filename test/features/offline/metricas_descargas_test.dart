import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/data/db/daos/assets_dao.dart';
import 'package:nb_sound_mobile/data/db/daos/downloads_dao.dart';
import 'package:nb_sound_mobile/data/db/database.dart';
import 'package:nb_sound_mobile/features/offline/application/download_providers.dart';
import 'package:nb_sound_mobile/features/offline/data/download_repository.dart';
import 'package:nb_sound_mobile/features/offline/data/offline_store.dart';

DescargaAudio _fila(
  int id,
  String estado, {
  String lyrics = 'none',
  String stems = 'none',
}) => DescargaAudio(
  pistaId: id,
  estado: estado,
  bytes: 0,
  lyricsEstado: lyrics,
  stemsEstado: stems,
  stemsBytes: 0,
  actualizadoEn: DateTime.utc(2026),
);

void main() {
  group('calcularMetricasDescargas', () {
    test(
      'lo que el PC no tiene no cuenta como pendiente: la barra llega al 100 %',
      () {
        final MetricasDescargas m = calcularMetricasDescargas(
          pistasPc: 3,
          albumesPc: 2,
          artistasPc: 2,
          descargas: <DescargaAudio>[
            _fila(1, 'done', lyrics: 'done', stems: 'done'),
            _fila(2, 'done', lyrics: 'unavailable', stems: 'unavailable'),
            _fila(3, 'unavailable'),
          ],
          covers: const ConteoAsset(done: 1, noDisponible: 1),
          artistas: const ConteoAsset(done: 2),
        );
        expect(m.pistas.hechas, 2);
        expect(m.pistas.total, 2);
        expect(m.pistas.progreso, 1.0);
        expect(m.portadas.completo, isTrue);
        expect(m.artistas.completo, isTrue);
        expect(m.letras.hechas, 1);
        expect(m.letras.total, 1);
        expect(m.karaoke.total, 1);
        expect(m.noDisponibles, 1);
      },
    );

    test('las filas de música local (id negativo) no cuentan', () {
      final MetricasDescargas m = calcularMetricasDescargas(
        pistasPc: 1,
        albumesPc: 0,
        artistasPc: 0,
        descargas: <DescargaAudio>[
          _fila(1, 'done'),
          _fila(-5, 'unavailable'),
          _fila(-6, 'done'),
        ],
        covers: const ConteoAsset(),
        artistas: const ConteoAsset(),
      );
      expect(m.pistas.hechas, 1);
      expect(m.pistas.total, 1);
      expect(m.noDisponibles, 0);
    });
  });

  group('DownloadsDao y la música local', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> fila(int id, String estado) => db.downloadsDao.upsert(
      DescargasAudioCompanion.insert(
        pistaId: Value(id),
        estado: Value(estado),
        actualizadoEn: DateTime.now().toUtc(),
      ),
    );

    test('resumen, lista y pendientes ignoran las pistas locales', () async {
      await fila(1, 'done');
      await fila(-2, 'unavailable');
      await fila(-3, 'failed');
      final ResumenDescargas r = await db.downloadsDao.watchResumen().first;
      expect(r.audioDone, 1);
      expect(r.audioNoDisponible, 0);
      expect(r.audioFailed, 0);
      expect(
        (await db.downloadsDao.watchTodas().first).map((d) => d.pistaId),
        <int>[1],
      );
      expect(await db.downloadsDao.pendientes(), isEmpty);
      expect(await db.downloadsDao.eliminarLocales(), 2);
    });

    test('marcarPendientes no pisa una descarga ya empezada', () async {
      await fila(1, 'downloading');
      await db.downloadsDao.marcarPendientes(<int>[1, 2]);
      expect((await db.downloadsDao.getEstado(1))?.estado, 'downloading');
      expect((await db.downloadsDao.getEstado(2))?.estado, 'pending');
    });

    test(
      'watchPistasPc y watchTotalPistasPc excluyen la música local',
      () async {
        await db.catalogDao.upsertPistas(<PistasCompanion>[
          PistasCompanion.insert(
            id: const Value(1),
            titulo: 'Del PC',
            artistaNombre: 'A',
          ),
          PistasCompanion.insert(
            id: const Value(-1),
            titulo: 'Del teléfono',
            artistaNombre: 'B',
            origen: const Value('local'),
          ),
        ]);
        expect(
          (await db.catalogDao.watchPistasPc().first).map((p) => p.id),
          <int>[1],
        );
        expect(await db.catalogDao.watchTotalPistasPc().first, 1);
      },
    );
  });

  group('LimitadorProgreso', () {
    test('no publica cada paquete: espera el intervalo o un salto grande', () {
      DateTime ahora = DateTime(2026);
      final LimitadorProgreso l = LimitadorProgreso(reloj: () => ahora);
      expect(l.debePublicar(1000, 1000000), isTrue); // el primero sí
      ahora = ahora.add(const Duration(milliseconds: 20));
      expect(l.debePublicar(2000, 1000000), isFalse);
      ahora = ahora.add(const Duration(milliseconds: 200));
      expect(l.debePublicar(3000, 1000000), isTrue); // pasó el intervalo
      ahora = ahora.add(const Duration(milliseconds: 1));
      expect(l.debePublicar(200000, 1000000), isTrue); // salto del 20 %
      ahora = ahora.add(const Duration(milliseconds: 1));
      expect(l.debePublicar(1000000, 1000000), isTrue); // el final siempre
    });
  });

  test(
    'el espacio incluye las actuaciones y el total cuadra con el desglose',
    () async {
      final Directory base = await Directory.systemTemp.createTemp(
        'nb_espacio',
      );
      addTearDown(() => base.delete(recursive: true));
      final OfflineStore store = OfflineStore(base);
      Future<void> escribir(File f, int n) async {
        await f.parent.create(recursive: true);
        await f.writeAsBytes(List<int>.filled(n, 1));
      }

      await escribir(store.audioFile(1), 100);
      await escribir(store.lyricsFile(1), 10);
      await escribir(store.actuacionFile(7, 2), 50);
      final EspacioOffline e = await store.calcularEspacio();
      expect(e.actuaciones, 50);
      expect(e.lyrics, 10);
      expect(e.total, 160);
      expect(
        e.audio + e.stems + e.covers + e.artists + e.lyrics + e.actuaciones,
        e.total,
      );
    },
  );

  test(
    'hashHeadTailSync coincide con el SHA-256 completo en archivos pequeños',
    () async {
      final Directory dir = await Directory.systemTemp.createTemp('nb_hash');
      addTearDown(() => dir.delete(recursive: true));
      final File f = File('${dir.path}/a.audio')..writeAsStringSync('hola');
      expect(
        DownloadRepository.hashHeadTailSync(f.path),
        'b221d9dbb083a7f33428d7c2a3c3198ae925614d70210e28716ccaa7cd4ddb79',
      );
    },
  );
}
