import 'package:material_ui/material_ui.dart';

import '../../../core/i18n/i18n.dart';
import '../../../shared/widgets/app_icons.dart';

/// El artista con el que el PC entrega los mashups de su biblioteca
/// (contrato del PC): así se reconocen en el teléfono.
const String artistaMashups = 'DJ MashUps';

/// Qué suena, como las barras contextuales de NB Sound en el PC
/// (`barra/modos.ts`): cada modo enseña solo lo que admite. La radio propia es
/// un reloj (no se busca ni se salta; al reanudar vuelve al directo), la radio
/// en vivo es un flujo sin duración, el DJ Privado salta entre canciones de su
/// actuación y un mashup del PC no tiene anterior ni siguiente.
enum ModoReproduccion {
  normal,
  radio,
  vivo,
  dj,
  mashup,

  /// Un fragmento de A ciegas en el PC: la pista no se dice.
  ciego;

  /// El modo que publica el PC en su estado (`modo`); uno desconocido es
  /// `normal`.
  static ModoReproduccion desdePc(String? v) => switch (v) {
    'radio' => radio,
    'vivo' => vivo,
    'dj' => dj,
    'mashup' => mashup,
    'ciego' => ciego,
    _ => normal,
  };

  /// La etiqueta del modo; null en la reproducción normal.
  String? get etiqueta => switch (this) {
    normal => null,
    radio => tr('Radio'),
    vivo => tr('Radio en vivo'),
    dj => tr('DJ Privado'),
    mashup => tr('DJ MashUps'),
    ciego => tr('A ciegas'),
  };

  IconData get icono => switch (this) {
    normal => AppIcons.note,
    radio => AppIcons.radio,
    vivo => AppIcons.antena,
    dj => AppIcons.dj,
    mashup => AppIcons.mashup,
    ciego => AppIcons.juego,
  };
}

/// Los controles que tienen sentido en un modo.
@immutable
class ControlesModo {
  const ControlesModo({
    required this.aleatorioYRepetir,
    required this.saltos,
    required this.buscar,
    required this.progreso,
    required this.cola,
    required this.karaoke,
    required this.modoSeguro,
    required this.letras,
  });

  /// Aleatorio y repetición.
  final bool aleatorioYRepetir;

  /// Anterior y siguiente.
  final bool saltos;

  /// El progreso deja buscar.
  final bool buscar;

  /// Hay progreso que enseñar (un flujo en vivo no tiene duración).
  final bool progreso;
  final bool cola;
  final bool karaoke;

  /// El modo seguro (versiones limpias) solo cambia lo que viene de la
  /// biblioteca: la radio y los mashups suenan como se emitieron.
  final bool modoSeguro;
  final bool letras;

  @override
  bool operator ==(Object other) =>
      other is ControlesModo &&
      other.aleatorioYRepetir == aleatorioYRepetir &&
      other.saltos == saltos &&
      other.buscar == buscar &&
      other.progreso == progreso &&
      other.cola == cola &&
      other.karaoke == karaoke &&
      other.modoSeguro == modoSeguro &&
      other.letras == letras;

  @override
  int get hashCode => Object.hash(
    aleatorioYRepetir,
    saltos,
    buscar,
    progreso,
    cola,
    karaoke,
    modoSeguro,
    letras,
  );
}

/// Los controles de [modo]. Un mashup de la biblioteca del teléfono suena
/// dentro de una cola como cualquier canción ([enCola]): conserva los saltos,
/// el aleatorio y la cola; el mashup que suena desde el PC no.
ControlesModo controlesDe(ModoReproduccion modo, {bool enCola = false}) =>
    switch (modo) {
      ModoReproduccion.normal => const ControlesModo(
        aleatorioYRepetir: true,
        saltos: true,
        buscar: true,
        progreso: true,
        cola: true,
        karaoke: true,
        modoSeguro: true,
        letras: true,
      ),
      ModoReproduccion.radio => const ControlesModo(
        aleatorioYRepetir: false,
        saltos: false,
        buscar: false,
        progreso: true,
        cola: false,
        karaoke: false,
        modoSeguro: false,
        letras: true,
      ),
      ModoReproduccion.vivo || ModoReproduccion.ciego => const ControlesModo(
        aleatorioYRepetir: false,
        saltos: false,
        buscar: false,
        progreso: false,
        cola: false,
        karaoke: false,
        modoSeguro: false,
        letras: false,
      ),
      ModoReproduccion.dj => const ControlesModo(
        aleatorioYRepetir: false,
        saltos: true,
        buscar: true,
        progreso: true,
        cola: false,
        karaoke: false,
        modoSeguro: true,
        letras: true,
      ),
      ModoReproduccion.mashup => ControlesModo(
        aleatorioYRepetir: enCola,
        saltos: enCola,
        buscar: true,
        progreso: true,
        cola: enCola,
        karaoke: false,
        modoSeguro: false,
        letras: true,
      ),
    };
