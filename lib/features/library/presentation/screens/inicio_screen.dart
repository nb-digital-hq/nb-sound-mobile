import '../../../local_media/application/local_media_mapper.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../data/db/database.dart';
import '../../../../shared/theme/nb_colors.dart';
import '../../../../shared/theme/nb_estilo.dart';
import '../../../../shared/theme/nb_tokens.dart';
import '../../../../shared/theme/nb_theme.dart';
import '../../../../shared/util/responsive.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/auto_fit_text.dart';
import '../../../../shared/widgets/cover.dart';
import '../../../../shared/widgets/scroll_persistido.dart';
import '../../../../shared/widgets/section_head.dart';
import '../../../../shared/widgets/top_bar.dart';
import '../../../../shared/widgets/mini_player_bar.dart';
import '../../../offline/application/image_resolver.dart';
import '../../../player/application/playback.dart';
import '../../../profile/application/profile_providers.dart';
import '../../application/library_providers.dart';
import '../widgets/library_cards.dart';
import '../widgets/pista_list.dart';
import '../widgets/playlist_art.dart';
import '../../../../core/i18n/i18n.dart';
import '../../../../core/plataforma.dart';

/// Pestaña Inicio: página dinámica que refleja los gustos del usuario (recientes,
/// más escuchadas, favoritas, artistas) y ofrece selecciones del catálogo
/// (novedades, clásicos, explorar) y playlists. Las secciones del catálogo **rotan
/// por sesión** (cada apertura puede mostrar otras), y en pantallas anchas se
/// muestran más ítems y más grandes.
class InicioScreen extends ConsumerWidget {
  const InicioScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String nombre = ref.watch(nombrePerfilProvider);
    // "Buenas noches, Nombre" si hay nombre; si no, solo el saludo.
    final String saludoBase = saludoPorHora(DateTime.now().hour);
    final String saludo = nombre.isEmpty ? saludoBase : '$saludoBase, $nombre';
    final String inicial = ref.watch(inicialPerfilProvider);
    final ImageProvider? avatarFoto = ref.watch(avatarPerfilProvider);
    final List<Pista> recientes =
        ref.watch(recientesProvider).value ?? const <Pista>[];
    final List<Pista> masEscuchadas =
        ref.watch(masEscuchadasProvider).value ?? const <Pista>[];
    final List<Pista> favoritas =
        ref.watch(favoritasProvider).value ?? const <Pista>[];
    final List<Artista> artistas = ref.watch(topArtistasProvider);
    final List<Album> albums =
        ref.watch(albumsProvider).value ?? const <Album>[];
    final List<Album> novedades = ref.watch(novedadesAlbumsProvider);
    final List<Album> clasicos = ref.watch(clasicosAlbumsProvider);
    final List<Album> explora = ref.watch(exploraAlbumsProvider);
    final List<PlaylistLocal> playlistsLocales =
        ref.watch(playlistsLocalesProvider).value ?? const <PlaylistLocal>[];
    final List<Playlist> playlistsGuardadas = ref.watch(
      playlistsGuardadasProvider,
    );

    final bool vacio =
        recientes.isEmpty &&
        favoritas.isEmpty &&
        albums.isEmpty &&
        masEscuchadas.isEmpty;

    if (vacio) {
      return ListView(
        children: <Widget>[
          TopBar(
            title: saludo,
            onProfile: () => context.push('/profile'),
            large: true,
            avatarInicial: inicial,
            avatarFoto: avatarFoto,
          ),
          _BibliotecaVacia(
            onSync: () => context.push('/sync'),
            onLocal: esAndroid ? () => context.push('/musica-local') : null,
          ),
        ],
      );
    }

    // Cuántos ítems por carril/rejilla según el ancho (más en tablet/Chromebook).
    final int nRail = context.countFor(8);
    // «Vuelve a tu música» no repite lo que ya enseña «Sigue escuchando»: lo
    // que está en marcha o, sin nada en marcha, lo último que sonó.
    final _EnMarcha enMarcha = ref.watch(_enMarchaProvider);
    final int? enTarjeta = enMarcha.hay
        ? enMarcha.id
        : recientes.firstOrNull?.id;
    final List<Pista> vuelve = recientes
        .where((Pista p) => p.id != enTarjeta)
        .take(nRail)
        .toList();

    final int nFav = context.countFor(6);
    final int cols = context.gridCols;
    final int nExplora = cols * (context.isWide ? 3 : 2);

