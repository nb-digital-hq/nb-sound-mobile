import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nb_sound_mobile/features/fiesta/application/fiesta_controller.dart';
import 'package:nb_sound_mobile/features/fiesta/domain/sala.dart';
import 'package:nb_sound_mobile/features/fiesta/presentation/sala_view.dart';
import 'package:nb_sound_mobile/shared/theme/nb_estilo.dart';
import 'package:nb_sound_mobile/shared/theme/nb_theme.dart';

/// Una sala con 60 versos, uno por segundo, en el segundo [seg].
class _Fiesta extends FiestaController {
  _Fiesta(this.seg);
  final double seg;

  @override
  SesionFiesta build() => SesionFiesta(
    enlace: Uri.parse('http://192.168.1.20:8831/f/x'),
    invitado: '0123456789abcdef',
    alias: 'Nate',
    sala: SalaFiesta(posicionSeg: seg),
    letra: LetraFiesta(
      lineas: <LineaFiesta>[
        for (int i = 0; i < 60; i++)
          LineaFiesta(
            inicioMs: i * 1000,
            palabras: <PalabraFiesta>[PalabraFiesta('verso-$i', i * 1000)],
          ),
      ],
    ),
  );
}

void main() {
  for (final int verso in <int>[0, 24, 59]) {
    testWidgets('abierta en el verso $verso, ese verso queda a la vista', (
      WidgetTester t,
    ) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [fiestaProvider.overrideWith(() => _Fiesta(verso + 0.5))],
          child: MaterialApp(
            theme: NbTheme.build('negro_puro', NbLenguaje.values.first),
            home: const Scaffold(body: LetraSala()),
          ),
        ),
      );
      await t.pumpAndSettle();
      final Finder f = find.textContaining('verso-$verso', findRichText: true);
      expect(f, findsWidgets);
      final Rect r = t.getRect(f.first);
      final Size pantalla = t.view.physicalSize / t.view.devicePixelRatio;
      expect(r.top, greaterThanOrEqualTo(0));
      expect(r.bottom, lessThanOrEqualTo(pantalla.height));
    });
  }
}
