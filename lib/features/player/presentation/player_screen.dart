import '../../local_media/application/local_media_mapper.dart';
import 'dart:ui';

import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/providers.dart';
import '../../../core/utils/duration_format.dart';
import '../../../data/db/database.dart';
import '../../../shared/theme/nb_colors.dart';
import '../../../shared/theme/nb_theme.dart';
import '../../../shared/util/responsive.dart';
import '../../../shared/widgets/app_icons.dart';
import '../../../shared/widgets/auto_fit_text.dart';
import '../../../shared/widgets/chip_pill.dart';
import '../../../shared/widgets/cover.dart';
import '../../lyrics/application/modos.dart';
import '../../library/application/library_providers.dart';
import '../../library/presentation/widgets/pista_list.dart';
import '../../lyrics/presentation/letra_view.dart';
import '../../offline/application/download_providers.dart';
import '../../offline/application/image_resolver.dart';
import '../../offline/data/download_repository.dart';
import '../../offline/presentation/download_actions.dart';
import '../../remote_control/presentation/destination_sheet.dart';
import '../../remote_control/presentation/remote_player_view.dart';
import '../../sync/application/conexion_provider.dart';
import '../../sync/application/remote_media_provider.dart';
import '../application/actuacion.dart';
import '../application/cover_prefetch.dart';
import '../application/playback.dart';
import '../application/player_controller.dart';
import '../domain/modo_reproduccion.dart';
import '../../../shared/theme/nb_tokens.dart';
import '../../../core/i18n/i18n.dart';

enum _View { portada, letra, cola }

