import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart';
import '../../../../core/utils/duration_format.dart';
import '../../../../data/db/database.dart';
import '../../../../shared/theme/nb_colors.dart';
import '../../../../shared/theme/nb_theme.dart';
import '../../../../shared/util/responsive.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/aviso.dart';
import '../../../../shared/widgets/sub_header.dart';
import '../../../offline/application/download_providers.dart';
import '../../../offline/data/download_repository.dart';
import '../../../offline/presentation/download_actions.dart';
import '../../../player/application/actuacion.dart';
import '../../../player/application/playback.dart';
import '../../../player/application/player_controller.dart';
import '../../application/library_providers.dart';
import '../widgets/collection_actions.dart';
import '../../../radio/domain/emisoras.dart';
import '../../../radio/presentation/convertir_emisora_button.dart';
import '../widgets/pista_list.dart';
import '../widgets/playlist_art.dart';
import '../../../../core/i18n/i18n.dart';

/// Detalle de playlist: mosaico, metadatos y pistas en orden.
class PlaylistDetailScreen extends ConsumerWidget {
  const PlaylistDetailScreen({super.key, required this.playlistId});

  final int playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final Playlist? playlist = ref.watch(playlistProvider(playlistId)).value;
    final List<Pista> pistas =
        ref.watch(pistasDePlaylistProvider(playlistId)).value ??
        const <Pista>[];
    final double total = pistas.fold<double>(
      0,
      (double a, Pista p) => a + p.duracionSeg,
    );
    // La playlist de una sesión del DJ Privado es una actuación: suena con sus
    // mezclas como un solo audio, y sus canciones no se cambian en el teléfono.
    final bool dj = playlist?.djSesionId != null;
    final bool lista = playlist != null && actuacionLista(playlist);
    void tocarActuacion(int indice) {
      final Playlist? pl = playlist;
      if (pl == null || !lista) {
        avisar(context, tr('Tu PC todavía está preparando esta actuación.'));
        return;
      }
      final List<CapituloDj> caps = capitulosDe(pl);
      final int pista = indice < pistas.length ? pistas[indice].id : -1;
      final int k = caps.indexWhere((CapituloDj c) => c.pistaId == pista);
      ref
          .read(playerControllerProvider.notifier)
          .reproducirActuacion(pl, capitulo: k < 0 ? 0 : k);
    }

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: MaxWidth(
          child: CustomScrollView(
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: Column(
                  children: <Widget>[
                    SubHeader(
                      title: playlist?.nombre ?? tr('Playlist'),
                      trailing: IconButton(
                        tooltip: tr('Más opciones'),
                        icon: Icon(AppIcons.moreV, color: c.text2),
                        onPressed: pistas.isEmpty
                            ? null
                            : () => mostrarMenuColeccion(context, ref, pistas),
                      ),
                    ),
                    Center(
                      child: PlaylistArt(
                        pistas: pistas,
                        size: 200,
                        radius: 18,
                        seed: playlistId,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            playlist?.nombre ?? '',
                            style: TextStyle(
                              fontFamily: NbFonts.display,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: c.text,
                            ),
                          ),
                          if (dj) ...<Widget>[
                            const SizedBox(height: 6),
                            Text(
                              lista
                                  ? tr(
                                      'Actuación del DJ Privado: suena con sus mezclas. Sus canciones las decide tu PC.',
                                    )
                                  : tr(
                                      'Tu PC todavía está preparando esta actuación.',
                                    ),
                              style: TextStyle(
                                fontFamily: NbFonts.ui,
                                fontSize: 13,
                                color: c.text2,
                              ),
                            ),
                          ],
                          const SizedBox(height: 6),
                          Text(
                            tr('{length} pistas  ·  {p1}', {
                              'length': pistas.length,
                              'p1': formatLongDuration(total),
                            }),
                            style: TextStyle(
                              fontFamily: NbFonts.ui,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: c.text2,
                            ),
                          ),
                          const SizedBox(height: 16),
                          // Los cuatro botones caben en una fila a 360 px.
                          Wrap(
                            spacing: 4,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: <Widget>[
                              FilledButton.icon(
                                onPressed: pistas.isEmpty
                                    ? null
                                    : dj
                                    ? () => tocarActuacion(0)
                                    : () => ref
                                          .read(playbackActionsProvider)
                                          .reproducirColeccion(pistas, 0),
                                style: FilledButton.styleFrom(
                                  backgroundColor: c.accent,
                                  foregroundColor: c.ink,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 12,
                                  ),
                                  shape: const StadiumBorder(),
                                ),
                                icon: Icon(
                                  AppIcons.play,
                                  color: c.ink,
                                  size: 22,
                                ),
                                label: Text(
                                  tr('Reproducir'),
                                  style: TextStyle(
                                    fontFamily: NbFonts.ui,
                                    fontWeight: FontWeight.w700,
                                    color: c.ink,
                                  ),
                                ),
                              ),
                              if (!dj) ShuffleCollectionButton(pistas: pistas),
                              if (!dj)
                                ConvertirEmisoraButton(
                                  origen: OrigenEmisora.playlist,
                                  id: playlistId,
                                  tema: playlist?.nombre ?? '',
                                  canciones: pistas
                                      .where((Pista p) => p.id > 0)
                                      .length,
                                ),
                              if (dj)
                                _DescargarActuacionButton(playlist: playlist)
                              else
                                _GuardarPlaylistButton(
                                  playlistId: playlistId,
                                  pistas: pistas,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                sliver: PistaSliverList(
                  pistas: pistas,
                  numbered: true,
                  showCover: false,
                  onReproducir: dj ? tocarActuacion : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Guardar/seguir una playlist del PC: pasa a "Tus playlists", se mantiene al día
/// por el sync y descarga todo su contenido para vivir offline. Botón **solo
/// ícono** que cambia según estado (como en álbumes): descargar → guardar+bajar;
/// descargando/descargada → tocar para dejar de seguir.
class _GuardarPlaylistButton extends ConsumerWidget {
  const _GuardarPlaylistButton({
    required this.playlistId,
    required this.pistas,
  });

  final int playlistId;
  final List<Pista> pistas;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final bool guardada = ref.watch(playlistGuardadaProvider(playlistId));

    if (guardada) {
      final Set<int> completas = ref.watch(pistasCompletasProvider);
      final int total = pistas.length;
      final int hechas = pistas
          .where((Pista p) => completas.contains(p.id))
          .length;
      final bool descargando = total > 0 && hechas < total;
      return IconButton(
        tooltip: descargando
            ? tr('Guardada · {hechas}/{total} · dejar de seguir', {
                'hechas': hechas,
                'total': total,
              })
            : tr('Guardada · dejar de seguir'),
        onPressed: () => _confirmarDejarDeSeguir(context, ref),
        icon: Icon(
          descargando ? AppIcons.downloading : AppIcons.downloadDone,
          size: 24,
          color: c.accent,
        ),
      );
    }

    return IconButton(
      tooltip: tr('Guardar y descargar'),
      onPressed: pistas.isEmpty
          ? null
          : () => encolarConAviso(context, ref, () async {
              await ref.read(followedPlaylistsDaoProvider).guardar(playlistId);
              await ref
                  .read(downloadQueueProvider.notifier)
                  .encolarPlaylist(playlistId);
            }, exito: tr('Guardada en Tus playlists · descargando')),
      icon: Icon(AppIcons.download, size: 24, color: c.text2),
    );
  }

  Future<void> _confirmarDejarDeSeguir(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final NbColors c = context.nb;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dctx) => AlertDialog(
        backgroundColor: c.bg2,
        title: Text(
          tr('Dejar de seguir'),
          style: TextStyle(color: c.text, fontFamily: NbFonts.display),
        ),
        content: Text(
          tr(
            'Saldrá de "Tus playlists". Las descargas ya hechas se conservan (gestiónalas en Descargas).',
          ),
          style: TextStyle(color: c.text2, fontFamily: NbFonts.ui),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(false),
            child: Text(tr('Cancelar'), style: TextStyle(color: c.text2)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: c.accent),
            child: Text(tr('Dejar de seguir'), style: TextStyle(color: c.ink)),
          ),
        ],
      ),
    );
    if (ok ?? false) {
      await ref.read(followedPlaylistsDaoProvider).dejarDeSeguir(playlistId);
    }
  }
}

/// Descargar la actuación de una playlist del DJ para escucharla sin conexión:
/// un solo archivo con sus mezclas, el de la revisión vigente.
class _DescargarActuacionButton extends ConsumerWidget {
  const _DescargarActuacionButton({required this.playlist});

  final Playlist? playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final Playlist? pl = playlist;
    if (pl == null || !actuacionLista(pl)) {
      return const SizedBox.shrink();
    }
    final DescargaActuacion? d = ref
        .watch(descargaActuacionProvider(pl.id))
        .value;
    final bool lista =
        d != null &&
        d.revision == pl.djRevision &&
        d.estado == DownloadEstado.done;
    final bool bajando = ref.watch(actuacionesEnCursoProvider).contains(pl.id);
    if (bajando) {
      return IconButton(
        tooltip: tr('Descargando la actuación'),
        onPressed: null,
        icon: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
        ),
      );
    }
    // Ya descargada pero el PC publicó otra versión de la sesión.
    final bool vieja =
        d != null &&
        d.estado == DownloadEstado.done &&
        d.revision != pl.djRevision;
    return IconButton(
      tooltip: lista
          ? tr('Descargada')
          : vieja
          ? tr('Hay una versión nueva de la actuación')
          : tr('Descargar la actuación'),
      icon: Icon(
        lista ? AppIcons.check : AppIcons.download,
        color: lista ? c.accent : c.text2,
      ),
      onPressed: lista
          ? null
          : () async {
              final bool ok = await ref
                  .read(descargaActuacionAccionesProvider)
                  .descargar(pl);
              if (!ok && context.mounted) {
                avisar(context, tr('No se pudo descargar la actuación.'));
              }
            },
    );
  }
}
