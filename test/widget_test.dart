import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/shared/theme/nb_estilo.dart';
import 'package:nb_sound_mobile/shared/theme/nb_theme.dart';
import 'package:nb_sound_mobile/shared/widgets/bottom_nav.dart';

// Smoke test de presentación: el tema y un widget compartido renderizan sin
// dependencias de BD/streams (esos flujos se validan con los tests de datos y
// el recorrido en emulador).
void main() {
  // Buscar no está en la barra: es la lupa de la barra superior.
  for (final NbLenguaje l in NbLenguaje.values) {
    testWidgets('BottomNav renderiza los 5 destinos en ${l.name}', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: NbTheme.build('negro_puro', l),
          home: Scaffold(
            bottomNavigationBar: BottomNav(currentIndex: 3, onTap: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BottomNav), findsOneWidget);
      for (final String t in <String>[
        'Inicio',
        'Biblioteca',
        'Playlists',
        'Radio',
        'Fiesta',
      ]) {
        expect(find.text(t), findsOneWidget);
      }
      expect(find.text('Buscar'), findsNothing);
    });
  }

  test('los lenguajes guardan el mismo id que el escritorio', () {
    expect(NbLenguaje.desde('material'), NbLenguaje.tonal);
    expect(NbLenguaje.desde('cupertino'), NbLenguaje.suave);
    expect(NbLenguaje.desde('fluent'), NbLenguaje.nitido);
    expect(NbLenguaje.desde(null), NbLenguaje.tonal);
    expect(NbLenguaje.desde('otro'), NbLenguaje.tonal);
    final NbEstilo n = NbEstilo.de(NbLenguaje.nitido, papel: false);
    expect(
      n.radioTarjeta,
      lessThan(NbEstilo.de(NbLenguaje.tonal, papel: false).radioTarjeta),
    );
    expect(n.chipSubrayado, isTrue);
  });

  test('catálogo de 100 temas: NB Sound primero y los personales al final', () {
    expect(kNbThemes.length, 100);
    expect(<String>{for (final NbThemeDef t in kNbThemes) t.key}.length, 100);
    expect(
      kNbThemes.take(10).every((NbThemeDef t) => t.grupo == 'nb_sound'),
      isTrue,
    );
    expect(kNbThemes.first.key, 'sound_terciopelo_borgona');
    expect(
      kNbThemes.skip(70).every((NbThemeDef t) => t.grupo == 'personal'),
      isTrue,
    );
    // Las otras seis apps, en orden canónico, entre las propias y las personales.
    final List<String> orden = <String>{
      for (final NbThemeDef t in kNbThemes.skip(10).take(60)) t.grupo,
    }.toList();
    expect(orden, <String>[
      'nb_hub',
      'nb_books',
      'nb_selfcare',
      'nb_capital',
      'nb_vault',
      'nb_memory',
    ]);
    expect(
      kNbThemes.any((NbThemeDef t) => t.brightness == Brightness.light),
      isTrue,
    );
  });

  test('todos los temas cumplen el contraste de la suite', () {
    double contraste(Color a, Color b) {
      final double la = a.computeLuminance();
      final double lb = b.computeLuminance();
      return ((la > lb ? la : lb) + 0.05) / ((la > lb ? lb : la) + 0.05);
    }

    for (final NbThemeDef t in kNbThemes) {
      for (final Color fondo in <Color>[t.colors.bg, t.colors.bg2]) {
        expect(
          contraste(t.colors.text, fondo),
          greaterThanOrEqualTo(7),
          reason: t.key,
        );
        expect(
          contraste(t.colors.text2, fondo),
          greaterThanOrEqualTo(4.5),
          reason: t.key,
        );
        expect(
          contraste(t.colors.accent, fondo),
          greaterThanOrEqualTo(4.5),
          reason: t.key,
        );
      }
    }
  });

  test(
    'las claves del catálogo anterior abren con su equivalente de la suite',
    () {
      expect(
        nbThemeKeyFromStored('sound_marfil_borgona'),
        'sound_marfil_borgona',
      );
      expect(nbThemeKeyFromStored('negro_puro'), 'sound_terciopelo_borgona');
      expect(nbThemeKeyFromStored('arcilla_calida'), 'hub_arcilla_calida');
      // Las camelCase de las primeras versiones pasan por su clave anterior.
      expect(nbThemeKeyFromStored('arcillaCalida'), 'hub_arcilla_calida');
      // Cada clave anterior resuelve a un tema del catálogo.
      for (final String antigua in kTemasAnteriores.keys) {
        expect(nbThemeByKey(antigua).key, kTemasAnteriores[antigua]);
      }
      expect(nbThemeKeyFromStored('inexistente'), kNbThemes.first.key);
      expect(nbThemeKeyFromStored(null), kNbThemes.first.key);
    },
  );
}
