import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/features/lyrics/data/lyrics_models.dart';
import 'package:nb_sound_mobile/features/radio/domain/emisoras.dart';
import 'package:nb_sound_mobile/features/radio/domain/reloj.dart';

Map<String, dynamic> _respuesta() => <String, dynamic>{
  'formato': 1,
  'epoca_ms': epocaRadioMs,
  'duracion_minima_ms': 1000,
  'emisoras': <Object>[
    <String, dynamic>{
      'id': 7,
      'clave': 'energia',
      'nombre': '',
      'origen': 'energia',
      'tema': '',
      'dial': 95.1,
      'por_horario': true,
      'automatica': true,
      'semilla': 'energia',
      'pistas': <Object>[
        <int>[12, 201500],
        <int>[40, 187000],
      ],
      'franjas': <String, dynamic>{
        'manana': <String, dynamic>{
          'semilla': 'energia#manana',
          'pistas': <Object>[
            <int>[12, 201500],
          ],
        },
      },
    },
    <String, dynamic>{
      'clave': 'rara',
      'origen': 'desconocido',
      'pistas': <Object>[],
    },
  ],
};

void main() {
  test('lee las emisoras resueltas por el PC', () {
    final List<EmisoraPropia> e = emisorasDelPc(_respuesta())!;
    expect(e.length, 1);
    expect(e.single.origen, OrigenEmisora.energia);
    expect(e.single.dial, 95.1);
    expect(e.single.delPc, isTrue);
    expect(e.single.porHorario, isTrue);
    expect(emisorasDelPc(<String, dynamic>{'formato': 2}), isNull);
  });

  test('la franja horaria usa su semilla y sus pistas, como el PC', () {
    final EmisoraPropia e = emisorasDelPc(_respuesta())!.single;
    final DateTime manana = DateTime(2026, 12, 22, 9);
    final DateTime noche = DateTime(2026, 12, 22, 22);
    final int t = manana.millisecondsSinceEpoch;
    expect(
      e.relojEn(manana)!.en(t).emision.pistaId,
      Reloj.nuevo(semillaDe('energia#manana'), const <PistaReloj>[
        PistaReloj(12, 201500),
      ])!.en(t).emision.pistaId,
    );
    final int tn = noche.millisecondsSinceEpoch;
    expect(
      e.relojEn(noche)!.en(tn).emision.pistaId,
      Reloj.nuevo(semillaDe('energia'), const <PistaReloj>[
        PistaReloj(12, 201500),
        PistaReloj(40, 187000),
      ])!.en(tn).emision.pistaId,
    );
    expect(franjaDe(3), 'madrugada');
    expect(franjaDe(12), 'tarde');
    expect(franjaDe(19), 'noche');
  });

  test('letra bilingüe: la traducción manda sobre la romanización', () {
    final Lyrics l = Lyrics.fromJson(<String, dynamic>{
      'synced_lyrics': '[00:01.00]Привет\n[00:02.00]\n[00:03.00]Мир',
      'bilingual_source': 'synced',
      'romanized_lines': <String>['Privet', 'Mir'],
      'translated_lines': <String>['Hola', ''],
    });
    expect(l.synced.map((LyricsLine x) => x.segunda), <String>[
      'Hola',
      '',
      'Mir',
    ]);
    expect(l.bilingue, isTrue);
    final Lyrics cache = Lyrics.fromJson(l.toCacheJson());
    expect(cache.synced.map((LyricsLine x) => x.segunda), <String>[
      'Hola',
      '',
      'Mir',
    ]);
  });
}
