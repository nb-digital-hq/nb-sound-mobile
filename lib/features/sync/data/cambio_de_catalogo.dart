import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../data/db/daos/sync_state_dao.dart';
import '../../../data/db/database.dart';

/// El teléfono pasa a otro catálogo: se enlazó con otro PC, o el mismo empezó de cero o
/// volvió a una copia. Los números que da un catálogo no valen en otro: sin esto, lo del
/// teléfono seguía señalando a los de antes, que allí son otras canciones.
///
/// Antes de bajar el catálogo nuevo se apunta qué canción era cada número de los que
/// usa el teléfono ([empezar]); después se buscan esas canciones en el nuevo
/// ([terminar]). El apunte se guarda: si la sincronización se corta, la siguiente sigue.
class CambioDeCatalogo {
  const CambioDeCatalogo(this.db);

  final AppDatabase db;

  static const String _kApunte = 'cambio_de_catalogo';

  /// Aparta los números ya traducidos de los que faltan mientras se traducen.
  static const int _aparte = 1 << 40;

  Future<bool> aMedias() async =>
      await db.syncStateDao.getValor(_kApunte) != null;

  Future<void> empezar() => db.transaction(() async {
    final List<FavoritoEntry> favoritos = await db.favoritesDao.noSubidos();
    final List<int> descargadas = await _ids(
      'SELECT pista_id AS n FROM descargas_audio WHERE pista_id > 0',
    );
    final Set<int> usadas = <int>{
      ...descargadas,
      for (final FavoritoEntry f in favoritos)
        if (f.pistaId > 0) f.pistaId,
      ...await _ids(
        'SELECT DISTINCT pista_id AS n FROM historial_local WHERE pista_id > 0',
      ),
      ...await _ids(
        'SELECT DISTINCT pista_id AS n FROM playlist_local_pistas '
        'WHERE pista_id > 0',
      ),
    };
    final Map<int, Pista> pistas = await db.catalogDao.getPistasPorIds(
      usadas.toList(),
    );
    final List<QueryRow> guardadas = await db
        .customSelect(
          'SELECT p.id AS n, p.nombre AS nombre FROM playlists_guardadas g '
          'JOIN playlists p ON p.id = g.playlist_id',
        )
        .get();
    final List<int> hasta = await _ids(
      'SELECT coalesce(max(id), 0) AS n FROM historial_local',
    );
    await db.syncStateDao.setValor(
      _kApunte,
      jsonEncode(<String, dynamic>{
        'usadas': usadas.toList(),
        'pistas': <String, dynamic>{
          for (final Pista p in pistas.values) '${p.id}': _senas(p),
        },
        'descargadas': descargadas,
        'favoritos': <dynamic>[
          for (final FavoritoEntry f in favoritos)
            if (f.pistaId > 0)
              <dynamic>[
                f.pistaId,
                f.esFavorita,
                f.actualizadoEn.toUtc().toIso8601String(),
              ],
        ],
        'guardadas': <String, String>{
          for (final QueryRow g in guardadas)
            '${g.read<int>('n')}': g.read<String>('nombre'),
        },
        'historial_hasta': hasta.single,
      }),
    );
    // Los favoritos ya subidos son los del otro catálogo; los de este llegan con él.
    await db.customStatement('DELETE FROM favoritos_local WHERE pista_id > 0');
    // La cola y lo último buscado llevan números de antes.
    await db.syncStateDao.borrarValor(SyncStateDao.kSesion);
    await db.syncStateDao.borrarValor(SyncStateDao.kBusquedasRecientesItems);
    await db.syncStateDao.borrarValor(SyncStateDao.kAudioRevisado);
    await db.syncStateDao.setUltimaSyncVersion(0);
  });

  /// [vivas]: lo que trae el catálogo nuevo, por entidad. Lo demás del PC se quita.
  Future<CatalogoCambiado> terminar(
    Map<String, Set<int>> vivas,
  ) => db.transaction(() async {
    final Map<String, dynamic> apunte =
        jsonDecode(await db.syncStateDao.getValor(_kApunte) ?? '{}')
            as Map<String, dynamic>;
    final CatalogoCambiado r = CatalogoCambiado();
    await _quitarLoDeAntes(vivas, r);

    final Map<int, int?> pistas = await _pistasDeAhora(apunte);
    for (final MapEntry<int, int?> e in pistas.entries) {
      final int hasta = apunte['historial_hasta'] as int? ?? 0;
      await _traducir('historial_local', 'pista_id', e, 'AND id <= $hasta');
      await _traducir('playlist_local_pistas', 'pista_id', e);
    }
    final Map<int, int?> playlists = await _playlistsDeAhora(apunte);
    for (final MapEntry<int, int?> e in playlists.entries) {
      await _traducir('playlists_guardadas', 'playlist_id', e);
    }
    for (final (String tabla, String columna) in <(String, String)>[
      ('historial_local', 'pista_id'),
      ('playlist_local_pistas', 'pista_id'),
      ('playlists_guardadas', 'playlist_id'),
    ]) {
      await db.customStatement(
        'UPDATE $tabla SET $columna = $columna - $_aparte '
        'WHERE $columna >= $_aparte',
      );
    }
    for (final dynamic f
        in apunte['favoritos'] as List<dynamic>? ?? <dynamic>[]) {
      final List<dynamic> favorito = f as List<dynamic>;
      final int? id = pistas[favorito[0] as int];
      if (id != null) {
        await db.favoritesDao.setFavorita(
          id,
          favorito[1] as bool,
          cuando: DateTime.parse(favorito[2] as String),
        );
      }
    }
    // Lo descargado se queda si es la misma canción con el mismo número; si no, se
    // quita y se vuelve a bajar con el suyo.
    for (final dynamic d
        in apunte['descargadas'] as List<dynamic>? ?? <dynamic>[]) {
      final int? ahora = pistas[d as int];
      if (ahora != d) {
        r.pistas.add(d);
        if (ahora != null) {
          r.porBajar.add(ahora);
        }
      }
    }
    await db.customStatement('UPDATE descargas_actuacion SET revision = -1');
    await db.syncStateDao.borrarValor(_kApunte);
    db.markTablesUpdated(<TableInfo<Table, dynamic>>[
      db.historialLocal,
      db.playlistLocalPistas,
      db.playlistsGuardadas,
      db.descargasActuacion,
    ]);
    return r;
  });