/// Reproductor a pantalla completa con vistas Portada / Letra / Cola.
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key});

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with SingleTickerProviderStateMixin {
  _View _view = _View.portada;
  double? _seekDrag;

  /// En la vista Letra: oculta cabecera/controles para ver la letra a pantalla
  /// completa. Se entra con el pellizco (zoom) o manteniendo pulsada la letra;
  /// vuelve a false al cambiar de vista.
  bool _immersive = false;

  /// Punteros activos sobre la letra y la distancia de referencia del pellizco
  /// (gesto de 2 dedos). Se usan punteros crudos (`Listener`) para no competir en
  /// la arena de gestos con el scroll ni el cambio de vista. El pellizco SOLO
  /// entra/sale del modo inmersivo (NO agranda la letra): abrir los dedos entra a
  /// pantalla completa, cerrarlos sale — como el long-press, pero por gesto.
  final Map<int, Offset> _punteros = <int, Offset>{};
  double? _pinchBaseDist;

  void _pinchDown(PointerDownEvent e) {
    _punteros[e.pointer] = e.position;
    if (_punteros.length == 2) {
      _pinchBaseDist = _distPunteros();
    }
  }

  void _pinchMove(PointerMoveEvent e) {
    if (!_punteros.containsKey(e.pointer)) {
      return;
    }
    _punteros[e.pointer] = e.position;
    final double? base = _pinchBaseDist;
    if (_punteros.length != 2 ||
        base == null ||
        base <= 0 ||
        _view != _View.letra) {
      return;
    }
    final double ratio = _distPunteros() / base;
    // Abrir (>1.25) entra en pantalla completa; cerrar (<0.8) sale. Se re-ancla la
    // base tras cada cambio para no re-disparar dentro del mismo gesto.
    if (ratio >= 1.25 && !_immersive) {
      setState(() => _immersive = true);
      _pinchBaseDist = _distPunteros();
    } else if (ratio <= 0.8 && _immersive) {
      setState(() => _immersive = false);
      _pinchBaseDist = _distPunteros();
    }
  }

  void _pinchUp(PointerEvent e) {
    _punteros.remove(e.pointer);
    if (_punteros.length < 2) {
      _pinchBaseDist = null;
    }
  }

  double _distPunteros() {
    final List<Offset> p = _punteros.values.toList();
    return p.length < 2 ? 0 : (p[0] - p[1]).distance;
  }

  /// Desplazamiento vertical del gesto de cerrar (arrastrar hacia abajo): el
  /// reproductor sigue al dedo y solo se cierra si se suelta pasado el umbral;
  /// si no, vuelve a su sitio con animación.
  double _dragY = 0;
  double _dragDesde = 0;
  late final AnimationController _snap =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 220),
      )..addListener(() {
        setState(() => _dragY = _dragDesde * (1 - _snap.value));
      });

  /// Umbral (px) para cerrar al soltar; por debajo, vuelve arriba.
  static const double _umbralCierre = 120;

  @override
  void dispose() {
    _snap.dispose();
    super.dispose();
  }

  void _cerrar() => Navigator.of(context).maybePop();

  void _onVDragUpdate(DragUpdateDetails d) {
    if (_snap.isAnimating) {
      _snap.stop();
    }
    setState(() => _dragY = (_dragY + d.delta.dy).clamp(0.0, 10000.0));
  }

  void _onVDragEnd(DragEndDetails d) {
    final double v = d.primaryVelocity ?? 0;
    if (_dragY > _umbralCierre || v > 700) {
      _cerrar();
      return;
    }
    // Vuelve arriba con animación.
    _dragDesde = _dragY;
    _snap.forward(from: 0);
  }

  /// Cambia entre vistas (Portada ↔ Letra ↔ Cola) al deslizar en horizontal,
  /// sin cambiar de canción. Avanza/retrocede una vista; no da la vuelta.
  void _cambiarVista(DragEndDetails d) {
    final double v = d.primaryVelocity ?? 0;
    if (v.abs() < 200) {
      return;
    }
    final List<_View> orden = _vistas(_controles);
    final int i = orden.indexOf(_view);
    final int next = (v < 0 ? i + 1 : i - 1).clamp(0, orden.length - 1);
    if (next != i) {
      setState(() {
        _view = orden[next];
        _immersive = false;
      });
    }
  }

  /// Lo que admite el modo que suena (lo fija cada `build`).
  ControlesModo _controles = controlesDe(ModoReproduccion.normal);
  ModoReproduccion _modo = ModoReproduccion.normal;

  /// Las vistas que tienen sentido en el modo: sin letra en un flujo en vivo,
  /// sin cola en la radio ni en una actuación.
  static List<_View> _vistas(ControlesModo ctl) => <_View>[
    _View.portada,
    if (ctl.letras) _View.letra,
    if (ctl.cola) _View.cola,
  ];

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    escucharVecinas(context, ref);

    // En modo "Mi PC" el reproductor controla al PC (misma entrada, otra fuente).
    if (ref.watch(playbackTargetProvider) == PlaybackTarget.remote) {
      return const RemotePlayerView();
    }

    // Se escucha todo MENOS posición/duración: estas cambian varias veces por
    // segundo y reconstruían la pantalla entera (fondo, portada, cola) en cada
    // tick. Solo el scrubber (su propio Consumer) las sigue.
    ref.watch(
      playerControllerProvider.select(
        (PlayerState s) => (
          s.queue,
          s.index,
          s.order,
          s.playing,
          s.shuffle,
          s.repeat,
          s.karaoke,
        ),
      ),
    );
    final PlayerState player = ref.read(playerControllerProvider);
    final Pista? pista = player.current;
    // Solo lo que cambia el modo o su nombre, no la posición.
    final ({ModoReproduccion modo, String? nombre, String title, String artist})
    np = ref.watch(
      nowPlayingProvider.select(
        (NowPlaying n) => (
          modo: n.modo,
          nombre: n.modoTitulo,
          title: n.title,
          artist: n.artist,
        ),
      ),
    );
    _modo = np.modo;
    _controles = ref.read(nowPlayingProvider).controles;
    // Si el modo ya no admite la vista abierta, se vuelve a la portada.
    if (!_vistas(_controles).contains(_view)) {
      _view = _View.portada;
      _immersive = false;
    }

    if (pista == null) {
      return Scaffold(
        backgroundColor: c.bg,
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(tr('Nada en reproducción')),
          ),
        ),
      );
    }

    // En la actuación del DJ, la portada de la canción que manda ahora.
    final Pista? capitulo = _modo == ModoReproduccion.dj
        ? ref.watch(capituloDjProvider).value
        : null;
    final ImageProvider? cover = ref
        .watch(coverResolverProvider)
        .imageFor(
          capitulo?.coverPath ?? pista.coverPath,
          cacheWidth: coverCachePx(context, MediaQuery.sizeOf(context).width),
        );
    final Set<int> favoritas =
        ref.watch(favoritasIdsProvider).value ?? const <int>{};
    final bool esFav = favoritas.contains(pista.id);

    // Letra a pantalla completa: oculta cabecera, pestañas y controles.
    final bool immersive = _view == _View.letra && _immersive;

    return Scaffold(
      backgroundColor: c.bg,
      body: Stack(
        children: <Widget>[
          _Ambient(cover: cover),
          Transform.translate(
            offset: Offset(0, _dragY),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Column(
                  children: <Widget>[
                    if (!immersive) ...<Widget>[
                      _header(c, pista, np.nombre),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            for (final (_View v, String l) tab
                                in <(_View, String)>[
                                  (_View.portada, tr('Portada')),
                                  if (_controles.letras)
                                    (_View.letra, tr('Letra')),
                                  if (_controles.cola) (_View.cola, tr('Cola')),
                                ]) ...<Widget>[
                              ChipPill(
                                label: tab.$2,
                                active: _view == tab.$1,
                                onTap: () => setState(() {
                                  _view = tab.$1;
                                  _immersive = false;
                                }),
                              ),
                              const SizedBox(width: 7),
                            ],
                          ],
                        ),
                      ),
                    ],
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        // Deslizar en horizontal cambia de vista (Portada/Letra/
                        // Cola), no de canción.
                        onHorizontalDragEnd: _cambiarVista,
                        child: _central(pista, cover, player),
                      ),
                    ),
                    if (!immersive) ...<Widget>[
                      _meta(c, pista, esFav, np.title, np.artist),
                      if (_controles.progreso)
                        _scrubber(c, player)
                      else
                        _enDirecto(c),
                      const SizedBox(height: 8),
                      _controls(c, player),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Cierra el reproductor y navega a [ruta] (álbum/artista). Se captura el router
  /// antes del pop para no usar un `context` desmontado.
  void _irA(String ruta) {
    final GoRouter router = GoRouter.of(context);
    Navigator.of(context).maybePop();
    router.push(ruta);
  }

  Widget _header(NbColors c, Pista pista, String? nombreModo) {
    // Arriba, dónde (el icono del teléfono) y qué suena: «EN ESTE TELÉFONO» o
    // el modo, «DJ PRIVADO». Juntos no caben al lado de los botones. Debajo,
    // de dónde sale: el álbum, la emisora o la sesión.
    final String? etiqueta = _modo.etiqueta;
    final String origen = switch (_modo) {
      ModoReproduccion.normal => pista.albumTitulo ?? tr('Tu biblioteca'),
      // El álbum de un mashup suele llamarse como él: no se repite.
      ModoReproduccion.mashup
          when pista.albumTitulo == null || pista.albumTitulo == pista.titulo =>
        tr('Tu biblioteca'),
      ModoReproduccion.radio => nombreModo ?? tr('Radio'),
      ModoReproduccion.vivo ||
      ModoReproduccion.dj => nombreModo ?? pista.titulo,
      _ => pista.albumTitulo ?? etiqueta ?? '',
    };
    final Widget contexto = Column(
      children: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              AppIcons.phone,
              size: 12,
              color: etiqueta == null ? c.text3 : c.accent,
            ),
            const SizedBox(width: NbSpace.xs),
            Flexible(
              child: Text(
                (etiqueta ?? tr('En este teléfono')).toUpperCase(),
                // El lector de pantalla no ve el icono: oye las dos cosas.
                semanticsLabel: <String>[
                  tr('En este teléfono'),
                  ?etiqueta,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: NbFonts.ui,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.4,
                  color: etiqueta == null ? c.text3 : c.accent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        AutoFitText(
          origen,
          textAlign: TextAlign.center,
          maxLines: 2,
          minFontSize: 10.5,
          style: TextStyle(
            fontFamily: NbFonts.ui,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: c.text,
          ),
        ),
      ],
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: _onVDragUpdate,
      onVerticalDragEnd: _onVDragEnd,
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: _cerrar,
            icon: Icon(
              AppIcons.chevronDown,
              color: c.text,
              size: 26,
              semanticLabel: tr('Cerrar'),
            ),
          ),
          Expanded(
            // Tocar "Reproduciendo desde [álbum]" abre el álbum ().
            child: pista.albumId == null || _modo != ModoReproduccion.normal
                ? contexto
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _irA('/album/${pista.albumId}'),
                    child: contexto,
                  ),
          ),
          // "Reproducir en Mi PC" solo tiene sentido con un PC conectado.
          if (ref.watch(conexionPcProvider) == ConexionEstado.conectado)
            IconButton(
              onPressed: () => mostrarSelectorDestino(context, ref),
              icon: Icon(
                AppIcons.cast,
                color: c.text,
                size: 22,
                semanticLabel: tr('Reproducir en…'),
              ),
            ),
          IconButton(
            tooltip: tr('Más opciones'),
            onPressed: () =>
                mostrarMenuPista(context, ref, pista, ajustesReproductor: true),
            icon: Icon(AppIcons.moreV, color: c.text, size: 22),
          ),
        ],
      ),
    );
  }

  Widget _central(Pista pista, ImageProvider? cover, PlayerState player) {
    switch (_view) {
      case _View.portada:
        // En tablet/Chromebook la portada es mayor (aprovecha el alto disponible),
        // acotada para no desbordar pantallas estrechas en vertical.
        final double lado = (320 * context.cardScale).clamp(
          280.0,
          MediaQuery.sizeOf(context).height * 0.46,
        );
        // Arrastra la portada hacia abajo para cerrar (sigue al dedo; se cierra al
        // soltar pasado el umbral, si no vuelve arriba).
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: _onVDragUpdate,
          onVerticalDragEnd: _onVDragEnd,
          child: Center(
            child: Cover(
              image: cover,
              size: lado,
              radius: 22,
              kind: CoverKind.track,
              coverSeed: pista.id,
              animatedPlaceholder: true,
              gapless: false,
            ),
          ),
        );
      case _View.letra:
        // Pellizca con dos dedos sobre la letra para agrandarla (y entrar en modo
        // inmersivo a pantalla completa); pellizca hacia dentro para reducir y
        // salir. Sustituye al antiguo botón de pantalla completa por un gesto, en
        // continuidad con el resto de la UI. Mantener pulsada la letra también
        // alterna el modo inmersivo; un toque sobre una línea salta a ese momento.
        // Listener (no GestureDetector) para no robar el scroll vertical ni el
        // deslizamiento horizontal entre vistas: solo lee punteros para el pinch.
        return Listener(
          onPointerDown: _pinchDown,
          onPointerMove: _pinchMove,
          onPointerUp: _pinchUp,
          onPointerCancel: _pinchUp,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPress: () => setState(() => _immersive = !_immersive),
            child: _modo == ModoReproduccion.dj
                ? const _LetraDj()
                : LetraView(pistaId: pista.id),
          ),
        );
      case _View.cola:
        return _Cola(player: player);
    }
  }

  Widget _meta(
    NbColors c,
    Pista pista,
    bool esFav,
    String titulo,
    String artista,
  ) {
    // Una emisora en vivo o una actuación no son canciones del catálogo.
    final bool cancion =
        _modo != ModoReproduccion.vivo && _modo != ModoReproduccion.dj;
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              // Título completo sin recorte (auto-ajusta y, si hace falta, 2 líneas).
              AutoFitText(
                titulo,
                maxLines: 2,
                minFontSize: 16,
                style: TextStyle(
                  fontFamily: NbFonts.display,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  height: 1.12,
                  color: c.text,
                ),
              ),
              const SizedBox(height: 3),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: pista.artistaId == null || !cancion
                    ? null
                    : () => _irA('/artist/${pista.artistaId}'),
                child: Text(
                  artista,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: NbFonts.ui,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: c.text2,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        // Acciones compactas (más pequeñas que el resto de la fila).
        if (cancion) _DownloadButton(pistaId: pista.id),
        if (_controles.karaoke) _KaraokeIconButton(pistaId: pista.id),
        if (_controles.modoSeguro) const _SeguroIconButton(),
        if (cancion)
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            onPressed: () =>
                ref.read(favoritesDaoProvider).setFavorita(pista.id, !esFav),
            icon: Icon(
              esFav ? AppIcons.heartFilled : AppIcons.heart,
              color: esFav ? c.accent : c.text2,
              size: 21,
              semanticLabel: esFav
                  ? tr('Quitar de favoritas')
                  : tr('Guardar en favoritas'),
            ),
          ),
      ],
    );
  }

  Widget _scrubber(NbColors c, PlayerState _) {
    return Consumer(
      builder: (BuildContext context, WidgetRef ref, Widget? _) {
        final PlayerState player = ref.watch(playerControllerProvider);
        return _scrubberCuerpo(c, player);
      },
    );
  }

  Widget _scrubberCuerpo(NbColors c, PlayerState player) {
    final double value = _seekDrag ?? player.progress;
    return Column(
      children: <Widget>[
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            activeTrackColor: c.accent,
            inactiveTrackColor: c.line2,
            thumbColor: c.accent,
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            disabledActiveTrackColor: c.accent,
            disabledInactiveTrackColor: c.line2,
            disabledThumbColor: c.accent,
          ),
          // La radio propia es un reloj: el progreso se ve pero no se busca.
          child: Slider(
            value: value.clamp(0.0, 1.0),
            onChanged: _controles.buscar
                ? (double v) => setState(() => _seekDrag = v)
                : null,
            onChangeEnd: _controles.buscar
                ? (double v) {
                    ref.read(playerControllerProvider.notifier).buscar(v);
                    setState(() => _seekDrag = null);
                  }
                : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                formatClock(player.position.inSeconds),
                style: _timeStyle(c),
              ),
              Text(
                formatClock(player.duration.inSeconds),
                style: _timeStyle(c),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// En lugar del progreso, un flujo en vivo dice que lo es. Ocupa el alto
  /// del progreso: los controles no saltan al cambiar de modo.
  Widget _enDirecto(NbColors c) {
    return Stack(
      alignment: Alignment.center,
      children: <Widget>[
        Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: _scrubberCuerpo(c, ref.read(playerControllerProvider)),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: c.accent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: NbSpace.s),
            Text(
              tr('En directo').toUpperCase(),
              style: TextStyle(
                fontFamily: NbFonts.ui,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.6,
                color: c.text2,
              ),
            ),
          ],
        ),
      ],
    );
  }

  TextStyle _timeStyle(NbColors c) => TextStyle(
    fontFamily: NbFonts.ui,
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    color: c.text3,
  );

  Widget _controls(NbColors c, PlayerState player) {
    final PlayerController ctrl = ref.read(playerControllerProvider.notifier);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        // Lo que el modo no admite deja su hueco: el botón central no se
        // mueve al pasar de la música a la radio.
        _hueco(
          _controles.aleatorioYRepetir,
          IconButton(
            onPressed: ctrl.alternarAleatorio,
            icon: Icon(
              AppIcons.shuffle,
              color: player.shuffle ? c.accent : c.text2,
              size: 22,
              semanticLabel: player.shuffle
                  ? tr('Quitar aleatorio')
                  : tr('Aleatorio'),
            ),
          ),
        ),
        _hueco(
          _controles.saltos,
          IconButton(
            onPressed: ctrl.anterior,
            icon: Icon(
              AppIcons.prev,
              color: c.text,
              size: 32,
              semanticLabel: tr('Canción anterior'),
            ),
          ),
        ),
        Semantics(
          button: true,
          label: player.playing ? tr('Pausar') : tr('Reproducir'),
          child: GestureDetector(
            onTap: ref.read(playbackActionsProvider).togglePlay,
            child: Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                color: c.accent,
                shape: BoxShape.circle,
                boxShadow: <BoxShadow>[
                  BoxShadow(color: c.ambient, blurRadius: 30, spreadRadius: 2),
                ],
              ),
              child: Icon(
                player.playing ? AppIcons.pause : AppIcons.play,
                color: c.ink,
                size: 34,
              ),
            ),
          ),
        ),
        _hueco(
          _controles.saltos,
          IconButton(
            onPressed: ctrl.siguiente,
            icon: Icon(
              AppIcons.next,
              color: c.text,
              size: 32,
              semanticLabel: tr('Canción siguiente'),
            ),
          ),
        ),
        _hueco(
          _controles.aleatorioYRepetir,
          IconButton(
            onPressed: ctrl.cicloRepeticion,
            icon: Icon(
              player.repeat == RepeatMode.one
                  ? AppIcons.repeatOne
                  : AppIcons.repeat,
              color: player.repeat == RepeatMode.off ? c.text2 : c.accent,
              size: 22,
              semanticLabel: switch (player.repeat) {
                RepeatMode.off => tr('Repetir: no'),
                RepeatMode.one => tr('Repetir: esta canción'),
                _ => tr('Repetir: toda la cola'),
              },
            ),
          ),
        ),
      ],
    );
  }

  /// [boton] si el modo lo admite; si no, su hueco (fuera del árbol de
  /// accesibilidad y sin recibir toques).
  Widget _hueco(bool visible, Widget boton) => Visibility(
    visible: visible,
    maintainSize: true,
    maintainAnimation: true,
    maintainState: true,
    child: boton,
  );
}

