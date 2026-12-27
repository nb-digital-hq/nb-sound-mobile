import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_sound_mobile/features/library/application/library_filters.dart';

// La vista y el orden guardados se leen al arrancar: el primer valor que ve la
// pantalla ya es el elegido (antes se pintaba la predeterminada y saltaba).
void main() {
  test('con la precarga, la vista y el orden nacen con lo guardado', () {
    final ProviderContainer c = ProviderContainer(
      overrides: [
        preferenciasVistaProvider.overrideWithValue(<String, String?>{
          'vista_albumes': 'mosaico',
          'vista_playlists': 'gridGrande',
          'orden_albumes': OrdenAlbumes.anioDesc.name,
        }),
      ],
    );
    addTearDown(c.dispose);
    expect(c.read(vistaAlbumesProvider), LibraryViewMode.mosaico);
    expect(c.read(vistaPlaylistsProvider), LibraryViewMode.gridGrande);
    expect(c.read(ordenAlbumesProvider), OrdenAlbumes.anioDesc);
  });

  test('un valor desconocido o ausente vuelve a la predeterminada', () {
    final ProviderContainer c = ProviderContainer(
      overrides: [
        preferenciasVistaProvider.overrideWithValue(<String, String?>{
          'vista_albumes': 'algo_viejo',
        }),
      ],
    );
    addTearDown(c.dispose);
    expect(c.read(vistaAlbumesProvider), LibraryViewMode.gridMediana);
    expect(c.read(vistaPlaylistsProvider), LibraryViewMode.gridMediana);
  });

  test('las claves precargadas incluyen todas las de vista y orden', () {
    for (final String k in <String>[
      'vista_albumes',
      'vista_artistas',
      'vista_pistas',
      'vista_playlists',
      'orden_albumes',
      'orden_artistas',
      'orden_pistas',
      'orden_playlists',
    ]) {
      expect(kClavesVista, contains(k));
    }
  });
}
