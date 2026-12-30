import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/security/secure_store.dart';
import '../../../core/utils/time.dart';
import '../../../data/db/daos/sync_state_dao.dart';
import '../../../data/db/database.dart';
import '../../../data/models/history_dto.dart';
import '../../../data/models/manifest_dto.dart';
import 'cambio_de_catalogo.dart';
import 'seleccion_dto.dart';
import 'sync_mappers.dart';

/// Resultado de una sincronización.
class SyncResult {
  const SyncResult({
    required this.syncVersion,
    required this.pistas,
    required this.albums,
    required this.artistas,
    required this.playlists,
    required this.tombstones,
    required this.historialSubido,
    required this.favoritosSubidos,
    this.pistasDelta = const <int>[],
    this.albumsDelta = const <int>[],
    this.artistasDelta = const <int>[],
    this.pistasBorradas = const <int>[],
    this.albumsBorrados = const <int>[],
    this.artistasBorrados = const <int>[],
    this.pistasPorBajar = const <int>[],
  });

  final int syncVersion;
  final int pistas;
  final int albums;
  final int artistas;
  final int playlists;
  final int tombstones;
  final int historialSubido;
  final int favoritosSubidos;

  /// Ids de entidades que llegaron CAMBIADAS en este delta (solo en sync
  /// incremental, `since > 0`). Alimentan la propagación PC→móvil: resetear los
  /// recursos offline (portada/letra/karaoke) ya descargados para que se vuelvan a
  /// bajar con su nuevo contenido. En la primera sync (`since == 0`) van vacíos
  /// (no hay nada descargado que propagar).
  final List<int> pistasDelta;
  final List<int> albumsDelta;
  final List<int> artistasDelta;

  /// Ids borrados por tombstone (siempre, también en la primera sync). La
  /// propagación borra su media offline huérfana.
  final List<int> pistasBorradas;
  final List<int> albumsBorrados;
  final List<int> artistasBorrados;

  /// Lo que estaba descargado y cambió de número al cambiar de catálogo.
  final List<int> pistasPorBajar;

  int get totalEntidades => pistas + albums + artistas + playlists;
}

/// Cliente del protocolo de sync (docs/architecture/pc-contract.md §4.3–4.4, §4.9):
/// manifest delta paginado + subida de historial/favoritos + selección.
class SyncRepository {
  SyncRepository({required this.db, required this.dioFor});

  final AppDatabase db;
  final Dio Function(PairedPc pc) dioFor;

  /// Sync completo: baja el manifest delta y sube los cambios locales.
  Future<SyncResult> sync(PairedPc pc, {int pageLimit = 500}) async {
    final _PullStats pull = await _pullManifest(pc, pageLimit: pageLimit);
    final HistoryUploadResponse push = await _pushHistory(pc);
    await _pullEmisoras(pc);
    return SyncResult(
      syncVersion: pull.syncVersion,
      pistas: pull.pistas,
      albums: pull.albums,
      artistas: pull.artistas,
      playlists: pull.playlists,
      tombstones: pull.tombstones,
      historialSubido: push.historialInsertado,
      favoritosSubidos: push.favoritosAplicados,
      pistasDelta: pull.pistasDelta.toList(),
      albumsDelta: pull.albumsDelta.toList(),
      artistasDelta: pull.artistasDelta.toList(),
      pistasBorradas: pull.pistasBorradas.toList(),
      albumsBorrados: pull.albumsBorrados.toList(),
      artistasBorrados: pull.artistasBorrados.toList(),
      pistasPorBajar: pull.pistasPorBajar.toList(),
    );
  }

  /// Clave de `sync_state` con las emisoras resueltas por el PC (JSON).
  static const String kRadioPc = 'radio_pc';

  /// Las emisoras del PC (energía, calma, redescubrimiento, por horario…),
  /// resueltas allí para que suenen idénticas. Un PC sin la ruta deja la radio
  /// del teléfono como estaba.
  Future<void> _pullEmisoras(PairedPc pc) async {
    try {
      final Response<dynamic> res = await dioFor(
        pc,
      ).get<dynamic>('/api/v1/radio/stations');
      final Object? data = res.data is String
          ? jsonDecode(res.data as String)
          : res.data;
      if (data is Map<String, dynamic> && data['formato'] == 1) {
        await db.syncStateDao.setValor(kRadioPc, jsonEncode(data));
      }
    } on DioException {
      // PC anterior a 1.1 o sin red: se conserva lo último recibido.
    } on FormatException {
      // Respuesta ilegible: igual.
    }
  }

