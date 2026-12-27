import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/offline/application/image_resolver.dart';
import '../../features/player/application/cover_prefetch.dart';
import '../../features/player/application/playback.dart';
import '../../features/remote_control/presentation/destination_sheet.dart';
import '../../features/sync/application/conexion_provider.dart';
import '../../features/player/domain/modo_reproduccion.dart';
import 'app_icons.dart';
import 'mini_player.dart';
import '../../core/i18n/i18n.dart';

/// Mini-reproductor ya cableado a los providers de "lo que suena". Se reutiliza
/// en el shell de pestañas (sobre la barra inferior) y en las vistas de detalle
/// (álbum/artista/playlist) vía un `ShellRoute`. Si no hay nada sonando, no ocupa
/// espacio (`SizedBox.shrink`), de modo que en detalle el contenido usa toda la
/// altura.
class MiniPlayerBar extends ConsumerWidget {
  const MiniPlayerBar({super.key, this.safeAreaBottom = false});

  /// True cuando el mini queda pegado al borde inferior de la pantalla (vistas de
  /// detalle): respeta el inset del sistema. En el shell de pestañas es la barra
  /// de navegación la que ya aporta el SafeArea, así que va en false.
  final bool safeAreaBottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Precarga las portadas de las pistas vecinas: al pasar de canción (desde
    // aquí, la notificación o el reproductor) la nueva ya está decodificada.
    escucharVecinas(context, ref);
    final NowPlaying np = ref.watch(nowPlayingProvider);
    if (!np.hasTrack) {
      return const SizedBox.shrink();
    }
    // El icono cast aparece si hay un PC EMPAREJADO (aunque aún no responda): así
    // no aparece de golpe al conectar y desplaza los controles. El selector ya
    // atenúa "Mi PC" mientras no está conectado.
    final bool puedeCast =
        ref.watch(conexionPcProvider) != ConexionEstado.sinEnlace;
    final ControlesModo ctl = np.controles;
    final Widget bar = Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: MiniPlayer(
        etiqueta: etiquetaJuntoAlIcono(np),
        etiquetaSemantica: etiquetaDeLoQueSuena(np),
        iconoEtiqueta: np.isRemote ? AppIcons.laptop : AppIcons.phone,
        mostrarProgreso: ctl.progreso,
        title: np.title,
        subtitle: np.artist,
        cover: ref
            .watch(coverResolverProvider)
            .imageFor(np.coverPath, cacheWidth: coverCachePx(context, 44)),
        coverSeed: np.title,
        playing: np.playing,
        progress: np.progress,
        onTap: () => context.push('/player'),
        onToggle: () => ref.read(playbackActionsProvider).togglePlay(),
        onPrev: ctl.saltos
            ? () => ref.read(playbackActionsProvider).prev()
            : null,
        onNext: ctl.saltos
            ? () => ref.read(playbackActionsProvider).next()
            : null,
        onCast: puedeCast ? () => mostrarSelectorDestino(context, ref) : null,
      ),
    );
    return safeAreaBottom ? SafeArea(top: false, child: bar) : bar;
  }
}

/// Dónde y qué suena, en una línea: «En tu PC · Radio · 98.5 · Rock».
/// Lo largo (el nombre de la emisora o la sesión) va al final, que es lo que se
/// corta si no cabe: dónde y en qué modo se leen siempre. El nombre del modo no
/// se repite si ya es el título o el subtítulo.
String etiquetaDeLoQueSuena(NowPlaying np) =>
    <String>[_lugar(np), ..._queSuena(np)].join(' · ');

/// Al lado del icono del teléfono o del PC, que ya dice dónde: el modo y su
/// nombre («DJ Privado · Sesión de noche»), o el lugar si es música normal.
/// Con los botones del mini no cabe todo junto.
String etiquetaJuntoAlIcono(NowPlaying np) {
  final List<String> que = _queSuena(np);
  return que.isEmpty ? _lugar(np) : que.join(' · ');
}

String _lugar(NowPlaying np) =>
    np.isRemote ? tr('En tu PC') : tr('En este teléfono');

List<String> _queSuena(NowPlaying np) => <String>[
  ?np.modo.etiqueta,
  if (np.modoTitulo case final String n
      when n.isNotEmpty && n != np.title && n != np.artist)
    n,
];