/// Fondo ambiente con blur de la portada.
///
/// Se dibuja a partir de una versión **diminuta** de la portada (64 px) con
/// [ImageFiltered], en vez de un [BackdropFilter] a pantalla completa sobre la
/// imagen a resolución de pantalla: el blur de fondo se recalculaba en cada
/// frame y cada cambio de canción decodificaba otra imagen grande, que era lo
/// que trababa al pasar canciones rápido. Con [RepaintBoundary] tampoco se
/// repinta al moverse el resto de la pantalla, y cruza con un fundido.
class _Ambient extends StatelessWidget {
  const _Ambient({required this.cover});
  final ImageProvider? cover;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final ImageProvider? img = cover == null ? null : coverAmbiente(cover!);
    return Positioned.fill(
      child: RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(color: c.bg),
            if (img != null)
              ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: 40,
                  sigmaY: 40,
                  tileMode: TileMode.clamp,
                ),
                child: Image(
                  image: img,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                  frameBuilder:
                      (BuildContext ctx, Widget child, int? frame, bool sync) {
                        if (sync) {
                          return child;
                        }
                        return AnimatedOpacity(
                          opacity: frame == null ? 0 : 1,
                          duration: const Duration(milliseconds: 220),
                          child: child,
                        );
                      },
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    c.bg.withValues(alpha: 0.55),
                    c.bg.withValues(alpha: 0.85),
                    c.bg,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Botón de karaoke de tres estados, como en el PC: apagado, esta canción
/// (icono con acento) y todas (icono relleno). "Todas" usa los instrumentales
/// descargados; las demás suenan con su voz.
class _KaraokeIconButton extends ConsumerWidget {
  const _KaraokeIconButton({required this.pistaId});

  final int pistaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final EstadoModo modo = ref.watch(
      modosProvider.select((ModosState s) => s.karaoke),
    );
    final String etiqueta = switch (modo) {
      EstadoModo.desactivado => tr('Karaoke desactivado'),
      EstadoModo.cancion => tr('Karaoke en esta canción'),
      EstadoModo.persistente => tr('Karaoke en todas las canciones'),
    };
    return Semantics(
      button: true,
      toggled: modo.activo,
      label: etiqueta,
      child: IconButton(
        tooltip: etiqueta,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        onPressed: () async {
          final bool ok = await ref
              .read(modosProvider.notifier)
              .ciclarKaraoke();
          if (!ok && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(tr('Esta pista no tiene karaoke.'))),
            );
          }
        },
        icon: Icon(
          modo == EstadoModo.persistente ? AppIcons.micTodas : AppIcons.mic,
          size: 20,
          color: modo.activo ? c.accent : c.text2,
        ),
      ),
    );
  }
}

