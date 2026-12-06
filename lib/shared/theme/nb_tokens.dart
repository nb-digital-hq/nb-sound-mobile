import 'package:flutter/widgets.dart';

/// Escala de espaciado de la suite móvil (múltiplos de 4 dp).
abstract final class NbSpace {
  static const double xxs = 2;
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double gutter = 18;
  static const double xl = 24;
  static const double xxl = 32;

  /// Espacio inferior reservado cuando hay una barra flotante sobre la barra
  /// de navegación (p. ej. el mini-reproductor).
  static const double bottomInset = 112;
}

/// Radios de esquina estándar; en Modo Papel, más contenidos.
abstract final class NbRadius {
  static const double card = 18;
  static const double tile = 14;
  static const double control = 12;
  static const double pill = 999;

  static const double flatCard = 14;
  static const double flatTile = 10;
  static const double flatControl = 8;

  static double cardOf({required bool papel}) => papel ? flatCard : card;
  static double tileOf({required bool papel}) => papel ? flatTile : tile;
  static double controlOf({required bool papel}) =>
      papel ? flatControl : control;
}

/// Duraciones y curvas de transición; respetan el movimiento reducido.
abstract final class NbMotion {
  static const Duration press = Duration(milliseconds: 110);
  static const Duration quick = Duration(milliseconds: 180);
  static const Duration standard = Duration(milliseconds: 280);

  static const Curve ease = Curves.easeOutCubic;

  static bool enabled(BuildContext context) =>
      !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  static Duration of(BuildContext context, Duration base) =>
      enabled(context) ? base : Duration.zero;
}
