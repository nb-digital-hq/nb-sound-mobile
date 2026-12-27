import 'dart:math' as math;

import '../../../local_media/application/local_media_mapper.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/di/providers.dart';
import '../../../../data/db/daos/sync_state_dao.dart';
import '../../../../data/db/database.dart';
import '../../../../shared/theme/nb_colors.dart';
import '../../../../shared/theme/nb_tokens.dart';
import '../../../../shared/theme/nb_theme.dart';
import '../../../../shared/util/responsive.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/chip_pill.dart';
import '../../../../shared/widgets/scroll_persistido.dart';
import '../../../../shared/widgets/top_bar.dart';
import '../../../offline/application/download_providers.dart';
import '../../../offline/presentation/download_actions.dart';
import '../../../player/application/playback.dart';
import '../../../profile/application/profile_providers.dart';
import '../../application/library_filters.dart';
import '../widgets/library_cards.dart';
import '../widgets/library_filter_bar.dart';
import '../widgets/pista_list.dart';
import '../../../../core/i18n/i18n.dart';

enum _Sub { albumes, artistas, pistas }

/// Pestaña Biblioteca: sub-secciones Álbumes / Artistas / Pistas, cada una con su
/// propio buscador difuso y su orden persistido (independientes).
class BibliotecaScreen extends ConsumerStatefulWidget {
  const BibliotecaScreen({super.key});

  @override
  ConsumerState<BibliotecaScreen> createState() => _BibliotecaScreenState();
}

class _BibliotecaScreenState extends ConsumerState<BibliotecaScreen> {
  _Sub _sub = _Sub.albumes;
  bool _elegidaAMano = false;

  @override
  void initState() {
    super.initState();
    // La sub-sección elegida la última vez: ya leída al arrancar (sin salto) o,
    // sin precarga, leída al vuelo.
    final Map<String, String?>? pre = ref.read(preferenciasVistaProvider);
    if (pre != null) {
      _sub =
          _Sub.values
              .where((_Sub s) => s.name == pre[SyncStateDao.kSubBiblioteca])
              .firstOrNull ??
          _Sub.albumes;
      return;
    }
    ref.read(syncStateDaoProvider).getValor(SyncStateDao.kSubBiblioteca).then((
      String? v,
    ) {
      final _Sub? guardada = _Sub.values
          .where((_Sub s) => s.name == v)
          .firstOrNull;
      if (mounted && guardada != null && !_elegidaAMano) {
        setState(() => _sub = guardada);
      }
    }, onError: (Object _) {});
  }

  void _elegir(_Sub s) {
    _elegidaAMano = true;
    setState(() => _sub = s);
    // Al volver a la pestaña en esta sesión se reconstruye con la última.
    ref.read(preferenciasVistaProvider)?[SyncStateDao.kSubBiblioteca] = s.name;
    ref
        .read(syncStateDaoProvider)
        .setValor(SyncStateDao.kSubBiblioteca, s.name)
        .catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        TopBar(
          title: tr('Tu biblioteca'),
          onProfile: () => context.push('/profile'),
          avatarInicial: ref.watch(inicialPerfilProvider),
          avatarFoto: ref.watch(avatarPerfilProvider),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: Row(
            children: <Widget>[
              ChipPill(
                label: tr('Álbumes'),
                active: _sub == _Sub.albumes,
                onTap: () => _elegir(_Sub.albumes),
              ),
              const SizedBox(width: 8),
              ChipPill(
                label: tr('Artistas'),
                active: _sub == _Sub.artistas,
                onTap: () => _elegir(_Sub.artistas),
              ),
              const SizedBox(width: 8),
              ChipPill(
                label: tr('Pistas'),
                active: _sub == _Sub.pistas,
                onTap: () => _elegir(_Sub.pistas),
              ),
            ],
          ),
        ),
        Expanded(child: _content()),
      ],
    );
  }

  Widget _content() {
    switch (_sub) {
      case _Sub.albumes:
        return const _AlbumesSeccion();
      case _Sub.artistas:
        return const _ArtistasSeccion();
      case _Sub.pistas:
        return const _PistasSeccion();
    }
  }
}

/// Mensaje cuando un buscador no devuelve nada.
class _SinResultados extends StatelessWidget {
  const _SinResultados();

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Center(
      child: Text(
        tr('Sin resultados'),
        style: TextStyle(fontFamily: NbFonts.ui, fontSize: 14, color: c.text3),
      ),
    );
  }
}

