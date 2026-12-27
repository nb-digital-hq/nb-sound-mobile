import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_shell.dart';
import '../../app/tab_reselect.dart';
import '../../features/library/presentation/screens/album_detail_screen.dart';
import '../../features/library/presentation/screens/artist_detail_screen.dart';
import '../../features/library/presentation/screens/biblioteca_screen.dart';
import '../../features/library/presentation/screens/buscar_screen.dart';
import '../../features/library/presentation/screens/favoritas_screen.dart';
import '../../features/library/presentation/screens/inicio_screen.dart';
import '../../features/library/presentation/screens/local_playlist_detail_screen.dart';
import '../../features/library/presentation/screens/playlist_detail_screen.dart';
import '../../features/library/presentation/screens/playlists_screen.dart';
import '../../features/equalizer/presentation/ecualizador_screen.dart';
import '../../features/lyrics/presentation/modo_seguro_screen.dart';
import '../../features/about/presentation/acerca_screen.dart';
import '../../features/local_media/presentation/local_media_screen.dart';
import '../../features/offline/presentation/descargas_screen.dart';
import '../../features/player/application/playback.dart';
import '../../features/player/presentation/player_screen.dart';
import '../../features/profile/presentation/configuracion_screen.dart';
import '../../features/profile/presentation/general_screen.dart';
import '../../features/profile/presentation/icono_app_screen.dart';
import '../../features/profile/presentation/perfil_screen.dart';
import '../../features/profile/presentation/privacidad_screen.dart';
import '../../features/profile/presentation/temas_screen.dart';
import '../../features/radio/presentation/radio_screen.dart';
import '../../features/suite/domain/contrato_suite.dart';
import '../../features/suite/presentation/abrir_desde_suite.dart';
import '../../features/fiesta/presentation/fiesta_screen.dart';
import '../../features/suite/presentation/suite_screen.dart';
import '../../features/sync/presentation/sync_screen.dart';
import '../../shared/theme/nb_colors.dart';
import '../../shared/widgets/mini_player_bar.dart';

final GlobalKey<NavigatorState> _rootKey = GlobalKey<NavigatorState>(
  debugLabel: 'root',
);
final GlobalKey<NavigatorState> _shellKey = GlobalKey<NavigatorState>(
  debugLabel: 'shell',
);

/// Convierte un parámetro de ruta a entero, con fallback defensivo a 0.
int _intParam(GoRouterState state, String name) =>
    int.tryParse(state.pathParameters[name] ?? '') ?? 0;

