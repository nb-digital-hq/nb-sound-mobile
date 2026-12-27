import 'package:material_ui/material_ui.dart';

import 'nb_colors.dart';

/// Lenguajes de diseño de la suite (segundo eje, ortogonal a los 100 temas).
///
/// El identificador es el mismo que guarda el escritorio (`material`,
/// `cupertino`, `fluent`) para que una copia o un vínculo futuro hablen el
/// mismo idioma; en pantalla solo se ven los nombres neutros Tonal, Suave y
/// Nítido (cero marcas ajenas en la interfaz).
enum NbLenguaje {
  tonal('material'),
  suave('cupertino'),
  nitido('fluent');

  const NbLenguaje(this.id);

  /// Clave persistida, igual que en el escritorio.
  final String id;

  /// Lenguaje guardado; cualquier valor desconocido vuelve al predeterminado.
  static NbLenguaje desde(String? id) => NbLenguaje.values.firstWhere(
    (NbLenguaje l) => l.id == id,
    orElse: () => NbLenguaje.tonal,
  );
}

/// Cómo marca la barra inferior el destino activo en cada lenguaje.
enum NbIndicadorNav {
  /// Píldora tonal suave detrás del icono.
  pastilla,

  /// Píldora sólida de acento con el icono en tinta.
  solido,

  /// Barra fina de acento sobre el destino (indicador direccional).
  barra,
}

/// Geometría, bordes e indicadores del lenguaje activo, leídos por los
/// componentes con `context.estilo`. Ningún valor toca el color: los colores
/// salen siempre del tema ([NbColors]).
@immutable
class NbEstilo extends ThemeExtension<NbEstilo> {
  const NbEstilo._({
    required this.lenguaje,
    required this.papel,
    required this.radioTarjeta,
    required this.radioFila,
    required this.radioControl,
    required this.radioChip,
    required this.radioHoja,
    required this.bordeTarjeta,
    required this.bisel,
    required this.indicadorNav,
    required this.chipSubrayado,
    required this.campoSubrayado,
    required this.fondoAmbiente,
  });

  /// Resuelve el lenguaje sobre el tema. El Modo Papel pertenece al tema y
  /// manda sobre la geometría: bordes nítidos y radios contenidos en los tres.
  factory NbEstilo.de(NbLenguaje lenguaje, {required bool papel}) {
    return switch (lenguaje) {
      NbLenguaje.tonal => NbEstilo._(
        lenguaje: lenguaje,
        papel: papel,
        radioTarjeta: papel ? 14 : 18,
        radioFila: papel ? 10 : 14,
        radioControl: papel ? 8 : 12,
        radioChip: 999,
        radioHoja: 28,
        bordeTarjeta: papel,
        bisel: false,
        indicadorNav: NbIndicadorNav.pastilla,
        chipSubrayado: false,
        campoSubrayado: false,
        fondoAmbiente: false,
      ),
      NbLenguaje.suave => NbEstilo._(
        lenguaje: lenguaje,
        papel: papel,
        radioTarjeta: papel ? 12 : 14,
        radioFila: papel ? 8 : 12,
        radioControl: papel ? 8 : 10,
        radioChip: 999,
        radioHoja: 16,
        bordeTarjeta: true,
        bisel: !papel,
        indicadorNav: NbIndicadorNav.solido,
        chipSubrayado: false,
        campoSubrayado: false,
        fondoAmbiente: false,
      ),
      NbLenguaje.nitido => NbEstilo._(
        lenguaje: lenguaje,
        papel: papel,
        radioTarjeta: 6,
        radioFila: 4,
        radioControl: 4,
        radioChip: 4,
        radioHoja: 8,
        bordeTarjeta: true,
        bisel: !papel,
        indicadorNav: NbIndicadorNav.barra,
        chipSubrayado: true,
        campoSubrayado: true,
        fondoAmbiente: !papel,
      ),
    };
  }

  final NbLenguaje lenguaje;
  final bool papel;

  /// Tarjetas y bloques grandes.
  final double radioTarjeta;

  /// Filas, portadas pequeñas y celdas de rejilla.
  final double radioFila;

  /// Botones, campos y controles.
  final double radioControl;

  /// Fichas de filtro (999 = cápsula).
  final double radioChip;

  /// Esquinas superiores de las hojas inferiores y diálogos.
  final double radioHoja;

  /// Tarjetas con borde fino (agrupadas o apiladas) en lugar de solo tono.
  final bool bordeTarjeta;

  /// Realce superior de un píxel que da volumen sin sombras costosas.
  final bool bisel;

  final NbIndicadorNav indicadorNav;

  /// Ficha activa marcada con barra inferior en vez de relleno.
  final bool chipSubrayado;

  /// Campos de texto con trazo inferior en vez de relleno redondeado.
  final bool campoSubrayado;

  /// Fondo continuo con un tinte muy leve del acento en toda la ventana.
  final bool fondoAmbiente;

  /// Decoración estándar de una tarjeta en este lenguaje.
  BoxDecoration tarjeta(NbColors c, {Color? color, double? radio}) {
    final BorderRadius r = BorderRadius.circular(radio ?? radioTarjeta);
    return BoxDecoration(
      color: color ?? c.bg2,
      borderRadius: r,
      border: bordeTarjeta || papel
          ? Border.all(color: papel ? c.line2 : c.line, width: papel ? 1.5 : 1)
          : null,
      // El bisel es un degradado de un píxel arriba: volumen sin sombra.
      gradient: bisel
          ? LinearGradient(
              begin: Alignment.topCenter,
              end: const Alignment(0, -0.9),
              colors: <Color>[
                Color.alphaBlend(
                  c.text.withValues(alpha: 0.06),
                  color ?? c.bg2,
                ),
                color ?? c.bg2,
              ],
            )
          : null,
    );
  }

  /// Forma de un control (botón, campo) en este lenguaje.
  RoundedRectangleBorder formaControl({BorderSide side = BorderSide.none}) =>
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radioControl),
        side: side,
      );

  /// Forma de una ficha de filtro.
  OutlinedBorder formaChip({BorderSide side = BorderSide.none}) =>
      radioChip >= 999
      ? StadiumBorder(side: side)
      : RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radioChip),
          side: side,
        );

  @override
  NbEstilo copyWith() => this;

  // Cambiar de lenguaje es instantáneo (sin interpolar geometrías a medias).
  @override
  NbEstilo lerp(covariant ThemeExtension<NbEstilo>? other, double t) =>
      other is NbEstilo && t >= 0.5 ? other : this;
}

/// Acceso ergonómico: `context.estilo.radioTarjeta`.
extension NbEstiloContext on BuildContext {
  NbEstilo get estilo => Theme.of(this).extension<NbEstilo>()!;
}
