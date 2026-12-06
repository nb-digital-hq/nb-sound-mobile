import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/core/security/secure_store.dart';
import 'package:nb_sound_mobile/features/lyrics/data/lyrics_repository.dart';

/// Un PC de mentira que responde lo que diga [responder].
class _Adaptador implements HttpClientAdapter {
  _Adaptador(this.responder);
  final Future<ResponseBody> Function() responder;
  int llamadas = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) {
    llamadas++;
    return responder();
  }

  @override
  void close({bool force = false}) {}
}

const PairedPc _pc = PairedPc(
  deviceToken: 't',
  fingerprint: null,
  host: '127.0.0.1',
  port: 1,
  nombre: 'PC',
);

ResponseBody _json(int status, String cuerpo) => ResponseBody.fromString(
  cuerpo,
  status,
  headers: <String, List<String>>{
    Headers.contentTypeHeader: <String>[Headers.jsonContentType],
  },
);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('nb_letras'));
  tearDown(() => dir.deleteSync(recursive: true));

  LyricsRepository repo(_Adaptador a) => LyricsRepository(
    lyricsDir: dir,
    timeout: const Duration(milliseconds: 300),
    dioFor: (_) =>
        Dio(BaseOptions(baseUrl: 'http://pc'))..httpClientAdapter = a,
  );

  test(
    'sin letra en el PC termina en inexistente y no se vuelve a pedir',
    () async {
      final _Adaptador a = _Adaptador(
        () async => _json(404, '{"error":"sin_lyrics"}'),
      );
      final LyricsRepository r = repo(a);
      expect((await r.load(_pc, 7)).estado, EstadoLetra.inexistente);
      expect((await r.load(_pc, 7)).estado, EstadoLetra.inexistente);
      expect(a.llamadas, 1);
      // El PC cambió la pista: se vuelve a preguntar.
      await r.invalidar(7);
      await r.load(_pc, 7);
      expect(a.llamadas, 2);
    },
  );

  test('un PC que no contesta termina en error de red, no en espera', () async {
    final _Adaptador a = _Adaptador(() async {
      await Future<void>.delayed(const Duration(seconds: 5));
      return _json(200, '{}');
    });
    final ResultadoLetra res = await repo(a).load(_pc, 8);
    expect(res.estado, EstadoLetra.errorRed);
  });

  test(
    'sin PC se dice que no se sabe; una respuesta rara es inválida',
    () async {
      final _Adaptador a = _Adaptador(() async => _json(200, '[1,2]'));
      final LyricsRepository r = repo(a);
      expect((await r.load(null, 9)).estado, EstadoLetra.desconocida);
      expect((await r.load(_pc, 9)).estado, EstadoLetra.invalida);
    },
  );

  test('una letra sincronizada se guarda y se lee sin red', () async {
    final _Adaptador a = _Adaptador(
      () async =>
          _json(200, '{"synced_lyrics":"[00:01.00]hola","plain_lyrics":""}'),
    );
    final LyricsRepository r = repo(a);
    expect((await r.load(_pc, 10)).estado, EstadoLetra.sincronizada);
    expect((await r.load(null, 10)).estado, EstadoLetra.sincronizada);
    expect(a.llamadas, 1);
  });
}
