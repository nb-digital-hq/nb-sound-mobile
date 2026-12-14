import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../../../core/security/secure_store.dart';
import 'lyrics_models.dart';

/// Lo que se sabe de la letra de una pista. Siempre termina en uno de estos
/// estados: la vista nunca se queda esperando sin saber por qué.
enum EstadoLetra {
  /// Letra con marcas de tiempo.
  sincronizada,

  /// Solo texto plano: existe, pero no se puede seguir.
  plana,

  /// El PC la preparó y no tiene voz.
  instrumental,

  /// El PC respondió que no hay letra.
  inexistente,

  /// Sin PC conectado y sin nada guardado: no se sabe hasta conectar.
  desconocida,

  /// El PC no respondió a tiempo o se cortó la conexión. Es temporal.
  errorRed,

  /// El PC respondió algo que no es una letra.
  invalida,
}

/// El resultado de pedir una letra.
class ResultadoLetra {
  const ResultadoLetra(this.estado, [this.lyrics]);

  final EstadoLetra estado;
  final Lyrics? lyrics;
}

/// Cliente de letra (docs/architecture/pc-contract.md §4.7): `GET /track/{id}/lyrics`.
///
/// **Cache-first**: una letra guardada no vuelve a pedirse. Que una pista no
/// tiene letra también se guarda (caché negativa, `{id}.none`) durante
/// [vidaNegativa]: sin ella, cada vez que se abría la vista de una canción sin
/// letra se repetía la petición, y con el PC lento o inalcanzable la vista se
/// quedaba cargando. Las dos se olvidan cuando el PC cambia la pista
/// ([invalidar], desde la sincronización).
class LyricsRepository {
  LyricsRepository({
    required this.dioFor,
    required this.lyricsDir,
    this.timeout = const Duration(seconds: 8),
    this.vidaNegativa = const Duration(days: 7),
  });

  final Dio Function(PairedPc pc) dioFor;
  final Directory lyricsDir;

  /// Lo más que se espera al PC por una letra: menos que el de la app, porque
  /// la letra se pide al abrir la vista y alguien la está mirando.
  final Duration timeout;
  final Duration vidaNegativa;

  File _fileFor(int pistaId) => File(p.join(lyricsDir.path, '$pistaId.json'));
  File _negativeFor(int pistaId) =>
      File(p.join(lyricsDir.path, '$pistaId.none'));

  static ResultadoLetra _de(Lyrics l) => ResultadoLetra(
    l.hasSynced
        ? EstadoLetra.sincronizada
        : l.instrumental
        ? EstadoLetra.instrumental
        : l.plain.isNotEmpty
        ? EstadoLetra.plana
        : EstadoLetra.inexistente,
    l,
  );

  /// Lo guardado de [pistaId], si lo hay y vale.
  Future<ResultadoLetra?> _desdeCache(int pistaId) async {
    final File cache = _fileFor(pistaId);
    if (await cache.exists()) {
      try {
        final Object? json = jsonDecode(await cache.readAsString());
        if (json is Map<String, dynamic>) {
          final Lyrics l = Lyrics.fromJson(json);
          if (!l.isEmpty) {
            return _de(l);
          }
        }
      } catch (_) {
        // Caché corrupta: se borra y se vuelve a pedir.
      }
      await cache.delete().catchError((Object _) => cache);
    }
    final File negativa = _negativeFor(pistaId);
    if (await negativa.exists()) {
      final DateTime cuando = await negativa.lastModified();
      if (DateTime.now().difference(cuando) < vidaNegativa) {
        return const ResultadoLetra(EstadoLetra.inexistente, Lyrics());
      }
    }
    return null;
  }

  Future<void> _guardarNegativa(int pistaId) async {
    await lyricsDir.create(recursive: true);
    await _negativeFor(pistaId).writeAsString('');
  }

  /// La letra de [pistaId]. Con [cancelar] se aborta la petición (la vista
  /// cambió de canción): entonces lanza el `DioException` de cancelación.
  Future<ResultadoLetra> load(
    PairedPc? pc,
    int pistaId, {
    CancelToken? cancelar,
  }) async {
    final ResultadoLetra? guardada = await _desdeCache(pistaId);
    if (guardada != null) {
      return guardada;
    }
    if (pc == null) {
      return const ResultadoLetra(EstadoLetra.desconocida);
    }
    try {
      final Response<dynamic> res = await dioFor(pc)
          .get<dynamic>(
            '/api/v1/track/$pistaId/lyrics',
            cancelToken: cancelar,
            options: Options(receiveTimeout: timeout, sendTimeout: timeout),
          )
          // El de conexión es el del cliente: este acota también un PC que
          // acepta la conexión y no contesta.
          .timeout(timeout + const Duration(seconds: 2));
      final Object? data = res.data;
      if (data is String && data.trim().isEmpty) {
        await _guardarNegativa(pistaId);
        return const ResultadoLetra(EstadoLetra.inexistente, Lyrics());
      }
      if (data is! Map<String, dynamic>) {
        return const ResultadoLetra(EstadoLetra.invalida);
      }
      final Lyrics lyrics = Lyrics.fromJson(data);
      if (lyrics.isEmpty) {
        await _guardarNegativa(pistaId);
        return const ResultadoLetra(EstadoLetra.inexistente, Lyrics());
      }
      await lyricsDir.create(recursive: true);
      await _fileFor(pistaId).writeAsString(jsonEncode(lyrics.toCacheJson()));
      return _de(lyrics);
    } on TimeoutException {
      return const ResultadoLetra(EstadoLetra.errorRed);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        rethrow;
      }
      final int? status = e.response?.statusCode;
      if (status == 404) {
        await _guardarNegativa(pistaId);
        return const ResultadoLetra(EstadoLetra.inexistente, Lyrics());
      }
      if (e.type == DioExceptionType.badResponse &&
          status != null &&
          status < 500) {
        return const ResultadoLetra(EstadoLetra.invalida);
      }
      return const ResultadoLetra(EstadoLetra.errorRed);
    } on FormatException {
      return const ResultadoLetra(EstadoLetra.invalida);
    }
  }

  /// Olvida lo guardado de [pistaId] (la letra y que no la había): el PC la
  /// cambió y la próxima vez se vuelve a pedir.
  Future<void> invalidar(int pistaId) async {
    for (final File f in <File>[_fileFor(pistaId), _negativeFor(pistaId)]) {
      if (await f.exists()) {
        await f.delete().catchError((Object _) => f);
      }
    }
  }
}
