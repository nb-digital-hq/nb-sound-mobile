import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/theme/nb_colors.dart';
import '../../../shared/theme/nb_tokens.dart';
import '../../../shared/theme/nb_theme.dart';
import '../../../shared/util/responsive.dart';
import '../../player/application/player_controller.dart';
import '../../remote_control/application/remote_controller.dart';
import '../../../core/di/providers.dart';
import '../../../data/db/database.dart';
import '../application/lyrics_providers.dart';
import '../application/modo_letra.dart';
import '../application/modos.dart';
import 'letra_modos_view.dart';
import '../data/lyrics_models.dart';
import '../../player/application/actuacion.dart';
import '../data/lyrics_repository.dart';
import '../../../core/i18n/i18n.dart';

/// Vista de letra: consume `/lyrics` (cache-first) y muestra la letra
/// sincronizada con la línea activa resaltada y auto-scroll; cae a texto plano,
/// y a estados claros cuando no hay letra o no hay PC. Incluye el toggle Karaoke.
class LetraView extends ConsumerWidget {
  const LetraView({
    super.key,
    required this.pistaId,
    this.remota = false,
    this.capitulo,
  });

  final int pistaId;

  /// True en Connect ("Mi PC"): sincroniza con la posición que publica el PC y
  /// tocar una línea salta en el PC.
  final bool remota;

  /// La canción dentro de la actuación del DJ que suena: su letra se sigue en el
  /// reloj de la actuación.
  final CapituloDj? capitulo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final AsyncValue<ResultadoLetra> lyricsAsync = ref.watch(
      lyricsProvider(pistaId),
    );
    // `skipLoadingOnReload`: cuando el provider se re-evalúa (p. ej. al
    // conectar/desconectar el PC) se sigue mostrando la letra ya cargada en vez
    // de pasar por el spinner. Ese paso por "cargando" destruía la lista y la
    // recreaba arriba del todo: la letra "subía al inicio de la nada" y solo
    // volvía a bajar con el siguiente cambio de línea.
    return lyricsAsync.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => Center(child: CircularProgressIndicator(color: c.accent)),
      // Una cancelación por cambio de canción no llega aquí (la vista ya es
      // otra); cualquier otro fallo inesperado termina en un estado claro.
      error: (Object _, StackTrace _) =>
          _reintentable(ref, c, tr('No se pudo cargar la letra.')),
      data: (ResultadoLetra r) {
        final Lyrics? lyrics = r.lyrics;
        switch (r.estado) {
          case EstadoLetra.sincronizada when capitulo?.mapa.isEmpty ?? false:
            return _message(
              c,
              tr('Sincroniza con tu PC para seguir la letra en esta sesión.'),
            );
          case EstadoLetra.sincronizada:
            // Una lista por pista: al cambiar de canción empieza de cero, pero
            // para la misma pista el estado (scroll) sobrevive a las recargas.
            return LetraSincronizada(
              key: ValueKey<int>(pistaId),
              lyrics: capitulo == null
                  ? lyrics!
                  : lyrics!.conReloj(capitulo!.enActuacion),
              remota: remota,
            );
          case EstadoLetra.desconocida:
            return _message(
              c,
              tr('Conéctate a tu PC para ver la letra de esta pista.'),
            );
          case EstadoLetra.errorRed:
            return _reintentable(
              ref,
              c,
              tr('No se pudo consultar la letra en tu PC. Revisa la conexión.'),
            );
          case EstadoLetra.invalida:
            return _reintentable(
              ref,
              c,
              tr('Tu PC devolvió una letra que no se puede leer.'),
            );
          // Solo se muestra la letra sincronizada (con auto-scroll). La letra
          // plana se descarga y conserva en disco, pero no se muestra: igual
          // que el PC, sin marcas de tiempo no hay experiencia de karaoke.
          case EstadoLetra.instrumental:
            return _message(
              c,
              tr('Esta canción es instrumental: no tiene letra.'),
            );
          case EstadoLetra.plana:
            return _message(
              c,
              tr('Esta canción tiene letra, pero sin sincronizar.'),
            );
          case EstadoLetra.inexistente:
            final bool verificada =
                ref.watch(_verificadaProvider(pistaId)).value ?? true;
            return _message(
              c,
              verificada
                  ? tr('¡Lo sentimos! No encontramos la letra de esta canción.')
                  : tr(
                      'Esta canción está sin verificar en tu PC y no tiene letra comprobada.',
                    ),
            );
        }
      },
    );
  }

  /// Un mensaje con "Reintentar": solo para lo que es temporal. Reintentar es
  /// una acción de la persona, no un bucle.
  Widget _reintentable(WidgetRef ref, NbColors c, String text) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        _message(c, text),
        TextButton(
          onPressed: () => ref.invalidate(lyricsProvider(pistaId)),
          child: Text(tr('Reintentar')),
        ),
      ],
    );
  }

  Widget _message(NbColors c, String text) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: NbFonts.display,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            height: 1.5,
            color: c.text2,
          ),
        ),
      ),
    );
  }
}

