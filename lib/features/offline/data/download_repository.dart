import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../../core/security/secure_store.dart';
import '../../../data/db/daos/assets_dao.dart';
import '../../../data/db/daos/sync_state_dao.dart';
import '../../../data/db/database.dart';
import '../../lyrics/data/lyrics_models.dart';
import 'offline_store.dart';

/// Estados de descarga por recurso (`descargas_audio` y `assets_descargados`).
abstract final class DownloadEstado {
  static const String none = 'none';
  static const String pending = 'pending';
  static const String downloading = 'downloading';
  static const String done = 'done';

  /// El PC respondió 404: el recurso no existe. NO se reintenta.
  static const String unavailable = 'unavailable';

  /// Error transitorio (red/IO): se reintenta en la próxima pasada.
  static const String failed = 'failed';
}

/// Decide cuándo vale la pena avisar del progreso de una transferencia. Un
/// stream HTTP entrega paquetes de pocos KB; avisar con cada uno reconstruye la
/// interfaz cientos de veces por segundo. Se publica como mucho cada
/// [intervalo], o antes si el avance es grande, y siempre al terminar.
class LimitadorProgreso {
  LimitadorProgreso({
    this.intervalo = const Duration(milliseconds: 200),
    this.saltoMinimo = 0.05,
    DateTime Function()? reloj,
  }) : _reloj = reloj ?? DateTime.now;

  final Duration intervalo;

  /// Fracción del total que justifica publicar sin esperar al [intervalo].
  final double saltoMinimo;
  final DateTime Function() _reloj;

  DateTime? _ultimaVez;
  int _ultimosBytes = -1;

  bool debePublicar(int recibidos, int? total) {
    final DateTime ahora = _reloj();
    final bool primera = _ultimaVez == null;
    final bool fin = total != null && recibidos >= total;
    final bool tiempo = !primera && ahora.difference(_ultimaVez!) >= intervalo;
    final bool salto =
        total != null &&
        total > 0 &&
        _ultimosBytes >= 0 &&
        (recibidos - _ultimosBytes) / total >= saltoMinimo;
    if (primera || fin || tiempo || salto) {
      if (recibidos == _ultimosBytes) {
        return false;
      }
      _ultimaVez = ahora;
      _ultimosBytes = recibidos;
      return true;
    }
    return false;
  }
}

/// Descarga offline **completa** de una pista (docs/architecture/pc-contract.md §4.5–4.8):
/// audio (`/track/{id}/audio`, Range + hash), portada (`/asset/cover/{albumId}`),
/// foto de artista (`/asset/artist/{artistaId}`), letra (`/track/{id}/lyrics`) e
/// instrumental de karaoke (`/track/{id}/stems`, Range). Cada recurso es
/// independiente, idempotente y selectivo: no rebaja lo ya `done`/`unavailable`.
class DownloadRepository {
  DownloadRepository({
    required this.db,
    required this.dioFor,
    required this.store,
  });

  final AppDatabase db;
  final Dio Function(PairedPc pc) dioFor;
  final OfflineStore store;

  /// Archivo final del audio descargado de [pistaId].
  File fileFor(int pistaId) => store.audioFile(pistaId);
  File _partOf(File f) => File('${f.path}.part');

  /// Descarga todo lo de [pista] para offline. Las sub-descargas son
  /// independientes: el fallo de una no aborta las demás (se marca y se reintenta
  /// en otra pasada). [onProgress] refleja el recurso pesado en curso (audio/stems).
  Future<void> descargarPista(
    PairedPc pc,
    Pista pista, {
    void Function(int received, int? total)? onProgress,
  }) async {
    try {
      await download(pc, pista, onProgress: onProgress);
    } on _RecursoNoDisponible {
      // 404: el PC no tiene el archivo de audio. No se reintenta.
      await _mark(pista.id, DownloadEstado.unavailable);
    } catch (_) {
      await _mark(pista.id, DownloadEstado.failed);
    }
    if (pista.albumId != null) {
      await _descargarAsset(pc, AssetTipo.cover, pista.albumId!);
    }
    if (pista.artistaId != null) {
      await _descargarAsset(pc, AssetTipo.artist, pista.artistaId!);
    }
    await _descargarLyrics(pc, pista.id);
    await _descargarStems(pc, pista.id, onProgress: onProgress);
  }

