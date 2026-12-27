import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/search/fuzzy.dart';
import '../../../../data/db/database.dart';
import '../../../../shared/widgets/scroll_persistido.dart';
import '../../../../shared/theme/nb_colors.dart';
import '../../../../shared/theme/nb_tokens.dart';
import '../../../../shared/theme/nb_theme.dart';
import '../../../../shared/util/responsive.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/section_label.dart';
import '../../../../shared/widgets/top_bar.dart';
import '../../../profile/application/profile_providers.dart';
import '../../application/library_filters.dart';
import '../../application/library_providers.dart';
import '../../application/playlist_pins.dart';
import '../widgets/library_cards.dart';
import '../widgets/library_filter_bar.dart';
import '../widgets/playlist_dialogs.dart';
import '../../../../core/i18n/i18n.dart';

/// Un elemento de playlist a renderizar, con su token de anclaje y si está
/// anclado (para flotar arriba y pintar el distintivo).
typedef _Item = ({String token, bool anclada, Widget card});

/// Pestaña Playlists: playlists locales del teléfono (editables) y las del PC
/// (solo lectura). Las **ancladas** quedan arriba en su sección (máx. 4 por
/// sección). El botón "+" crea una playlist local.
class PlaylistsScreen extends ConsumerWidget {
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    // Bases sin filtrar (deciden el estado vacío y los conteos de anclaje).
    final List<PlaylistLocal> localesBase =
        ref.watch(playlistsLocalesProvider).value ?? const <PlaylistLocal>[];
    final List<Playlist> guardadasBase = ref.watch(playlistsGuardadasProvider);
    final List<Playlist> delPcBase = ref.watch(
      playlistsDelPcNoGuardadasProvider,
    );
    // "Tus me gusta" (favoritas) es una playlist de primera clase: aparece aquí,
    // no solo en Inicio. Cuenta como contenido (no se muestra el estado vacío si
    // hay favoritas aunque no haya playlists).
    final List<Pista> favoritas =
        ref.watch(favoritasProvider).value ?? const <Pista>[];
    final bool baseVacia =
        localesBase.isEmpty &&
        guardadasBase.isEmpty &&
        delPcBase.isEmpty &&
        favoritas.isEmpty;

    if (baseVacia) {
      return Column(
        children: <Widget>[
          _topBar(context, ref, c),
          Expanded(
            child: _Empty(
              onCrear: () async {
                final int? id = await crearPlaylistLocal(context, ref);
                if (id != null && context.mounted) {
                  context.push('/playlist-local/$id');
                }
              },
            ),
          ),
        ],
      );
    }

    // Filtro + orden (difuso, persistido) aplicado a las tres listas.
    final String q = normalizar(ref.watch(queryPlaylistsProvider));
    final OrdenPlaylists orden = ref.watch(ordenPlaylistsProvider);
    final LibraryViewMode vista = ref.watch(vistaPlaylistsProvider);
    final bool esLista = vista == LibraryViewMode.lista;
    final Map<int, int> conteosLocal =
        ref.watch(conteosPlaylistsLocalesProvider).value ?? const <int, int>{};
    final Map<int, int> conteosPc =
        ref.watch(conteosPlaylistsPcProvider).value ?? const <int, int>{};

    final List<PlaylistLocal> locales = filtrarOrdenarPlaylistsLocales(
      localesBase,
      q,
      orden,
      conteosLocal,
    );
    final List<Playlist> guardadas = filtrarOrdenarPlaylistsPc(
      guardadasBase,
      q,
      orden,
      conteosPc,
    );
    final List<Playlist> delPc = filtrarOrdenarPlaylistsPc(
      delPcBase,
      q,
      orden,
      conteosPc,
    );

    // Estado de anclaje (reactivo). Las cuentas por sección se calculan sobre las
    // bases (una anclada filtrada por búsqueda sigue contando para el máximo).
    final Set<String> ancladas =
        (ref.watch(playlistsAncladasProvider).value ?? const <String>[])
            .toSet();
    final int ancladasTus = <String>[
      for (final PlaylistLocal p in localesBase) tokenLocal(p.id),
      for (final Playlist p in guardadasBase) tokenPc(p.id),
    ].where(ancladas.contains).length;
    final int ancladasDelPc = <String>[
      for (final Playlist p in delPcBase) tokenPc(p.id),
    ].where(ancladas.contains).length;