/// Botón del Modo seguro, de tres estados. Si lo que suena no se puede filtrar
/// (sin letra por palabra preparada en el PC), lo dice en su etiqueta y en color
/// de aviso: nunca suena sin filtrar sin que se vea.
class _SeguroIconButton extends ConsumerWidget {
  const _SeguroIconButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final ModosState m = ref.watch(modosProvider);
    final bool sinFiltrar =
        m.seguro.activo && m.cobertura == CoberturaSegura.sinPreparar;
    final String etiqueta = switch (m.seguro) {
      EstadoModo.desactivado => tr('Modo seguro desactivado'),
      EstadoModo.cancion => tr('Modo seguro en esta canción'),
      EstadoModo.persistente => tr('Modo seguro en todas las canciones'),
    };
    final String completa = sinFiltrar
        ? '$etiqueta. ${tr('Suena sin filtrar: su letra no está preparada en tu PC.')}'
        : etiqueta;
    return Semantics(
      button: true,
      toggled: m.seguro.activo,
      label: completa,
      child: IconButton(
        tooltip: completa,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        onPressed: () => ref.read(modosProvider.notifier).ciclarSeguro(),
        icon: Icon(
          m.seguro == EstadoModo.persistente
              ? AppIcons.escudoTodas
              : AppIcons.escudo,
          size: 20,
          color: sinFiltrar
              ? Theme.of(context).colorScheme.error
              : m.seguro.activo
              ? c.accent
              : c.text2,
        ),
      ),
    );
  }
}

