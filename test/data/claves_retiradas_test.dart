import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/data/db/daos/sync_state_dao.dart';
import 'package:nb_sound_mobile/data/db/database.dart';

// Al arrancar se borran las preferencias que ya nada lee; las vigentes quedan.
void main() {
  test('borra solo las claves retiradas', () async {
    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final SyncStateDao dao = db.syncStateDao;
    for (final String k in SyncStateDao.kClavesRetiradas) {
      await dao.setValor(k, 'viejo');
    }
    await dao.setValor(SyncStateDao.kPestanaPrincipal, '3');
    await dao.borrarRetiradas();
    for (final String k in SyncStateDao.kClavesRetiradas) {
      expect(await dao.getValor(k), isNull, reason: k);
    }
    expect(await dao.getValor(SyncStateDao.kPestanaPrincipal), '3');
    await dao.borrarRetiradas();
  });
}
