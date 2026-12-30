import 'dart:io';

import 'comun.dart';

// Un botón que solo lleva un ícono dice su nombre a los lectores de pantalla: con
// `tooltip` o con `semanticLabel` en el ícono. Sin eso, TalkBack solo lee «botón».
void main() {
  final Informe inf = Informe('accesible');
  final RegExp boton = RegExp(
    r'\bIconButton(\.(filled|filledTonal|outlined))?\(',
  );
  for (final File f in archivos(<String>['lib/'], <String>['.dart'])) {
    final String s = f.readAsStringSync();
    for (final RegExpMatch m in boton.allMatches(s)) {
      final String cuerpo = _hastaElCierre(s, m.end - 1);
      if (!RegExp(r'\b(tooltip|semanticLabel):').hasMatch(cuerpo)) {
        final int linea = '\n'.allMatches(s.substring(0, m.start)).length + 1;
        inf.fallo('${f.path}:$linea', 'botón sin nombre para lectores');
      }
    }
  }
  exit(inf.cerrar());
}

/// El texto entre el paréntesis abierto en [inicio] y el que lo cierra.
String _hastaElCierre(String s, int inicio) {
  int abiertos = 0;
  for (int i = inicio; i < s.length; i++) {
    if (s[i] == '(') {
      abiertos++;
    } else if (s[i] == ')' && --abiertos == 0) {
      return s.substring(inicio, i);
    }
  }
  return s.substring(inicio);
}