    // Construye los ítems de cada sección con anclaje y los ordena (ancladas
    // arriba), preservando el orden de filtro/orden dentro de cada grupo.
    List<_Item> tusItems = <_Item>[
      for (final PlaylistLocal pl in locales)
        (
          token: tokenLocal(pl.id),
          anclada: ancladas.contains(tokenLocal(pl.id)),
          card: esLista
              ? LocalPlaylistTile(
                  playlist: pl,
                  pinned: ancladas.contains(tokenLocal(pl.id)),
                  onLongPress: () => _accionesAnclar(
                    context,
                    ref,
                    nombre: pl.nombre,
                    token: tokenLocal(pl.id),
                    anclada: ancladas.contains(tokenLocal(pl.id)),
                    ancladasEnSeccion: ancladasTus,
                  ),
                )
              : LocalPlaylistCard(
                  playlist: pl,
                  pinned: ancladas.contains(tokenLocal(pl.id)),
                  onLongPress: () => _accionesAnclar(
                    context,
                    ref,
                    nombre: pl.nombre,
                    token: tokenLocal(pl.id),
                    anclada: ancladas.contains(tokenLocal(pl.id)),
                    ancladasEnSeccion: ancladasTus,
                  ),
                ),
        ),
      for (final Playlist pl in guardadas)
        (
          token: tokenPc(pl.id),
          anclada: ancladas.contains(tokenPc(pl.id)),
          card: esLista
              ? PlaylistTile(
                  playlist: pl,
                  pinned: ancladas.contains(tokenPc(pl.id)),
                  onLongPress: () => _accionesAnclar(
                    context,
                    ref,
                    nombre: pl.nombre,
                    token: tokenPc(pl.id),
                    anclada: ancladas.contains(tokenPc(pl.id)),
                    ancladasEnSeccion: ancladasTus,
                  ),
                )
              : PlaylistCard(
                  playlist: pl,
                  pinned: ancladas.contains(tokenPc(pl.id)),
                  onLongPress: () => _accionesAnclar(
                    context,
                    ref,
                    nombre: pl.nombre,
                    token: tokenPc(pl.id),
                    anclada: ancladas.contains(tokenPc(pl.id)),
                    ancladasEnSeccion: ancladasTus,
                  ),
                ),
        ),
    ];
    tusItems = conAncladasArriba(tusItems, ancladas, (_Item e) => e.token);

    List<_Item> delPcItems = <_Item>[
      for (final Playlist pl in delPc)
        (
          token: tokenPc(pl.id),
          anclada: ancladas.contains(tokenPc(pl.id)),
          card: esLista
              ? PlaylistTile(
                  playlist: pl,
                  pinned: ancladas.contains(tokenPc(pl.id)),
                  onLongPress: () => _accionesAnclar(
                    context,
                    ref,
                    nombre: pl.nombre,
                    token: tokenPc(pl.id),
                    anclada: ancladas.contains(tokenPc(pl.id)),
                    ancladasEnSeccion: ancladasDelPc,
                  ),
                )
              : PlaylistCard(
                  playlist: pl,
                  pinned: ancladas.contains(tokenPc(pl.id)),
                  onLongPress: () => _accionesAnclar(
                    context,
                    ref,
                    nombre: pl.nombre,
                    token: tokenPc(pl.id),
                    anclada: ancladas.contains(tokenPc(pl.id)),
                    ancladasEnSeccion: ancladasDelPc,
                  ),
                ),
        ),
    ];
    delPcItems = conAncladasArriba(delPcItems, ancladas, (_Item e) => e.token);

    // "Tus me gusta" se muestra arriba de "Tus playlists" si hay favoritas y, con
    // búsqueda activa, si el nombre coincide (difuso).
    final bool meGustaVisible =
        favoritas.isNotEmpty &&
        (q.isEmpty ||
            puntuarTexto(
                  q,
                  normalizar(tr('Tus me gusta')),
                  tokenizar(normalizar(tr('Tus me gusta'))),
                ) >=
                0.45);
    final bool hayTuyas = tusItems.isNotEmpty || meGustaVisible;
    final bool nada = !hayTuyas && delPcItems.isEmpty;

