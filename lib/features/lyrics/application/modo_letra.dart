import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/i18n/i18n.dart';
import '../data/lyrics_models.dart';

/// Cómo se ve la letra sincronizada (los modos de NB Sound en el PC, salvo
/// Escenario: en el teléfono era una caja negra que no aportaba sobre «Solo la
/// línea actual»; si estaba elegido, se abre en Clásico).
enum ModoLetra {
  /// Lista con desplazamiento y la línea activa resaltada.
  clasico,

  /// Igual, con la línea activa mucho más grande.
  enfasis,

  /// Solo el verso que suena.
  soloLinea,

  /// La línea actual arriba y la siguiente debajo, con anticipación.
  doble,

  /// La línea se pinta palabra por palabra al ritmo del audio. Sin tiempos por
  /// palabra se queda en la línea completa (no se inventan tiempos).
  karaoke,

  /// Desplazamiento continuo a la velocidad de cada línea.
  teleprompter,

  /// La línea activa late con el pulso de la canción (BPM del PC).
  pulso,

  /// Reto de memoria: el verso que suena se oculta hasta que termina.
  sinLetra,

  /// Debajo de cada línea, la traducción o la romanización del PC.
  bilingue;

  static ModoLetra desde(String? s) => values.firstWhere(
    (ModoLetra m) => m.name == s,
    orElse: () => ModoLetra.clasico,
  );

  String get nombre => switch (this) {
    ModoLetra.clasico => tr('Clásico'),
    ModoLetra.enfasis => tr('Énfasis'),
    ModoLetra.soloLinea => tr('Solo la línea actual'),
    ModoLetra.doble => tr('Doble línea'),
    ModoLetra.karaoke => tr('Karaoke progresivo'),
    ModoLetra.teleprompter => tr('Teleprompter'),
    ModoLetra.pulso => tr('Pulso'),
    ModoLetra.sinLetra => tr('Sin letra (reto)'),
    ModoLetra.bilingue => tr('Bilingüe'),
  };

  String get descripcion => switch (this) {
    ModoLetra.clasico => tr('Toda la letra, con la línea que suena resaltada.'),
    ModoLetra.enfasis => tr(
      'La línea que suena, enorme; el resto casi desaparece.',
    ),
    ModoLetra.soloLinea => tr('Solo el verso que está sonando.'),
    ModoLetra.doble => tr(
      'La línea que suena y la siguiente, para anticiparte.',
    ),
    ModoLetra.karaoke => tr('La línea se pinta palabra por palabra.'),
    ModoLetra.teleprompter => tr('Desplazamiento continuo y suave.'),
    ModoLetra.pulso => tr('La línea late con el ritmo de la canción.'),
    ModoLetra.sinLetra => tr(
      'El verso se oculta hasta que lo terminas de cantar.',
    ),
    ModoLetra.bilingue => tr(
      'Debajo de cada línea, la traducción que pegaste en el PC o su romanización.',
    ),
  };
}

const String kLetraModo = 'letra_modo';

class ModoLetraController extends Notifier<ModoLetra> {
  @override
  ModoLetra build() {
    final StreamSubscription<String?> s = ref
        .watch(syncStateDaoProvider)
        .watchValor(kLetraModo)
        .listen((String? v) => state = ModoLetra.desde(v));
    ref.onDispose(s.cancel);
    return ModoLetra.clasico;
  }

  /// El modo de antes de pulsar «Traducir», para volver a él.
  ModoLetra _antesDeTraducir = ModoLetra.clasico;

  Future<void> elegir(ModoLetra m) async {
    state = m;
    await ref.read(syncStateDaoProvider).setValor(kLetraModo, m.name);
  }

  Future<void> alternarTraduccion() async {
    if (state == ModoLetra.bilingue) {
      await elegir(_antesDeTraducir);
      return;
    }
    _antesDeTraducir = state;
    await elegir(ModoLetra.bilingue);
  }
}

final NotifierProvider<ModoLetraController, ModoLetra> modoLetraProvider =
    NotifierProvider<ModoLetraController, ModoLetra>(ModoLetraController.new);

/// Cuándo termina la línea [i]: su fin, el inicio de la siguiente o, en la
/// última, cuatro segundos después.
Duration finDeLinea(Lyrics l, int i) {
  if (i < 0 || i >= l.synced.length) {
    return Duration.zero;
  }
  final Duration? fin = i < l.fines.length ? l.fines[i] : null;
  if (fin != null && fin > l.synced[i].time) {
    return fin;
  }
  if (i + 1 < l.synced.length) {
    return l.synced[i + 1].time;
  }
  return l.synced[i].time + const Duration(seconds: 4);
}

/// Avance de la línea [i] en [pos], de 0 a 1.
double avanceDeLinea(Lyrics l, int i, Duration pos) {
  if (i < 0 || i >= l.synced.length) {
    return 0;
  }
  final int ini = l.synced[i].time.inMilliseconds;
  final int fin = finDeLinea(l, i).inMilliseconds;
  if (fin <= ini) {
    return 1;
  }
  return ((pos.inMilliseconds - ini) / (fin - ini)).clamp(0.0, 1.0);
}

/// Cuántas palabras de la línea ya sonaron en [pos] (con fracción de la que
/// suena). `null` si la línea no tiene tiempos por palabra: entonces el modo
/// karaoke se queda en la línea completa.
double? palabrasSonadas(List<PalabraTiempo>? palabras, Duration pos) {
  if (palabras == null || palabras.isEmpty) {
    return null;
  }
  if (palabras.every((PalabraTiempo p) => p.inicio == null)) {
    return null;
  }
  double n = 0;
  for (int k = 0; k < palabras.length; k++) {
    final PalabraTiempo p = palabras[k];
    final Duration? ini = p.inicio;
    if (ini == null) {
      // Sin tiempo propio: cuenta cuando ya sonó la siguiente con tiempo.
      continue;
    }
    if (pos < ini) {
      break;
    }
    final Duration fin =
        p.fin ??
        (k + 1 < palabras.length && palabras[k + 1].inicio != null
            ? palabras[k + 1].inicio!
            : ini + const Duration(milliseconds: 400));
    final int dur = (fin - ini).inMilliseconds;
    final double f = dur <= 0
        ? 1
        : ((pos - ini).inMilliseconds / dur).clamp(0.0, 1.0);
    n = k + f;
  }
  return n;
}

/// Fase del pulso (0 a 1) con [bpm] en [pos]; 0 sin BPM fiable.
double fasePulso(double? bpm, Duration pos) {
  if (bpm == null || bpm < 40 || bpm > 240) {
    return 0;
  }
  final double periodo = 60000 / bpm;
  final double t = pos.inMilliseconds % periodo;
  return 1 - (t / periodo);
}