/// Router de la app. Pestañas en un [StatefulShellRoute] (bottom nav
/// persistente); detalle y overlays (player/perfil/sync) sobre el navegador
/// raíz a pantalla completa.
final Provider<GoRouter> appRouterProvider = Provider<GoRouter>((Ref ref) {
  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/inicio',
    // Una dirección desconocida (un enlace ajeno o de otra versión) lleva a Inicio.
    onException: (_, _, GoRouter router) => router.go('/inicio'),
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        parentNavigatorKey: _rootKey,
        builder:
            (
              BuildContext context,
              GoRouterState state,
              StatefulNavigationShell navigationShell,
            ) {
              return AppShell(navigationShell: navigationShell);
            },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            navigatorKey: _shellKey,
            routes: <RouteBase>[
              GoRoute(
                path: '/inicio',
                builder: (BuildContext context, GoRouterState state) =>
                    const ScrollArribaAlReseleccionar(
                      tab: 0,
                      child: InicioScreen(),
                    ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/biblioteca',
                builder: (BuildContext context, GoRouterState state) =>
                    const ScrollArribaAlReseleccionar(
                      tab: 1,
                      child: BibliotecaScreen(),
                    ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/playlists',
                builder: (BuildContext context, GoRouterState state) =>
                    const ScrollArribaAlReseleccionar(
                      tab: 2,
                      child: PlaylistsScreen(),
                    ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/radio',
                builder: (BuildContext context, GoRouterState state) =>
                    const ScrollArribaAlReseleccionar(
                      tab: 3,
                      child: RadioScreen(),
                    ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              // `?u=` trae el enlace de invitados cuando la fiesta se abre desde
              // un QR, un enlace `nbsound://fiesta` o la página web del PC, y
              // `?v=` la pestaña que el invitado tenía abierta en esa página.
              GoRoute(
                path: '/fiesta',
                builder: (BuildContext context, GoRouterState state) =>
                    ScrollArribaAlReseleccionar(
                      tab: 4,
                      child: FiestaScreen(
                        enlace: state.uri.queryParameters['u'],
                        vista: state.uri.queryParameters['v'],
                      ),
                    ),
              ),
            ],
          ),
        ],
      ),
      // Vistas de detalle (álbum/artista/playlist) bajo un ShellRoute que les
      // ancla el mini-reproductor debajo del contenido (nunca lo tapa: queda como
      // hermano, no como overlay). No aplica a player/perfil/sync/descargas.
      ShellRoute(
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state, Widget child) {
          return _DetailWithMiniPlayer(child: child);
        },
        routes: <RouteBase>[
          GoRoute(
            path: '/album/:id',
            builder: (BuildContext context, GoRouterState state) =>
                AlbumDetailScreen(albumId: _intParam(state, 'id')),
          ),
          GoRoute(
            path: '/artist/:id',
            builder: (BuildContext context, GoRouterState state) =>
                ArtistDetailScreen(artistId: _intParam(state, 'id')),
          ),
          GoRoute(
            path: '/playlist/:id',
            builder: (BuildContext context, GoRouterState state) =>
                PlaylistDetailScreen(playlistId: _intParam(state, 'id')),
          ),
          GoRoute(
            path: '/playlist-local/:id',
            builder: (BuildContext context, GoRouterState state) =>
                LocalPlaylistDetailScreen(playlistId: _intParam(state, 'id')),
          ),
          GoRoute(
            path: '/favoritas',
            builder: (BuildContext context, GoRouterState state) =>
                const FavoritasScreen(),
          ),
          // Buscar se abre desde la lupa de la barra superior, encima de la
          // pestaña actual y con el mini-reproductor debajo.
          GoRoute(
            path: '/buscar',
            builder: (BuildContext context, GoRouterState state) =>
                const BuscarScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/player',
        parentNavigatorKey: _rootKey,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            CustomTransitionPage<void>(
              key: state.pageKey,
              transitionDuration: const Duration(milliseconds: 320),
              child: const PlayerScreen(),
              transitionsBuilder: _slideUp,
            ),
      ),
      GoRoute(
        path: '/profile',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const GeneralScreen(),
      ),
      GoRoute(
        path: '/perfil',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const PerfilScreen(),
      ),
      GoRoute(
        path: '/configuracion',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const ConfiguracionScreen(),
      ),
      GoRoute(
        path: '/privacidad',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const PrivacidadScreen(),
      ),
      GoRoute(
        path: '/ecualizador',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const EcualizadorScreen(),
      ),
      GoRoute(
        path: '/modo-seguro',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const ModoSeguroScreen(),
      ),
      GoRoute(
        path: '/temas',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const TemasScreen(),
      ),
      GoRoute(
        path: '/icono-app',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const IconoAppScreen(),
      ),
      GoRoute(
        path: '/musica-local',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const LocalMediaScreen(),
      ),
      GoRoute(
        path: '/acerca',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const AcercaScreen(),
      ),
      GoRoute(
        path: '/sync',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const SyncScreen(),
      ),
      GoRoute(
        path: '/suite',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const SuiteScreen(),
      ),
      // Funciones entre apps: NB SelfCare o NB Books piden una playlist.
      GoRoute(
        path: '/suite/reproducir/:tipo/:id',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            AbrirPistaDesdeSuite(
              pistaId: 0,
              playlist: (
                local: state.pathParameters['tipo'] == 'local',
                id: _intParam(state, 'id'),
              ),
            ),
      ),
      // Rutas de Spotlight y de la orden `abrir` de NB Hub (`nb-sound://pista/7`, que llega como `/suite/pista/7`).
      GoRoute(
        path: '/suite/:tipo/:id',
        parentNavigatorKey: _rootKey,
        redirect: (BuildContext context, GoRouterState state) {
          final ({String tipo, int id})? r = rutaSuite(state.uri.path);
          return switch (r?.tipo) {
            'album' => '/album/${r!.id}',
            'artista' => '/artist/${r!.id}',
            'playlist' => '/playlist/${r!.id}',
            'pista' => null,
            _ => '/inicio',
          };
        },
        builder: (BuildContext context, GoRouterState state) =>
            AbrirPistaDesdeSuite(pistaId: _intParam(state, 'id')),
      ),
      GoRoute(
        path: '/descargas',
        parentNavigatorKey: _rootKey,
        builder: (BuildContext context, GoRouterState state) =>
            const DescargasScreen(),
      ),
    ],
  );
});

/// Envuelve una vista de detalle con el mini-reproductor anclado debajo. Cuando
/// hay algo sonando, cede el inset inferior del sistema a la barra (poniendo a 0
/// el `padding.bottom` del contenido) para que no quede un hueco doble entre la
/// última pista y el mini. Sin nada sonando, el contenido conserva su SafeArea.
class _DetailWithMiniPlayer extends ConsumerWidget {
  const _DetailWithMiniPlayer({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool hasTrack = ref.watch(
      nowPlayingProvider.select((NowPlaying np) => np.hasTrack),
    );
    if (!hasTrack) {
      return child;
    }
    final MediaQueryData mq = MediaQuery.of(context);
    return ColoredBox(
      color: context.nb.bg,
      child: Column(
        children: <Widget>[
          Expanded(
            child: MediaQuery(
              data: mq.copyWith(
                padding: mq.padding.copyWith(bottom: 0),
                viewPadding: mq.viewPadding.copyWith(bottom: 0),
              ),
              child: child,
            ),
          ),
          const MiniPlayerBar(safeAreaBottom: true),
        ],
      ),
    );
  }
}

/// Transición de deslizamiento hacia arriba (estilo reproductor).
Widget _slideUp(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  final Animation<Offset> offset = Tween<Offset>(
    begin: const Offset(0, 1),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
  return SlideTransition(position: offset, child: child);
}