/// Columnas y relación de aspecto de una cuadrícula según el modo. La pequeña
/// añade columnas (celdas menores); las celdas son a prueba de desbordes, así que
/// la relación de aspecto solo afecta a la estética, no produce overflow.
({int cols, double aspect}) _gridParams(
  BuildContext context,
  LibraryViewMode m,
) {
  final int base = gridColumns(MediaQuery.sizeOf(context).width);
  return switch (m) {
    LibraryViewMode.gridGrande => (cols: math.max(1, base - 1), aspect: 0.8),
    LibraryViewMode.gridMediana => (cols: base, aspect: 0.74),
    LibraryViewMode.gridPequena => (cols: base + 2, aspect: 0.74),
    LibraryViewMode.mosaico => (cols: base + 1, aspect: 1),
    LibraryViewMode.lista => (cols: 1, aspect: 1),
  };
}

class _AlbumesSeccion extends ConsumerWidget {
  const _AlbumesSeccion();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<Album> albums = ref.watch(albumesFiltradosProvider);
    final OrdenAlbumes orden = ref.watch(ordenAlbumesProvider);
    final LibraryViewMode vista = ref.watch(vistaAlbumesProvider);
    return Column(
      children: <Widget>[
        LibraryFilterBar(
          hint: tr('Buscar álbumes'),
          ordenActivo: orden != OrdenAlbumes.tituloAsc,
          vistaIcono: iconoVista(vista),
          onAbrirVista: () => mostrarVistaSheet(
            context: context,
            actual: vista,
            onSelect: (LibraryViewMode m) =>
                ref.read(vistaAlbumesProvider.notifier).seleccionar(m),
          ),
          onChanged: (String v) =>
              ref.read(queryAlbumesProvider.notifier).set(v),
          onAbrirOrden: () => mostrarOrdenSheet<OrdenAlbumes>(
            context: context,
            titulo: tr('Ordenar álbumes'),
            opciones: OrdenAlbumes.values,
            actual: orden,
            etiqueta: (OrdenAlbumes o) => o.etiqueta,
            onSelect: (OrdenAlbumes o) =>
                ref.read(ordenAlbumesProvider.notifier).seleccionar(o),
            onLimpiar: () => ref.read(ordenAlbumesProvider.notifier).limpiar(),
          ),
        ),
        Expanded(
          child: BarraScrollLista(
            clave: 'biblioteca.albumes',
            child: albums.isEmpty
                ? const _SinResultados()
                : MaxWidth(
                    child: vista == LibraryViewMode.lista
                        ? ListView.builder(
                            padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
                            itemCount: albums.length,
                            itemBuilder: (BuildContext context, int i) =>
                                AlbumTile(album: albums[i]),
                          )
                        : _grid(
                            context,
                            vista,
                            albums.length,
                            (int i) => AlbumGridCell(album: albums[i]),
                          ),
                  ),
          ),
        ),
      ],
    );
  }
}

/// Constructor común de cuadrícula (álbumes/artistas/pistas) según el modo.
Widget _grid(
  BuildContext context,
  LibraryViewMode vista,
  int count,
  Widget Function(int) itemBuilder,
) {
  final ({int cols, double aspect}) g = _gridParams(context, vista);
  final bool mosaico = vista == LibraryViewMode.mosaico;
  return SoloPortadas(
    activo: mosaico,
    child: GridView.builder(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: g.cols,
        mainAxisSpacing: mosaico ? NbSpace.xs : 18,
        crossAxisSpacing: mosaico ? NbSpace.xs : 16,
        childAspectRatio: g.aspect,
      ),
      itemCount: count,
      itemBuilder: (BuildContext context, int i) => itemBuilder(i),
    ),
  );
}