  // ── Manifest delta (paginado, transaccional, reanudable) ─────────────────
  Future<_PullStats> _pullManifest(
    PairedPc pc, {
    required int pageLimit,
  }) async {
    final Dio dio = dioFor(pc);
    int since = await db.syncStateDao.getUltimaSyncVersion();
    // La primera sync (`since == 0`) trae el catálogo entero: no se recolectan ids
    // de delta (nada descargado que propagar y la lista sería enorme). Los
    // tombstones sí se recolectan siempre (son pocos y borran media huérfana).
    int? deltaDesde = since > 0 ? since : null;
    // La identidad del PC es la de su certificado, que solo cambia si es otro o si
    // empezó de cero.
    final String pcDeAhora = pc.fingerprint ?? '';
    final String? pcDeAntes = await db.syncStateDao.getValor(
      SyncStateDao.kPcDelCatalogo,
    );
    final CambioDeCatalogo cambio = CambioDeCatalogo(db);
    bool otroCatalogo = await cambio.aMedias();
    if (!otroCatalogo &&
        since > 0 &&
        pcDeAntes != null &&
        pcDeAntes != pcDeAhora) {
      await cambio.empezar();
      otroCatalogo = true;
    }
    // Reparación única: antes, una tumba vieja podía borrar una entidad que el
    // PC había recreado con el mismo id en la misma página, y el delta ya no la
    // volvía a traer. Un catálogo completo, una vez, recupera lo perdido.
    final bool reparar =
        since > 0 &&
        (pcDeAntes == null ||
            await db.syncStateDao.getValor(SyncStateDao.kReparacionTumbas) ==
                null);
    final int vista = otroCatalogo ? 0 : since;
    if (reparar || otroCatalogo) {
      since = 0;
    }
    if (otroCatalogo) {
      deltaDesde = -1;
    }
    final _PullStats stats = _PullStats();

    while (true) {
      final Response<dynamic> res = await dio.get<dynamic>(
        '/api/v1/manifest',
        queryParameters: <String, dynamic>{'since': since, 'limit': pageLimit},
      );
      final ManifestDto m = ManifestDto.fromJson(_asMap(res.data));
      // El PC va por detrás de lo que ya se vio de él: empezó de cero o volvió a una
      // copia, y los números que ha dado desde entonces son otros.
      if (!otroCatalogo && m.syncVersionActual < vista) {
        await cambio.empezar();
        otroCatalogo = true;
        deltaDesde = -1;
        since = 0;
        continue;
      }
      await _applyPage(m);
      stats.add(m, deltaDesde: deltaDesde);

      if (m.hasMore) {
        // Avanza el cursor; NO se persiste ultima_sync_version hasta el final
        // (reanudable: si una página falla, se reintenta desde el mismo since).
        since = m.nextSince;
      } else {
        if (otroCatalogo) {
          stats.cambiar(await cambio.terminar(stats.vivas));
        }
        await db.syncStateDao.setUltimaSyncVersion(m.syncVersionActual);
        await db.syncStateDao.setValor(SyncStateDao.kPcDelCatalogo, pcDeAhora);
        if (reparar) {
          await db.syncStateDao.setValor(SyncStateDao.kReparacionTumbas, '1');
        }
        stats.syncVersion = m.syncVersionActual;
        return stats;
      }
    }
  }

