// Prueba cruzada con el PC: lee lo que el servidor de NB Sound respondió de
// verdad en su arnés de respuestas doradas y lo pasa por los modelos del
// teléfono. Las doradas del PC prueban lo que el PC dice; esta prueba que el
// teléfono lo entiende igual. Como los modelos toleran campos ausentes (para no
// romperse con un PC más viejo), un nombre cambiado en un lado no fallaría al
// leer: por eso se compara campo a campo lo leído con lo recibido.
//
// Se ejecuta con `tool/contrato_cruzado.sh`, que exporta primero las
// respuestas del PC; sin la variable NB_CONTRATO_CRUZADO se omite.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/data/models/history_dto.dart';
import 'package:nb_sound_mobile/data/models/manifest_dto.dart';
import 'package:nb_sound_mobile/features/lyrics/data/lyrics_models.dart';
import 'package:nb_sound_mobile/features/player/application/playback.dart';
import 'package:nb_sound_mobile/features/player/domain/modo_reproduccion.dart';
import 'package:nb_sound_mobile/features/remote_control/application/remote_controller.dart';
import 'package:nb_sound_mobile/features/remote_control/data/remote_dtos.dart';
import 'package:nb_sound_mobile/features/sync/data/pairing_models.dart';
import 'package:nb_sound_mobile/features/sync/data/seleccion_dto.dart';
import 'package:nb_sound_mobile/features/sync/data/sync_mappers.dart';

final String? _carpeta = Platform.environment['NB_CONTRATO_CRUZADO'];

Object? _leer(String nombre) =>
    jsonDecode(File('$_carpeta/$nombre.json').readAsStringSync());

/// Cada campo que el teléfono lee tiene que valer lo que mandó el PC. Un campo
/// que el teléfono espera y el PC no manda solo se admite si queda vacío
/// (`null`): si el modelo le pone otro valor por defecto, el teléfono estaría
/// mostrando algo que el PC nunca dijo.
void _coinciden(
  String ruta,
  Object? leido,
  Object? recibido,
  List<String> fallos,
) {
  if (leido is Map && recibido is Map) {
    for (final MapEntry<dynamic, dynamic> e in leido.entries) {
      final String r = '$ruta.${e.key}';
      if (!recibido.containsKey(e.key)) {
        if (e.value != null) {
          fallos.add('$r: el teléfono espera el campo y el PC no lo manda');
        }
        continue;
      }
      _coinciden(r, e.value, recibido[e.key], fallos);
    }
    return;
  }
  if (leido is List && recibido is List) {
    if (leido.length != recibido.length) {
      fallos.add(
        '$ruta: ${recibido.length} elementos, el teléfono lee '
        '${leido.length}',
      );
      return;
    }
    for (int i = 0; i < leido.length; i++) {
      _coinciden('$ruta[$i]', leido[i], recibido[i], fallos);
    }
    return;
  }
  if (leido is num && recibido is num) {
    if (leido != recibido) {
      fallos.add('$ruta: el PC manda $recibido, el teléfono lee $leido');
    }
    return;
  }
  if (leido != recibido) {
    fallos.add('$ruta: el PC manda $recibido, el teléfono lee $leido');
  }
}

/// Lo que el modelo leyó, en la misma forma JSON que lo recibido.
Object? _comoJson(Map<String, dynamic> m) => jsonDecode(jsonEncode(m));

