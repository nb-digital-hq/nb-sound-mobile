import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/di/providers.dart';
import '../../../data/db/database.dart';
import '../../../shared/theme/nb_colors.dart';
import '../../player/application/playback.dart';
import '../../player/application/player_controller.dart';
import '../../remote_control/application/remote_controller.dart';

/// Abre una pista elegida en Spotlight de NB Hub: suena donde esté el destino
/// (teléfono o PC) y se muestra el reproductor.
class AbrirPistaDesdeSuite extends ConsumerStatefulWidget {
  const AbrirPistaDesdeSuite({super.key, required this.pistaId, this.playlist});

  final int pistaId;

  /// Playlist pedida por otra app de la suite (del PC o del teléfono).
  final ({bool local, int id})? playlist;

  @override
  ConsumerState<AbrirPistaDesdeSuite> createState() =>
      _AbrirPistaDesdeSuiteState();
}

class _AbrirPistaDesdeSuiteState extends ConsumerState<AbrirPistaDesdeSuite> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _abrir());
  }

  Future<void> _abrir() async {
    final ({bool local, int id})? pl = widget.playlist;
    if (pl != null) {
      final List<Pista> ps = pl.local
          ? await ref.read(localPlaylistsDaoProvider).watchPistas(pl.id).first
          : await ref
                .read(catalogDaoProvider)
                .watchPistasDePlaylist(pl.id)
                .first;
      if (ps.isNotEmpty) {
        await ref.read(playbackActionsProvider).reproducirColeccion(ps, 0);
      }
      if (mounted) {
        context.go('/inicio');
        if (ps.isNotEmpty) {
          context.push('/player');
        }
      }
      return;
    }
    final Pista? p = await ref
        .read(catalogDaoProvider)
        .getPista(widget.pistaId);
    if (!mounted) {
      return;
    }
    if (p != null) {
      if (ref.read(playbackTargetProvider) == PlaybackTarget.remote &&
          p.id > 0) {
        ref.read(remoteControllerProvider.notifier).reproducirPista(p.id);
      } else {
        await ref.read(playerControllerProvider.notifier).reproducirPista(p);
      }
    }
    if (mounted) {
      context.go('/inicio');
      if (p != null) {
        context.push('/player');
      }
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.nb.bg,
    child: Center(child: CircularProgressIndicator(color: context.nb.accent)),
  );
}