  /// Aplica una página del manifest en una transacción (atómica por lote).
  Future<void> _applyPage(ManifestDto m) async {
    await db.transaction(() async {
      if (m.artistas.isNotEmpty) {
        await db.catalogDao.upsertArtistas(
          m.artistas.map(toArtistaCompanion).toList(),
        );
      }
      if (m.albums.isNotEmpty) {
        await db.catalogDao.upsertAlbums(
          m.albums.map(toAlbumCompanion).toList(),
        );
      }
      if (m.pistas.isNotEmpty) {
        await db.catalogDao.upsertPistas(
          m.pistas.map(toPistaCompanion).toList(),
        );
      }
      for (final PlaylistDto pl in m.playlists) {
        await db.catalogDao.upsertPlaylists(<PlaylistsCompanion>[
          toPlaylistCompanion(pl),
        ]);
        await db.catalogDao.replacePlaylistPistas(pl.id, toPlaylistPistas(pl));
      }
      // Una tumba solo borra si es posterior a lo que llega de esa entidad en
      // esta misma página: el PC puede borrar algo y recrearlo con el mismo id
      // (SQLite reutiliza el último), y entonces la versión nueva es la que vale.
      final Map<String, int> vivas = versionesDePagina(m);
      for (final TombstoneDto t in m.tombstones) {
        if (t.syncVersion > (vivas['${t.entidad}:${t.entidadId}'] ?? -1)) {
          await _applyTombstone(t);
        }
      }
      // Reconciliación de favoritos: el PC gana si su timestamp es posterior.
      for (final PistaDto p in m.pistas) {
        final DateTime? ts = parseIsoUtc(p.favoritaActualizadaEn);
        if (ts != null) {
          await db.favoritesDao.applyRemote(p.id, p.favorita, ts);
        }
      }
      // Perfil del PC (solo lectura): se guarda como JSON para mostrarlo.
      final PerfilDto? perfil = m.perfil;
      if (perfil != null) {
        await db.syncStateDao.setValor(
          SyncStateDao.kPerfil,
          jsonEncode(<String, dynamic>{
            'nombre': perfil.nombre,
            'total_pistas': perfil.estadisticas?.totalPistas ?? 0,
            'total_favoritas': perfil.estadisticas?.totalFavoritas ?? 0,
          }),
        );
      }
    });
  }

  Future<void> _applyTombstone(TombstoneDto t) async {
    switch (t.entidad) {
      case 'pista':
        await db.catalogDao.deletePista(t.entidadId);
      case 'album':
        await db.catalogDao.deleteAlbum(t.entidadId);
      case 'artista':
        await db.catalogDao.deleteArtista(t.entidadId);
      case 'playlist':
        await db.catalogDao.deletePlaylist(t.entidadId);
    }
  }

  // ── Subida de historial + favoritos (POST /history) ──────────────────────
  Future<HistoryUploadResponse> _pushHistory(PairedPc pc) async {
    final List<HistorialEntry> hist = await db.historyDao.noSubidos();
    final List<FavoritoEntry> favs = await db.favoritesDao.noSubidos();
    if (hist.isEmpty && favs.isEmpty) {
      return const HistoryUploadResponse(ok: true);
    }

    final HistoryUploadRequest req = HistoryUploadRequest(
      historial: <HistorialItemDto>[
        for (final HistorialEntry h in hist)
          HistorialItemDto(
            pistaId: h.pistaId,
            reproducidoEn: isoUtc(h.reproducidoEn),
            duracionSeg: h.duracionSeg,
            completada: h.completada,
          ),
      ],
      favoritos: <FavoritoItemDto>[
        for (final FavoritoEntry f in favs)
          FavoritoItemDto(
            pistaId: f.pistaId,
            favorita: f.esFavorita,
            actualizadaEn: isoUtc(f.actualizadoEn),
          ),
      ],
    );

    final Response<dynamic> res = await dioFor(
      pc,
    ).post<dynamic>('/api/v1/history', data: req.toJson());
    final HistoryUploadResponse resp = HistoryUploadResponse.fromJson(
      _asMap(res.data),
    );
    if (resp.ok) {
      await db.historyDao.marcarSubidos(<int>[
        for (final HistorialEntry h in hist) h.id,
      ]);
      await db.favoritesDao.marcarSubidos(<int>[
        for (final FavoritoEntry f in favs) f.pistaId,
      ]);
    }
    return resp;
  }

  // ── Selección de sync (qué metadata entra; docs §4.4) ────────────────────
  Future<SeleccionDto> getSeleccion(PairedPc pc) async {
    final Response<dynamic> res = await dioFor(
      pc,
    ).get<dynamic>('/api/v1/seleccion');
    return SeleccionDto.fromJson(_unwrapSeleccion(_asMap(res.data)));
  }

  Future<SeleccionDto> setSeleccion(PairedPc pc, SeleccionDto seleccion) async {
    final Response<dynamic> res = await dioFor(pc).post<dynamic>(
      '/api/v1/seleccion',
      data: <String, dynamic>{'seleccion': seleccion.toJson()},
    );
    return SeleccionDto.fromJson(_unwrapSeleccion(_asMap(res.data)));
  }

  static Map<String, dynamic> _unwrapSeleccion(Map<String, dynamic> data) {
    final Object? inner = data['seleccion'];
    return inner is Map<String, dynamic> ? inner : data;
  }

  static Map<String, dynamic> _asMap(dynamic data) =>
      data is Map<String, dynamic> ? data : <String, dynamic>{};
}

