import 'package:drift/drift.dart';

import '../database.dart';
import '../tables.dart';

part 'downloads_dao.g.dart';

/// Conteos persistentes de descargas por recurso (audio/letra/karaoke), para los
/// contadores reales de la pantalla de Descargas. `pendientes` = `pending` +
/// `downloading`. No incluye `none` (recurso no intentado). `unavailable` se
/// cuenta aparte: el PC no tiene ese recurso, así que no es pendiente ni resta
/// progreso. Solo cuenta pistas del PC (id positivo): la música local del
/// teléfono no se descarga.
class ResumenDescargas {
  const ResumenDescargas({
    this.audioDone = 0,
    this.audioFailed = 0,
    this.audioPendientes = 0,
    this.audioNoDisponible = 0,
    this.lyricsDone = 0,
    this.lyricsFailed = 0,
    this.lyricsNoDisponible = 0,
    this.stemsDone = 0,
    this.stemsFailed = 0,
    this.stemsNoDisponible = 0,
  });

  final int audioDone;
  final int audioFailed;
  final int audioPendientes;
  final int audioNoDisponible;
  final int lyricsDone;
  final int lyricsFailed;
  final int lyricsNoDisponible;
  final int stemsDone;
  final int stemsFailed;
  final int stemsNoDisponible;

  /// Total de recursos en estado `failed` (audio + letra + karaoke).
  int get totalFallidas => audioFailed + lyricsFailed + stemsFailed;
}

