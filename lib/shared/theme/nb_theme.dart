import 'package:material_ui/material_ui.dart';

import 'nb_colors.dart';

part 'temas_suite.dart';

/// Familias tipográficas bundleadas (ver `pubspec.yaml`).
abstract final class NbFonts {
  /// Titulares y cifras destacadas.
  static const String display = 'SpaceGrotesk';

  /// Texto de interfaz.
  static const String ui = 'Manrope';
}

/// Definición de un tema NB Sound: clave estable (espejo del PC, para
/// persistencia), nombre legible, brillo (derivado del fondo) y paleta [NbColors].
@immutable
class NbThemeDef {
  const NbThemeDef({
    required this.key,
    required this.label,
    required this.brightness,
    required this.colors,
    required this.grupo,
    this.papel = false,
  });

  /// Grupo del catálogo de la suite (`nb_sound`, `nb_hub`… o `personal`).
  final String grupo;

  /// Modo Papel: bordes nítidos, sin halos ni transiciones (lectura en tinta).
  final bool papel;

  /// Clave estable (snake_case, espejo del escritorio) usada al persistir.
  final String key;

  /// Nombre legible para la UI de selección de tema.
  final String label;

  /// Claridad de la paleta (afecta ColorScheme y overlays del sistema). Se deriva
  /// de la luminancia del fondo en [_def].
  final Brightness brightness;

  /// Paleta de tokens resuelta.
  final NbColors colors;
}

/// Construye una [NbColors] desde los tokens del escritorio, derivando
/// line/line2 del borde y soft/ambient/ink del acento.
NbColors _buildColors({
  required int fondo,
  required int fondoElevado,
  required int superficieAlt,
  required int borde,
  required int texto,
  required int textoSec,
  required int textoMuted,
  required int acento,
  required int acentoFuerte,
}) {
  final Color accent = Color(acento);
  final Color bordeC = Color(borde);
  // Tinta legible sobre el acento según su luminancia.
  final Color ink = accent.computeLuminance() > 0.55
      ? const Color(0xFF0A0A0A)
      : const Color(0xFFFFFFFF);
  return NbColors(
    bg: Color(fondo),
    bg2: Color(fondoElevado),
    bg3: Color(superficieAlt),
    line: bordeC.withValues(alpha: 0.5),
    line2: bordeC,
    text: Color(texto),
    text2: Color(textoSec),
    text3: Color(textoMuted),
    accent: accent,
    accent2: Color(acentoFuerte),
    ink: ink,
    soft: accent.withValues(alpha: 0.14),
    ambient: accent.withValues(alpha: 0.22),
  );
}

/// Crea una definición de tema, derivando el brillo de la luminancia del fondo
/// (claro si la luminancia > 0.5).
NbThemeDef _def(
  String key,
  String label, {
  required String grupo,
  bool papel = false,
  required int fondo,
  required int fondoElevado,
  required int superficieAlt,
  required int borde,
  required int texto,
  required int textoSec,
  required int textoMuted,
  required int acento,
  required int acentoFuerte,
}) {
  final Brightness brightness = Color(fondo).computeLuminance() > 0.5
      ? Brightness.light
      : Brightness.dark;
  return NbThemeDef(
    key: key,
    label: label,
    grupo: grupo,
    papel: papel,
    brightness: brightness,
    colors: _buildColors(
      fondo: fondo,
      fondoElevado: fondoElevado,
      superficieAlt: superficieAlt,
      borde: borde,
      texto: texto,
      textoSec: textoSec,
      textoMuted: textoMuted,
      acento: acento,
      acentoFuerte: acentoFuerte,
    ),
  );
}

final Map<String, NbThemeDef> _porKey = <String, NbThemeDef>{
  for (final NbThemeDef t in kNbThemes) t.key: t,
};

/// Resuelve una clave de tema persistida: las del catálogo de la suite se usan tal
/// cual; las del catálogo anterior (y las camelCase de las primeras versiones)
/// abren con su equivalente. Respaldo al tema predeterminado de la app.
String nbThemeKeyFromStored(String? v) {
  if (v == null) return kNbThemes.first.key;
  if (_porKey.containsKey(v)) return v;
  const Map<String, String> camel = <String, String>{
    'negroPuro': 'negro_puro',
    'arcillaNocturna': 'arcilla_nocturna',
    'hieloOled': 'hielo_oled',
    'arcillaCalida': 'arcilla_calida',
    'blancoEditorial': 'blanco_editorial',
    'marfilGrafito': 'marfil_grafito',
  };
  final String? nueva = kTemasAnteriores[camel[v] ?? v];
  if (nueva != null && _porKey.containsKey(nueva)) return nueva;
  return kNbThemes.first.key;
}

/// Definición de un tema por su clave (respaldo al primero).
NbThemeDef nbThemeByKey(String key) =>
    _porKey[key] ?? _porKey[nbThemeKeyFromStored(key)]!;

/// Construye el [ThemeData] de la app a partir de la clave de tema [key].
abstract final class NbTheme {
  static ThemeData build(String key) {
    final NbThemeDef def = nbThemeByKey(key);
    final NbColors c = def.colors;
    final Brightness brightness = def.brightness;
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: c.accent,
      brightness: brightness,
      surface: c.bg,
      onSurface: c.text,
      primary: c.accent,
      onPrimary: c.ink,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.bg,
      canvasColor: c.bg,
      fontFamily: NbFonts.ui,
      splashFactory: InkSparkle.splashFactory,
      extensions: <ThemeExtension<dynamic>>[c],
      textTheme: _textTheme(c),
      iconTheme: IconThemeData(color: c.text, size: 22),
      dividerColor: c.line,
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (Set<WidgetState> st) => st.contains(WidgetState.dragged)
              ? c.accent
              : c.text3.withValues(alpha: 0.7),
        ),
      ),
      // Avisos breves: flotantes, redondeados y en contraste
      // invertido (claro sobre temas oscuros y viceversa).
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.text,
        contentTextStyle: TextStyle(
          fontFamily: NbFonts.ui,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: c.bg,
        ),
        actionTextColor: c.accent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        insetPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        elevation: 4,
      ),
    );
  }

  static TextTheme _textTheme(NbColors c) {
    TextStyle display(double size, FontWeight w) => TextStyle(
      fontFamily: NbFonts.display,
      fontSize: size,
      fontWeight: w,
      letterSpacing: -0.02 * size,
      color: c.text,
      height: 1.1,
    );
    TextStyle ui(double size, FontWeight w, Color color) => TextStyle(
      fontFamily: NbFonts.ui,
      fontSize: size,
      fontWeight: w,
      color: color,
    );

    return TextTheme(
      displaySmall: display(24, FontWeight.w800),
      headlineMedium: display(22, FontWeight.w800),
      headlineSmall: display(19, FontWeight.w800),
      titleLarge: display(18, FontWeight.w700),
      titleMedium: ui(15, FontWeight.w600, c.text),
      titleSmall: ui(13.5, FontWeight.w600, c.text),
      bodyLarge: ui(15, FontWeight.w500, c.text),
      bodyMedium: ui(13.5, FontWeight.w500, c.text2),
      bodySmall: ui(12.5, FontWeight.w500, c.text3),
      labelLarge: ui(13.5, FontWeight.w600, c.text),
      labelMedium: ui(12, FontWeight.w600, c.text2),
      labelSmall: ui(11, FontWeight.w600, c.text3),
    );
  }
}
