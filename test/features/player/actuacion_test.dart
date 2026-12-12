import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/data/db/database.dart';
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
