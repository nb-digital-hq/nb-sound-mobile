import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/data/db/database.dart';
import 'package:nb_sound_mobile/features/player/application/actuacion.dart';
import 'package:nb_sound_mobile/features/player/application/playback.dart';
import 'package:nb_sound_mobile/features/player/application/player_controller.dart';
import 'package:nb_sound_mobile/features/player/domain/modo_reproduccion.dart';
import 'package:nb_sound_mobile/features/radio/application/radio_providers.dart';
import 'package:nb_sound_mobile/features/radio/domain/vivo.dart';
import 'package:nb_sound_mobile/features/remote_control/application/remote_controller.dart';
import 'package:nb_sound_mobile/features/remote_control/data/remote_dtos.dart';
import 'package:nb_sound_mobile/shared/widgets/mini_player_bar.dart';

Pista _pista(int id, {String artista = 'Artista', String titulo = 'Canción'}) =>
    Pista(
      id: id,
      titulo: titulo,
      artistaNombre: artista,
      albumTitulo: 'Álbum',
      duracionSeg: 200,
      syncVersion: 1,
      origen: 'pc',
      verificada: true,
    );

PlayerState _sonando(List<Pista> cola) =>
    PlayerState.initial().copyWith(queue: cola, index: 0, playing: true);

RemoteState _pc(RemoteEstadoDto e) =>
    RemoteState(connection: RemoteConnection.connected, estado: e);

const RemotePistaDto _remota = RemotePistaDto(
  id: 5,
  titulo: 'Remota',
  artista: 'Alguien',
  album: 'Disco',
  duracionSeg: 180,
);

