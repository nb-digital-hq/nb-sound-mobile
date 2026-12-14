import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/network/nb_api_client.dart';
import '../../../core/security/secure_store.dart';
import '../../offline/application/download_providers.dart';
import '../../sync/application/sync_controller.dart';
import '../data/lyrics_repository.dart';

/// Directorio de letras cacheadas (`<docs>/lyrics`). Misma convención que usa el
/// repositorio de descargas, vía [offlineStoreProvider], para que la letra que se
/// descarga sea exactamente la que lee [LyricsRepository] offline.
final Provider<Directory> lyricsDirProvider = Provider<Directory>(
  (Ref ref) => ref.watch(offlineStoreProvider).lyricsDir,
);

final Provider<LyricsRepository> lyricsRepositoryProvider =
    Provider<LyricsRepository>((Ref ref) {
      final SecureStore store = ref.watch(secureStoreProvider);
      return LyricsRepository(
        lyricsDir: ref.watch(lyricsDirProvider),
        dioFor: (PairedPc pc) => NbApiClient.create(
          baseUrl: pc.baseUrl,
          fingerprint: pc.fingerprint,
          token: store.deviceToken,
        ),
      );
    });

/// Letra de una pista (cache-first), siempre con un estado final.
///
/// Solo vuelve a evaluarse cuando cambia **a qué PC** se puede preguntar (su
/// dirección), no cada vez que el estado de la sincronización produce un objeto
/// nuevo con el mismo PC: eso relanzaba la petición sin fin y, con un PC que
/// tardaba, la vista no salía de "cargando". Al salir de la vista (otra canción)
/// la petición se cancela.
final lyricsProvider = FutureProvider.autoDispose.family<ResultadoLetra, int>((
  Ref ref,
  int pistaId,
) async {
  final String? direccion = ref.watch(
    syncControllerProvider.select((SyncState s) => s.pc?.baseUrl),
  );
  final PairedPc? pc = direccion == null
      ? null
      : ref.read(syncControllerProvider).pc;
  final CancelToken cancelar = CancelToken();
  ref.onDispose(cancelar.cancel);
  return ref
      .watch(lyricsRepositoryProvider)
      .load(pc, pistaId, cancelar: cancelar);
});