    // Accesos rápidos (): "Tus me gusta" + tus playlists, arriba.
    final List<_QuickItem> quick = <_QuickItem>[
      if (favoritas.isNotEmpty)
        _QuickItem(
          nombre: tr('Tus me gusta'),
          corazon: true,
          onTap: () => context.push('/favoritas'),
        ),
      for (final PlaylistLocal pl in playlistsLocales)
        _QuickItem(
          nombre: pl.nombre,
          playlistId: pl.id,
          local: true,
          onTap: () => context.push('/playlist-local/${pl.id}'),
        ),
      for (final Playlist pl in playlistsGuardadas)
        _QuickItem(
          nombre: pl.nombre,
          playlistId: pl.id,
          onTap: () => context.push('/playlist/${pl.id}'),
        ),
    ];

    return ScrollPersistido(
      clave: 'inicio',
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: <Widget>[
          TopBar(
            title: saludo,
            onProfile: () => context.push('/profile'),
            large: true,
            avatarInicial: inicial,
            avatarFoto: avatarFoto,
          ),
          _SigueEscuchando(recientes: recientes),
          if (quick.isNotEmpty) _QuickPicks(items: quick),
          if (vuelve.isNotEmpty)
            _TrackRail(title: tr('Vuelve a tu música'), pistas: vuelve),
          if (masEscuchadas.isNotEmpty)
            _TrackRail(
              title: tr('Escuchas a menudo'),
              pistas: masEscuchadas.take(nRail).toList(),
            ),
          if (favoritas.isNotEmpty) ...<Widget>[
            _Pad(
              child: SectionHead(
                title: tr('Tus favoritas'),
                actionLabel: tr('Ver todas'),
                onAction: () => context.push('/favoritas'),
              ),
            ),
            _Pad(child: PistaList(pistas: favoritas.take(nFav).toList())),
            const SizedBox(height: 8),
          ],
          if (artistas.isNotEmpty)
            _ArtistRail(
              title: tr('Artistas para ti'),
              artistas: artistas.take(nRail).toList(),
            ),
          if (novedades.isNotEmpty)
            _AlbumRail(
              title: tr('Novedades'),
              albums: novedades.take(nRail).toList(),
            ),
          if (explora.isNotEmpty) ...<Widget>[
            _Pad(child: SectionHead(title: tr('Explora tu biblioteca'))),
            _AlbumGrid(albums: explora.take(nExplora).toList()),
            const SizedBox(height: 8),
          ],
          if (clasicos.isNotEmpty)
            _AlbumRail(
              title: tr('Clásicos de tu biblioteca'),
              albums: clasicos.take(nRail).toList(),
            ),
          if (playlistsLocales.isNotEmpty || playlistsGuardadas.isNotEmpty)
            _PlaylistRail(
              title: tr('Tus playlists'),
              locales: playlistsLocales,
              guardadas: playlistsGuardadas,
              limite: context.countFor(8),
            ),
        ],
      ),
    );
  }
}