  // ── Audio (recurso principal) ─────────────────────────────────────────────
  /// Descarga (o reanuda) el audio de [pista]. Idempotente: si ya está completo
  /// no hace nada. Reintenta fallos transitorios con backoff; un 404 lanza
  /// [_RecursoNoDisponible] (la pista no tiene archivo en el PC). Un mismatch de
  /// hash NO descarta el archivo (ver más abajo).
  Future<File> download(
    PairedPc pc,
    Pista pista, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final File dest = fileFor(pista.id);
    if (await dest.exists() && await audioVigente(pista)) {
      await _mark(pista.id, DownloadEstado.done, hashOk: true);
      return dest;
    }
    await store.audioDir.create(recursive: true);

    // Lo que quedó de una descarga cortada puede ser de otro archivo si el PC lo
    // cambió entretanto: si la mezcla no cuadra, se baja entera una vez.
    final bool reanudada = await _partOf(dest).exists();
    _Transferencia t = await _bajarAudio(pc, pista, dest, onProgress);
    String? expected = t.hash ?? pista.hashSha256;
    String? actual;
    if (expected != null && expected.isNotEmpty) {
      actual = await _hashHeadTail(dest);
      if (reanudada && actual.toLowerCase() != expected.toLowerCase()) {
        t = await _bajarAudio(pc, pista, dest, onProgress);
        expected = t.hash ?? pista.hashSha256;
        actual = await _hashHeadTail(dest);
      }
    }

    // Verificación de integridad. El PC define `hash_sha256` / `X-NB-Sound-Hash`
    // como SHA256 de los primeros 512KB + los últimos 512KB del archivo (hash de
    // identidad; NO del archivo completo, ver docs/architecture/pc-contract.md
    // §4.5). Un mismatch NO
    // descarta el archivo: TLS ya garantiza la integridad de transporte y el
    // tamaño se valida por Range, así que se conserva y se marca `hashOk=false`
    // ("descargado, no verificado"). hashOk=null si el PC no envió hash.
    final bool? hashOk = actual == null
        ? null
        : actual.toLowerCase() == expected!.toLowerCase();
    await _recordarHuella(pista, actual);
    await _mark(
      pista.id,
      DownloadEstado.done,
      bytes: t.received,
      total: t.total ?? t.received,
      hashOk: hashOk,
    );
    return dest;
  }

  Future<_Transferencia> _bajarAudio(
    PairedPc pc,
    Pista pista,
    File dest,
    void Function(int received, int? total)? onProgress,
  ) => _conReintentos(
    () => _descargarStream(
      pc,
      '/api/v1/track/${pista.id}/audio',
      dest,
      onProgress: onProgress,
      onStart: (int start) =>
          _mark(pista.id, DownloadEstado.downloading, bytes: start),
      onPersist: (int recibidos, int? total) => _mark(
        pista.id,
        DownloadEstado.downloading,
        bytes: recibidos,
        total: total,
      ),
    ),
  );

  /// Si el audio guardado de [pista] sigue siendo el que tiene el PC. El PC puede
  /// cambiar el archivo de una canción, o dar el número de una borrada a otra
  /// nueva: sin mirarlo sonaría la de antes con el título y la portada de ahora.
  Future<bool> audioVigente(Pista pista) async {
    final String huella = (pista.hashSha256 ?? '').toLowerCase();
    if (huella.isEmpty) {
      return true; // el PC no la dice: no hay con qué comparar
    }
    if (await db.syncStateDao.getValor(_claveHuella(pista.id)) == huella) {
      return true; // ya se bajó con esta huella y el PC sirve otra: es la buena
    }
    return (await _hashHeadTail(fileFor(pista.id))).toLowerCase() == huella;
  }

  static String _claveHuella(int id) => '${SyncStateDao.kHuellaVista}$id';

  /// Apunta la huella del catálogo si lo recién bajado no coincide con ella
  /// (puede ir por detrás del archivo), y la olvida si coincide.
  Future<void> _recordarHuella(Pista pista, String? actual) async {
    final String huella = (pista.hashSha256 ?? '').toLowerCase();
    if (huella.isEmpty || actual == null || actual.toLowerCase() == huella) {
      await db.syncStateDao.borrarValor(_claveHuella(pista.id));
    } else {
      await db.syncStateDao.setValor(_claveHuella(pista.id), huella);
    }
  }