/// Vista de cola: la lista de reproducción actual. Con aleatorio apagado se puede
/// **reordenar** (arrastrar) y **quitar** pistas; con aleatorio activo se muestra
/// el orden barajado real (sin reordenar, pero sí saltar/quitar). Tocar una fila
/// salta a esa pista.
class _Cola extends ConsumerWidget {
  const _Cola({required this.player});
  final PlayerState player;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final CoverResolver resolver = ref.watch(coverResolverProvider);
    final int px = coverCachePx(context, 40);
    final PlayerController ctrl = ref.read(playerControllerProvider.notifier);

    // Con aleatorio activo: orden efectivo, sin reordenar (just_audio no expone
    // reordenar la baraja). Se conserva saltar y quitar (mapeando al índice real).
    final Widget lista;
    if (player.shuffle) {
      final List<int> orden = ordenEfectivo(player.order, player.queue.length);
      lista = ListView.builder(
        padding: const EdgeInsets.only(top: 4, bottom: 12),
        itemCount: orden.length,
        itemBuilder: (BuildContext context, int i) {
          final int origIdx = orden[i];
          return _colaTile(
            context,
            ctrl,
            resolver,
            px,
            pista: player.queue[origIdx],
            actual: origIdx == player.index,
            onTap: () => ctrl.irACola(origIdx),
            onRemove: () => ctrl.quitarDeCola(origIdx),
          );
        },
      );
    } else {
      // Sin aleatorio: orden natural, reordenable por arrastre.
      lista = ReorderableListView.builder(
        padding: const EdgeInsets.only(top: 4, bottom: 12),
        buildDefaultDragHandles: false,
        itemCount: player.queue.length,
        onReorderItem: ctrl.moverEnCola,
        itemBuilder: (BuildContext context, int i) {
          return _colaTile(
            context,
            ctrl,
            resolver,
            px,
            key: ValueKey<int>(i),
            pista: player.queue[i],
            actual: i == player.index,
            onTap: () => ctrl.irACola(i),
            onRemove: () => ctrl.quitarDeCola(i),
            dragIndex: i,
          );
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 4, 0),
          child: Row(
            children: <Widget>[
              Text(
                tr('EN COLA'),
                style: TextStyle(
                  fontFamily: NbFonts.ui,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: c.text3,
                ),
              ),
              const Spacer(),
              if (player.queue.length > 1)
                TextButton(
                  onPressed: ctrl.limpiarCola,
                  child: Text(
                    tr('Borrar cola'),
                    style: TextStyle(
                      fontFamily: NbFonts.ui,
                      fontWeight: FontWeight.w600,
                      color: c.text2,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(child: lista),
      ],
    );
  }

  /// Fila de cola reutilizable. Si [dragIndex] no es null, muestra el asa de
  /// arrastre. La pista en curso no se puede quitar (se marca con el icono de
  /// volumen).
  Widget _colaTile(
    BuildContext context,
    PlayerController ctrl,
    CoverResolver resolver,
    int px, {
    Key? key,
    required Pista pista,
    required bool actual,
    required VoidCallback onTap,
    required VoidCallback onRemove,
    int? dragIndex,
  }) {
    final NbColors c = context.nb;
    return ListTile(
      key: key,
      dense: true,
      onTap: onTap,
      leading: Cover(
        image: resolver.imageFor(pista.coverPath, cacheWidth: px),
        size: 40,
        radius: 8,
        shadow: false,
        kind: CoverKind.track,
        coverSeed: pista.id,
      ),
      title: Text(
        pista.titulo,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: NbFonts.ui,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: actual ? c.accent : c.text,
        ),
      ),
      subtitle: Text(
        artistaVisible(pista.artistaNombre),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontFamily: NbFonts.ui, fontSize: 12, color: c.text2),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (actual)
            Icon(AppIcons.volume, color: c.accent, size: 18)
          else
            IconButton(
              tooltip: tr('Quitar de la cola'),
              visualDensity: VisualDensity.compact,
              onPressed: onRemove,
              icon: Icon(AppIcons.close, size: 18, color: c.text3),
            ),
          if (dragIndex != null)
            ReorderableDragStartListener(
              index: dragIndex,
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(AppIcons.dragHandle, size: 20, color: c.text3),
              ),
            ),
        ],
      ),
    );
  }
}

