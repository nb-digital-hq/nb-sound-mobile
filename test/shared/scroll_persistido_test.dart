import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nb_sound_mobile/core/di/providers.dart';
import 'package:nb_sound_mobile/data/db/daos/sync_state_dao.dart';
import 'package:nb_sound_mobile/data/db/database.dart';
import 'package:nb_sound_mobile/shared/widgets/scroll_persistido.dart';

Widget _lista(AppDatabase db) => ProviderScope(
  overrides: [databaseProvider.overrideWithValue(db)],
  child: MaterialApp(
    home: Scaffold(
      body: ScrollPersistido(
        clave: 'prueba',
        child: ListView.builder(
          itemCount: 200,
          itemExtent: 50,
          itemBuilder: (BuildContext c, int i) => Text('Fila $i'),
        ),
      ),
    ),
  ),
);

void main() {
  setUp(reiniciarScrollsPersistidos);

  testWidgets('la posición de la lista se guarda y se restaura al reabrir', (
    WidgetTester t,
  ) async {
    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await t.pumpWidget(_lista(db));
    await t.drag(find.byType(ListView), const Offset(0, -600));
    await t.pumpAndSettle();
    final double guardada = t
        .state<ScrollableState>(find.byType(Scrollable))
        .position
        .pixels;
    expect(guardada, greaterThan(0));
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    final String? raw = await t.runAsync<String?>(
      () => db.syncStateDao.getValor(SyncStateDao.kPosicionesScroll),
    );
    expect(raw, contains('prueba'));

    // "Reinicio": se olvida lo cargado en memoria y se monta de nuevo.
    await t.pumpWidget(const SizedBox());
    reiniciarScrollsPersistidos();
    await t.pumpWidget(_lista(db));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
    expect(
      t.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
      guardada,
    );
  });
}