  /// Deja [pistaId] pendiente de bajar otra vez, sin borrar todavía lo que hay:
  /// deja de contar como descargada, así que no suena, y se reemplaza al llegar.
  Future<void> marcarAudioCambiado(int pistaId) async {
    final File parte = _partOf(fileFor(pistaId));
    if (await parte.exists()) {
      await parte.delete();
    }
    await _mark(pistaId, DownloadEstado.pending);
  }

  /// Descarga (o reanuda) la actuación de una playlist del DJ en su revisión
  /// actual, comprueba su huella y borra las de revisiones anteriores. Devuelve
  /// el archivo. Sin audio publicado todavía (el PC la está renderizando),
  /// lanza [StateError].
  Future<File> descargarActuacion(
    PairedPc pc,
    Playlist pl, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final int? revision = pl.djRevision;
    final String? url = pl.djAudioUrl;
    if (revision == null || url == null) {
      throw StateError('actuacion_pendiente');
    }
    final File dest = store.actuacionFile(pl.id, revision);
    await store.actuacionesDir.create(recursive: true);
    Future<void> marcar(
      String estado, {
      int bytes = 0,
      int? total,
      String? hash,
    }) => db.downloadsDao.marcarActuacion(
      pl.id,
      revision,
      estado,
      bytes: bytes,
      total: total,
      hash: hash,
    );
    if (!await dest.exists()) {
      await marcar(DownloadEstado.downloading);
      final _Transferencia t = await _conReintentos(
        () => _descargarStream(
          pc,
          url,
          dest,
          onProgress: onProgress,
          onPersist: (int r, int? total) =>
              marcar(DownloadEstado.downloading, bytes: r, total: total),
        ),
      );
      final String? esperada = t.hash ?? pl.djHash;
      if (esperada != null && esperada.isNotEmpty) {
        final String real = await _hashHeadTail(dest);
        if (real.toLowerCase() != esperada.toLowerCase()) {
          // Una actuación que no es la publicada no se reproduce: se borra y
          // se vuelve a bajar en la próxima vuelta.
          await dest.delete();
          await marcar(DownloadEstado.failed);
          throw StateError('actuacion_distinta');
        }
      }
      await marcar(
        DownloadEstado.done,
        bytes: t.received,
        total: t.total,
        hash: esperada,
      );
    }
    await limpiarActuaciones(pl.id, salvo: revision);
    return dest;
  }

  /// Borra las actuaciones descargadas de [playlistId] que no son la revisión
  /// [salvo] (todas, sin ella).
  Future<void> limpiarActuaciones(int playlistId, {int? salvo}) async {
    final Directory dir = store.actuacionesDir;
    if (!await dir.exists()) {
      return;
    }
    await for (final FileSystemEntity e in dir.list()) {
      final String n = p.basename(e.path);
      if (n.startsWith('$playlistId-') &&
          (salvo == null || !n.startsWith('$playlistId-$salvo.'))) {
        await e.delete().catchError((Object _) => e);
      }
    }
  }

  /// Borra las actuaciones descargadas de playlists que ya no están en
  /// [vigentes] (el PC las borró o dejaron de ser del DJ).
  Future<void> limpiarActuacionesHuerfanas(Set<int> vigentes) async {
    final Directory dir = store.actuacionesDir;
    if (!await dir.exists()) {
      return;
    }
    await for (final FileSystemEntity e in dir.list()) {
      final int? id = int.tryParse(p.basename(e.path).split('-').first);
      if (id != null && !vigentes.contains(id)) {
        await e.delete().catchError((Object _) => e);
        await db.downloadsDao.olvidarActuacion(id);
      }
    }
  }