/// Si la pista está verificada en el PC (las de la música local, sí).
final _verificadaProvider = FutureProvider.autoDispose.family<bool, int>((
  Ref ref,
  int pistaId,
) async {
  final Pista? p = await ref
      .watch(databaseProvider)
      .catalogDao
      .getPista(pistaId);
  return p?.verificada ?? true;
});

/// Lista de la letra sincronizada: resalta la línea activa y la mantiene
/// centrada. Solo se reconstruye cuando **cambia la línea activa** (no en cada
/// tick de posición).
class LetraSincronizada extends ConsumerStatefulWidget {
  const LetraSincronizada({
    super.key,
    required this.lyrics,
    this.remota = false,
  });

  final Lyrics lyrics;
  final bool remota;

  @override
  ConsumerState<LetraSincronizada> createState() => _LetraSincronizadaState();
}

class _LetraSincronizadaState extends ConsumerState<LetraSincronizada> {
  static const EdgeInsets _padding = EdgeInsets.symmetric(
    vertical: 24,
    horizontal: 8,
  );

  /// Se crea en el primer build, ya colocado sobre la línea activa (sin animar
  /// desde arriba cada vez que se abre la letra).
  ScrollController? _scroll;
  int _lastActive = -1;
  double _lastViewport = -1;
  double _itemExtent = 58;
  double _lastExtent = 58;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  /// Offset que centra la línea [index] en un viewport de alto [viewport].
  double _offsetPara(int index, double viewport) {
    final double total =
        widget.lyrics.synced.length * _itemExtent + _padding.vertical;
    final double max = math.max(0, total - viewport);
    final double target =
        (index * _itemExtent) - (viewport / 2) + (_itemExtent / 2);
    return target.clamp(0.0, max);
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final Lyrics lyrics = widget.lyrics;
    final int active = widget.remota
        ? ref.watch(
            remoteControllerProvider.select(
              (RemoteState s) => lyrics.activeIndex(
                Duration(milliseconds: (s.estado.posicionSeg * 1000).round()),
              ),
            ),
          )
        : ref.watch(
            playerControllerProvider.select(
              (PlayerState s) => lyrics.activeIndex(s.position),
            ),
          );
    // Escala de letra por tamaño de pantalla (en grande, mucho mayor).
    final double escala = switch (context.bp) {
      Bp.compact => 1.0,
      Bp.medium => 1.5,
      Bp.expanded => 2.0,
    };
    final ModoLetra modo = ref.watch(modoLetraProvider);
    final bool enfasis = modo == ModoLetra.enfasis;
    // Énfasis, como en el PC: cada verso tiene sitio para la línea activa
    // enorme; el resto se encoge y casi desaparece (cambia escala y opacidad,
    // nunca el alto: la lista no se recoloca a cada verso).
    _itemExtent = 58 * escala * (enfasis ? 1.9 : 1);
    final int? tapar = widget.remota
        ? null
        : ref.watch(
            modosProvider.select(
              (ModosState m) => m.seguro.activo ? m.categorias : null,
            ),
          );

    // Bilingüe sin nada que poner debajo se ve como el clásico, con un aviso.
    final bool bilingue = modo == ModoLetra.bilingue && lyrics.bilingue;
    if (modo != ModoLetra.clasico &&
        modo != ModoLetra.enfasis &&
        modo != ModoLetra.bilingue) {
      return Stack(
        children: <Widget>[
          Positioned.fill(
            child: LetraEnfocada(
              key: ValueKey<ModoLetra>(modo),
              lyrics: lyrics,
              modo: modo,
              remota: widget.remota,
            ),
          ),
          const Positioned(top: 0, right: 0, child: BotonesLetra()),
        ],
      );
    }
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: _lista(c, lyrics, active, escala, tapar, enfasis, bilingue),
        ),
        if (modo == ModoLetra.bilingue && !lyrics.bilingue)
          Positioned(
            top: 0,
            left: NbSpace.s,
            right: 96,
            child: Text(
              tr(
                'Esta letra aún no tiene traducción. Tradúcela en NB Sound de tu PC y sincroniza.',
              ),
              maxLines: 2,
              style: TextStyle(
                fontFamily: NbFonts.ui,
                fontSize: 12,
                height: 1.35,
                color: c.text3,
              ),
            ),
          ),
        const Positioned(top: 0, right: 0, child: BotonesLetra()),
      ],
    );
  }

  Widget _lista(
    NbColors c,
    Lyrics lyrics,
    int active,
    double escala,
    int? tapar,
    bool enfasis,
    bool bilingue,
  ) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double viewport = constraints.maxHeight;
        final ScrollController scroll = _scroll ??= ScrollController(
          initialScrollOffset: active < 0 ? 0 : _offsetPara(active, viewport),
        );
        if (_lastActive == -1 && _lastViewport < 0) {
          // Primer build: la lista ya nace en su sitio.
          _lastActive = active;
          _lastViewport = viewport;
          _lastExtent = _itemExtent;
        } else if (viewport != _lastViewport || _itemExtent != _lastExtent) {
          // Cambió el alto (pantalla completa, giro) o el modo (Énfasis da
          // más sitio a cada verso): recoloca sin animar.
          _lastViewport = viewport;
          _lastExtent = _itemExtent;
          _lastActive = active;
          _trasElFrame(() => _irA(active, animar: false));
        } else if (active != _lastActive) {
          _lastActive = active;
          _trasElFrame(() => _irA(active, animar: true));
        }
        final double anchoLinea = math.max(
          0,
          constraints.maxWidth - _padding.horizontal - 12,
        );
        return ListView.builder(
          controller: scroll,
          itemExtent: _itemExtent,
          padding: _padding,
          itemCount: lyrics.synced.length,
          itemBuilder: (BuildContext context, int i) {
            final LyricsLine linea = lyrics.synced[i];
            final double alto = bilingue ? _itemExtent * 0.62 : _itemExtent - 4;
            Widget conSegunda(Widget principal) => !bilingue
                ? principal
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      principal,
                      // Como en el PC: la traducción (o la pronunciación)
                      // debajo, en el color secundario y sin cursiva.
                      if (linea.segunda.isNotEmpty)
                        Text(
                          linea.segunda,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: NbFonts.ui,
                            fontSize: 14 * escala,
                            fontWeight: FontWeight.w500,
                            color: c.text2,
                          ),
                        ),
                    ],
                  );
            // Énfasis: la activa a 1,45× y el resto a 0,7× y casi
            // transparente; los versos ya cantados, algo más tenues.
            final bool viva = i == active;
            final double escalaLinea = enfasis && viva ? escala * 1.45 : escala;
            Widget atenuar(Widget w) {
              final double opacidad = enfasis
                  ? (viva ? 1 : 0.3)
                  : (i < active ? 0.55 : 1);
              final Duration d = NbMotion.of(context, NbMotion.standard);
              return AnimatedOpacity(
                opacity: opacidad,
                duration: d,
                curve: NbMotion.ease,
                child: AnimatedScale(
                  scale: enfasis && !viva ? 0.7 : 1,
                  duration: d,
                  curve: NbMotion.ease,
                  child: w,
                ),
              );
            }

            final List<PalabraTiempo>? palabras = lyrics.palabras?[i];
            if (palabras != null) {
              // Por palabra la unidad es la palabra: la línea no se toca entera.
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Center(
                  child: atenuar(
                    conSegunda(
                      LineaPorPalabras(
                        lyrics: lyrics,
                        indice: i,
                        palabras: palabras,
                        activa: viva,
                        remota: widget.remota,
                        escala: escalaLinea,
                        maxWidth: anchoLinea,
                        maxHeight: alto,
                      ),
                    ),
                  ),
                ),
              );
            }
            final List<PalabraTiempo>? tapables =
                lyrics.tapables != null && i < lyrics.tapables!.length
                ? lyrics.tapables![i]
                : null;
            final String texto = tapar != null && tapables != null
                ? textoTapado(tapables, tapar)
                : linea.text;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Toca una línea para saltar a ese momento de la canción.
              onTap: () => widget.remota
                  ? ref
                        .read(remoteControllerProvider.notifier)
                        .buscarSeg(linea.time.inMilliseconds / 1000.0)
                  : ref
                        .read(playerControllerProvider.notifier)
                        .buscarPosicion(linea.time),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Center(
                  child: atenuar(
                    conSegunda(
                      LineaLetra(
                        texto: texto.isEmpty ? '…' : texto,
                        activa: viva,
                        escala: escalaLinea,
                        maxWidth: anchoLinea,
                        maxHeight: alto,
                        color: c.text3,
                        colorActiva: c.text,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _trasElFrame(VoidCallback f) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        f();
      }
    });
  }

  void _irA(int index, {required bool animar}) {
    final ScrollController? scroll = _scroll;
    if (index < 0 || scroll == null || !scroll.hasClients) {
      return;
    }
    final double viewport = scroll.position.viewportDimension;
    final double target =
        ((index * _itemExtent) - (viewport / 2) + (_itemExtent / 2)).clamp(
          0.0,
          scroll.position.maxScrollExtent,
        );
    if (animar) {
      scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
      );
    } else {
      scroll.jumpTo(target);
    }
  }
}

