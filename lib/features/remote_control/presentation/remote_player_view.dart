import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../../../shared/theme/nb_estilo.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/utils/duration_format.dart';
import '../../../shared/theme/nb_colors.dart';
import '../../../shared/theme/nb_theme.dart';
import '../../../shared/widgets/app_icons.dart';
import '../../../shared/widgets/cover.dart';
import '../../library/application/library_providers.dart';
import '../../lyrics/presentation/letra_view.dart';
import '../../offline/application/image_resolver.dart';
import '../application/remote_controller.dart';
import '../data/remote_dtos.dart';
import '../../player/application/playback.dart';
import '../../player/domain/modo_reproduccion.dart';
import '../../../shared/theme/nb_tokens.dart';
import 'destination_sheet.dart';
import '../../../core/i18n/i18n.dart';

/// Reproductor en modo "Mi PC": refleja el estado del PC y envía comandos.
class RemotePlayerView extends ConsumerWidget {
  const RemotePlayerView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final RemoteState s = ref.watch(remoteControllerProvider);
    final RemoteController ctrl = ref.read(remoteControllerProvider.notifier);
    final RemotePistaDto? p = s.pista;
    // En sesión de DJ Privado el PC tiene el control global: el móvil solo informa,
    // los comandos quedan bloqueados hasta que la sesión termine.
    final bool dj = s.estado.djActivo;
    // Qué suena en el PC: cada modo enseña solo lo que admite, como su barra.
    final NowPlaying np = ref.watch(nowPlayingProvider);
    final ControlesModo ctl = np.controles;
    final ImageProvider? cover = ref
        .watch(coverResolverProvider)
        .imageFor(p?.coverUrl, cacheWidth: coverCachePx(context, 300));

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(
            children: <Widget>[
              _header(context, ref, c, s, np),
              if (dj) _djBanner(context, c),
              const Spacer(),
              Cover(
                image: cover,
                size: 300,
                radius: 22,
                gapless: false,
                overlay: cover == null
                    ? Center(
                        // Sin portada (en vivo, a ciegas), el icono de lo
                        // que suena.
                        child: Icon(
                          np.modo == ModoReproduccion.normal
                              ? AppIcons.cast
                              : np.modo.icono,
                          size: 64,
                          color: c.text3,
                        ),
                      )
                    : null,
              ),
              const Spacer(),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          np.title.isNotEmpty
                              ? np.title
                              : tr('Nada sonando en el PC'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: NbFonts.display,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: c.text,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          np.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: NbFonts.ui,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: c.text2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Me gusta de la pista del PC (misma biblioteca, mismas ids):
                  // favorito local que se sube al PC en la siguiente sync.
                  if (p != null &&
                      p.id > 0 &&
                      np.modo != ModoReproduccion.ciego)
                    _FavoritoRemoto(pistaId: p.id),
                ],
              ),
              // Los controles de transporte se bloquean durante DJ Privado.
              IgnorePointer(
                ignoring: dj,
                child: Opacity(
                  opacity: dj ? 0.4 : 1,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      // Sin progreso (en vivo), su hueco: los controles no
                      // saltan al cambiar de modo.
                      Visibility(
                        visible: ctl.progreso,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: IgnorePointer(
                          ignoring: !ctl.buscar,
                          child: _RemoteScrubber(state: s, ctrl: ctrl),
                        ),
                      ),
                      const SizedBox(height: 4),
                      _controls(context, c, s, ctrl, ctl),
                      const SizedBox(height: 8),
                      _RemoteVolume(state: s, ctrl: ctrl),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              // Wrap con padding compacto: caben en una línea en un teléfono
              // normal y, si es muy estrecho, bajan de línea en vez de desbordar.
              TextButtonTheme(
                data: TextButtonThemeData(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    if (ctl.karaoke)
                      Builder(
                        builder: (BuildContext context) {
                          // Habilitado solo si el PC tiene una pista con instrumental
                          // listo. Sin karaoke ⇒ botón atenuado y no cliqueable (el
                          // PC ignoraría el toggle de todas formas).
                          final bool karaokeOk =
                              p != null && s.estado.karaokeDisponible;
                          final Color karaokeColor = !karaokeOk
                              ? c.text3
                              : (s.estado.karaokeActivo ? c.accent : c.text2);
                          return IgnorePointer(
                            ignoring: dj,
                            child: Opacity(
                              opacity: dj ? 0.4 : 1,
                              child: TextButton.icon(
                                onPressed: karaokeOk
                                    ? ctrl.alternarKaraoke
                                    : null,
                                icon: Icon(
                                  AppIcons.mic,
                                  size: 18,
                                  color: karaokeColor,
                                ),
                                label: Text(
                                  tr('Karaoke'),
                                  style: TextStyle(
                                    fontFamily: NbFonts.ui,
                                    fontWeight: FontWeight.w600,
                                    color: karaokeColor,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    if (ctl.letras && p != null && p.id > 0)
                      TextButton.icon(
                        onPressed: () => _mostrarLetra(context, p.id),
                        icon: Icon(AppIcons.lyrics, size: 18, color: c.text2),
                        label: Text(
                          tr('Letra'),
                          style: TextStyle(
                            fontFamily: NbFonts.ui,
                            fontWeight: FontWeight.w600,
                            color: c.text2,
                          ),
                        ),
                      ),
                    if (ctl.cola)
                      TextButton.icon(
                        onPressed: () {
                          ctrl.pedirCola();
                          _mostrarCola(context, ref, dj);
                        },
                        icon: Icon(AppIcons.queue, size: 18, color: c.text2),
                        label: Text(
                          tr('Cola del PC'),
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
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(
    BuildContext context,
    WidgetRef ref,
    NbColors c,
    RemoteState s,
    NowPlaying np,
  ) {
    final String estadoConn = switch (s.connection) {
      RemoteConnection.connected => tr('MI PC'),
      RemoteConnection.connecting => tr('CONECTANDO…'),
      RemoteConnection.error => tr('SIN CONEXIÓN'),
      RemoteConnection.disconnected => tr('DESCONECTADO'),
    };
    // Arriba, qué suena («RADIO · 98.5 · ROCK»); debajo, dónde.
    final String? etiqueta = np.modo.etiqueta;
    final String arriba = etiqueta == null
        ? tr('REPRODUCIENDO EN')
        : <String>[
            etiqueta,
            if (np.modoTitulo case final String n
                when n.isNotEmpty && n != np.title && n != np.artist)
              n,
          ].join(' · ').toUpperCase();
    return Row(
      children: <Widget>[
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: Icon(
            AppIcons.chevronDown,
            color: c.text,
            size: 26,
            semanticLabel: tr('Cerrar'),
          ),
        ),
        Expanded(
          child: Column(
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (etiqueta != null) ...<Widget>[
                    Icon(np.modo.icono, size: 12, color: c.accent),
                    const SizedBox(width: NbSpace.xs),
                  ],
                  Flexible(
                    child: Text(
                      arriba,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: NbFonts.ui,
                        fontSize: 10.5,
                        fontWeight: etiqueta == null
                            ? FontWeight.w600
                            : FontWeight.w700,
                        letterSpacing: 1.4,
                        color: etiqueta == null ? c.text3 : c.accent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    AppIcons.laptop,
                    size: 13,
                    color: s.conectado ? c.accent : c.text2,
                  ),
                  const SizedBox(width: NbSpace.xs),
                  Text(
                    estadoConn,
                    style: TextStyle(
                      fontFamily: NbFonts.ui,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: s.conectado ? c.accent : c.text2,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: () => mostrarSelectorDestino(context, ref),
          icon: Icon(
            AppIcons.cast,
            color: c.accent,
            size: 24,
            semanticLabel: tr('Reproducir en…'),
          ),
        ),
      ],
    );
  }

  Widget _djBanner(BuildContext context, NbColors c) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(context.estilo.radioFila),
        border: Border.all(color: c.accent.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: <Widget>[
          Icon(AppIcons.mic, size: 18, color: c.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tr(
                'DJ Privado en sesión — el PC tiene el control. Volverá al terminar la sesión.',
              ),
              style: TextStyle(
                fontFamily: NbFonts.ui,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: c.text,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(
    BuildContext context,
    NbColors c,
    RemoteState s,
    RemoteController ctrl,
    ControlesModo ctl,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        _hueco(
          ctl.aleatorioYRepetir,
          IconButton(
            onPressed: () => ctrl.setAleatorio(!s.estado.aleatorio),
            icon: Icon(
              AppIcons.shuffle,
              color: s.estado.aleatorio ? c.accent : c.text2,
              size: 22,
              semanticLabel: s.estado.aleatorio
                  ? tr('Quitar aleatorio')
                  : tr('Aleatorio'),
            ),
          ),
        ),
        _hueco(
          ctl.saltos,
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
        Consumer(
          builder: (BuildContext context, WidgetRef ref, Widget? boton) =>
              GestureDetector(
                // Reanudar la radio propia vuelve al directo, como en el PC.
                onTap: ref.read(playbackActionsProvider).togglePlay,
                child: boton,
              ),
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
              s.estado.reproduciendo ? AppIcons.pause : AppIcons.play,
              color: c.ink,
              size: 34,
              semanticLabel: s.estado.reproduciendo
                  ? tr('Pausar')
                  : tr('Reproducir'),
            ),
          ),
        ),
        _hueco(
          ctl.saltos,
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
          ctl.aleatorioYRepetir,
          IconButton(
            onPressed: ctrl.cicloRepeticion,
            icon: Icon(
              s.estado.modoRepeticion == ModoRepeticionPc.uno
                  ? AppIcons.repeatOne
                  : AppIcons.repeat,
              color: s.estado.modoRepeticion == ModoRepeticionPc.ninguno
                  ? c.text2
                  : c.accent,
              size: 22,
              semanticLabel: switch (s.estado.modoRepeticion) {
                ModoRepeticionPc.ninguno => tr('Repetir: no'),
                ModoRepeticionPc.uno => tr('Repetir: esta canción'),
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

  /// Letra sincronizada con la posición del PC (misma vista que en local).
  void _mostrarLetra(BuildContext context, int pistaId) {
    final NbColors c = context.nb;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.bg2,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height * 0.75,
        child: SafeArea(child: LetraView(pistaId: pistaId, remota: true)),
      ),
    );
  }

  void _mostrarCola(BuildContext context, WidgetRef ref, bool dj) {
    final NbColors c = context.nb;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.bg2,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return Consumer(
          builder: (BuildContext ctx, WidgetRef r, _) {
            final RemoteState s = r.watch(remoteControllerProvider);
            final RemoteController ctrl = r.read(
              remoteControllerProvider.notifier,
            );
            return SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // Cabecera: "Cola del PC" + vaciar (bloqueado en DJ).
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            tr('Cola del PC'),
                            style: TextStyle(
                              fontFamily: NbFonts.display,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: c.text,
                            ),
                          ),
                        ),
                        if (s.cola.length > 1 && !dj)
                          TextButton.icon(
                            onPressed: ctrl.vaciarCola,
                            icon: Icon(
                              AppIcons.trash,
                              size: 16,
                              color: c.text2,
                            ),
                            label: Text(
                              tr('Vaciar'),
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
                  if (s.cola.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        tr('Cola vacía o no disponible.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: NbFonts.ui,
                          color: c.text3,
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: ReorderableListView.builder(
                        shrinkWrap: true,
                        buildDefaultDragHandles: !dj,
                        itemCount: s.cola.length,
                        // `onReorderItem` ya entrega el índice destino ajustado.
                        onReorderItem: (int oldIndex, int newIndex) {
                          if (!dj && newIndex != oldIndex) {
                            ctrl.moverEnCola(oldIndex, newIndex);
                          }
                        },
                        itemBuilder: (BuildContext ctx, int i) {
                          final RemotePistaDto it = s.cola[i];
                          final bool actual = i == s.estado.indiceCola;
                          return ListTile(
                            key: ValueKey<int>(
                              it.id != 0
                                  ? it.id
                                  : i.hashCode ^ it.titulo.hashCode,
                            ),
                            dense: true,
                            onTap: dj ? null : () => ctrl.reproducirIndice(i),
                            title: Text(
                              it.titulo,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: NbFonts.ui,
                                fontWeight: FontWeight.w600,
                                color: actual ? c.accent : c.text,
                              ),
                            ),
                            subtitle: Text(
                              it.artista,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: NbFonts.ui,
                                color: c.text2,
                              ),
                            ),
                            // No se quita la pista en curso (igual que en local).
                            trailing: (actual || dj)
                                ? null
                                : IconButton(
                                    icon: Icon(
                                      AppIcons.close,
                                      size: 18,
                                      color: c.text3,
                                      semanticLabel: tr('Quitar de la cola'),
                                    ),
                                    onPressed: () => ctrl.quitarDeCola(i),
                                  ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

TextStyle _estiloTiempo(NbColors c) => TextStyle(
  fontFamily: NbFonts.ui,
  fontSize: 11.5,
  fontWeight: FontWeight.w500,
  color: c.text3,
);

/// Slider deslizable de verdad para el reproductor remoto: el pulgar sigue al
/// dedo mientras se arrastra (estado local), aplica el cambio EN VIVO al PC
/// (acotado por [intervaloVivo], como deslizar nativamente en el PC) y el valor
/// definitivo al soltar. Mientras se arrastra ignora el valor que publica el PC;
/// al soltar mantiene la posición elegida hasta que el PC la refleje (evita el
/// "salto atrás" con el último frame viejo en vuelo) o venza un tiempo de gracia.
class _LiveSlider extends StatefulWidget {
  const _LiveSlider({
    required this.value,
    required this.onLive,
    required this.onChangeEnd,
    required this.builder,
    this.activeColor,
    this.inactiveColor,
    this.intervaloVivo = const Duration(milliseconds: 90),
  });

  /// Valor autoritativo que publica el PC (0..1).
  final double value;

  /// Aplica el cambio en vivo mientras se arrastra (acotado por [intervaloVivo]).
  final ValueChanged<double> onLive;

  /// Aplica el valor definitivo al soltar.
  final ValueChanged<double> onChangeEnd;

  /// Construye la UI alrededor del [slider] usando el valor mostrado (0..1), para
  /// reflejar en vivo etiquetas (tiempo, porcentaje) durante el arrastre.
  final Widget Function(BuildContext context, double mostrado, Widget slider)
  builder;

  final Color? activeColor;
  final Color? inactiveColor;
  final Duration intervaloVivo;

  @override
  State<_LiveSlider> createState() => _LiveSliderState();
}

class _LiveSliderState extends State<_LiveSlider> {
  double? _arrastre; // valor mostrado mientras se arrastra (null = sigue al PC)
  bool _arrastrando = false;
  bool _esperandoEco = false; // soltado: mantener override hasta que el PC eco
  DateTime _ultimoVivo = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _graciaEco;

  @override
  void didUpdateWidget(_LiveSlider old) {
    super.didUpdateWidget(old);
    // Tras soltar, suelta el override SOLO cuando el PC se acerca al valor
    // elegido (la búsqueda/volumen ya llegó): así no se salta a un frame viejo
    // aún en vuelo. La gracia (timer) cubre el caso de que el PC no lo confirme.
    if (!_arrastrando &&
        _esperandoEco &&
        widget.value != old.value &&
        (_arrastre == null || (widget.value - _arrastre!).abs() <= 0.04)) {
      _soltarEco();
    }
  }

  void _soltarEco() {
    _graciaEco?.cancel();
    _graciaEco = null;
    if (!mounted) {
      _arrastre = null;
      _esperandoEco = false;
      return;
    }
    setState(() {
      _arrastre = null;
      _esperandoEco = false;
    });
  }

  @override
  void dispose() {
    _graciaEco?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double mostrado = (_arrastre ?? widget.value).clamp(0.0, 1.0);
    final Widget slider = Slider(
      value: mostrado,
      activeColor: widget.activeColor,
      inactiveColor: widget.inactiveColor,
      onChangeStart: (_) {
        _arrastrando = true;
        _esperandoEco = false;
        _graciaEco?.cancel();
      },
      onChanged: (double v) {
        setState(() => _arrastre = v);
        final DateTime ahora = DateTime.now();
        if (ahora.difference(_ultimoVivo) >= widget.intervaloVivo) {
          _ultimoVivo = ahora;
          widget.onLive(v);
        }
      },
      onChangeEnd: (double v) {
        _arrastrando = false;
        widget.onChangeEnd(v);
        // Mantén la posición elegida hasta que el PC la refleje (evita el salto
        // atrás); suéltala igual tras la gracia por si el PC no la confirma.
        setState(() {
          _arrastre = v;
          _esperandoEco = true;
        });
        _graciaEco?.cancel();
        _graciaEco = Timer(const Duration(seconds: 2), _soltarEco);
      },
    );
    return widget.builder(context, mostrado, slider);
  }
}

/// Barra de reproducción del PC: deslizable de verdad (el tiempo sigue al dedo) y
/// busca en vivo en el PC mientras se arrastra.
class _RemoteScrubber extends StatelessWidget {
  const _RemoteScrubber({required this.state, required this.ctrl});
  final RemoteState state;
  final RemoteController ctrl;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final double dur = state.estado.pista?.duracionSeg ?? 0;
    return _LiveSlider(
      value: state.progress,
      // Acotado a ~180 ms para que la búsqueda en vivo no sature al PC.
      intervaloVivo: const Duration(milliseconds: 180),
      onLive: (double p) {
        if (dur > 0) {
          ctrl.buscarProgreso(p);
        }
      },
      onChangeEnd: (double p) {
        if (dur > 0) {
          ctrl.buscarProgreso(p);
        }
      },
      builder: (BuildContext context, double mostrado, Widget slider) {
        return Column(
          children: <Widget>[
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                activeTrackColor: c.accent,
                inactiveTrackColor: c.line2,
                thumbColor: c.accent,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
              ),
              child: slider,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(formatClock(dur * mostrado), style: _estiloTiempo(c)),
                  Text(formatClock(dur), style: _estiloTiempo(c)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Volumen del PC: deslizable de verdad y aplicado en vivo mientras se arrastra
/// (como mover el deslizador directamente en el PC).
class _RemoteVolume extends StatelessWidget {
  const _RemoteVolume({required this.state, required this.ctrl});
  final RemoteState state;
  final RemoteController ctrl;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return _LiveSlider(
      value: (state.estado.volumen / 100).clamp(0.0, 1.0),
      activeColor: c.accent,
      inactiveColor: c.line2,
      onLive: (double v) => ctrl.setVolumen((v * 100).round()),
      onChangeEnd: (double v) => ctrl.setVolumen((v * 100).round()),
      builder: (BuildContext context, double mostrado, Widget slider) {
        return Row(
          children: <Widget>[
            Icon(AppIcons.volume, size: 18, color: c.text2),
            Expanded(child: slider),
            SizedBox(
              width: 30,
              child: Text(
                '${(mostrado * 100).round()}',
                textAlign: TextAlign.end,
                style: _estiloTiempo(c),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _FavoritoRemoto extends ConsumerWidget {
  const _FavoritoRemoto({required this.pistaId});

  final int pistaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final bool esFav = ref.watch(
      favoritasIdsProvider.select(
        (AsyncValue<Set<int>> v) => v.value?.contains(pistaId) ?? false,
      ),
    );
    return IconButton(
      tooltip: esFav ? tr('Quitar de favoritos') : tr('Añadir a favoritos'),
      onPressed: () =>
          ref.read(favoritesDaoProvider).setFavorita(pistaId, !esFav),
      icon: Icon(
        esFav ? AppIcons.heartFilled : AppIcons.heart,
        color: esFav ? c.accent : c.text2,
        size: 24,
      ),
    );
  }
}