void main() {
  group('controles por modo (como las barras del PC)', () {
    test('la música normal lo admite todo', () {
      final ControlesModo c = controlesDe(ModoReproduccion.normal);
      expect(<bool>[
        c.aleatorioYRepetir,
        c.saltos,
        c.buscar,
        c.progreso,
        c.cola,
        c.karaoke,
        c.modoSeguro,
        c.letras,
      ], everyElement(isTrue));
    });

    test('la radio propia es un reloj: progreso sin búsqueda ni saltos', () {
      final ControlesModo c = controlesDe(ModoReproduccion.radio);
      expect(c.progreso, isTrue);
      expect(c.letras, isTrue);
      expect(c.buscar, isFalse);
      expect(c.saltos, isFalse);
      expect(c.cola, isFalse);
      expect(c.aleatorioYRepetir, isFalse);
      expect(c.karaoke, isFalse);
    });

    test('en vivo y a ciegas no hay progreso ni letra', () {
      for (final ModoReproduccion m in <ModoReproduccion>[
        ModoReproduccion.vivo,
        ModoReproduccion.ciego,
      ]) {
        final ControlesModo c = controlesDe(m);
        expect(c.progreso, isFalse);
        expect(c.letras, isFalse);
        expect(c.saltos, isFalse);
      }
    });

    test('el DJ salta entre sus canciones pero no tiene cola ni aleatorio', () {
      final ControlesModo c = controlesDe(ModoReproduccion.dj);
      expect(c.saltos, isTrue);
      expect(c.buscar, isTrue);
      expect(c.cola, isFalse);
      expect(c.aleatorioYRepetir, isFalse);
    });

    test('un mashup solo salta si suena dentro de una cola', () {
      expect(controlesDe(ModoReproduccion.mashup).saltos, isFalse);
      expect(controlesDe(ModoReproduccion.mashup, enCola: true).saltos, isTrue);
      expect(controlesDe(ModoReproduccion.mashup).karaoke, isFalse);
    });

    test('los controles se comparan por valor', () {
      expect(
        controlesDe(ModoReproduccion.mashup, enCola: true),
        controlesDe(ModoReproduccion.mashup, enCola: true),
      );
    });

    test('el modo del PC se lee y uno desconocido es normal', () {
      expect(ModoReproduccion.desdePc('vivo'), ModoReproduccion.vivo);
      expect(ModoReproduccion.desdePc('mashup'), ModoReproduccion.mashup);
      expect(ModoReproduccion.desdePc('otro'), ModoReproduccion.normal);
      expect(ModoReproduccion.desdePc(null), ModoReproduccion.normal);
    });
  });

  group('qué suena en el teléfono', () {
    test('música normal', () {
      final NowPlaying np = NowPlaying.fromLocal(_sonando(<Pista>[_pista(1)]));
      expect(np.modo, ModoReproduccion.normal);
      expect(np.pistaId, 1);
    });

    test('una actuación del DJ Privado', () {
      final NowPlaying np = NowPlaying.fromLocal(
        _sonando(<Pista>[_pista(idActuacion(3), titulo: 'Sesión de noche')]),
      );
      expect(np.modo, ModoReproduccion.dj);
      expect(np.title, 'Sesión de noche');
    });

    test('en la actuación, el título es la canción que manda ahora', () {
      final NowPlaying np = NowPlaying.fromLocal(
        _sonando(<Pista>[_pista(idActuacion(3), titulo: 'Sesión de noche')]),
        capitulo: _pista(42, artista: 'Banda', titulo: 'Tema del medio'),
      );
      expect(np.modo, ModoReproduccion.dj);
      expect(np.title, 'Tema del medio');
      expect(np.artist, 'Banda');
      expect(np.modoTitulo, 'Sesión de noche');
      expect(
        etiquetaDeLoQueSuena(np),
        'En este teléfono · DJ Privado · Sesión de noche',
      );
      // Junto al icono del teléfono, que ya dice dónde, va solo lo que suena.
      expect(etiquetaJuntoAlIcono(np), 'DJ Privado · Sesión de noche');
      expect(
        etiquetaJuntoAlIcono(
          NowPlaying.fromLocal(_sonando(<Pista>[_pista(7)])),
        ),
        'En este teléfono',
      );
      // Fuera de una actuación, un capítulo que quedara no cambia nada.
      final NowPlaying normal = NowPlaying.fromLocal(
        _sonando(<Pista>[_pista(7, titulo: 'Suelta')]),
        capitulo: _pista(42, titulo: 'Tema del medio'),
      );
      expect(normal.title, 'Suelta');
    });

    test('una emisora en vivo con lo que anuncia', () {
      final NowPlaying np = NowPlaying.fromLocal(
        _sonando(<Pista>[
          _pista(idDeReproduccionVivo('u1'), titulo: 'Onda Libre'),
        ]),
        radio: const RadioState(tituloVivo: 'Canción en antena'),
      );
      expect(np.modo, ModoReproduccion.vivo);
      expect(np.title, 'Canción en antena');
      expect(np.modoTitulo, 'Onda Libre');
      expect(np.controles.progreso, isFalse);
    });

    test('la radio propia sintonizada en el teléfono', () {
      final NowPlaying np = NowPlaying.fromLocal(
        _sonando(<Pista>[_pista(1), _pista(2)]),
        radio: const RadioState(clave: 'rock'),
        nombreEmisora: '98.5 · Rock',
      );
      expect(np.modo, ModoReproduccion.radio);
      expect(np.modoTitulo, '98.5 · Rock');
      expect(np.controles.saltos, isFalse);
    });

    test('la radio que suena en el PC no marca la música del teléfono', () {
      final NowPlaying np = NowPlaying.fromLocal(
        _sonando(<Pista>[_pista(1)]),
        radio: const RadioState(clave: 'rock', enPc: true),
      );
      expect(np.modo, ModoReproduccion.normal);
    });

    test('un mashup de la biblioteca, dentro de una cola', () {
      final NowPlaying np = NowPlaying.fromLocal(
        _sonando(<Pista>[_pista(1, artista: artistaMashups), _pista(2)]),
      );
      expect(np.modo, ModoReproduccion.mashup);
      expect(np.controles.saltos, isTrue);
    });

    test('el nombre de un mashup no se repite debajo', () {
      expect(subtituloMashup('Brisa', 'Brisa'), artistaMashups);
      expect(subtituloMashup('Brisa', null), artistaMashups);
      expect(subtituloMashup('Brisa II', 'Brisa'), 'Brisa');
    });
  });

  group('qué suena en el PC', () {
    test('un PC anterior que no dice el modo es música normal', () {
      final NowPlaying np = NowPlaying.fromRemote(
        _pc(const RemoteEstadoDto(pista: _remota)),
      );
      expect(np.modo, ModoReproduccion.normal);
      expect(np.isRemote, isTrue);
      expect(etiquetaDeLoQueSuena(np), 'En tu PC');
    });

    test('en vivo sin pista también es algo sonando', () {
      final NowPlaying np = NowPlaying.fromRemote(
        _pc(
          const RemoteEstadoDto(
            modo: 'vivo',
            modoTitulo: 'Onda Libre',
            tituloVivo: 'Canción en antena',
          ),
        ),
      );
      expect(np.hasTrack, isTrue);
      expect(np.title, 'Canción en antena');
      expect(np.artist, 'Onda Libre');
      // El nombre ya va debajo del título: la etiqueta no lo repite.
      expect(etiquetaDeLoQueSuena(np), 'En tu PC · Radio en vivo');
    });

    test('a ciegas la canción no se dice', () {
      final NowPlaying np = NowPlaying.fromRemote(
        _pc(const RemoteEstadoDto(modo: 'ciego')),
      );
      expect(np.hasTrack, isTrue);
      expect(np.title, 'A ciegas');
      expect(np.pistaId, isNull);
    });

    test('la sesión del DJ y su nombre', () {
      final NowPlaying np = NowPlaying.fromRemote(
        _pc(
          const RemoteEstadoDto(
            pista: _remota,
            modo: 'dj',
            modoTitulo: 'Sesión de noche',
          ),
        ),
      );
      expect(np.modo, ModoReproduccion.dj);
      expect(
        etiquetaDeLoQueSuena(np),
        'En tu PC · DJ Privado · Sesión de noche',
      );
    });

    test('la radio propia que el teléfono sintonizó en el PC', () {
      final NowPlaying np = NowPlaying.fromRemote(
        _pc(const RemoteEstadoDto(pista: _remota)),
        radio: const RadioState(clave: 'rock', enPc: true),
        nombreEmisora: '98.5 · Rock',
      );
      expect(np.modo, ModoReproduccion.radio);
      expect(etiquetaDeLoQueSuena(np), 'En tu PC · Radio · 98.5 · Rock');
    });

    test('el mashup del PC no salta: no tiene anterior ni siguiente', () {
      final NowPlaying np = NowPlaying.fromRemote(
        _pc(
          const RemoteEstadoDto(
            pista: _remota,
            modo: 'mashup',
            modoTitulo: 'Mezcla',
          ),
        ),
      );
      expect(np.controles.saltos, isFalse);
      expect(np.controles.buscar, isTrue);
    });
  });

  test('el estado del PC lee los campos nuevos', () {
    final RemoteEstadoDto e = RemoteEstadoDto.fromJson(<String, dynamic>{
      'reproduciendo': true,
      'modo': 'radio',
      'modo_titulo': 'Rock',
      'titulo_vivo': null,
    });
    expect(e.modo, 'radio');
    expect(e.modoTitulo, 'Rock');
    expect(RemoteEstadoDto.fromJson(<String, dynamic>{}).modo, 'normal');
  });
}