  /// Descarga (o reanuda) un recurso por **streaming con Range** a [dest] y
  /// devuelve los bytes transferidos + el hash de respuesta. 404 ⇒
  /// [_RecursoNoDisponible] (permanente). NO marca estado en BD: cada llamador
  /// (audio/karaoke) lo hace por [onStart]/[onPersist]. Idempotente: reanuda
  /// desde el `.part` si quedó uno de un intento previo.
  Future<_Transferencia> _descargarStream(
    PairedPc pc,
    String path,
    File dest, {
    void Function(int received, int? total)? onProgress,
    void Function(int start)? onStart,
    void Function(int received, int? total)? onPersist,
  }) async {
    final File part = _partOf(dest);
    int start = await part.exists() ? await part.length() : 0;
    onStart?.call(start);

    final Response<ResponseBody> res = await dioFor(pc).get<ResponseBody>(
      path,
      options: Options(
        responseType: ResponseType.stream,
        headers: start > 0 ? <String, dynamic>{'range': 'bytes=$start-'} : null,
        validateStatus: (int? s) => s != null && s < 500,
      ),
    );
    final int code = res.statusCode ?? 0;
    if (code == 404) {
      throw const _RecursoNoDisponible();
    }
    if (code != 200 && code != 206) {
      // 401 (revocado) u otros: transitorio/permanente lo decide _esTransitorio.
      throw DioException(requestOptions: res.requestOptions, response: res);
    }

    final bool partial = code == 206;
    if (!partial) {
      // El servidor ignoró el Range (200): se reescribe desde cero.
      start = 0;
    }
    final int? total = _totalBytes(res.headers, start);
    final IOSink sink = part.openWrite(
      mode: partial ? FileMode.append : FileMode.writeOnly,
    );
    int received = start;
    int lastPersisted = start;
    final LimitadorProgreso limitador = LimitadorProgreso();
    try {
      await for (final List<int> chunk in res.data!.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (onProgress != null && limitador.debePublicar(received, total)) {
          onProgress(received, total);
        }
        // Cada escritura en la base de datos despierta a todos sus observadores
        // (contadores, completitud): se persiste cada pocos MB, no cada paquete.
        if (received - lastPersisted >= 4 << 20) {
          lastPersisted = received;
          onPersist?.call(received, total);
        }
      }
    } finally {
      await sink.close();
    }
    if (onProgress != null && limitador.debePublicar(received, total)) {
      onProgress(received, total);
    }
    await part.rename(dest.path);
    return _Transferencia(
      received: received,
      total: total,
      hash: res.headers.value('x-nb-sound-hash'),
    );
  }

  /// Garantiza la portada local de [albumId]: si ya está en disco la devuelve; si
  /// no, la descarga (reusa [_descargarAsset]) y la devuelve, o null si no existe
  /// (404) o falla. Pensado para materializar la carátula de la notificación de la
  /// pista en curso aunque se reproduzca en streaming (sin descargarla entera).
  Future<File?> ensureCover(PairedPc pc, int albumId) async {
    final File dest = store.coverFile(albumId);
    if (await dest.exists()) {
      return dest;
    }
    await _descargarAsset(pc, AssetTipo.cover, albumId);
    return await dest.exists() ? dest : null;
  }

  // ── Imágenes (portada de álbum / foto de artista) ─────────────────────────
  /// Descarga la imagen [tipo]/[refId] a disco. Deduplicada: si ya está
  /// `done`/`unavailable` no hace nada. 404 ⇒ `unavailable` (no se reintenta).
  Future<void> _descargarAsset(PairedPc pc, String tipo, int refId) async {
    final AssetDescargado? cur = await db.assetsDao.getEstado(tipo, refId);
    if (cur?.estado == DownloadEstado.done ||
        cur?.estado == DownloadEstado.unavailable) {
      return;
    }
    final File dest = tipo == AssetTipo.cover
        ? store.coverFile(refId)
        : store.artistFile(refId);
    try {
      final Response<List<int>> res = await dioFor(pc).get<List<int>>(
        '/api/v1/asset/$tipo/$refId',
        options: Options(
          responseType: ResponseType.bytes,
          validateStatus: (int? s) => s != null && s < 500,
        ),
      );
      final List<int>? data = res.data;
      if (res.statusCode == 200 && data != null && data.isNotEmpty) {
        await dest.parent.create(recursive: true);
        await dest.writeAsBytes(data);
        await db.assetsDao.setEstado(tipo, refId, DownloadEstado.done);
      } else {
        // 404 u otra respuesta sin cuerpo útil: no existe imagen.
        await db.assetsDao.setEstado(tipo, refId, DownloadEstado.unavailable);
      }
    } catch (_) {
      await db.assetsDao.setEstado(tipo, refId, DownloadEstado.failed);
    }
  }