/// Botón de descarga en caliente del reproductor: permite guardar la pista que
/// suena en streaming. Refleja el estado (descargando/descargada) y solo aparece
/// cuando hay un PC emparejado o la pista ya está descarga (gestionable).
class _DownloadButton extends ConsumerWidget {
  const _DownloadButton({required this.pistaId});

  final int pistaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final DescargaAudio? d = ref.watch(descargaEstadoProvider(pistaId)).value;
    final String? estado = d?.estado;

    const BoxConstraints compact = BoxConstraints(minWidth: 40, minHeight: 40);
    if (estado == DownloadEstado.done) {
      return IconButton(
        tooltip: tr('Descargada · quitar'),
        visualDensity: VisualDensity.compact,
        constraints: compact,
        onPressed: () =>
            ref.read(downloadQueueProvider.notifier).eliminar(pistaId),
        icon: Icon(AppIcons.downloadDone, color: c.accent, size: 20),
      );
    }
    if (estado == DownloadEstado.downloading ||
        estado == DownloadEstado.pending) {
      return Padding(
        padding: const EdgeInsets.all(11),
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
        ),
      );
    }
    // Sin descarga: solo ofrecer descargar si hay PC emparejado.
    if (ref.watch(remoteMediaProvider) == null) {
      return const SizedBox.shrink();
    }
    return IconButton(
      tooltip: tr('Descargar'),
      visualDensity: VisualDensity.compact,
      constraints: compact,
      // El audio se baja en streaming desde el PC: sin PC/conexión se avisa en
      // vez de encolar en silencio (criterio unificado con el resto de la app).
      onPressed: () => encolarConAviso(
        context,
        ref,
        () => ref.read(downloadQueueProvider.notifier).encolarPista(pistaId),
      ),
      icon: Icon(AppIcons.download, color: c.text2, size: 20),
    );
  }
}

/// La letra de la canción que manda en la actuación del DJ, en el reloj de la
/// actuación: cambia sola con cada mezcla.
class _LetraDj extends ConsumerWidget {
  const _LetraDj();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(playerControllerProvider.select((PlayerState s) => s.capituloDj));
    final CapituloDj? capitulo = ref
        .read(playerControllerProvider.notifier)
        .capituloActual;
    return capitulo == null
        ? const SizedBox.shrink()
        : LetraView(pistaId: capitulo.pistaId, capitulo: capitulo);
  }
}