/// Estado de la descarga offline por pista: audio (recurso principal), letra y
/// karaoke (instrumental). Las imágenes (portada/artista) se trackean en
/// [AssetsDao] porque se comparten entre pistas.
@DriftAccessor(tables: <Type>[DescargasAudio, DescargasActuacion])
class DownloadsDao extends DatabaseAccessor<AppDatabase>
    with _$DownloadsDaoMixin {
  DownloadsDao(super.db);

  /// Filas de descarga de pistas del PC (id positivo). Las de música local no
  /// deberían existir; si quedaron de una versión anterior no se muestran.
  Stream<List<DescargaAudio>> watchTodas() => (select(
    descargasAudio,
  )..where((t) => t.pistaId.isBiggerThanValue(0))).watch();

  /// Borra filas de descarga de pistas locales (id negativo) que versiones
  /// anteriores encolaban contra el PC y quedaban como `unavailable`.
  Future<int> eliminarLocales() => (delete(
    descargasAudio,
  )..where((t) => t.pistaId.isSmallerThanValue(0))).go();

  /// Marca de intención `pending` para las [ids] que aún no tienen fila, en una
  /// sola transacción por lotes (no pisa descargas ya en curso o parciales).
  Future<void> marcarPendientes(List<int> ids) async {
    if (ids.isEmpty) {
      return;
    }
    final DateTime ahora = DateTime.now().toUtc();
    await batch((Batch b) {
      b.insertAll(descargasAudio, <DescargasAudioCompanion>[
        for (final int id in ids)
          DescargasAudioCompanion.insert(
            pistaId: Value(id),
            estado: const Value('pending'),
            actualizadoEn: ahora,
          ),
      ], mode: InsertMode.insertOrIgnore);
    });
  }

  /// El estado de la descarga de la actuación de [playlistId] en [revision].
  Future<void> marcarActuacion(
    int playlistId,
    int revision,
    String estado, {
    int bytes = 0,
    int? total,
    String? hash,
  }) => into(descargasActuacion).insertOnConflictUpdate(
    DescargasActuacionCompanion.insert(
      playlistId: Value(playlistId),
      revision: revision,
      estado: Value(estado),
      bytes: Value(bytes),
      totalBytes: Value(total),
      hash: Value(hash),
      actualizadaEn: Value(DateTime.now()),
    ),
  );

  /// La descarga de la actuación de [playlistId], si la hay.
  Stream<DescargaActuacion?> watchActuacion(int playlistId) => (select(
    descargasActuacion,
  )..where((t) => t.playlistId.equals(playlistId))).watchSingleOrNull();

  Future<void> olvidarActuacion(int playlistId) => (delete(
    descargasActuacion,
  )..where((t) => t.playlistId.equals(playlistId))).go();

  Stream<DescargaAudio?> watchEstado(int pistaId) => (select(
    descargasAudio,
  )..where((t) => t.pistaId.equals(pistaId))).watchSingleOrNull();

  Future<DescargaAudio?> getEstado(int pistaId) => (select(
    descargasAudio,
  )..where((t) => t.pistaId.equals(pistaId))).getSingleOrNull();

  /// Filas de descarga de un conjunto de pistas, en lotes (límite de variables de
  /// SQLite). Solo devuelve las pistas que YA tienen fila (las offline-trackeadas);
  /// las demás simplemente faltan. Lo usa la propagación PC→móvil para resetear
  /// recursos de pistas ya descargadas cuando el PC las re-etiqueta.
  Future<List<DescargaAudio>> getEstadosPorIds(List<int> ids) async {
    if (ids.isEmpty) {
      return const <DescargaAudio>[];
    }
    final List<DescargaAudio> filas = <DescargaAudio>[];
    const int lote = 800;
    for (int i = 0; i < ids.length; i += lote) {
      final int fin = (i + lote < ids.length) ? i + lote : ids.length;
      filas.addAll(
        await (select(
          descargasAudio,
        )..where((t) => t.pistaId.isIn(ids.sublist(i, fin)))).get(),
      );
    }
    return filas;
  }

  Future<void> upsert(DescargasAudioCompanion companion) =>
      into(descargasAudio).insertOnConflictUpdate(companion);

  /// Fija el estado de la letra de [pistaId] sin tocar el resto de recursos.
  Future<void> setLyricsEstado(int pistaId, String estado) => upsert(
    DescargasAudioCompanion.insert(
      pistaId: Value(pistaId),
      lyricsEstado: Value(estado),
      actualizadoEn: DateTime.now().toUtc(),
    ),
  );

  /// Fija el estado (y progreso) del instrumental de karaoke de [pistaId].
  Future<void> setStemsEstado(
    int pistaId,
    String estado, {
    int? bytes,
    int? total,
  }) => upsert(
    DescargasAudioCompanion.insert(
      pistaId: Value(pistaId),
      stemsEstado: Value(estado),
      stemsBytes: bytes != null ? Value(bytes) : const Value.absent(),
      stemsTotalBytes: total != null ? Value(total) : const Value.absent(),
      actualizadoEn: DateTime.now().toUtc(),
    ),
  );

  Future<void> eliminar(int pistaId) =>
      (delete(descargasAudio)..where((t) => t.pistaId.equals(pistaId))).go();

  /// Ids de pistas con audio descargado (para resolver reproducción offline).
  Stream<Set<int>> watchDescargadas() =>
      (select(
        descargasAudio,
      )..where((t) => t.estado.equals('done'))).watch().map(
        (List<DescargaAudio> rows) =>
            rows.map((DescargaAudio r) => r.pistaId).toSet(),
      );

  /// Ids de pistas con instrumental de karaoke descargado (resolución offline).
  Stream<Set<int>> watchStemsDescargados() =>
      (select(
        descargasAudio,
      )..where((t) => t.stemsEstado.equals('done'))).watch().map(
        (List<DescargaAudio> rows) =>
            rows.map((DescargaAudio r) => r.pistaId).toSet(),
      );

  /// Conteos persistentes por estado/recurso, en una sola consulta reactiva.
  Stream<ResumenDescargas> watchResumen() {
    Expression<int> cuenta(Expression<bool> filtro) =>
        descargasAudio.pistaId.count(filter: filtro);
    final Expression<int> audioDone = cuenta(
      descargasAudio.estado.equals('done'),
    );
    final Expression<int> audioFailed = cuenta(
      descargasAudio.estado.equals('failed'),
    );
    final Expression<int> audioPend = cuenta(
      descargasAudio.estado.isIn(<String>['pending', 'downloading']),
    );
    final Expression<int> audioNoDisp = cuenta(
      descargasAudio.estado.equals('unavailable'),
    );
    final Expression<int> lyricsNoDisp = cuenta(
      descargasAudio.lyricsEstado.equals('unavailable'),
    );
    final Expression<int> stemsNoDisp = cuenta(
      descargasAudio.stemsEstado.equals('unavailable'),
    );
    final Expression<int> lyricsDone = cuenta(
      descargasAudio.lyricsEstado.equals('done'),
    );
    final Expression<int> lyricsFailed = cuenta(
      descargasAudio.lyricsEstado.equals('failed'),
    );
    final Expression<int> stemsDone = cuenta(
      descargasAudio.stemsEstado.equals('done'),
    );
    final Expression<int> stemsFailed = cuenta(
      descargasAudio.stemsEstado.equals('failed'),
    );

    final query = selectOnly(descargasAudio)
      ..where(descargasAudio.pistaId.isBiggerThanValue(0))
      ..addColumns(<Expression<Object>>[
        audioNoDisp,
        lyricsNoDisp,
        stemsNoDisp,
        audioDone,
        audioFailed,
        audioPend,
        lyricsDone,
        lyricsFailed,
        stemsDone,
        stemsFailed,
      ]);
    return query.watchSingle().map(
      (TypedResult row) => ResumenDescargas(
        audioDone: row.read(audioDone) ?? 0,
        audioFailed: row.read(audioFailed) ?? 0,
        audioPendientes: row.read(audioPend) ?? 0,
        audioNoDisponible: row.read(audioNoDisp) ?? 0,
        lyricsNoDisponible: row.read(lyricsNoDisp) ?? 0,
        stemsNoDisponible: row.read(stemsNoDisp) ?? 0,
        lyricsDone: row.read(lyricsDone) ?? 0,
        lyricsFailed: row.read(lyricsFailed) ?? 0,
        stemsDone: row.read(stemsDone) ?? 0,
        stemsFailed: row.read(stemsFailed) ?? 0,
      ),
    );
  }

  /// Pistas con el audio descargado cuya letra o karaoke el PC no tenía.
  Future<List<DescargaAudio>> conRecursoNoDisponible() =>
      (select(descargasAudio)..where(
            (t) =>
                t.estado.equals('done') &
                (t.lyricsEstado.equals('unavailable') |
                    t.stemsEstado.equals('unavailable')),
          ))
          .get();

  Future<bool> estaDescargada(int pistaId) async {
    final DescargaAudio? row = await getEstado(pistaId);
    return row?.estado == 'done';
  }

  Future<bool> tieneStems(int pistaId) async {
    final DescargaAudio? row = await getEstado(pistaId);
    return row?.stemsEstado == 'done';
  }

  /// Descargas pendientes, a medias o fallidas (para reanudar/reintentar al
  /// arrancar). `none` (recurso no intentado) queda fuera: se completa cuando el
  /// usuario vuelve a pedir la descarga (selección incremental). 404 (`unavailable`)
  /// no se reintenta.
  Future<List<DescargaAudio>> pendientes() =>
      (select(descargasAudio)..where(
            (t) =>
                t.pistaId.isBiggerThanValue(0) &
                (t.estado.isIn(<String>['pending', 'downloading', 'failed']) |
                    t.lyricsEstado.isIn(<String>['pending', 'failed']) |
                    t.stemsEstado.isIn(<String>[
                      'pending',
                      'downloading',
                      'failed',
                    ])),
          ))
          .get();
}