  // ── Letra ──────────────────────────────────────────────────────────────────
  /// Descarga y cachea la letra en `lyrics/{id}.json` (mismo path que lee
  /// [LyricsRepository], así sirve offline). Guarda lo que venga (synced y/o
  /// plain); la presentación decide qué mostrar. 404/sin contenido ⇒ `unavailable`.
  Future<void> _descargarLyrics(PairedPc pc, int pistaId) async {
    final DescargaAudio? row = await db.downloadsDao.getEstado(pistaId);
    if (row?.lyricsEstado == DownloadEstado.done ||
        row?.lyricsEstado == DownloadEstado.unavailable) {
      return;
    }
    try {
      final Response<dynamic> res = await dioFor(pc).get<dynamic>(
        '/api/v1/track/$pistaId/lyrics',
        options: Options(validateStatus: (int? s) => s != null && s < 500),
      );
      if (res.statusCode != 200) {
        await db.downloadsDao.setLyricsEstado(
          pistaId,
          DownloadEstado.unavailable,
        );
        return;
      }
      final Map<String, dynamic> data = res.data is Map<String, dynamic>
          ? res.data as Map<String, dynamic>
          : <String, dynamic>{};
      final Lyrics lyrics = Lyrics.fromJson(data);
      if (lyrics.isEmpty) {
        await db.downloadsDao.setLyricsEstado(
          pistaId,
          DownloadEstado.unavailable,
        );
        return;
      }
      await store.lyricsDir.create(recursive: true);
      await store
          .lyricsFile(pistaId)
          .writeAsString(jsonEncode(lyrics.toCacheJson()));
      await db.downloadsDao.setLyricsEstado(pistaId, DownloadEstado.done);
    } catch (_) {
      await db.downloadsDao.setLyricsEstado(pistaId, DownloadEstado.failed);
    }
  }

  // ── Karaoke (instrumental) ──────────────────────────────────────────────────
  /// Descarga (o reanuda) el instrumental a `stems/{id}.audio`. 404 ⇒
  /// `unavailable` (la pista no tiene karaoke). Sin validación de hash (el PC no
  /// expone uno para stems).
  Future<void> _descargarStems(
    PairedPc pc,
    int pistaId, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final DescargaAudio? row = await db.downloadsDao.getEstado(pistaId);
    if (row?.stemsEstado == DownloadEstado.done ||
        row?.stemsEstado == DownloadEstado.unavailable) {
      return;
    }
    final File dest = store.stemFile(pistaId);
    if (await dest.exists()) {
      await db.downloadsDao.setStemsEstado(pistaId, DownloadEstado.done);
      return;
    }
    try {
      await store.stemsDir.create(recursive: true);
      final _Transferencia t = await _conReintentos(
        () => _descargarStream(
          pc,
          '/api/v1/track/$pistaId/stems',
          dest,
          onProgress: onProgress,
          onStart: (int start) => db.downloadsDao.setStemsEstado(
            pistaId,
            DownloadEstado.downloading,
            bytes: start,
          ),
          onPersist: (int recibidos, int? total) =>
              db.downloadsDao.setStemsEstado(
                pistaId,
                DownloadEstado.downloading,
                bytes: recibidos,
                total: total,
              ),
        ),
      );
      await db.downloadsDao.setStemsEstado(
        pistaId,
        DownloadEstado.done,
        bytes: t.received,
        total: t.total ?? t.received,
      );
    } on _RecursoNoDisponible {
      await db.downloadsDao.setStemsEstado(pistaId, DownloadEstado.unavailable);
    } catch (_) {
      await db.downloadsDao.setStemsEstado(pistaId, DownloadEstado.failed);
    }
  }

  // Ventanas del hash de identidad del PC (deben coincidir con el PC).
  static const int _hashHead = 512 * 1024;
  static const int _hashTail = 512 * 1024;

  /// SHA256 de los primeros [_hashHead] + últimos [_hashTail] bytes (réplica de
  /// `_calcular_hash_combinado` del PC). Para archivos ≤512KB equivale al SHA256
  /// del archivo completo; el tail solo entra si el archivo supera 1 MB.
  /// Lectura y SHA-256 van en otro isolate: hasta 1 MB de hash por pista
  /// bloquearía frames del hilo de la interfaz en mitad de un lote.
  static Future<String> _hashHeadTail(File f) {
    final String ruta = f.path;
    return Isolate.run(() => hashHeadTailSync(ruta));
  }

