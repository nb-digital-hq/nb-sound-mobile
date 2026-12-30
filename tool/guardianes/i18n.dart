import 'dart:io';

import 'comun.dart';

// Cada texto de la interfaz se escribe en español dentro de tr('...') y debe
// tener traducción en los catálogos de inglés y portugués, con los mismos
// marcadores {nombre}. Una clave que ya no se usa también es un fallo: los
// catálogos solo contienen lo que la app muestra.
final RegExp _uso = RegExp(r"\btr\(\s*'((?:[^'\\]|\\.)*)'");
final RegExp _entrada = RegExp(
  r"^\s*'((?:[^'\\]|\\.)*)':\s*$|^\s*'((?:[^'\\]|\\.)*)':\s*'((?:[^'\\]|\\.)*)',\s*$",
);

Map<String, String> _leerCatalogo(String ruta) {
  final List<String> l = File(ruta).readAsLinesSync();
  final Map<String, String> m = <String, String>{};
  for (int i = 0; i < l.length; i++) {
    final RegExpMatch? a = _entrada.firstMatch(l[i]);
    if (a == null) {
      continue;
    }
    if (a.group(2) != null) {
      m[a.group(2)!] = a.group(3)!;
    } else {
      final RegExpMatch? v = RegExp(
        r"^\s*'((?:[^'\\]|\\.)*)',\s*$",
      ).firstMatch(l[i + 1]);
      m[a.group(1)!] = v?.group(1) ?? '';
    }
  }
  return m;
}

// Texto visible escrito sin tr(): un literal pasado directamente a un widget
// de texto o a un argumento de etiqueta, o un literal que pega una variable a
// una palabra ('$n pistas'). Se ignoran interpolaciones y los nombres propios
// de la suite, que no se traducen. Una línea con `// i18n: literal` queda
// exenta (p. ej. el nombre de un idioma escrito en ese idioma).
final RegExp _literalVisible = RegExp(
  r"(?:\bText\(|\b(?:label|title|subtitle|hintText|labelText|helperText|tooltip|semanticLabel|message|etiqueta|subtitulo|titulo):)\s*'((?:[^'\\]|\\.)*)'",
);
final RegExp _variableYPalabra = RegExp(
  r"'\$\{?\w+\}?\s+[a-záéíóúñ]{3,}(?:[^'\\]|\\.)*'",
);
final RegExp _palabra = RegExp(r'[A-Za-zÁÉÍÓÚÑáéíóúñ]{3,}');
const List<String> _nombresPropios = <String>[
  'NB Sound',
  'NB Hub',
  'NB Digital',
];

bool _pareceTexto(String literal) {
  String t = literal
      .replaceAll(RegExp(r'\$\{[^}]*\}'), ' ')
      .replaceAll(RegExp(r'\$\w+'), ' ');
  for (final String n in _nombresPropios) {
    t = t.replaceAll(n, ' ');
  }
  return _palabra.hasMatch(t);
}

void _buscarLiterales(Informe inf) {
  for (final File f in archivos(<String>['lib/'], <String>['.dart'])) {
    final String ruta = f.path;
    if (ruta.startsWith('lib/core/i18n/') ||
        ruta.endsWith('.g.dart') ||
        ruta.endsWith('.freezed.dart') ||
        !(ruta.contains('/presentation/') || ruta.startsWith('lib/shared/'))) {
      continue;
    }
    final List<String> lineas = f.readAsLinesSync();
    for (int i = 0; i < lineas.length; i++) {
      final String l = lineas[i];
      final String sinEspacios = l.trimLeft();
      if (sinEspacios.startsWith('//') || l.contains('// i18n: literal')) {
        continue;
      }
      for (final RegExpMatch m in _literalVisible.allMatches(l)) {
        if (_pareceTexto(m.group(1)!)) {
          inf.fallo('$ruta:${i + 1}', 'texto visible sin tr(): ${m.group(0)}');
        }
      }
      for (final RegExpMatch m in _variableYPalabra.allMatches(l)) {
        if (!l.contains('tr(')) {
          inf.fallo('$ruta:${i + 1}', 'texto visible sin tr(): ${m.group(0)}');
        }
      }
    }
  }
}

Set<String> _marcadores(String s) =>
    RegExp(r'\{(\w+)\}').allMatches(s).map((Match m) => m.group(1)!).toSet();

void main() {
  final Informe inf = Informe('i18n');
  final Map<String, String> usos = <String, String>{};
  for (final File f in archivos(<String>['lib/'], <String>['.dart'])) {
    if (f.path.startsWith('lib/core/i18n/')) {
      continue;
    }
    final String s = f.readAsStringSync();
    for (final RegExpMatch m in _uso.allMatches(s)) {
      usos.putIfAbsent(m.group(1)!, () => f.path);
    }
  }
  // Los nombres de los temas se traducen al mostrarse (tr(def.label)).
  final String temas = File(
    'lib/shared/theme/temas_suite.dart',
  ).readAsStringSync();
  for (final RegExpMatch m in RegExp(
    r"_def\(\s*'[^']*',\s*'((?:[^'\\]|\\.)*)'",
  ).allMatches(temas)) {
    usos.putIfAbsent(m.group(1)!, () => 'lib/shared/theme/temas_suite.dart');
  }
  for (final String idioma in <String>['en', 'pt']) {
    final String ruta = 'lib/core/i18n/$idioma.dart';
    final Map<String, String> cat = _leerCatalogo(ruta);
    usos.forEach((String clave, String donde) {
      final String? t = cat[clave];
      if (t == null || t.isEmpty) {
        inf.fallo(donde, 'sin traducción ($idioma): "$clave"');
      } else if (_marcadores(t).length != _marcadores(clave).length ||
          !_marcadores(t).containsAll(_marcadores(clave))) {
        inf.fallo(ruta, 'marcadores distintos en "$clave"');
      }
    });
    for (final String clave in cat.keys) {
      if (!usos.containsKey(clave)) {
        inf.fallo(ruta, 'clave sin uso: "$clave"');
      }
    }
  }
  _buscarLiterales(inf);
  exit(inf.cerrar());
}