    return Column(
      children: <Widget>[
        _topBar(context, ref, c),
        LibraryFilterBar(
          hint: tr('Buscar playlists'),
          ordenActivo: orden != OrdenPlaylists.nombreAsc,
          vistaIcono: iconoVista(vista),
          onAbrirVista: () => mostrarVistaSheet(
            context: context,
            actual: vista,
            onSelect: (LibraryViewMode m) =>
                ref.read(vistaPlaylistsProvider.notifier).seleccionar(m),
          ),
          onChanged: (String v) =>
              ref.read(queryPlaylistsProvider.notifier).set(v),
          onAbrirOrden: () => mostrarOrdenSheet<OrdenPlaylists>(
            context: context,
            titulo: tr('Ordenar playlists'),
            opciones: OrdenPlaylists.values,
            actual: orden,
            etiqueta: (OrdenPlaylists o) => o.etiqueta,
            onSelect: (OrdenPlaylists o) =>
                ref.read(ordenPlaylistsProvider.notifier).seleccionar(o),
            onLimpiar: () =>
                ref.read(ordenPlaylistsProvider.notifier).limpiar(),
          ),
        ),
        Expanded(
          child: nada
              ? Center(
                  child: Text(
                    tr('Sin resultados'),
                    style: TextStyle(
                      fontFamily: NbFonts.ui,
                      fontSize: 14,
                      color: c.text3,
                    ),
                  ),
                )
              : ScrollPersistido(
                  clave: 'playlists',
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                    children: <Widget>[
                      if (hayTuyas) ...<Widget>[
                        SectionLabel(label: tr('Tus playlists')),
                        _seccion(vista, <Widget>[
                          if (meGustaVisible)
                            esLista
                                ? MeGustaTile(conteo: favoritas.length)
                                : MeGustaCard(conteo: favoritas.length),
                          for (final _Item it in tusItems) it.card,
                        ]),
                      ],
                      if (delPcItems.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 8),
                        SectionLabel(label: tr('Del PC')),
                        _seccion(vista, <Widget>[
                          for (final _Item it in delPcItems) it.card,
                        ]),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  /// Hoja de acciones de anclaje (long-press). Ancla/desancla respetando el máximo
  /// por sección.
  void _accionesAnclar(
    BuildContext context,
    WidgetRef ref, {
    required String nombre,
    required String token,
    required bool anclada,
    required int ancladasEnSeccion,
  }) {
    final NbColors c = context.nb;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.bg2,
      showDragHandle: true,
      useRootNavigator: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    nombre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: NbFonts.display,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: c.text,
                    ),
                  ),
                ),
              ),
              ListTile(
                leading: Icon(
                  anclada ? AppIcons.pinFilled : AppIcons.pin,
                  color: anclada ? c.accent : c.text,
                ),
                title: Text(
                  anclada ? tr('Quitar de arriba') : tr('Anclar arriba'),
                  style: TextStyle(
                    fontFamily: NbFonts.ui,
                    fontWeight: FontWeight.w600,
                    color: c.text,
                  ),
                ),
                subtitle: anclada
                    ? null
                    : Text(
                        tr('Hasta {kMaxAncladasPorSeccion} por sección', {
                          'kMaxAncladasPorSeccion': kMaxAncladasPorSeccion,
                        }),
                        style: TextStyle(
                          fontFamily: NbFonts.ui,
                          fontSize: 12,
                          color: c.text3,
                        ),
                      ),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final List<String> actuales =
                      ref.read(playlistsAncladasProvider).value ??
                      const <String>[];
                  final PlaylistPinsController ctrl = ref.read(
                    playlistPinsControllerProvider,
                  );
                  if (anclada) {
                    await ctrl.desanclar(actuales, token);
                  } else if (puedeAnclar(ancladasEnSeccion)) {
                    await ctrl.anclar(actuales, token);
                  } else if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          tr(
                            'Máximo {kMaxAncladasPorSeccion} ancladas en esta sección.',
                            {'kMaxAncladasPorSeccion': kMaxAncladasPorSeccion},
                          ),
                        ),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _topBar(BuildContext context, WidgetRef ref, NbColors c) => TopBar(
    title: tr('Playlists'),
    onProfile: () => context.push('/profile'),
    avatarInicial: ref.watch(inicialPerfilProvider),
    avatarFoto: ref.watch(avatarPerfilProvider),
    trailing: IconButton(
      tooltip: tr('Nueva playlist'),
      onPressed: () async {
        final int? id = await crearPlaylistLocal(context, ref);
        if (id != null && context.mounted) {
          context.push('/playlist-local/$id');
        }
      },
      icon: Icon(AppIcons.plus, size: 24, color: c.accent),
    ),
  );
}

/// Renderiza una sección de playlists en lista (Column de tiles) o en cuadrícula
/// (pequeña o mediana, según [vista]).
Widget _seccion(LibraryViewMode vista, List<Widget> children) =>
    vista == LibraryViewMode.lista
    ? Column(children: children)
    : _Grid(vista: vista, children: children);

class _Grid extends StatelessWidget {
  const _Grid({required this.vista, required this.children});
  final LibraryViewMode vista;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // La cuadrícula pequeña añade 2 columnas sobre la mediana (celdas menores),
    // igual que en la Biblioteca; con las mismas columnas serían idénticas.
    final int base = gridColumns(MediaQuery.sizeOf(context).width);
    final bool mosaico = vista == LibraryViewMode.mosaico;
    final int cols = switch (vista) {
      LibraryViewMode.gridPequena => base + 2,
      LibraryViewMode.gridGrande => math.max(1, base - 1),
      LibraryViewMode.mosaico => base + 1,
      _ => base,
    };
    return SoloPortadas(
      activo: mosaico,
      child: GridView.count(
        crossAxisCount: cols,
        mainAxisSpacing: mosaico ? NbSpace.xs : 18,
        crossAxisSpacing: mosaico ? NbSpace.xs : 16,
        childAspectRatio: mosaico ? 1 : 0.82,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: children,
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onCrear});
  final VoidCallback onCrear;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(AppIcons.note, size: 52, color: c.text3),
            const SizedBox(height: 16),
            Text(
              tr('Aún no tienes playlists'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: NbFonts.display,
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: c.text,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              tr('Crea una para organizar tu música a tu manera.'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: NbFonts.ui,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: c.text2,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onCrear,
              style: FilledButton.styleFrom(
                backgroundColor: c.accent,
                foregroundColor: c.ink,
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 12,
                ),
                shape: const StadiumBorder(),
              ),
              icon: Icon(AppIcons.plus, color: c.ink, size: 20),
              label: Text(
                tr('Nueva playlist'),
                style: TextStyle(
                  fontFamily: NbFonts.ui,
                  fontWeight: FontWeight.w700,
                  color: c.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