class _ArtistasSeccion extends ConsumerWidget {
  const _ArtistasSeccion();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<Artista> artistas = ref.watch(artistasFiltradosProvider);
    final OrdenArtistas orden = ref.watch(ordenArtistasProvider);
    final LibraryViewMode vista = ref.watch(vistaArtistasProvider);
    return Column(
      children: <Widget>[
        LibraryFilterBar(
          hint: tr('Buscar artistas'),
          ordenActivo: orden != OrdenArtistas.nombreAsc,
          vistaIcono: iconoVista(vista),
          onAbrirVista: () => mostrarVistaSheet(
            context: context,
            actual: vista,
            onSelect: (LibraryViewMode m) =>
                ref.read(vistaArtistasProvider.notifier).seleccionar(m),
          ),
          onChanged: (String v) =>
              ref.read(queryArtistasProvider.notifier).set(v),
          onAbrirOrden: () => mostrarOrdenSheet<OrdenArtistas>(
            context: context,
            titulo: tr('Ordenar artistas'),
            opciones: OrdenArtistas.values,
            actual: orden,
            etiqueta: (OrdenArtistas o) => o.etiqueta,
            onSelect: (OrdenArtistas o) =>
                ref.read(ordenArtistasProvider.notifier).seleccionar(o),
            onLimpiar: () => ref.read(ordenArtistasProvider.notifier).limpiar(),
          ),
        ),
        Expanded(
          child: BarraScrollLista(
            clave: 'biblioteca.artistas',
            child: artistas.isEmpty
                ? const _SinResultados()
                : MaxWidth(
                    child: vista == LibraryViewMode.lista
                        ? ListView.builder(
                            padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
                            itemCount: artistas.length,
                            itemBuilder: (BuildContext context, int i) =>
                                ArtistTile(artista: artistas[i]),
                          )
                        : _grid(
                            context,
                            vista,
                            artistas.length,
                            (int i) => ArtistGridCell(artista: artistas[i]),
                          ),
                  ),
          ),
        ),
      ],
    );
  }
}

class _PistasSeccion extends ConsumerStatefulWidget {
  const _PistasSeccion();

  @override
  ConsumerState<_PistasSeccion> createState() => _PistasSeccionState();
}

class _PistasSeccionState extends ConsumerState<_PistasSeccion> {
  bool _seleccionando = false;
  final Set<int> _sel = <int>{};

  void _salir() => setState(() {
    _seleccionando = false;
    _sel.clear();
  });