/// Reparto de una línea de letra: el texto con sus saltos de renglón ya fijados
/// y el tamaño de fuente en reposo y resaltada.
@immutable
class AjusteLinea {
  const AjusteLinea({
    required this.texto,
    required this.fontSize,
    required this.fontSizeActiva,
  });

  /// Texto con los saltos de renglón explícitos (`\n`).
  final String texto;
  final double fontSize;
  final double fontSizeActiva;

  int get renglones => '\n'.allMatches(texto).length + 1;
}

/// Calcula el reparto de una línea de letra de modo que **resaltarla no la
/// cambie de forma**: los renglones se deciden una sola vez con el estilo en
/// reposo (16 px, hasta 2 renglones, reduciendo hasta 13 px; nunca elipsis) y la
/// línea activa conserva exactamente esos renglones. Al resaltarse crece hacia
/// los 20 px en negrita solo hasta donde cabe a lo ancho y a lo alto; si la
/// línea ya ocupaba todo el ancho, se queda del mismo tamaño en vez de partirse
/// en más renglones o cortarse con "…".
AjusteLinea ajustarLineaLetra({
  required String texto,
  required double maxWidth,
  required double maxHeight,
  required double escala,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final double base = 16 * escala;
  final double minimo = 13 * escala;
  final double tope = 20 * escala;

  TextPainter pintor(String t, double size, FontWeight w, {int? maxLines}) {
    return TextPainter(
      text: TextSpan(text: t, style: estiloLineaLetra(size, w)),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: maxLines,
    );
  }

  final String palabraLarga = texto
      .split(RegExp(r'\s+'))
      .fold<String>('', (String a, String w) => w.length > a.length ? w : a);

  bool cabe(double size, int renglones) {
    final TextPainter p = pintor(
      texto,
      size,
      FontWeight.w600,
      maxLines: renglones,
    )..layout(maxWidth: maxWidth);
    final bool ok = !p.didExceedMaxLines && p.height <= maxHeight + 0.5;
    p.dispose();
    if (!ok) {
      return false;
    }
    // Ninguna palabra debe partirse por la mitad.
    final TextPainter w = pintor(palabraLarga, size, FontWeight.w600)..layout();
    final bool palabraOk = w.width <= maxWidth + 0.5;
    w.dispose();
    return palabraOk;
  }

  // 1) Tamaño en reposo: el mayor que quepa en 2 renglones; si ni al mínimo,
  //    se permite un tercer renglón antes que cortar el texto.
  double size = minimo;
  bool hallado = false;
  for (final int renglones in const <int>[2, 3]) {
    for (double s = base; s >= minimo - 0.01; s -= 1) {
      if (cabe(s, renglones)) {
        size = s;
        hallado = true;
        break;
      }
    }
    if (hallado) {
      break;
    }
  }

  // 2) Renglones resultantes, fijados con saltos explícitos.
  final TextPainter p = pintor(texto, size, FontWeight.w600)
    ..layout(maxWidth: maxWidth);
  final List<String> renglones = <String>[];
  int inicio = 0;
  while (inicio < texto.length) {
    final TextRange r = p.getLineBoundary(TextPosition(offset: inicio));
    if (!r.isValid || r.end <= inicio) {
      renglones.add(texto.substring(inicio));
      break;
    }
    renglones.add(texto.substring(r.start, r.end));
    inicio = r.end;
  }
  p.dispose();
  final String fijado = <String>[
    for (final String r in renglones)
      if (r.trim().isNotEmpty) r.trim(),
  ].join('\n');
  final String textoFinal = fijado.isEmpty ? texto : fijado;

  // 3) Tamaño resaltada: crece hasta el tope sin salirse del ancho ni del alto.
  double activa = size;
  for (double s = tope; s > size; s -= 0.5) {
    final TextPainter a = pintor(textoFinal, s, FontWeight.w800)..layout();
    final bool ok = a.width <= maxWidth + 0.5 && a.height <= maxHeight + 0.5;
    a.dispose();
    if (ok) {
      activa = s;
      break;
    }
  }
  return AjusteLinea(texto: textoFinal, fontSize: size, fontSizeActiva: activa);
}

/// Resultados recientes de [ajustarLineaLetra]. Medir una línea crea decenas
/// de [TextPainter]; sin caché se repetía en cada avance de la palabra activa y
/// en cada rebuild de la lista, aunque ni el texto ni el hueco cambiaran.
final Map<(String, double, double, double, TextScaler), AjusteLinea>
_cacheAjustes = <(String, double, double, double, TextScaler), AjusteLinea>{};
const int _maxCacheAjustes = 400;

/// [ajustarLineaLetra] memoizado por texto, hueco, escala y escalado de texto.
AjusteLinea ajustarLineaLetraCacheado({
  required String texto,
  required double maxWidth,
  required double maxHeight,
  required double escala,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final (String, double, double, double, TextScaler) clave = (
    texto,
    maxWidth,
    maxHeight,
    escala,
    textScaler,
  );
  final AjusteLinea? previo = _cacheAjustes.remove(clave);
  if (previo != null) {
    // Reinsertar la deja la última: el mapa conserva el orden de inserción y
    // así se descarta primero la menos usada.
    _cacheAjustes[clave] = previo;
    return previo;
  }
  final AjusteLinea nuevo = ajustarLineaLetra(
    texto: texto,
    maxWidth: maxWidth,
    maxHeight: maxHeight,
    escala: escala,
    textScaler: textScaler,
  );
  if (_cacheAjustes.length >= _maxCacheAjustes) {
    _cacheAjustes.remove(_cacheAjustes.keys.first);
  }
  _cacheAjustes[clave] = nuevo;
  return nuevo;
}

/// Tamaño actual de la caché de ajustes (solo para pruebas).
@visibleForTesting
int get tamanoCacheAjustes => _cacheAjustes.length;

/// Estilo tipográfico de una línea de letra.
TextStyle estiloLineaLetra(double size, FontWeight weight, [Color? color]) {
  return TextStyle(
    fontFamily: NbFonts.display,
    fontSize: size,
    fontWeight: weight,
    height: 1.2,
    color: color,
  );
}

/// Una línea de la letra. Sus renglones son los mismos esté o no resaltada
/// (ver [ajustarLineaLetra]); el resaltado solo cambia color, grosor y —si hay
/// sitio— tamaño, con una transición corta.
class LineaLetra extends StatelessWidget {
  const LineaLetra({
    super.key,
    required this.texto,
    required this.activa,
    required this.escala,
    required this.maxWidth,
    required this.maxHeight,
    required this.color,
    required this.colorActiva,
  });

  final String texto;
  final bool activa;
  final double escala;
  final double maxWidth;
  final double maxHeight;
  final Color color;
  final Color colorActiva;

  @override
  Widget build(BuildContext context) {
    final AjusteLinea ajuste = ajustarLineaLetraCacheado(
      texto: texto,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      escala: escala,
      textScaler: MediaQuery.textScalerOf(context),
    );
    return SizedBox(
      width: maxWidth,
      height: maxHeight,
      // Red de seguridad: si aun así no cupiera (negrita un pelo más ancha, texto
      // enorme del sistema), se reduce entera; nunca se recorta ni pone "…".
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          textAlign: TextAlign.center,
          softWrap: false,
          overflow: TextOverflow.visible,
          style: activa
              ? estiloLineaLetra(
                  ajuste.fontSizeActiva,
                  FontWeight.w800,
                  colorActiva,
                )
              : estiloLineaLetra(ajuste.fontSize, FontWeight.w600, color),
          child: Text(ajuste.texto),
        ),
      ),
    );
  }
}

