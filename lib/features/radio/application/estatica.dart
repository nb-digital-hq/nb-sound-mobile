import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as ruta;
import 'package:path_provider/path_provider.dart';

/// La estática del sintonizador: el ruido de una radio entre emisoras, que se
/// limpia al acercarse a una y vuelve al alejarse (como `estaticaContinua.ts`
/// del PC). Se genera en el teléfono, no es un archivo ni sale del equipo, y
/// suena en un reproductor aparte que no pide el foco de audio: nunca pausa ni
/// interrumpe la música.
class EstaticaContinua {
  /// El nivel con la aguja en mitad de la nada.
  static const double _nivel = 0.16;

  AudioPlayer? _player;
  double _ultimo = 0;
  bool _montando = false;

  /// Ajusta la estática: [intensidad] de 0 (limpio) a 1 (sin señal).
  Future<void> fijar(double intensidad) async {
    final double nivel = _nivel * intensidad.clamp(0.0, 1.0);
    if ((nivel - _ultimo).abs() < 0.002) {
      return;
    }
    _ultimo = nivel;
    if (nivel <= 0.0005) {
      await _player?.pause();
      return;
    }
    final AudioPlayer? p = await _montar();
    if (p == null) {
      return;
    }
    await p.setVolume(nivel);
    if (!p.playing) {
      // Sin await: `play()` termina cuando acaba el audio, y este va en bucle.
      p.play().ignore();
    }
  }

  /// Para la estática y libera el reproductor.
  Future<void> apagar() async {
    final AudioPlayer? p = _player;
    _player = null;
    _ultimo = 0;
    await p?.dispose();
  }

  Future<AudioPlayer?> _montar() async {
    if (_player != null || _montando) {
      return _player;
    }
    _montando = true;
    try {
      final AudioPlayer player = AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
        androidApplyAudioAttributes: false,
      );
      // Un archivo de caché (se regenera si el sistema lo borra): just_audio
      // lo lee del disco, sin servidor ni red.
      final File f = File(
        ruta.join((await getTemporaryDirectory()).path, 'estatica_radio.wav'),
      );
      if (!f.existsSync()) {
        await f.writeAsBytes(ruidoWav(), flush: true);
      }
      await player.setAudioSource(AudioSource.file(f.path));
      await player.setLoopMode(LoopMode.one);
      _player = player;
      return player;
    } on Object {
      // Sin estática antes que romper el sintonizador.
      return null;
    } finally {
      _montando = false;
    }
  }
}

/// Dos segundos de ruido (blanco más marrón, con chisporroteos sueltos) en un
/// WAV mono de 16 bits; la vuelta del bucle se funde para que no chasquee.
Uint8List ruidoWav({int frecuencia = 22050, int? semilla}) {
  final math.Random r = math.Random(semilla);
  final int n = frecuencia * 2;
  final Float64List datos = Float64List(n);
  double marron = 0;
  double suave = 0;
  for (int i = 0; i < n; i++) {
    final double blanco = r.nextDouble() * 2 - 1;
    marron = (marron + 0.02 * blanco) / 1.02;
    final double chispa = r.nextDouble() < 0.0008
        ? (r.nextDouble() * 2 - 1) * 0.9
        : 0;
    // Paso bajo suave: la estática de un receptor no es un siseo agudo.
    suave += 0.45 * (blanco * 0.55 + marron * 2.5 + chispa - suave);
    datos[i] = suave;
  }
  final int borde = frecuencia ~/ 100;
  for (int i = 0; i < borde; i++) {
    final double k = i / borde;
    datos[i] = datos[i] * k + datos[n - borde + i] * (1 - k);
  }
  final ByteData b = ByteData(44 + n * 2);
  void texto(int o, String s) {
    for (int i = 0; i < s.length; i++) {
      b.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  texto(0, 'RIFF');
  b.setUint32(4, 36 + n * 2, Endian.little);
  texto(8, 'WAVE');
  texto(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, frecuencia, Endian.little);
  b.setUint32(28, frecuencia * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  texto(36, 'data');
  b.setUint32(40, n * 2, Endian.little);
  for (int i = 0; i < n; i++) {
    b.setInt16(
      44 + i * 2,
      (datos[i].clamp(-1.0, 1.0) * 32767).round(),
      Endian.little,
    );
  }
  return b.buffer.asUint8List();
}
