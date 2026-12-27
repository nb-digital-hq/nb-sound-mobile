import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/data/db/database.dart';
import 'package:nb_sound_mobile/features/lyrics/data/lyrics_models.dart';
import 'package:nb_sound_mobile/features/player/application/actuacion.dart';

const List<CapituloDj> _caps = <CapituloDj>[
  CapituloDj(
    pistaId: 1,
    posicion: 0,
    inicio: Duration.zero,
    manda: Duration.zero,
  ),
  CapituloDj(
    pistaId: 2,
    posicion: 1,
    inicio: Duration(seconds: 180),
    manda: Duration(seconds: 200),
  ),
  CapituloDj(
    pistaId: 3,
    posicion: 3,
    inicio: Duration(seconds: 380),
    manda: Duration(seconds: 395),
  ),
];

void main() {
  test('la canción que manda cambia a mitad de su mezcla', () {
    expect(capituloEn(_caps, const Duration(seconds: 190)), 0);
    expect(capituloEn(_caps, const Duration(seconds: 200)), 1);
    expect(capituloEn(_caps, const Duration(seconds: 900)), 2);
  });

  test('siguiente y anterior saltan entre canciones sin romper la mezcla', () {
    expect(
      saltoDeCapitulo(_caps, const Duration(seconds: 10), 1),
      const Duration(seconds: 180),
    );
    expect(saltoDeCapitulo(_caps, const Duration(seconds: 400), 1), isNull);
    // Dentro de la canción, "anterior" vuelve a su principio.
    expect(
      saltoDeCapitulo(_caps, const Duration(seconds: 250), -1),
      const Duration(seconds: 180),
    );
    expect(
      saltoDeCapitulo(_caps, const Duration(seconds: 201), -1),
      Duration.zero,
    );
  });

  test('la letra de cada canción se sigue en el reloj de la actuación', () {
    const CapituloDj c = CapituloDj(
      pistaId: 2,
      posicion: 1,
      inicio: Duration(seconds: 180),
      manda: Duration(seconds: 200),
      mapa: <({Duration audio, Duration cancion})>[
        (audio: Duration(seconds: 200), cancion: Duration(seconds: 30)),
        // Diez segundos de audio son once de canción: aún va más rápida.
        (audio: Duration(seconds: 210), cancion: Duration(seconds: 41)),
      ],
    );
    expect(
      c.enActuacion(const Duration(seconds: 30)),
      const Duration(seconds: 200),
    );
    expect(
      c.enActuacion(const Duration(milliseconds: 35500)),
      const Duration(seconds: 205),
    );
    expect(
      c.enActuacion(const Duration(seconds: 61)),
      const Duration(seconds: 230),
    );
    expect(
      c.enActuacion(const Duration(seconds: 25)),
      const Duration(seconds: 195),
    );
    // Lo anotado llega intacto desde lo guardado.
    final List<CapituloDj> leidos = capitulosDe(
      playlistDj(id: 1, capitulos: <CapituloDj>[c]),
    );
    expect(leidos.single.mapa, c.mapa);

    const Lyrics l = Lyrics(
      synced: <LyricsLine>[LyricsLine(Duration(seconds: 30), 'uno dos', 'one')],
      palabras: <List<PalabraTiempo>>[
        <PalabraTiempo>[
          PalabraTiempo('uno', Duration(seconds: 30), null, 0),
          PalabraTiempo('dos', null, Duration(seconds: 41), 4),
        ],
      ],
      fines: <Duration?>[Duration(seconds: 41)],
    );
    final Lyrics en = l.conReloj(c.enActuacion);
    expect(en.synced.single.time, const Duration(seconds: 200));
    expect(en.synced.single.segunda, 'one');
    expect(en.palabras!.single.first.inicio, const Duration(seconds: 200));
    expect(en.palabras!.single.last.inicio, isNull);
    expect(en.palabras!.single.last.fin, const Duration(seconds: 210));
    expect(en.palabras!.single.last.mascara, 4);
    expect(en.fines.single, const Duration(seconds: 210));
    expect(en.activeIndex(const Duration(seconds: 199)), -1);
    expect(en.activeIndex(const Duration(seconds: 201)), 0);
  });

  test('una actuación es una pista que no es del catálogo ni local', () {
    final Playlist pl = playlistDj(id: 70, capitulos: _caps);
    expect(capitulosDe(pl).length, 3);
    expect(capitulosDe(pl)[1].manda, const Duration(seconds: 200));
    final Pista p = pistaDeActuacion(pl);
    expect(esActuacion(p.id), isTrue);
    expect(playlistDeActuacion(p.id), 70);
    expect(p.audioPath, '/api/v1/dj/70/audio');
    expect(
      pistaDeActuacion(pl, archivoLocal: '/x.audio').audioPath,
      '/x.audio',
    );
    expect(esActuacion(-5), isFalse);
    expect(actuacionLista(pl), isTrue);
  });
}