/// Una línea de una letra preparada por palabra. Mientras es la activa, la
/// palabra que suena se resalta; cualquier palabra con tiempo se toca para ir a
/// ella, y una sin tiempo se ve pero no lleva a ningún sitio (no se inventa).
/// Solo la línea activa sigue la posición: las demás no se reconstruyen.
/// Una palabra de las categorías [tapar] del Modo seguro se ve como puntos.
String palabraTapada(PalabraTiempo p, int tapar) => p.mascara & tapar != 0
    ? '\u2022' * math.min(p.texto.runes.length, 12)
    : p.texto;

/// La línea con sus palabras de las categorías [tapar] cambiadas por puntos.
String textoTapado(List<PalabraTiempo> palabras, int tapar) =>
    palabras.map((PalabraTiempo p) => palabraTapada(p, tapar)).join(' ');

class LineaPorPalabras extends ConsumerStatefulWidget {
  const LineaPorPalabras({
    super.key,
    required this.lyrics,
    required this.indice,
    required this.palabras,
    required this.activa,
    required this.remota,
    required this.escala,
    required this.maxWidth,
    required this.maxHeight,
  });

  final Lyrics lyrics;
  final int indice;
  final List<PalabraTiempo> palabras;
  final bool activa;
  final bool remota;
  final double escala;
  final double maxWidth;
  final double maxHeight;

