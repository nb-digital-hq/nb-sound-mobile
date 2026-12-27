import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nb_sound_mobile/shared/theme/nb_estilo.dart';
import 'package:nb_sound_mobile/shared/theme/nb_theme.dart';

void main() {
  test('la bolita se distingue de su pista en todos los temas', () {
    for (final NbThemeDef d in kNbThemes) {
      for (final NbLenguaje l in NbLenguaje.values) {
        final SwitchThemeData s = NbTheme.build(d.key, l).switchTheme;
        for (final Set<WidgetState> e in <Set<WidgetState>>[
          <WidgetState>{},
          <WidgetState>{WidgetState.selected},
        ]) {
          final double a = s.thumbColor!.resolve(e)!.computeLuminance();
          final double b = s.trackColor!.resolve(e)!.computeLuminance();
          final double contraste = a > b
              ? (a + 0.05) / (b + 0.05)
              : (b + 0.05) / (a + 0.05);
          final double minimo = e.isEmpty ? 1.7 : 2.4;
          expect(contraste, greaterThan(minimo), reason: '${d.key} $l $e');
        }
      }
    }
  });

  test('ninguna pantalla pisa los colores del interruptor', () {
    for (final FileSystemEntity f in Directory(
      'lib',
    ).listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) {
        continue;
      }
      expect(
        f.readAsStringSync().contains('activeThumbColor'),
        isFalse,
        reason: f.path,
      );
    }
  });
}