  void _descargar() {
    final DownloadQueueController q = ref.read(downloadQueueProvider.notifier);
    final List<int> ids = _sel.toList();
    final int n = ids.length;
    _salir();
    // Avisa si no hay PC emparejado / sin conexión, igual que el resto de la app.
    encolarConAviso(
      context,
      ref,
      () async {
        for (final int id in ids) {
          await q.encolarPista(id);
        }
      },
      exito: n == 1
          ? tr('1 pista en descarga.')
          : tr('{n} pistas en descarga.', {'n': n}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final List<Pista> pistas = ref.watch(pistasFiltradasProvider);
    final OrdenPistas orden = ref.watch(ordenPistasProvider);
    final LibraryViewMode vista = ref.watch(vistaPistasProvider);
    // Solo se descarga lo que falta: las pistas ya completas no son seleccionables.
    final Set<int> completas = ref.watch(pistasCompletasProvider);
    final List<Pista> incompletas = <Pista>[
      for (final Pista p in pistas)
        if (!completas.contains(p.id)) p,
    ];
    final bool todasMarcadas =
        incompletas.isNotEmpty &&
        incompletas.every((Pista p) => _sel.contains(p.id));

    return Column(
      children: <Widget>[
        LibraryFilterBar(
          hint: tr('Buscar pistas'),
          ordenActivo: orden != OrdenPistas.tituloAsc,
          // En modo selección no se ofrece cambiar la vista (es una lista con
          // checkboxes); fuera de él, lista o cuadrícula.
          vistaIcono: _seleccionando ? null : iconoVista(vista),
          onAbrirVista: _seleccionando
              ? null
              : () => mostrarVistaSheet(
                  context: context,
                  actual: vista,
                  onSelect: (LibraryViewMode m) =>
                      ref.read(vistaPistasProvider.notifier).seleccionar(m),
                ),
          onChanged: (String v) =>
              ref.read(queryPistasProvider.notifier).set(v),
          onAbrirOrden: () => mostrarOrdenSheet<OrdenPistas>(
            context: context,
            titulo: tr('Ordenar pistas'),
            opciones: OrdenPistas.values,
            actual: orden,
            etiqueta: (OrdenPistas o) => o.etiqueta,
            onSelect: (OrdenPistas o) =>
                ref.read(ordenPistasProvider.notifier).seleccionar(o),
            onLimpiar: () => ref.read(ordenPistasProvider.notifier).limpiar(),
          ),
        ),
        // Barra de selección. "Seleccionar" solo se muestra si hay algo por
        // descargar (pistas incompletas): si toda la biblioteca ya está
        // descargada no aparece, y reaparece sola cuando algo queda incompleto
        // (se quitó una descarga o el PC sincronizó pistas nuevas) — la fuente
        // `pistasCompletasProvider` es reactiva.
        if (_seleccionando)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 6, 2),
            child: Row(
              children: <Widget>[
                TextButton(
                  onPressed: incompletas.isEmpty
                      ? null
                      : () => setState(() {
                          if (todasMarcadas) {
                            _sel.clear();
                          } else {
                            _sel
                              ..clear()
                              ..addAll(incompletas.map((Pista p) => p.id));
                          }
                        }),
                  child: Text(
                    todasMarcadas ? tr('Ninguna') : tr('Todas'),
                    style: TextStyle(color: c.accent),
                  ),
                ),
                const Spacer(),
                Text(
                  '${_sel.length}',
                  style: TextStyle(
                    fontFamily: NbFonts.ui,
                    fontWeight: FontWeight.w700,
                    color: c.text2,
                  ),
                ),
                IconButton(
                  tooltip: tr('Descargar seleccionadas'),
                  onPressed: _sel.isEmpty ? null : _descargar,
                  icon: Icon(AppIcons.download, color: c.accent),
                ),
                IconButton(
                  tooltip: tr('Cancelar'),
                  onPressed: _salir,
                  icon: Icon(AppIcons.close, color: c.text2),
                ),
              ],
            ),
          )
        else if (incompletas.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 6, 2),
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => setState(() => _seleccionando = true),
                child: Text(
                  tr('Seleccionar'),
                  style: TextStyle(color: c.text2),
                ),
              ),
            ),
          ),
        Expanded(
          child: BarraScrollLista(
            clave: 'biblioteca.pistas',
            child: pistas.isEmpty
                ? const _SinResultados()
                : MaxWidth(
                    child: _seleccionando
                        ? ListView.builder(
                            padding: const EdgeInsets.only(bottom: 24),
                            itemCount: pistas.length,
                            itemBuilder: (BuildContext context, int i) {
                              final Pista p = pistas[i];
                              final bool ya = completas.contains(p.id);
                              return CheckboxListTile(
                                value: ya || _sel.contains(p.id),
                                onChanged: ya
                                    ? null
                                    : (bool? v) => setState(() {
                                        if (v ?? false) {
                                          _sel.add(p.id);
                                        } else {
                                          _sel.remove(p.id);
                                        }
                                      }),
                                activeColor: c.accent,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: Text(
                                  p.titulo,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: NbFonts.ui,
                                    fontWeight: FontWeight.w600,
                                    color: c.text,
                                  ),
                                ),
                                subtitle: Text(
                                  ya
                                      ? tr('{artistaNombre} · descargada', {
                                          'artistaNombre': artistaVisible(
                                            p.artistaNombre,
                                          ),
                                        })
                                      : artistaVisible(p.artistaNombre),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: NbFonts.ui,
                                    fontSize: 12.5,
                                    color: ya ? c.accent : c.text3,
                                  ),
                                ),
                              );
                            },
                          )
                        : (vista == LibraryViewMode.lista
                              ? PistaListView(
                                  pistas: pistas,
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    0,
                                    14,
                                    24,
                                  ),
                                )
                              : _grid(
                                  context,
                                  vista,
                                  pistas.length,
                                  (int i) => TrackGridCell(
                                    pista: pistas[i],
                                    onTap: () => ref
                                        .read(playbackActionsProvider)
                                        .reproducirColeccion(pistas, i),
                                  ),
                                )),
                  ),
          ),
        ),
      ],
    );
  }
}

/// Barra de desplazamiento arrastrable para listas largas (miles de pistas),
/// como un desplazamiento rápido. Usa el `PrimaryScrollController` de la
/// ruta, que heredan las listas de cada pestaña.
class BarraScrollLista extends StatelessWidget {
  const BarraScrollLista({super.key, required this.child, this.clave});

  final Widget child;

  /// Si se indica, la posición de la lista se conserva entre pestañas y
  /// reinicios (ver [ScrollPersistido]).
  final String? clave;

  @override
  Widget build(BuildContext context) {
    final Widget barra = Scrollbar(
      interactive: true,
      thickness: 6,
      radius: const Radius.circular(3),
      child: child,
    );
    final String? k = clave;
    return k == null ? barra : ScrollPersistido(clave: k, child: barra);
  }
}