  @override
  ConsumerState<LineaPorPalabras> createState() => _LineaPorPalabrasState();
}

class _LineaPorPalabrasState extends ConsumerState<LineaPorPalabras> {
  /// Un reconocedor por palabra, reutilizado entre rebuilds: el resaltado
  /// avanza varias veces por segundo y recrearlos todos en cada avance cuesta
  /// y puede perder un toque que estaba en curso. Solo se liberan si la línea
  /// cambia o el widget se desmonta.
  final List<TapGestureRecognizer?> _toques = <TapGestureRecognizer?>[];

  void _liberarToques() {
    for (final TapGestureRecognizer? t in _toques) {
      t?.dispose();
    }
    _toques.clear();
  }

  TapGestureRecognizer _toque(int k, Duration inicio) {
    while (_toques.length <= k) {
      _toques.add(null);
    }
    final TapGestureRecognizer t = _toques[k] ??= TapGestureRecognizer();
    t.onTap = () => _ir(inicio);
    return t;
  }

  @override
  void didUpdateWidget(covariant LineaPorPalabras old) {
    super.didUpdateWidget(old);
    if (!identical(old.palabras, widget.palabras) ||
        old.indice != widget.indice) {
      _liberarToques();
    }
  }

  @override
  void dispose() {
    _liberarToques();
    super.dispose();
  }