  /// Núcleo síncrono de [_hashHeadTail] (público para las pruebas).
  static String hashHeadTailSync(String ruta) {
    final RandomAccessFile raf = File(ruta).openSync();
    try {
      final int size = raf.lengthSync();
      final int headLen = size < _hashHead ? size : _hashHead;
      final BytesBuilder bytes = BytesBuilder(copy: false)
        ..add(raf.readSync(headLen));
      if (size > _hashHead + _hashTail) {
        raf.setPositionSync(size - _hashTail);
        bytes.add(raf.readSync(_hashTail));
      }
      return sha256.convert(bytes.takeBytes()).toString();
    } finally {
      raf.closeSync();
    }
  }

  /// Borra la media descargada de [pistaId] (audio + karaoke + letra) y su estado.
  /// NO toca las imágenes (portada/artista): se comparten con otras pistas.
  Future<void> remove(int pistaId) async {
    final List<File> files = <File>[
      fileFor(pistaId),
      _partOf(fileFor(pistaId)),
      store.stemFile(pistaId),
      _partOf(store.stemFile(pistaId)),
      store.lyricsFile(pistaId),
    ];
    for (final File f in files) {
      if (await f.exists()) {
        await f.delete();
      }
    }
    await db.downloadsDao.eliminar(pistaId);
    await db.syncStateDao.borrarValor(_claveHuella(pistaId));
  }

  Future<void> _mark(
    int pistaId,
    String estado, {
    int? bytes,
    int? total,
    bool? hashOk,
  }) {
    return db.downloadsDao.upsert(
      DescargasAudioCompanion.insert(
        pistaId: Value(pistaId),
        estado: Value(estado),
        bytes: bytes != null ? Value(bytes) : const Value.absent(),
        totalBytes: total != null ? Value(total) : const Value.absent(),
        hashOk: hashOk != null ? Value(hashOk) : const Value.absent(),
        actualizadoEn: DateTime.now().toUtc(),
      ),
    );
  }

  // ── Reintentos ─────────────────────────────────────────────────────────────
  static const int _maxIntentos = 3;

  /// Ejecuta [op] reintentando ante fallos **transitorios** (timeout/conexión/
  /// 5xx/corte de stream) con backoff exponencial (0.5s · 1s · 2s). Los fallos
  /// permanentes ([_RecursoNoDisponible] = 404, o 4xx) se propagan sin reintentar.
  Future<T> _conReintentos<T>(Future<T> Function() op) async {
    for (int intento = 1; ; intento++) {
      try {
        return await op();
      } on _RecursoNoDisponible {
        rethrow;
      } catch (e) {
        if (intento >= _maxIntentos || !_esTransitorio(e)) {
          rethrow;
        }
        await Future<void>.delayed(
          Duration(milliseconds: 500 * (1 << (intento - 1))),
        );
      }
    }
  }

  static bool _esTransitorio(Object e) {
    if (e is DioException) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.connectionError:
          return true;
        case DioExceptionType.badResponse:
          return (e.response?.statusCode ?? 0) >= 500;
        case DioExceptionType.unknown:
          // Errores de IO durante el streaming (socket caído, etc.).
          return true;
        default:
          return false;
      }
    }
    return e is HttpException || e is SocketException;
  }

  static int? _totalBytes(Headers headers, int start) {
    // Content-Range: "bytes 200-1023/1024" → total = 1024.
    final String? cr = headers.value('content-range');
    if (cr != null) {
      final int slash = cr.lastIndexOf('/');
      if (slash >= 0) {
        final int? t = int.tryParse(cr.substring(slash + 1).trim());
        if (t != null) {
          return t;
        }
      }
    }
    final String? cl = headers.value('content-length');
    final int? len = cl != null ? int.tryParse(cl) : null;
    return len != null ? len + start : null;
  }
}

/// Resultado de una transferencia por streaming: bytes recibidos, total esperado
/// (si el PC lo informó) y el hash de respuesta (`X-NB-Sound-Hash`, si vino).
class _Transferencia {
  const _Transferencia({required this.received, this.total, this.hash});

  final int received;
  final int? total;
  final String? hash;
}

/// El PC respondió 404: el recurso no existe (no se reintenta).
class _RecursoNoDisponible implements Exception {
  const _RecursoNoDisponible();
}