void main() {
  final bool sinPc = _carpeta == null;
  const String motivo = 'sin respuestas del PC (tool/contrato_cruzado.sh)';

  group('el teléfono entiende lo que el PC responde de verdad', () {
    late final Map<String, Map<String, dynamic>> respuestas;

    setUpAll(() {
      if (sinPc) {
        return;
      }
      respuestas = <String, Map<String, dynamic>>{
        for (final Map<String, dynamic> r
            in (_leer('respuestas')! as List<Object?>)
                .cast<Map<String, dynamic>>())
          r['nombre'] as String: r,
      };
    });

    Map<String, dynamic> cuerpo(String nombre) {
      final Map<String, dynamic>? r = respuestas[nombre];
      expect(r, isNotNull, reason: 'el PC respondió «$nombre»');
      return r!['cuerpo'] as Map<String, dynamic>;
    }

    void revisar(String nombre, Map<String, dynamic> leido) {
      final List<String> fallos = <String>[];
      _coinciden(nombre, _comoJson(leido), cuerpo(nombre), fallos);
      expect(fallos, isEmpty, reason: fallos.join('\n'));
    }

    test('presencia y emparejamiento', () {
      for (final String n in <String>[
        'ping sin autenticación',
        'ping con autenticación (presencia)',
      ]) {
        final PingResponse p = PingResponse.fromJson(cuerpo(n));
        expect(p.ok, isTrue);
        expect(p.versionProtocolo, greaterThan(0));
        revisar(n, p.toJson());
      }
      final PairResponse par = PairResponse.fromJson(
        cuerpo('pair con el token del QR'),
      );
      expect(par.ok, isTrue);
      expect(par.deviceToken, isNotEmpty);
      revisar('pair con el token del QR', par.toJson());
    }, skip: sinPc ? motivo : null);

    test('cada página del catálogo se lee y se guarda entera', () {
      final List<String> manifiestos = respuestas.keys
          .where(
            (String n) =>
                n.startsWith('manifest') && respuestas[n]!['estado'] == 200,
          )
          .toList();
      expect(manifiestos.length, greaterThanOrEqualTo(6));
      for (final String n in manifiestos) {
        final ManifestDto m = ManifestDto.fromJson(cuerpo(n));
        revisar(n, m.toJson());
        // Lo leído se convierte en filas de la base sin perder nada.
        for (final PistaDto p in m.pistas) {
          expect(toPistaCompanion(p).id.value, p.id);
        }
        for (final AlbumDto a in m.albums) {
          expect(toAlbumCompanion(a).id.value, a.id);
        }
        for (final ArtistaDto a in m.artistas) {
          expect(toArtistaCompanion(a).id.value, a.id);
        }
        for (final PlaylistDto p in m.playlists) {
          expect(toPlaylistCompanion(p).id.value, p.id);
          expect(toPlaylistPistas(p).length, p.pistaIds.length);
        }
      }
    }, skip: sinPc ? motivo : null);

    test('la selección, con o sin envoltorio', () {
      for (final String n in respuestas.keys.where(
        (String n) =>
            n.startsWith('selección') && respuestas[n]!['estado'] == 200,
      )) {
        final Map<String, dynamic> c = cuerpo(n);
        final Object? dentro = c['seleccion'];
        final Map<String, dynamic> s = dentro is Map<String, dynamic>
            ? dentro
            : c;
        final List<String> fallos = <String>[];
        _coinciden(n, _comoJson(SeleccionDto.fromJson(s).toJson()), s, fallos);
        // Las listas vacías se omiten en el PC: el teléfono las lee vacías.
        fallos.removeWhere(
          (String f) => f.contains('_ids: el teléfono espera'),
        );
        expect(fallos, isEmpty, reason: fallos.join('\n'));
      }
    }, skip: sinPc ? motivo : null);

    test('letras e historial', () {
      final Lyrics l = Lyrics.fromJson(cuerpo('letras'));
      expect(l.synced, isNotEmpty);
      expect(l.synced.first.text, 'primera linea');
      expect(l.plain, isNotEmpty);
      final HistoryUploadResponse h = HistoryUploadResponse.fromJson(
        cuerpo('historial y favoritos'),
      );
      expect(h.ok, isTrue);
      revisar('historial y favoritos', h.toJson());
    }, skip: sinPc ? motivo : null);

    test('los frames del control remoto', () {
      final List<Object?> frames =
          respuestas['control remoto']!['frames'] as List<Object?>;
      expect(frames, isNotEmpty);
      final List<String> fallos = <String>[];
      for (final Object? f in frames) {
        final Map<String, dynamic> m = f! as Map<String, dynamic>;
        switch (m['tipo']) {
          case 'estado':
            _coinciden(
              'estado',
              _comoJson(RemoteEstadoDto.fromJson(m).toJson()),
              m,
              fallos,
            );
          case 'cola':
            _coinciden(
              'cola',
              _comoJson(RemoteColaDto.fromJson(m).toJson()),
              m,
              fallos,
            );
        }
      }
      expect(fallos, isEmpty, reason: fallos.join('\n'));
    }, skip: sinPc ? motivo : null);
  });

  test('cada modo del PC elige la barra y la etiqueta que le tocan', () {
    final List<Object?> frames = _leer('modos')! as List<Object?>;
    final Map<String, ModoReproduccion> esperado = <String, ModoReproduccion>{
      'ciego': ModoReproduccion.ciego,
      'vivo': ModoReproduccion.vivo,
      'radio': ModoReproduccion.radio,
      'mashup': ModoReproduccion.mashup,
      'dj': ModoReproduccion.dj,
      'normal': ModoReproduccion.normal,
    };
    expect(
      frames.map((Object? f) => (f! as Map<String, dynamic>)['modo']).toSet(),
      esperado.keys.toSet(),
    );
    for (final Object? f in frames) {
      final Map<String, dynamic> m = f! as Map<String, dynamic>;
      final RemoteEstadoDto e = RemoteEstadoDto.fromJson(m);
      final List<String> fallos = <String>[];
      _coinciden(m['modo'] as String, _comoJson(e.toJson()), m, fallos);
      expect(fallos, isEmpty, reason: fallos.join('\n'));

      final NowPlaying np = NowPlaying.fromRemote(
        RemoteState(connection: RemoteConnection.connected, estado: e),
      );
      final ModoReproduccion modo = esperado[m['modo']]!;
      expect(np.modo, modo, reason: 'modo ${m['modo']}');
      expect(np.controles, controlesDe(modo, enCola: false));
      expect(np.hasTrack, isTrue, reason: 'algo suena en ${m['modo']}');
      if (modo != ModoReproduccion.dj) {
        expect(e.dj, isNull, reason: 'solo el DJ dice su sesión');
      }
      switch (modo) {
        case ModoReproduccion.ciego:
          // A ciegas el teléfono no puede delatar la canción.
          expect(np.pistaId, isNull);
          expect(np.title, isNot(m['pista']?['titulo']));
        case ModoReproduccion.vivo:
          expect(np.title, 'Artista - Tema');
          expect(np.modoTitulo, 'Onda Libre');
        case ModoReproduccion.dj:
          // Dónde va la sesión, para retomarla en el teléfono.
          expect(np.pistaId, isNotNull);
          expect(e.dj?.sesionId, 1);
        default:
          expect(np.pistaId, isNotNull);
      }
    }
  }, skip: sinPc ? motivo : null);
}