  void _ir(Duration d) {
    if (widget.remota) {
      ref
          .read(remoteControllerProvider.notifier)
          .buscarSeg(d.inMilliseconds / 1000.0);
    } else {
      ref.read(playerControllerProvider.notifier).buscarPosicion(d);
    }
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final int sonando = !widget.activa
        ? -1
        : widget.remota
        ? ref.watch(
            remoteControllerProvider.select(
              (RemoteState s) => widget.lyrics.palabraActiva(
                widget.indice,
                Duration(milliseconds: (s.estado.posicionSeg * 1000).round()),
              ),
            ),
          )
        : ref.watch(
            playerControllerProvider.select(
              (PlayerState s) =>
                  widget.lyrics.palabraActiva(widget.indice, s.position),
            ),
          );
    // Con el Modo seguro activo, lo que se tapa al oído tampoco se lee: cada
    // palabra de las categorías elegidas se ve como puntos, como en el PC.
    final int? tapar = widget.remota
        ? null
        : ref.watch(
            modosProvider.select(
              (ModosState m) => m.seguro.activo ? m.categorias : null,
            ),
          );
    final List<String> mostradas = <String>[
      for (final PalabraTiempo p in widget.palabras)
        tapar == null ? p.texto : palabraTapada(p, tapar),
    ];
    final AjusteLinea ajuste = ajustarLineaLetraCacheado(
      texto: mostradas.join(' '),
      maxWidth: widget.maxWidth,
      maxHeight: widget.maxHeight,
      escala: widget.escala,
      textScaler: MediaQuery.textScalerOf(context),
    );
    // Los renglones los fijó el ajuste con saltos explícitos: se recorren sus
    // palabras en orden, que son las mismas que las de la línea.
    final List<InlineSpan> spans = <InlineSpan>[];
    int k = 0;
    final List<String> renglones = ajuste.texto.split('\n');
    for (int r = 0; r < renglones.length; r++) {
      final List<String> ws = renglones[r]
          .split(' ')
          .where((String w) => w.isNotEmpty)
          .toList();
      for (int w = 0; w < ws.length; w++) {
        final PalabraTiempo? p = k < widget.palabras.length
            ? widget.palabras[k]
            : null;
        final Duration? inicio = p?.inicio;
        final TapGestureRecognizer? toque = inicio != null
            ? _toque(k, inicio)
            : null;
        final bool dicha = widget.activa && k < sonando;
        spans.add(
          TextSpan(
            text: ws[w],
            recognizer: toque,
            style: TextStyle(
              color: k == sonando
                  ? c.accent
                  : dicha || widget.activa
                  ? (dicha ? c.text : c.text2)
                  : c.text3,
            ),
          ),
        );
        if (w < ws.length - 1) {
          spans.add(const TextSpan(text: ' '));
        }
        k++;
      }
      if (r < renglones.length - 1) {
        spans.add(const TextSpan(text: '\n'));
      }
    }
    return SizedBox(
      width: widget.maxWidth,
      height: widget.maxHeight,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text.rich(
          TextSpan(children: spans),
          textAlign: TextAlign.center,
          softWrap: false,
          style: widget.activa
              ? estiloLineaLetra(ajuste.fontSizeActiva, FontWeight.w800)
              : estiloLineaLetra(ajuste.fontSize, FontWeight.w600),
        ),
      ),
    );
  }
}
