import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/di/providers.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/network/salidas.dart';
import '../../../data/db/database.dart';
import '../../../shared/theme/nb_colors.dart';
import '../../../shared/theme/nb_estilo.dart';
import '../../../shared/theme/nb_theme.dart';
import '../../../shared/theme/nb_tokens.dart';
import '../../../shared/widgets/app_icons.dart';
import '../../../shared/widgets/aviso.dart';
import '../../../shared/widgets/top_bar.dart';
import '../../library/application/library_providers.dart';
import '../../profile/application/profile_providers.dart';
import '../../player/application/playback.dart';
import '../application/estatica.dart';
import '../application/radio_providers.dart';
import '../domain/emisoras.dart';
import '../domain/reloj.dart';
import '../domain/sintonia.dart';
import '../domain/vivo.dart';

/// Radio: las emisoras propias (reloj determinista, las mismas que en el
/// PC con la misma biblioteca) y la radio AM/FM en vivo por internet.
class RadioScreen extends ConsumerStatefulWidget {
  const RadioScreen({super.key});

  @override
  ConsumerState<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends ConsumerState<RadioScreen> {
  bool _enVivo = false;

  @override
  Widget build(BuildContext context) {
    // Pestaña de la shell: el fondo lo pinta ella (con el ambiente de Nítido).
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            TopBar(
              title: tr('Radio'),
              onProfile: () => context.push('/profile'),
              avatarInicial: ref.watch(inicialPerfilProvider),
              avatarFoto: ref.watch(avatarPerfilProvider),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                NbSpace.gutter,
                0,
                NbSpace.gutter,
                NbSpace.s,
              ),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: <ButtonSegment<bool>>[
                  ButtonSegment<bool>(
                    value: false,
                    label: Text(tr('Tus emisoras')),
                  ),
                  ButtonSegment<bool>(
                    value: true,
                    label: Text(tr('En vivo · AM/FM')),
                  ),
                ],
                selected: <bool>{_enVivo},
                onSelectionChanged: (Set<bool> s) =>
                    setState(() => _enVivo = s.first),
              ),
            ),
            Expanded(
              child: _enVivo ? const _VistaVivo() : const _VistaPropias(),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Emisoras propias ───────────────────────────────────────────────────────

class _VistaPropias extends ConsumerStatefulWidget {
  const _VistaPropias();

  @override
  ConsumerState<_VistaPropias> createState() => _VistaPropiasState();
}

class _VistaPropiasState extends ConsumerState<_VistaPropias> {
  /// Lo que la aguja tiene que quedarse quieta para que cambie lo que suena.
  static const Duration _reposo = Duration(milliseconds: 260);

  Timer? _reloj;
  Timer? _espera;
  final Map<int, Pista> _pistas = <int, Pista>{};
  final Set<int> _pidiendo = <int>{};
  final EstaticaContinua _estatica = EstaticaContinua();
  AppLifecycleListener? _ciclo;

  /// Dónde está la aguja (null hasta conocer las emisoras).
  double? _frecuencia;
  bool _girando = false;

  /// La radio se enciende al tocar el sintonizador (o si ya estaba al aire):
  /// abrir la pestaña no pone nada a sonar.
  bool _encendida = false;
  bool _visible = true;
  bool _enPrimerPlano = true;
  List<EmisoraPropia> _lista = const <EmisoraPropia>[];
  String? _ultimaClave;

  @override
  void initState() {
    super.initState();
    _reloj = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {});
      }
    });
    _ciclo = AppLifecycleListener(
      onHide: () {
        _enPrimerPlano = false;
        _ajustarEstatica();
      },
      onShow: () {
        _enPrimerPlano = true;
        _ajustarEstatica();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Las pestañas ocultas siguen montadas: la estática solo suena con la
    // Radio a la vista.
    final bool visible = TickerMode.valuesOf(context).enabled;
    if (visible != _visible) {
      _visible = visible;
      _ajustarEstatica();
    }
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _espera?.cancel();
    _ciclo?.dispose();
    unawaited(_estatica.apagar());
    super.dispose();
  }

  void _cargar(Iterable<int> ids) {
    final List<int> faltan = ids
        .where((int id) => !_pistas.containsKey(id) && !_pidiendo.contains(id))
        .toList();
    if (faltan.isEmpty) {
      return;
    }
    _pidiendo.addAll(faltan);
    ref.read(catalogDaoProvider).getPistasPorIds(faltan).then((
      Map<int, Pista> m,
    ) {
      if (mounted) {
        setState(() => _pistas.addAll(m));
      }
    });
  }

  static double _dial(EmisoraPropia e) => e.dial;

  bool get _activa =>
      _encendida || ref.read(radioControllerProvider).clave != null;

  /// La estática suena en el teléfono, con la radio encendida, a la vista y
  /// solo si suena aquí (controlando el PC, el sonido sale del PC).
  void _ajustarEstatica() {
    final double? f = _frecuencia;
    final bool local = ref.read(playbackTargetProvider) == PlaybackTarget.local;
    final bool permitida = ref.read(_estaticaProvider).value ?? true;
    final double intensidad =
        f == null ||
            !_activa ||
            !_visible ||
            !_enPrimerPlano ||
            !local ||
            !permitida
        ? 0
        : 1 - senal(_lista.map(_dial).toList(), f);
    unawaited(_estatica.fijar(intensidad));
  }

  void _mover(double mhz) {
    setState(() {
      _frecuencia = ajustar(mhz);
      _encendida = true;
    });
    _ajustarEstatica();
    _espera?.cancel();
    _espera = Timer(_reposo, _alReposar);
  }

  void _saltar(int sentido) {
    final double? f = _frecuencia;
    if (f == null) {
      return;
    }
    final EmisoraPropia? e = vecina(_lista, _dial, f, sentido);
    if (e != null) {
      _mover(e.dial);
    }
  }

  void _soltar() {
    _girando = false;
    final double? f = _frecuencia;
    final EmisoraPropia? e = f == null ? null : enSenal(_lista, _dial, f);
    // Al soltar dentro de la tolerancia del receptor, la aguja cae en el centro.
    if (f != null && e != null && enTolerancia(e.dial, f)) {
      _mover(e.dial);
    }
  }

  /// La aguja quieta: cerca de una emisora, suena (o vuelve al directo);
  /// lejos de todas, lo que sonaba de la radio se calla y queda la estática.
  void _alReposar() {
    final double? f = _frecuencia;
    if (!mounted || f == null || !_activa) {
      return;
    }
    final EmisoraPropia? e = enSenal(_lista, _dial, f);
    final RadioState radio = ref.read(radioControllerProvider);
    final bool suena = ref.read(nowPlayingProvider).playing;
    if (e != null) {
      if (!_girando && enTolerancia(e.dial, f) && e.dial != f) {
        setState(() => _frecuencia = e.dial);
        _ajustarEstatica();
      }
      if (radio.clave != e.clave || !suena) {
        unawaited(_sintonizar(e));
      }
      return;
    }
    if (radio.clave != null && suena) {
      ref.read(playbackActionsProvider).togglePlay();
    }
  }

  Future<void> _sintonizar(EmisoraPropia e) async {
    final FalloRadio? f = await ref
        .read(radioControllerProvider.notifier)
        .sintonizar(e);
    if (mounted && f == FalloRadio.sinPistas) {
      avisar(context, tr('Esta emisora se quedó sin canciones.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final AsyncValue<List<EmisoraPropia>> emisoras = ref.watch(
      emisorasProvider,
    );
    final RadioState radio = ref.watch(radioControllerProvider);
    // La aguja sigue a la emisora que suena, se cambie desde aquí, desde la
    // notificación o desde el PC.
    ref.listen<RadioState>(radioControllerProvider, (
      RadioState? _,
      RadioState ahora,
    ) {
      final double? f = _frecuencia;
      if (_girando || ahora.clave == null || f == null) {
        return;
      }
      if (enSenal(_lista, _dial, f)?.clave == ahora.clave) {
        return;
      }
      for (final EmisoraPropia e in _lista) {
        if (e.clave == ahora.clave) {
          setState(() => _frecuencia = e.dial);
          _ajustarEstatica();
        }
      }
    });
    ref.listen(_estaticaProvider, (_, _) => _ajustarEstatica());
    ref.listen(playbackTargetProvider, (_, _) => _ajustarEstatica());
    return emisoras.when(
      loading: () => Center(child: CircularProgressIndicator(color: c.accent)),
      error: (Object _, StackTrace _) =>
          _Mensaje(texto: tr('No se pudieron calcular las emisoras.')),
      data: (List<EmisoraPropia> lista) {
        if (lista.isEmpty) {
          return _Mensaje(
            texto: tr(
              'Aún no hay emisoras. Con 20 canciones de un mismo género, de una misma década o entre tus favoritas aparece una sola. También puedes convertir una playlist o un artista con 20 canciones o más.',
            ),
          );
        }
        _lista = lista;
        final double f = _frecuencia ??= _inicial(lista, radio.clave);
        final EmisoraPropia? enAire = enSenal(lista, _dial, f);
        if (enAire != null) {
          _ultimaClave = enAire.clave;
        }
        // Lo de abajo (programación, historial) es de la emisora que se oye
        // o, entre emisoras, de la última por la que pasó la aguja.
        final EmisoraPropia elegida =
            enAire ??
            lista.firstWhere(
              (EmisoraPropia e) => e.clave == (_ultimaClave ?? radio.clave),
              orElse: () => lista.first,
            );
        final Reloj? reloj = elegida.reloj;
        final int ahora = DateTime.now().millisecondsSinceEpoch;
        final ({Emision emision, int dentroMs})? actual = reloj?.en(ahora);
        final List<Emision> antes = reloj?.anteriores(ahora, 8) ?? <Emision>[];
        final List<Emision> despues =
            reloj?.siguientes(ahora, 5) ?? <Emision>[];
        _cargar(<int>[
          if (actual != null) actual.emision.pistaId,
          ...antes.map((Emision e) => e.pistaId),
          ...despues.map((Emision e) => e.pistaId),
        ]);
        final bool alAire = radio.clave == elegida.clave;
        final double nivel = senal(lista.map(_dial).toList(), f);
        return ListView(
          padding: const EdgeInsets.only(bottom: NbSpace.xxl),
          children: <Widget>[
            _Sintonizador(
              emisoras: lista,
              frecuencia: f,
              enAire: enAire,
              nivel: nivel,
              activa: _activa,
              titulo: alAire && enAire != null && actual != null
                  ? _pistas[actual.emision.pistaId]?.titulo
                  : null,
              onMover: (double mhz) {
                _girando = true;
                _mover(mhz);
              },
              onSoltar: _soltar,
              onPaso: (double d) => _mover(f + d),
              onSaltar: _saltar,
            ),
            if (actual != null)
              _AlAire(
                emisora: elegida,
                emision: actual.emision,
                dentroMs: actual.dentroMs,
                pista: _pistas[actual.emision.pistaId],
                alAire: alAire,
                onSintonizar: () {
                  setState(() => _encendida = true);
                  _mover(elegida.dial);
                  unawaited(_sintonizar(elegida));
                },
                onSalir: () {
                  setState(() => _encendida = false);
                  ref.read(radioControllerProvider.notifier).salir();
                  _ajustarEstatica();
                },
              ),
            if (despues.isNotEmpty) ...<Widget>[
              _Titulo(tr('A continuación')),
              for (final Emision e in despues)
                _FilaEmision(
                  pista: _pistas[e.pistaId],
                  hora: e.inicioMs,
                  pistaId: e.pistaId,
                ),
            ],
            if (antes.isNotEmpty) ...<Widget>[
              _Titulo(tr('¿Qué acaba de sonar?')),
              for (final Emision e in antes)
                _FilaEmision(
                  pista: _pistas[e.pistaId],
                  hora: e.inicioMs,
                  pistaId: e.pistaId,
                  guardable: true,
                ),
            ],
            _Pie(emisora: elegida),
          ],
        );
      },
    );
  }

  /// Dónde empieza la aguja: en la emisora que suena o en la primera.
  static double _inicial(List<EmisoraPropia> lista, String? clave) {
    for (final EmisoraPropia e in lista) {
      if (e.clave == clave) {
        return e.dial;
      }
    }
    return lista.first.dial;
  }
}

/// El color de una emisora: su tono en la rueda de color.
Color _colorDe(int tono) =>
    HSLColor.fromAHSL(1, tono.toDouble(), 0.55, 0.55).toColor();

/// El sintonizador, como el del PC adaptado al teléfono: una pantalla con la
/// emisora que se oye y la señal, la escala de FM con su aguja (se desliza) y
/// una perilla que gira sin tope y afina de forma continua.
class _Sintonizador extends StatelessWidget {
  const _Sintonizador({
    required this.emisoras,
    required this.frecuencia,
    required this.enAire,
    required this.nivel,
    required this.activa,
    required this.titulo,
    required this.onMover,
    required this.onSoltar,
    required this.onPaso,
    required this.onSaltar,
  });

  final List<EmisoraPropia> emisoras;
  final double frecuencia;
  final EmisoraPropia? enAire;
  final double nivel;
  final bool activa;
  final String? titulo;
  final ValueChanged<double> onMover;
  final VoidCallback onSoltar;
  final ValueChanged<double> onPaso;
  final ValueChanged<int> onSaltar;

  static const int _barras = 5;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final NbEstilo e = context.estilo;
    final EmisoraPropia? aire = enAire;
    final String mhz = frecuencia.toStringAsFixed(1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        NbSpace.gutter,
        NbSpace.xs,
        NbSpace.gutter,
        NbSpace.s,
      ),
      child: DecoratedBox(
        decoration: e
            .tarjeta(c)
            .copyWith(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[c.bg3, c.bg2],
              ),
            ),
        child: Padding(
          padding: const EdgeInsets.all(NbSpace.m),
          child: Column(
            children: <Widget>[
              // La pantalla: un cristal hundido con la emisora que se oye.
              Container(
                padding: const EdgeInsets.all(NbSpace.m),
                decoration: BoxDecoration(
                  color: c.bg,
                  borderRadius: BorderRadius.circular(e.radioFila),
                  border: Border.all(color: c.line),
                ),
                child: Row(
                  children: <Widget>[
                    SizedBox.square(
                      dimension: 56,
                      child: aire == null
                          ? CustomPaint(painter: _Nieve(c.text3))
                          : Opacity(
                              opacity: 0.35 + 0.65 * nivel,
                              child: CustomPaint(
                                painter: _Forma(
                                  forma: aire.forma,
                                  color: _colorDe(aire.tono),
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(width: NbSpace.m),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '$mhz MHz',
                            style: TextStyle(
                              fontFamily: NbFonts.display,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                              color: c.accent,
                            ),
                          ),
                          Text(
                            aire == null
                                ? tr('Sin señal')
                                : nombreEmisora(aire),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: NbFonts.display,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: c.text,
                            ),
                          ),
                          Text(
                            aire == null
                                ? tr('Gira la perilla o desliza la escala')
                                : (titulo != null
                                      ? tr('Suena: {t}', <String, Object?>{
                                          't': titulo,
                                        })
                                      : <String>[
                                          aire.automatica
                                              ? tr('Automática')
                                              : tr('Tuya'),
                                          tr('{n} canciones', <String, Object?>{
                                            'n': aire.pistas.length,
                                          }),
                                        ].join(' · ')),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: NbFonts.ui,
                              fontSize: 12.5,
                              color: c.text3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: NbSpace.s),
                    // El medidor de señal: cinco barras que se encienden.
                    Semantics(
                      label: tr('Señal'),
                      value: '${(nivel * 100).round()} %',
                      child: SizedBox(
                        width: 26,
                        height: 22,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            for (int i = 0; i < _barras; i++)
                              Container(
                                width: 3,
                                height: 22 * (0.4 + i * 0.15),
                                decoration: BoxDecoration(
                                  color: activa && nivel > i / _barras + 0.01
                                      ? c.accent
                                      : c.line2,
                                  borderRadius: BorderRadius.circular(1.5),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: NbSpace.m),
              _Escala(
                emisoras: emisoras,
                frecuencia: frecuencia,
                enAire: aire,
                onMover: onMover,
                onSoltar: onSoltar,
              ),
              const SizedBox(height: NbSpace.s),
              Row(
                children: <Widget>[
                  IconButton.filledTonal(
                    tooltip: tr('Emisora anterior'),
                    onPressed: () => onSaltar(-1),
                    icon: const Icon(AppIcons.prev),
                  ),
                  Expanded(
                    child: Center(
                      child: _Perilla(
                        frecuencia: frecuencia,
                        mhz: mhz,
                        nombre: aire == null ? null : nombreEmisora(aire),
                        onMover: onMover,
                        onSoltar: onSoltar,
                        onPaso: onPaso,
                      ),
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: tr('Emisora siguiente'),
                    onPressed: () => onSaltar(1),
                    icon: const Icon(AppIcons.next),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La escala de FM: marcas cada 0,25 MHz, números en los pares, un punto por
/// emisora que se ilumina al acercar la aguja, y la aguja. Se toca o se
/// desliza para mover la aguja de golpe.
class _Escala extends StatelessWidget {
  const _Escala({
    required this.emisoras,
    required this.frecuencia,
    required this.enAire,
    required this.onMover,
    required this.onSoltar,
  });

  final List<EmisoraPropia> emisoras;
  final double frecuencia;
  final EmisoraPropia? enAire;
  final ValueChanged<double> onMover;
  final VoidCallback onSoltar;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double ancho = box.maxWidth;
        void enX(double x) => onMover(
          minimoFm + (x / ancho).clamp(0.0, 1.0) * (maximoFm - minimoFm),
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (TapDownDetails d) => enX(d.localPosition.dx),
          onTapUp: (_) => onSoltar(),
          onHorizontalDragStart: (DragStartDetails d) =>
              enX(d.localPosition.dx),
          onHorizontalDragUpdate: (DragUpdateDetails d) =>
              enX(d.localPosition.dx),
          onHorizontalDragEnd: (_) => onSoltar(),
          child: SizedBox(
            height: 66,
            width: ancho,
            child: CustomPaint(
              painter: _PintorEscala(
                marcas: marcasFm(),
                diales: <(double, Color)>[
                  for (final EmisoraPropia e in emisoras)
                    (e.dial, _colorDe(e.tono)),
                ],
                frecuencia: frecuencia,
                enAire: enAire?.dial,
                c: c,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PintorEscala extends CustomPainter {
  _PintorEscala({
    required this.marcas,
    required this.diales,
    required this.frecuencia,
    required this.enAire,
    required this.c,
  });

  final List<MarcaFm> marcas;
  final List<(double, Color)> diales;
  final double frecuencia;
  final double? enAire;
  final NbColors c;

  /// Desde dónde se iluminan los puntos al acercar la aguja (solo a la vista).
  static const double _brillo = 0.4;

  @override
  void paint(Canvas canvas, Size size) {
    final double base = size.height - 30;
    final Paint linea = Paint()
      ..color = c.line2
      ..strokeWidth = 1;
    for (final MarcaFm m in marcas) {
      final double x = fraccion(m.mhz) * size.width;
      final double alto = m.mayor ? 14 : 7;
      canvas.drawLine(Offset(x, base - alto), Offset(x, base), linea);
      final String? n = m.etiqueta;
      if (n != null) {
        final TextPainter tp = TextPainter(
          text: TextSpan(
            text: n,
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              // Los múltiplos de 4 se leen primero; los demás, más suaves.
              color: int.parse(n) % 4 == 0 ? c.text2 : c.text3,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, base + 4));
      }
    }
    for (final (double dial, Color color) in diales) {
      final double x = fraccion(dial) * size.width;
      final double cerca = (1 - (dial - frecuencia).abs() / _brillo).clamp(
        0.0,
        1.0,
      );
      final bool activa = dial == enAire;
      canvas.drawCircle(
        Offset(x, base + 22),
        activa ? 4.5 : 3 + cerca,
        Paint()..color = color.withValues(alpha: 0.45 + 0.55 * cerca),
      );
    }
    // La aguja, con el color del acento.
    final double xa = fraccion(frecuencia) * size.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(xa, (base - 4) / 2 + 2),
          width: 3,
          height: base,
        ),
        const Radius.circular(1.5),
      ),
      Paint()..color = c.accent,
    );
  }

  @override
  bool shouldRepaint(_PintorEscala old) =>
      old.frecuencia != frecuencia ||
      old.enAire != enAire ||
      old.c != c ||
      old.diales.length != diales.length;
}

/// La perilla: gira sin tope y cada vuelta mueve 2 MHz. Para quien no puede
/// girarla, es un control deslizante accesible (subir y bajar una décima).
class _Perilla extends StatefulWidget {
  const _Perilla({
    required this.frecuencia,
    required this.mhz,
    required this.nombre,
    required this.onMover,
    required this.onSoltar,
    required this.onPaso,
  });

  final double frecuencia;
  final String mhz;
  final String? nombre;
  final ValueChanged<double> onMover;
  final VoidCallback onSoltar;
  final ValueChanged<double> onPaso;

  @override
  State<_Perilla> createState() => _PerillaState();
}

class _PerillaState extends State<_Perilla> {
  static const double _lado = 112;
  double _previo = 0;

  /// La frecuencia sin redondear mientras se gira: los giros pequeños suman.
  double _exacta = minimoFm;

  double _angulo(Offset p) {
    final Offset d = p - const Offset(_lado / 2, _lado / 2);
    // 0° arriba, positivo en el sentido de las agujas del reloj.
    return math.atan2(d.dx, -d.dy) * 180 / math.pi;
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Semantics(
      slider: true,
      label: tr('Sintonizador'),
      value: widget.nombre == null
          ? '${widget.mhz} MHz'
          : '${widget.mhz} MHz, ${widget.nombre}',
      onIncrease: () => widget.onPaso(pasoFm),
      onDecrease: () => widget.onPaso(-pasoFm),
      child: GestureDetector(
        onPanStart: (DragStartDetails d) {
          _previo = _angulo(d.localPosition);
          _exacta = widget.frecuencia;
        },
        onPanUpdate: (DragUpdateDetails d) {
          final double a = _angulo(d.localPosition);
          // El giro se suma por pasos: cruzar las 6 en punto no da un salto.
          double delta = a - _previo;
          if (delta > 180) {
            delta -= 360;
          }
          if (delta < -180) {
            delta += 360;
          }
          _previo = a;
          _exacta = (_exacta + avance(delta)).clamp(minimoFm, maximoFm);
          widget.onMover(_exacta);
        },
        onPanEnd: (_) => widget.onSoltar(),
        child: SizedBox.square(
          dimension: _lado,
          child: CustomPaint(
            painter: _PintorPerilla(
              giro: giro(widget.frecuencia) * math.pi / 180,
              c: c,
            ),
          ),
        ),
      ),
    );
  }
}

class _PintorPerilla extends CustomPainter {
  _PintorPerilla({required this.giro, required this.c});
  final double giro;
  final NbColors c;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset o = size.center(Offset.zero);
    final double r = size.width / 2;
    // Las muescas fijas alrededor, como en un receptor.
    final Paint muesca = Paint()
      ..color = c.line2
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 36; i++) {
      final double a = i * math.pi / 18;
      final double largo = i % 3 == 0 ? 6 : 3;
      canvas.drawLine(
        o + Offset(math.sin(a), -math.cos(a)) * (r - 1),
        o + Offset(math.sin(a), -math.cos(a)) * (r - 1 - largo),
        muesca,
      );
    }
    // El pomo, con relieve suave.
    final double rp = r - 12;
    canvas.drawCircle(
      o,
      rp,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.4),
          colors: <Color>[c.bg3, c.bg],
        ).createShader(Rect.fromCircle(center: o, radius: rp)),
    );
    canvas.drawCircle(
      o,
      rp,
      Paint()
        ..color = c.line2
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    // El indicador gira con la frecuencia.
    final Offset dir = Offset(math.sin(giro), -math.cos(giro));
    canvas.drawLine(
      o + dir * (rp * 0.45),
      o + dir * (rp - 6),
      Paint()
        ..color = c.accent
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_PintorPerilla old) => old.giro != giro || old.c != c;
}

/// Sin señal: nieve quieta (la estática se oye, no se anima).
class _Nieve extends CustomPainter {
  _Nieve(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final math.Random r = math.Random(7);
    final Paint p = Paint()..color = color.withValues(alpha: 0.5);
    final Offset o = size.center(Offset.zero);
    for (int i = 0; i < 70; i++) {
      final double a = r.nextDouble() * math.pi * 2;
      final double d = math.sqrt(r.nextDouble()) * size.width / 2.2;
      canvas.drawCircle(
        o + Offset(math.cos(a), math.sin(a)) * d,
        0.6 + r.nextDouble() * 1.1,
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_Nieve old) => old.color != color;
}

class _Forma extends CustomPainter {
  _Forma({required this.forma, required this.color});

  final String forma;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()..color = color;
    final Offset o = size.center(Offset.zero);
    final double r = size.width / 2;
    final Path path = Path();
    switch (forma) {
      case 'rombo':
        path
          ..moveTo(o.dx, o.dy - r)
          ..lineTo(o.dx + r, o.dy)
          ..lineTo(o.dx, o.dy + r)
          ..lineTo(o.dx - r, o.dy)
          ..close();
      case 'hexagono':
        for (int i = 0; i < 6; i++) {
          final double a = math.pi / 3 * i - math.pi / 2;
          final Offset q = o + Offset(math.cos(a) * r, math.sin(a) * r);
          i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
        }
        path.close();
      case 'estrella':
        for (int i = 0; i < 10; i++) {
          final double a = math.pi / 5 * i - math.pi / 2;
          final double rr = i.isEven ? r : r * 0.48;
          final Offset q = o + Offset(math.cos(a) * rr, math.sin(a) * rr);
          i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
        }
        path.close();
      case 'onda':
        path.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCircle(center: o, radius: r),
            Radius.circular(r * 0.45),
          ),
        );
      default:
        path.addOval(Rect.fromCircle(center: o, radius: r));
    }
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_Forma old) => old.forma != forma || old.color != color;
}

class _AlAire extends ConsumerWidget {
  const _AlAire({
    required this.emisora,
    required this.emision,
    required this.dentroMs,
    required this.pista,
    required this.alAire,
    required this.onSintonizar,
    required this.onSalir,
  });

  final EmisoraPropia emisora;
  final Emision emision;
  final int dentroMs;
  final Pista? pista;
  final bool alAire;
  final VoidCallback onSintonizar;
  final VoidCallback onSalir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final double progreso = emision.duracionMs <= 0
        ? 0
        : (dentroMs / emision.duracionMs).clamp(0.0, 1.0);
    final bool enPc =
        ref.watch(playbackTargetProvider) == PlaybackTarget.remote;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.bg2,
        borderRadius: BorderRadius.circular(context.estilo.radioTarjeta),
        border: Border.all(color: alAire ? c.accent : c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: alAire ? c.accent : c.bg3,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  tr('Al aire'),
                  style: TextStyle(
                    fontFamily: NbFonts.ui,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: alAire ? c.ink : c.text2,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${emisora.dial.toStringAsFixed(1)} MHz',
                style: TextStyle(
                  fontFamily: NbFonts.display,
                  fontSize: 13,
                  color: c.text3,
                ),
              ),
              const Spacer(),
              Text(
                tr('{n} canciones', <String, Object?>{
                  'n': emisora.pistas.length,
                }),
                style: TextStyle(
                  fontFamily: NbFonts.ui,
                  fontSize: 12,
                  color: c.text3,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            nombreEmisora(emisora),
            style: TextStyle(
              fontFamily: NbFonts.display,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: c.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            pista == null ? '…' : '${pista!.titulo} · ${pista!.artistaNombre}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 14,
              color: c.text2,
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: progreso,
              minHeight: 4,
              color: c.accent,
              backgroundColor: c.bg3,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              FilledButton.icon(
                onPressed: onSintonizar,
                icon: Icon(alAire ? AppIcons.refresh : AppIcons.play),
                label: Text(alAire ? tr('Volver al aire') : tr('Sintonizar')),
              ),
              const SizedBox(width: 10),
              if (alAire)
                TextButton(
                  onPressed: onSalir,
                  child: Text(tr('Dejar la radio')),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            enPc
                ? tr(
                    'Suena en tu PC, en el mismo segundo que calcula NB Sound allí.',
                  )
                : tr(
                    'Suena en este teléfono. Con la misma biblioteca, tu PC oye lo mismo a la misma hora.',
                  ),
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 11.5,
              color: c.text3,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilaEmision extends ConsumerWidget {
  const _FilaEmision({
    required this.pista,
    required this.hora,
    required this.pistaId,
    this.guardable = false,
  });

  final Pista? pista;
  final int hora;
  final int pistaId;
  final bool guardable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final DateTime t = DateTime.fromMillisecondsSinceEpoch(hora);
    final String hhmm =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final bool fav = (ref.watch(favoritasIdsProvider).value ?? const <int>{})
        .contains(pistaId);
    return ListTile(
      dense: true,
      leading: Text(
        hhmm,
        style: TextStyle(
          fontFamily: NbFonts.display,
          fontSize: 12.5,
          color: c.text3,
        ),
      ),
      title: Text(
        pista?.titulo ?? '…',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontFamily: NbFonts.ui, fontSize: 14, color: c.text),
      ),
      subtitle: Text(
        pista?.artistaNombre ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontFamily: NbFonts.ui, fontSize: 12, color: c.text3),
      ),
      trailing: guardable
          ? IconButton(
              tooltip: fav
                  ? tr('Quitar de favoritas')
                  : tr('Guardar en favoritas'),
              icon: Icon(
                fav ? AppIcons.heartFilled : AppIcons.heart,
                color: fav ? c.accent : c.text3,
              ),
              onPressed: () =>
                  ref.read(favoritesDaoProvider).setFavorita(pistaId, !fav),
            )
          : null,
    );
  }
}

class _Pie extends ConsumerWidget {
  const _Pie({required this.emisora});
  final EmisoraPropia emisora;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (!emisora.automatica && !emisora.delPc)
            TextButton.icon(
              onPressed: () async {
                await quitarEmisora(
                  ref.read(syncStateDaoProvider),
                  emisora.clave,
                );
                ref.read(radioControllerProvider.notifier).salir();
              },
              icon: const Icon(AppIcons.trash),
              label: Text(tr('Quitar esta emisora')),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Estática entre emisoras')),
            subtitle: Text(
              tr('El ruido de una radio de verdad al girar el dial'),
            ),
            value: ref.watch(_estaticaProvider).value ?? true,
            onChanged: (bool v) => ref
                .read(syncStateDaoProvider)
                .setValor(kRadioEstatica, v ? '1' : '0'),
          ),
          Text(
            emisora.delPc
                ? (emisora.porHorario
                      ? tr(
                          'Emisora de tu PC con programación por horario: cambia según la hora del día y suena idéntica en los dos.',
                        )
                      : tr(
                          'Emisora de tu PC: suena idéntica en los dos, a la misma hora.',
                        ))
                : tr(
                    'Sincroniza con NB Sound 1.1 o posterior en tu PC para recibir también las emisoras por energía, calma, redescubrimiento y por horario.',
                  ),
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 11.5,
              color: c.text3,
            ),
          ),
        ],
      ),
    );
  }
}

final StreamProvider<bool> _estaticaProvider = StreamProvider<bool>(
  (Ref ref) => ref
      .watch(syncStateDaoProvider)
      .watchValor(kRadioEstatica)
      .map((String? v) => v != '0'),
);

// ── En vivo ──────────────────────────────────────────────────────────────

class _VistaVivo extends ConsumerStatefulWidget {
  const _VistaVivo();

  @override
  ConsumerState<_VistaVivo> createState() => _VistaVivoState();
}

class _VistaVivoState extends ConsumerState<_VistaVivo> {
  final TextEditingController _texto = TextEditingController();
  Banda? _banda;
  List<EmisoraVivo>? _resultados;
  bool _buscando = false;
  bool _fallo = false;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _buscar() async {
    setState(() {
      _buscando = true;
      _fallo = false;
    });
    try {
      final List<EmisoraVivo> r = await buscarEnDirectorio(
        texto: _texto.text,
        banda: _banda,
      );
      if (mounted) {
        setState(() => _resultados = r);
      }
    } on RedNoPermitida {
      if (mounted) {
        setState(() => _fallo = true);
      }
    } on Object {
      if (mounted) {
        setState(() => _fallo = true);
      }
    } finally {
      if (mounted) {
        setState(() => _buscando = false);
      }
    }
  }

  Future<void> _escuchar(EmisoraVivo v) async {
    final FalloRadio? f = await ref
        .read(radioControllerProvider.notifier)
        .sintonizarVivo(v);
    if (!mounted) {
      return;
    }
    switch (f) {
      case FalloRadio.vivoEnPc:
        avisar(
          context,
          tr(
            'La radio en vivo suena en este teléfono: elige «Este teléfono» como destino para escucharla.',
          ),
        );
      case FalloRadio.redApagada:
        avisar(context, tr('Activa «Radio en vivo» para escucharla.'));
      case FalloRadio.sinPistas || FalloRadio.sinPc || null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final bool directorio = ref.watch(radioBrowserProvider);
    final bool vivo = ref.watch(radioEnVivoProvider);
    final List<EmisoraVivo> favoritas =
        ref.watch(favoritasVivoProvider).value ?? const <EmisoraVivo>[];
    final RadioState radio = ref.watch(radioControllerProvider);
    final List<TituloGuardado> guardados =
        ref.watch(titulosGuardadosProvider).value ?? const <TituloGuardado>[];
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: <Widget>[
        if (!directorio || !vivo) const _Permisos(),
        if (radio.vivo != null) _AhoraEnVivo(radio: radio),
        if (directorio) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              controller: _texto,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _buscar(),
              decoration: InputDecoration(
                hintText: tr('Busca una emisora por nombre'),
                prefixIcon: const Icon(AppIcons.search),
                suffixIcon: IconButton(
                  tooltip: tr('Buscar'),
                  icon: const Icon(AppIcons.chevronRight),
                  onPressed: _buscar,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 8,
              children: <Widget>[
                for (final (Banda?, String) b in <(Banda?, String)>[
                  (null, tr('Todas')),
                  (Banda.fm, 'FM'),
                  (Banda.am, 'AM'),
                ])
                  ChoiceChip(
                    label: Text(b.$2),
                    selected: _banda == b.$1,
                    onSelected: (_) {
                      setState(() => _banda = b.$1);
                      if (_resultados != null) {
                        _buscar();
                      }
                    },
                  ),
              ],
            ),
          ),
        ],
        if (favoritas.isNotEmpty) ...<Widget>[
          _Titulo(tr('Tus emisoras en vivo')),
          for (final EmisoraVivo v in favoritas)
            _FilaVivo(
              emisora: v,
              favorita: true,
              sonando: radio.vivo?.uuid == v.uuid,
              onEscuchar: () => _escuchar(v),
            ),
        ],
        if (_buscando)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator(color: c.accent)),
          )
        else if (_fallo)
          _Mensaje(
            texto: tr(
              'No se pudo consultar el directorio de radio. Revisa tu conexión a internet.',
            ),
          )
        else if (_resultados != null) ...<Widget>[
          _Titulo(tr('Resultados')),
          if (_resultados!.isEmpty)
            _Mensaje(
              texto: tr(
                'No hay emisoras con ese nombre que se puedan escuchar aquí.',
              ),
            ),
          for (final EmisoraVivo v in _resultados!)
            _FilaVivo(
              emisora: v,
              favorita: favoritas.any((EmisoraVivo f) => f.uuid == v.uuid),
              sonando: radio.vivo?.uuid == v.uuid,
              onEscuchar: () => _escuchar(v),
            ),
        ],
        if (guardados.isNotEmpty) ...<Widget>[
          _Titulo(tr('Lo que guardaste de la radio')),
          for (final TituloGuardado g in guardados.take(30))
            ListTile(
              dense: true,
              leading: Icon(AppIcons.star, color: c.text3),
              title: Text(g.titulo),
              subtitle: Text(g.emisora),
            ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text(
            tr(
              'La radio AM y FM llega por internet desde el directorio abierto Radio Browser, no por antena. Solo se muestran emisoras con conexión cifrada.',
            ),
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 11.5,
              color: c.text3,
            ),
          ),
        ),
      ],
    );
  }
}

class _Permisos extends ConsumerWidget {
  const _Permisos();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.bg2,
        borderRadius: BorderRadius.circular(context.estilo.radioTarjeta),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            tr('La radio en vivo usa internet'),
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: c.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              'Están apagados de fábrica. Al buscar, el directorio recibe lo que escribes; al escuchar, la emisora ve la dirección IP de tu conexión. Nada más sale del teléfono.',
            ),
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 12.5,
              color: c.text2,
            ),
          ),
          const RedRadioInterruptores(),
        ],
      ),
    );
  }
}

/// Los dos interruptores de red de la radio (también en Privacidad).
class RedRadioInterruptores extends ConsumerWidget {
  const RedRadioInterruptores({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: <Widget>[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Directorio de radio')),
          subtitle: Text(tr('Buscar emisoras en Radio Browser')),
          value: ref.watch(radioBrowserProvider),
          onChanged: (bool v) =>
              ref.read(radioBrowserProvider.notifier).fijar(v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Radio en vivo')),
          subtitle: Text(tr('Escuchar las emisoras que eliges')),
          value: ref.watch(radioEnVivoProvider),
          onChanged: (bool v) =>
              ref.read(radioEnVivoProvider.notifier).fijar(v),
        ),
      ],
    );
  }
}

class _AhoraEnVivo extends ConsumerWidget {
  const _AhoraEnVivo({required this.radio});
  final RadioState radio;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final EmisoraVivo v = radio.vivo!;
    final String? titulo = radio.tituloVivo;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.bg2,
        borderRadius: BorderRadius.circular(context.estilo.radioTarjeta),
        border: Border.all(color: c.accent),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            tr('Al aire'),
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: c.accent,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            v.nombre,
            style: TextStyle(
              fontFamily: NbFonts.display,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: c.text,
            ),
          ),
          if (frecuenciaVisible(v).isNotEmpty)
            Text(
              frecuenciaVisible(v),
              style: TextStyle(
                fontFamily: NbFonts.display,
                fontSize: 13,
                color: c.text3,
              ),
            ),
          const SizedBox(height: 8),
          Text(
            titulo == null || titulo.isEmpty
                ? tr('La emisora no anuncia qué suena.')
                : titulo,
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 14,
              color: c.text2,
            ),
          ),
          if (titulo != null && titulo.isNotEmpty)
            TextButton.icon(
              onPressed: () async {
                await guardarTitulo(
                  ref.read(syncStateDaoProvider),
                  titulo,
                  v.nombre,
                );
                if (context.mounted) {
                  avisar(context, tr('Guardado'));
                }
              },
              icon: const Icon(AppIcons.star),
              label: Text(tr('Guardar lo que suena')),
            ),
          TextButton(
            onPressed: () => ref.read(radioControllerProvider.notifier).salir(),
            child: Text(tr('Dejar la radio')),
          ),
        ],
      ),
    );
  }
}