  Future<void> _quitarLoDeAntes(
    Map<String, Set<int>> vivas,
    CatalogoCambiado r,
  ) async {
    Future<List<int>> sobran(String tabla, String entidad) async => <int>[
      for (final int id in await _ids(
        'SELECT id AS n FROM $tabla WHERE id > 0',
      ))
        if (!(vivas[entidad]?.contains(id) ?? false)) id,
    ];
    for (final int id in await sobran('pistas', 'pista')) {
      await db.catalogDao.deletePista(id);
      r.pistas.add(id);
    }
    for (final int id in await sobran('albums', 'album')) {
      await db.catalogDao.deleteAlbum(id);
      r.albums.add(id);
    }
    for (final int id in await sobran('artistas', 'artista')) {
      await db.catalogDao.deleteArtista(id);
      r.artistas.add(id);
    }
    for (final int id in await sobran('playlists', 'playlist')) {
      await db.customStatement(
        'DELETE FROM playlist_pistas WHERE playlist_id = ?',
        <Object>[id],
      );
      await db.customStatement('DELETE FROM playlists WHERE id = ?', <Object>[
        id,
      ]);
    }
  }

  /// El número de ahora de cada canción que usa el teléfono; nulo si ya no está.
  /// Por la huella del archivo y, si no, por título, artista y duración.
  Future<Map<int, int?>> _pistasDeAhora(Map<String, dynamic> apunte) async {
    final Map<String, int> porHuella = <String, int>{};
    final Map<String, int> porSenas = <String, int>{};
    for (final Pista p in await (db.select(
      db.pistas,
    )..where(($PistasTable t) => t.id.isBiggerThanValue(0))).get()) {
      final List<dynamic> s = _senas(p);
      if (s[0] != null) {
        porHuella.putIfAbsent(s[0] as String, () => p.id);
      }
      porSenas.putIfAbsent(s[1] as String, () => p.id);
    }
    final Map<String, dynamic> senas =
        apunte['pistas'] as Map<String, dynamic>? ?? <String, dynamic>{};
    return <int, int?>{
      for (final dynamic id
          in apunte['usadas'] as List<dynamic>? ?? <dynamic>[])
        id as int: switch (senas['$id']) {
          <dynamic>[final String? huella, final String resto] =>
            porHuella[huella] ?? porSenas[resto],
          _ => null,
        },
    };
  }

  Future<Map<int, int?>> _playlistsDeAhora(Map<String, dynamic> apunte) async {
    final Map<String, int> porNombre = <String, int>{
      for (final Playlist p in await db.select(db.playlists).get())
        p.nombre: p.id,
    };
    return <int, int?>{
      for (final MapEntry<String, dynamic> g
          in (apunte['guardadas'] as Map<String, dynamic>? ??
                  <String, dynamic>{})
              .entries)
        int.parse(g.key): porNombre[g.value],
    };
  }

  Future<void> _traducir(
    String tabla,
    String columna,
    MapEntry<int, int?> e, [
    String solo = '',
  ]) => e.value == null
      ? db.customStatement(
          'DELETE FROM $tabla WHERE $columna = ? $solo',
          <Object>[e.key],
        )
      : db.customStatement(
          'UPDATE OR REPLACE $tabla SET $columna = ? WHERE $columna = ? $solo',
          <Object>[e.value! + _aparte, e.key],
        );

  static List<dynamic> _senas(Pista p) => <dynamic>[
    (p.hashSha256?.isEmpty ?? true) ? null : p.hashSha256,
    '${p.titulo.toLowerCase()}\n${p.artistaNombre.toLowerCase()}\n'
        '${p.duracionSeg.round()}',
  ];

  Future<List<int>> _ids(String sql) async => <int>[
    for (final QueryRow f in await db.customSelect(sql).get()) f.read<int>('n'),
  ];
}

/// Lo que hay que quitar del teléfono y lo que hay que volver a bajar.
class CatalogoCambiado {
  final Set<int> pistas = <int>{};
  final Set<int> albums = <int>{};
  final Set<int> artistas = <int>{};
  final Set<int> porBajar = <int>{};
}