class _Pad extends StatelessWidget {
  const _Pad({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(18, 8, 18, 0), child: child);
}

/// Carrusel horizontal de pistas (portada + título): toca para reproducir la
/// lista como cola desde esa pista.
class _TrackRail extends ConsumerWidget {
  const _TrackRail({required this.title, required this.pistas});
  final String title;
  final List<Pista> pistas;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final CoverResolver resolver = ref.watch(coverResolverProvider);
    final double s = context.cardScale;
    final double w = 144 * s;
    final int px = coverCachePx(context, w);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _Pad(child: SectionHead(title: title)),
        SizedBox(
          height: 200 * s,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: pistas.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (BuildContext context, int i) {
              final Pista p = pistas[i];
              return GestureDetector(
                onTap: () => ref
                    .read(playbackActionsProvider)
                    .reproducirColeccion(pistas, i),
                child: SizedBox(
                  width: w,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Cover(
                        image: resolver.imageFor(p.coverPath, cacheWidth: px),
                        size: w,
                        radius: context.estilo.radioTarjeta,
                        kind: CoverKind.track,
                        coverSeed: p.id,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        p.titulo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: NbFonts.ui,
                          fontSize: 13 * context.uiScale,
                          fontWeight: FontWeight.w600,
                          color: c.text,
                        ),
                      ),
                      Text(
                        artistaVisible(p.artistaNombre),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: NbFonts.ui,
                          fontSize: 12 * context.uiScale,
                          fontWeight: FontWeight.w500,
                          color: c.text3,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Carrusel horizontal de álbumes.
class _AlbumRail extends StatelessWidget {
  const _AlbumRail({required this.title, required this.albums});
  final String title;
  final List<Album> albums;

  @override
  Widget build(BuildContext context) {
    final double s = context.cardScale;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _Pad(child: SectionHead(title: title)),
        SizedBox(
          height: 222 * s,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: albums.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (BuildContext context, int i) => SizedBox(
              width: 168 * s,
              child: AlbumCard(album: albums[i]),
            ),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Carrusel horizontal de artistas (círculos).
class _ArtistRail extends StatelessWidget {
  const _ArtistRail({required this.title, required this.artistas});
  final String title;
  final List<Artista> artistas;

  @override
  Widget build(BuildContext context) {
    final double s = context.cardScale;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _Pad(child: SectionHead(title: title)),
        SizedBox(
          height: 184 * s,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: artistas.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (BuildContext context, int i) =>
                ArtistCircle(artista: artistas[i], size: 120 * s),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Cuadrícula de tarjetas de álbum para "explorar".
class _AlbumGrid extends StatelessWidget {
  const _AlbumGrid({required this.albums});
  final List<Album> albums;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
      child: GridView.count(
        crossAxisCount: gridColumns(MediaQuery.sizeOf(context).width),
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.78,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: <Widget>[for (final Album a in albums) AlbumCard(album: a)],
      ),
    );
  }
}

/// Carrusel horizontal de playlists (locales + guardadas). Acotado a [limite]
/// (como las demás secciones), no carga todas.
class _PlaylistRail extends StatelessWidget {
  const _PlaylistRail({
    required this.title,
    required this.locales,
    required this.guardadas,
    required this.limite,
  });
  final String title;
  final List<PlaylistLocal> locales;
  final List<Playlist> guardadas;
  final int limite;

  @override
  Widget build(BuildContext context) {
    final double s = context.cardScale;
    final List<Widget> tarjetas = <Widget>[
      for (final PlaylistLocal pl in locales)
        SizedBox(
          width: 168 * s,
          child: LocalPlaylistCard(playlist: pl),
        ),
      for (final Playlist pl in guardadas)
        SizedBox(
          width: 168 * s,
          child: PlaylistCard(playlist: pl),
        ),
    ];
    final List<Widget> visibles = tarjetas.length > limite
        ? tarjetas.sublist(0, limite)
        : tarjetas;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _Pad(child: SectionHead(title: title)),
        SizedBox(
          height: 230 * s,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: visibles.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (BuildContext context, int i) => visibles[i],
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Lo que muestra la tarjeta «Sigue escuchando»: lo que hay en marcha (en el
/// teléfono o en el PC) sin la posición, que cambia varias veces por segundo.
typedef _EnMarcha = ({
  bool hay,
  bool suena,
  String titulo,
  String artista,
  String? portada,
  int? id,
  String donde,
  IconData icono,
});

final Provider<_EnMarcha> _enMarchaProvider = Provider<_EnMarcha>((Ref ref) {
  final NowPlaying np = ref.watch(nowPlayingProvider);
  return (
    hay: np.hasTrack,
    suena: np.playing,
    titulo: np.title,
    artista: np.artist,
    portada: np.coverPath,
    id: np.pistaId,
    donde: etiquetaDeLoQueSuena(np),
    icono: np.isRemote ? AppIcons.laptop : AppIcons.phone,
  );
});

/// Lo primero del Inicio. Con algo en marcha (sonando o en pausa, aquí o en el
/// PC) lo retoma donde iba, en su modo; si no hay nada, arranca lo último que
/// sonó. Su fondo toma el acento sin texto encima de la imagen, así se lee
/// bien en cualquier tema.
class _SigueEscuchando extends ConsumerWidget {
  const _SigueEscuchando({required this.recientes});
  final List<Pista> recientes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final NbEstilo e = context.estilo;
    final _EnMarcha m = ref.watch(_enMarchaProvider);
    if (!m.hay && recientes.isEmpty) {
      return const SizedBox.shrink();
    }
    final Pista? p = m.hay ? null : recientes.first;
    final String titulo = p?.titulo ?? m.titulo;
    final String artista = p == null
        ? m.artista
        : artistaVisible(p.artistaNombre);
    final CoverResolver resolver = ref.watch(coverResolverProvider);
    final double lado = 112 * context.cardScale;
    // Con algo en marcha: el botón continúa o pausa (la radio vuelve al
    // directo) y la tarjeta abre el reproductor. Sin nada: suena lo último.
    void boton() => m.hay
        ? ref.read(playbackActionsProvider).togglePlay()
        : ref.read(playbackActionsProvider).reproducirColeccion(recientes, 0);
    void tocar() => m.hay ? context.push('/player') : boton();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        NbSpace.gutter,
        NbSpace.xs,
        NbSpace.gutter,
        NbSpace.m,
      ),
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: e
              .tarjeta(c)
              .copyWith(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    Color.alphaBlend(c.accent.withValues(alpha: 0.22), c.bg2),
                    c.bg2,
                  ],
                ),
              ),
          child: InkWell(
            borderRadius: BorderRadius.circular(e.radioTarjeta),
            onTap: tocar,
            child: Padding(
              padding: const EdgeInsets.all(NbSpace.m),
              child: Row(
                children: <Widget>[
                  Cover(
                    image: resolver.imageFor(
                      p?.coverPath ?? m.portada,
                      cacheWidth: coverCachePx(context, lado),
                    ),
                    size: lado,
                    radius: e.radioFila,
                    kind: CoverKind.track,
                    coverSeed: p?.id ?? m.id ?? titulo,
                  ),
                  const SizedBox(width: NbSpace.l),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          (m.suena
                                  ? tr('Sonando ahora')
                                  : tr('Sigue escuchando'))
                              .toUpperCase(),
                          style: TextStyle(
                            fontFamily: NbFonts.ui,
                            fontSize: 11 * context.uiScale,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                            color: c.accent,
                          ),
                        ),
                        const SizedBox(height: NbSpace.xs),
                        Text(
                          titulo,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: NbFonts.display,
                            fontSize: 20 * context.uiScale,
                            height: 1.15,
                            fontWeight: FontWeight.w800,
                            color: c.text,
                          ),
                        ),
                        const SizedBox(height: NbSpace.xxs),
                        Text(
                          artista,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: NbFonts.ui,
                            fontSize: 13 * context.uiScale,
                            fontWeight: FontWeight.w500,
                            color: c.text2,
                          ),
                        ),
                        // Qué es y dónde suena («Radio · En tu PC»).
                        if (m.hay) ...<Widget>[
                          const SizedBox(height: NbSpace.xs),
                          Row(
                            children: <Widget>[
                              Icon(m.icono, size: 13, color: c.text3),
                              const SizedBox(width: NbSpace.xs),
                              Expanded(
                                child: Text(
                                  m.donde,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: NbFonts.ui,
                                    fontSize: 11.5 * context.uiScale,
                                    fontWeight: FontWeight.w600,
                                    color: c.text3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: NbSpace.s),
                  IconButton.filled(
                    tooltip: m.suena ? tr('Pausar') : tr('Reproducir'),
                    onPressed: boton,
                    style: IconButton.styleFrom(
                      backgroundColor: c.accent,
                      foregroundColor: c.ink,
                      minimumSize: const Size.square(52),
                    ),
                    icon: Icon(
                      m.suena ? AppIcons.pause : AppIcons.play,
                      size: 28,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Un acceso rápido del Inicio (colección): "Tus me gusta" o una playlist.
class _QuickItem {
  const _QuickItem({
    required this.nombre,
    required this.onTap,
    this.corazon = false,
    this.playlistId,
    this.local = false,
  });
  final String nombre;
  final VoidCallback onTap;
  final bool corazon;

  /// Id de la playlist (para resolver su portada); null en "Tus me gusta".
  final int? playlistId;

  /// True si es una playlist local del teléfono (decide de qué provider salen
  /// sus pistas para la portada).
  final bool local;
}

/// Rejilla compacta de accesos rápidos (2–4 columnas): tarjetas
/// anchas con su portada real + nombre. La altura de cada tarjeta es **fija**
/// (no escala con el ancho) para que en tablet/Chromebook no se vean
/// desproporcionadas: la densidad extra se gana con más columnas, no con
/// tarjetas gigantes.
class _QuickPicks extends StatelessWidget {
  const _QuickPicks({required this.items});
  final List<_QuickItem> items;

  /// Alto fijo de cada tarjeta (== lado de su miniatura, que va a sangre).
  static const double _alto = 64;

  @override
  Widget build(BuildContext context) {
    final int max = context.countFor(6);
    final List<_QuickItem> visibles = items.length > max
        ? items.sublist(0, max)
        : items;
    final int cols = switch (context.bp) {
      Bp.compact => 2,
      Bp.medium => 3,
      Bp.expanded => 4,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
      child: GridView.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          mainAxisExtent: _alto,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
        ),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: visibles.length,
        itemBuilder: (BuildContext context, int i) =>
            _QuickTile(item: visibles[i], lado: _alto),
      ),
    );
  }
}

/// Una tarjeta de acceso rápido. Resuelve su miniatura: "Tus me gusta" usa el
/// degradado con el corazón; una playlist usa un **mosaico 2×2** con sus 4
/// primeras portadas distintas (igual que en la lista de Playlists), o una sola
/// portada si tiene menos, o el placeholder si ninguna tiene.
class _QuickTile extends ConsumerWidget {
  const _QuickTile({required this.item, required this.lado});
  final _QuickItem item;
  final double lado;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final Widget leading;
    if (item.corazon) {
      leading = Container(
        width: lado,
        height: lado,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[c.accent, c.ambient],
          ),
        ),
        child: Icon(AppIcons.heartFilled, color: c.ink, size: 22),
      );
    } else {
      final List<Pista> pistas = item.playlistId == null
          ? const <Pista>[]
          : (item.local
                        ? ref.watch(
                            pistasDePlaylistLocalProvider(item.playlistId!),
                          )
                        : ref.watch(pistasDePlaylistProvider(item.playlistId!)))
                    .value ??
                const <Pista>[];
      // Mosaico de portadas distintas; pistas sin carátula → placeholder tipado;
      // ninguna carátula → placeholder de playlist.
      leading = PlaylistArt(
        pistas: pistas,
        size: lado,
        radius: 0,
        shadow: false,
        seed: item.playlistId,
      );
    }

    return Material(
      color: c.bg2,
      borderRadius: BorderRadius.circular(context.estilo.radioFila),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: item.onTap,
        child: Row(
          children: <Widget>[
            leading,
            const SizedBox(width: 10),
            Expanded(
              // Sin partir palabras con texto grande (accesibilidad).
              child: AutoFitText(
                item.nombre,
                minFontSize: 10,
                stepGranularity: 0.5,
                style: TextStyle(
                  fontFamily: NbFonts.ui,
                  fontSize: 13 * context.uiScale,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                  color: c.text,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

/// Estado vacío de Inicio: sin biblioteca local, guía a sincronizar con el PC.
class _BibliotecaVacia extends StatelessWidget {
  const _BibliotecaVacia({required this.onSync, this.onLocal});
  final VoidCallback onSync;

  /// Acceso a la música ya guardada en el dispositivo: el primer uso no debe
  /// depender de tener un PC a mano. Null donde no hay música local.
  final VoidCallback? onLocal;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 80, 28, 0),
      child: Column(
        children: <Widget>[
          Icon(AppIcons.laptop, size: 56, color: c.accent),
          const SizedBox(height: 18),
          Text(
            tr('Tu biblioteca está vacía'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: NbFonts.display,
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: c.text,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'Sincroniza con NB Sound en tu PC para traer tu música por la red local.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              height: 1.5,
              color: c.text2,
            ),
          ),
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: onSync,
            style: FilledButton.styleFrom(
              backgroundColor: c.accent,
              foregroundColor: c.ink,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
              shape: const StadiumBorder(),
            ),
            icon: Icon(AppIcons.cast, color: c.ink, size: 20),
            label: Text(
              tr('Sincronizar con PC'),
              style: TextStyle(
                fontFamily: NbFonts.ui,
                fontWeight: FontWeight.w700,
                color: c.ink,
              ),
            ),
          ),
          if (onLocal != null) ...<Widget>[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onLocal,
              style: OutlinedButton.styleFrom(
                foregroundColor: c.accent,
                side: BorderSide(color: c.line2),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 13,
                ),
                shape: const StadiumBorder(),
              ),
              icon: Icon(AppIcons.note, color: c.accent, size: 20),
              label: Text(
                tr('Música local'),
                style: TextStyle(
                  fontFamily: NbFonts.ui,
                  fontWeight: FontWeight.w700,
                  color: c.accent,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