/// La versión más alta de cada entidad (`'pista:12'`) que llega viva en [m].
Map<String, int> versionesDePagina(ManifestDto m) {
  final Map<String, int> v = <String, int>{};
  void marcar(String entidad, int id, int version) {
    final String k = '$entidad:$id';
    if (version > (v[k] ?? -1)) {
      v[k] = version;
    }
  }

  for (final PistaDto p in m.pistas) {
    marcar('pista', p.id, p.syncVersion);
  }
  for (final AlbumDto a in m.albums) {
    marcar('album', a.id, a.syncVersion);
  }
  for (final ArtistaDto a in m.artistas) {
    marcar('artista', a.id, a.syncVersion);
  }
  for (final PlaylistDto p in m.playlists) {
    marcar('playlist', p.id, p.syncVersion);
  }
  return v;
}

class _PullStats {
  int syncVersion = 0;
  int pistas = 0;
  int albums = 0;
  int artistas = 0;
  int playlists = 0;
  int tombstones = 0;

  final Set<int> pistasDelta = <int>{};
  final Set<int> albumsDelta = <int>{};
  final Set<int> artistasDelta = <int>{};
  final Set<int> pistasBorradas = <int>{};
  final Set<int> albumsBorrados = <int>{};
  final Set<int> artistasBorrados = <int>{};

  final Set<int> pistasPorBajar = <int>{};

  /// Lo que trae el catálogo, por entidad.
  Map<String, Set<int>> get vivas {
    final Map<String, Set<int>> v = <String, Set<int>>{};
    _ultimaViva.forEach((String k, int version) {
      if (version >= (_ultimaTumba[k] ?? -1)) {
        final int i = k.indexOf(':');
        v
            .putIfAbsent(k.substring(0, i), () => <int>{})
            .add(int.parse(k.substring(i + 1)));
      }
    });
    return v;
  }

  void cambiar(CatalogoCambiado c) {
    pistasBorradas.addAll(c.pistas);
    albumsBorrados.addAll(c.albums);
    artistasBorrados.addAll(c.artistas);
    pistasPorBajar.addAll(c.porBajar);
  }

  /// Última versión vista de cada entidad en esta sync, viva o borrada: decide
  /// si al final cuenta como borrada (su media se limpia) o como recreada.
  final Map<String, int> _ultimaViva = <String, int>{};
  final Map<String, int> _ultimaTumba = <String, int>{};

  /// [deltaDesde]: solo cuenta como cambiado lo posterior a esa versión (en la
  /// reparación llega el catálogo entero, pero solo lo nuevo se propaga); null
  /// en la primera sync, que no propaga nada.
  void add(ManifestDto m, {required int? deltaDesde}) {
    pistas += m.pistas.length;
    albums += m.albums.length;
    artistas += m.artistas.length;
    playlists += m.playlists.length;
    tombstones += m.tombstones.length;
    if (deltaDesde != null) {
      for (final PistaDto p in m.pistas) {
        if (p.syncVersion > deltaDesde) {
          pistasDelta.add(p.id);
        }
      }
      for (final AlbumDto a in m.albums) {
        if (a.syncVersion > deltaDesde) {
          albumsDelta.add(a.id);
        }
      }
      for (final ArtistaDto a in m.artistas) {
        if (a.syncVersion > deltaDesde) {
          artistasDelta.add(a.id);
        }
      }
    }
    versionesDePagina(m).forEach((String k, int v) {
      if (v > (_ultimaViva[k] ?? -1)) {
        _ultimaViva[k] = v;
      }
    });
    for (final TombstoneDto t in m.tombstones) {
      final String k = '${t.entidad}:${t.entidadId}';
      if (t.syncVersion > (_ultimaTumba[k] ?? -1)) {
        _ultimaTumba[k] = t.syncVersion;
      }
    }
    pistasBorradas
      ..clear()
      ..addAll(_borradas('pista'));
    albumsBorrados
      ..clear()
      ..addAll(_borradas('album'));
    artistasBorrados
      ..clear()
      ..addAll(_borradas('artista'));
  }

  /// Ids de [entidad] cuya última noticia en esta sync es una tumba.
  Iterable<int> _borradas(String entidad) sync* {
    for (final MapEntry<String, int> e in _ultimaTumba.entries) {
      final int i = e.key.indexOf(':');
      if (e.key.substring(0, i) == entidad &&
          e.value > (_ultimaViva[e.key] ?? -1)) {
        yield int.parse(e.key.substring(i + 1));
      }
    }
  }
}