class _FilaVivo extends ConsumerWidget {
  const _FilaVivo({
    required this.emisora,
    required this.favorita,
    required this.sonando,
    required this.onEscuchar,
  });

  final EmisoraVivo emisora;
  final bool favorita;
  final bool sonando;
  final VoidCallback onEscuchar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final String detalle = <String>[
      if (frecuenciaVisible(emisora).isNotEmpty) frecuenciaVisible(emisora),
      if (emisora.pais.isNotEmpty) emisora.pais,
      if (emisora.codec.isNotEmpty)
        emisora.bitrate > 0
            ? '${emisora.codec} ${emisora.bitrate} kbps'
            : emisora.codec,
    ].join(' · ');
    return ListTile(
      onTap: onEscuchar,
      leading: Icon(
        sonando ? AppIcons.volume : AppIcons.wifi,
        color: sonando ? c.accent : c.text2,
      ),
      title: Text(
        emisora.nombre,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontFamily: NbFonts.ui, fontSize: 14, color: c.text),
      ),
      subtitle: Text(
        detalle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontFamily: NbFonts.ui, fontSize: 12, color: c.text3),
      ),
      trailing: IconButton(
        tooltip: favorita
            ? tr('Quitar de tus emisoras')
            : tr('Guardar emisora'),
        icon: Icon(
          favorita ? AppIcons.starFilled : AppIcons.star,
          color: favorita ? c.accent : c.text3,
        ),
        onPressed: () =>
            alternarFavoritaVivo(ref.read(syncStateDaoProvider), emisora),
      ),
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
      child: Text(
        texto,
        style: TextStyle(
          fontFamily: NbFonts.display,
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: c.text,
        ),
      ),
    );
  }
}

class _Mensaje extends StatelessWidget {
  const _Mensaje({required this.texto});
  final String texto;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        texto,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: NbFonts.ui,
          fontSize: 13.5,
          color: c.text2,
          height: 1.4,
        ),
      ),
    );
  }
}
