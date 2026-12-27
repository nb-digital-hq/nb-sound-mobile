import 'dart:typed_data';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/i18n/i18n.dart';
import '../../../shared/theme/nb_colors.dart';
import '../../../shared/theme/nb_estilo.dart';
import '../../../shared/theme/nb_theme.dart';
import '../../../shared/theme/nb_tokens.dart';
import '../../../shared/widgets/app_icons.dart';
import '../../../shared/widgets/aviso.dart';
import '../../../shared/widgets/lector_qr.dart';
import '../../../shared/widgets/top_bar.dart';
import '../../profile/application/profile_providers.dart';
import '../application/fiesta_controller.dart';
import 'sala_view.dart';

/// Pestaña Fiesta. Sin sesión, invita a unirse a la fiesta que se enciende en
/// NB Sound del PC (enlace pegado, QR o el anuncio del PC vinculado). Con
/// sesión, es la sala completa de invitados en nativo: pedir, karaoke, letra,
/// A ciegas y reacciones. La sala vive en el PC; el teléfono no guarda nada y
/// la vista se cierra sola cuando la fiesta se apaga.
class FiestaScreen extends ConsumerStatefulWidget {
  const FiestaScreen({super.key, this.enlace, this.vista});

  /// Enlace recibido por un QR leído en otra vista o un enlace profundo.
  final String? enlace;

  /// Pestaña con la que abrir la sala, con los nombres de la página web del PC
  /// (`pedir`, `karaoke`, `letra`, `juego`).
  final String? vista;

  @override
  ConsumerState<FiestaScreen> createState() => _FiestaScreenState();
}

class _FiestaScreenState extends ConsumerState<FiestaScreen> {
  @override
  void initState() {
    super.initState();
    _quizaUnirse(widget.enlace, widget.vista);
  }

  @override
  void didUpdateWidget(FiestaScreen old) {
    super.didUpdateWidget(old);
    if (widget.enlace != old.enlace) {
      _quizaUnirse(widget.enlace, widget.vista);
    }
  }

  void _quizaUnirse(String? enlace, String? vista) {
    if (enlace == null || enlace.isEmpty) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unirseYAvisar(context, ref, enlace, vista: vistaDeLaWeb(vista));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // La fiesta terminó en el PC (o el teléfono salió de su red): se avisa una
    // vez, aunque se esté mirando otra pestaña.
    ref.listen<SesionFiesta?>(fiestaProvider, (
      SesionFiesta? antes,
      SesionFiesta? ahora,
    ) {
      if (antes != null &&
          ahora == null &&
          ref.read(fiestaProvider.notifier).ultimoFin == FinFiesta.termino) {
        avisar(context, tr('La fiesta terminó.'));
      }
    });
    final bool enSala = ref.watch(
      fiestaProvider.select((SesionFiesta? s) => s != null),
    );
    // Pestaña de la shell: el fondo lo pinta ella (con el ambiente de Nítido).
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: enSala ? const SalaView() : const _Bienvenida(),
      ),
    );
  }
}

/// Intenta unirse con [texto] y explica por qué no se pudo, si falla.
/// La pestaña de la página web del PC en la sala nativa (`juego` es A ciegas).
VistaFiesta? vistaDeLaWeb(String? v) => switch (v) {
  'pedir' => VistaFiesta.pedir,
  'karaoke' => VistaFiesta.karaoke,
  'letra' => VistaFiesta.letra,
  'juego' => VistaFiesta.ciegas,
  _ => null,
};

Future<void> unirseYAvisar(
  BuildContext context,
  WidgetRef ref,
  String texto, {
  VistaFiesta? vista,
}) async {
  final ResultadoUnirse r = await ref
      .read(fiestaProvider.notifier)
      .unirse(texto);
  if (!context.mounted) {
    return;
  }
  switch (r) {
    case ResultadoUnirse.ok:
      if (vista != null) {
        ref.read(fiestaProvider.notifier).elegirVista(vista);
      }
      // Limpia `?u=` de la ruta: el enlace no debe quedar en la navegación.
      if (GoRouterState.of(context).uri.queryParameters.isNotEmpty) {
        context.go('/fiesta');
      }
    case ResultadoUnirse.enlaceInvalido:
      avisar(
        context,
        tr('Ese no es un enlace del Modo fiesta de tu red local.'),
      );
    case ResultadoUnirse.caducado:
      avisar(context, tr('Esa fiesta ya terminó o el enlace caducó.'));
    case ResultadoUnirse.sinConexion:
      avisar(
        context,
        tr(
          'No se pudo conectar con la fiesta. Comprueba que estás en la misma red Wi-Fi que el PC.',
        ),
      );
  }
}

class _Bienvenida extends ConsumerStatefulWidget {
  const _Bienvenida();

  @override
  ConsumerState<_Bienvenida> createState() => _BienvenidaState();
}

class _BienvenidaState extends ConsumerState<_Bienvenida> {
  final TextEditingController _enlace = TextEditingController();
  bool _uniendo = false;

  @override
  void dispose() {
    _enlace.dispose();
    super.dispose();
  }

  Future<void> _unirse(String texto) async {
    if (_uniendo || texto.trim().isEmpty) {
      return;
    }
    setState(() => _uniendo = true);
    await unirseYAvisar(context, ref, texto);
    if (mounted) {
      setState(() => _uniendo = false);
    }
  }

  Future<void> _pegar() async {
    final ClipboardData? d = await Clipboard.getData(Clipboard.kTextPlain);
    final String? t = d?.text?.trim();
    if (t != null && t.isNotEmpty) {
      _enlace.text = t;
      await _unirse(t);
    }
  }

  Future<void> _escanear() async {
    final String? leido = await leerQr(
      context,
      indicacion: tr('Apunta al código QR de la fiesta en tu PC'),
    );
    if (leido != null && mounted) {
      await _unirse(leido);
    }
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final NbEstilo e = context.estilo;
    final Uri? delPc = ref.watch(fiestaDelPcProvider);
    return ListView(
      padding: const EdgeInsets.only(bottom: NbSpace.xxl),
      children: <Widget>[
        TopBar(
          title: tr('Fiesta'),
          onProfile: () => context.push('/profile'),
          avatarInicial: ref.watch(inicialPerfilProvider),
          avatarFoto: ref.watch(avatarPerfilProvider),
        ),
        const _Portada(),
        if (delPc != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              NbSpace.gutter,
              NbSpace.l,
              NbSpace.gutter,
              0,
            ),
            child: DecoratedBox(
              decoration: e.tarjeta(c, color: c.soft),
              child: Padding(
                padding: const EdgeInsets.all(NbSpace.l),
                child: Row(
                  children: <Widget>[
                    Icon(AppIcons.laptop, color: c.accent),
                    const SizedBox(width: NbSpace.m),
                    Expanded(
                      child: Text(
                        tr('Tu PC tiene una fiesta en marcha'),
                        style: TextStyle(
                          fontFamily: NbFonts.ui,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: c.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: NbSpace.s),
                    FilledButton(
                      onPressed: _uniendo
                          ? null
                          : () => _unirse(delPc.toString()),
                      child: Text(tr('Unirme')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        _Titulo(tr('Únete a una fiesta')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: NbSpace.gutter),
          child: TextField(
            controller: _enlace,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: _unirse,
            decoration: InputDecoration(
              hintText: tr('Pega aquí el enlace de la fiesta'),
              prefixIcon: Icon(AppIcons.link, color: c.text3, size: 20),
              suffixIcon: IconButton(
                tooltip: tr('Pegar'),
                onPressed: _uniendo ? null : _pegar,
                icon: Icon(AppIcons.pegar, color: c.text2, size: 20),
              ),
            ),
          ),
        ),
        const SizedBox(height: NbSpace.m),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: NbSpace.gutter),
          child: Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _uniendo ? null : _escanear,
                  icon: const Icon(AppIcons.qr, size: 20),
                  label: Text(tr('Escanear QR')),
                ),
              ),
              const SizedBox(width: NbSpace.m),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _uniendo ? null : () => _unirse(_enlace.text),
                  icon: _uniendo
                      ? SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: c.ink,
                          ),
                        )
                      : const Icon(AppIcons.fiesta, size: 20),
                  label: Text(tr('Unirme')),
                ),
              ),
            ],
          ),
        ),
        _Titulo(tr('Qué puedes hacer')),
        const _Funciones(),
        _Titulo(tr('Cómo funciona')),
        _Paso(
          n: 1,
          texto: tr('En NB Sound de tu PC, enciende el Modo fiesta.'),
        ),
        _Paso(
          n: 2,
          texto: tr(
            'Escanea su código QR o pega su enlace. El teléfono tiene que estar en la misma red Wi-Fi.',
          ),
        ),
        _Paso(
          n: 3,
          texto: tr(
            'Cuando la fiesta se apaga, esta vista se cierra sola. No se guarda nada en el teléfono.',
          ),
        ),
      ],
    );
  }
}

/// Cabecera festiva con el color del tema: confeti hecho con formas fijas
/// (sin animación) y el nombre del modo.
class _Portada extends StatelessWidget {
  const _Portada();

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final NbEstilo e = context.estilo;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: NbSpace.gutter),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(e.radioTarjeta),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[c.accent, c.accent2],
            ),
          ),
          child: CustomPaint(
            painter: _Confeti(c.ink.withValues(alpha: 0.16)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                NbSpace.xl,
                NbSpace.xl,
                NbSpace.xl,
                NbSpace.xl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: c.ink.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(AppIcons.fiesta, color: c.ink, size: 28),
                  ),
                  const SizedBox(height: NbSpace.l),
                  Text(
                    tr('Modo fiesta'),
                    style: TextStyle(
                      fontFamily: NbFonts.display,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: NbSpace.s),
                  Text(
                    tr(
                      'Pide canciones, canta en el karaoke con tu color, sigue la letra, juega A ciegas y reacciona a lo que suena.',
                    ),
                    style: TextStyle(
                      fontFamily: NbFonts.ui,
                      fontSize: 14,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                      color: c.ink.withValues(alpha: 0.86),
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

class _Confeti extends CustomPainter {
  _Confeti(this.color);
  final Color color;

  // Posiciones relativas fijas: el dibujo es el mismo en cada pintado.
  static const List<(double, double, double, int)> _piezas =
      <(double, double, double, int)>[
        (0.78, 0.10, 7, 0),
        (0.90, 0.30, 5, 1),
        (0.70, 0.36, 4, 2),
        (0.86, 0.58, 8, 1),
        (0.62, 0.14, 5, 2),
        (0.95, 0.80, 6, 0),
        (0.74, 0.72, 4, 2),
        (0.55, 0.05, 3, 0),
      ];

  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()..color = color;
    for (final (double x, double y, double r, int forma) in _piezas) {
      final Offset o = Offset(size.width * x, size.height * y);
      switch (forma) {
        case 0:
          canvas.drawCircle(o, r, p);
        case 1:
          canvas.save();
          canvas.translate(o.dx, o.dy);
          canvas.rotate(0.6);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: r * 2.4, height: r),
              Radius.circular(r / 2),
            ),
            p,
          );
          canvas.restore();
        default:
          canvas.drawPath(
            Path()
              ..moveTo(o.dx, o.dy - r)
              ..lineTo(o.dx + r, o.dy + r)
              ..lineTo(o.dx - r, o.dy + r)
              ..close(),
            p,
          );
      }
    }
  }

  @override
  bool shouldRepaint(_Confeti old) => old.color != color;
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        NbSpace.gutter,
        NbSpace.xl,
        NbSpace.gutter,
        NbSpace.m,
      ),
      child: Text(
        texto,
        style: TextStyle(
          fontFamily: NbFonts.display,
          fontSize: 19,
          fontWeight: FontWeight.w800,
          color: c.text,
        ),
      ),
    );
  }
}

/// Las cuatro cosas que se hacen en la sala, en una cuadrícula de 2 × 2.
class _Funciones extends StatelessWidget {
  const _Funciones();

  @override
  Widget build(BuildContext context) {
    final List<(IconData, String, String)> f = <(IconData, String, String)>[
      (
        AppIcons.queue,
        tr('Pedir'),
        tr('Busca en la música del PC y pídela, con dedicatoria si quieres.'),
      ),
      (
        AppIcons.mic,
        tr('Karaoke'),
        tr('Apúntate a cantar, solo o en dúo, con tu color.'),
      ),
      (
        AppIcons.lyrics,
        tr('Letra'),
        tr('La letra sincronizada, pintada según quién canta.'),
      ),
      (
        AppIcons.juego,
        tr('A ciegas'),
        tr('Adivina la canción antes que nadie y suma puntos.'),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: NbSpace.gutter),
      child: Column(
        children: <Widget>[
          for (int fila = 0; fila < 2; fila++) ...<Widget>[
            if (fila > 0) const SizedBox(height: NbSpace.m),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Expanded(child: _Funcion(dato: f[fila * 2])),
                  const SizedBox(width: NbSpace.m),
                  Expanded(child: _Funcion(dato: f[fila * 2 + 1])),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Funcion extends StatelessWidget {
  const _Funcion({required this.dato});
  final (IconData, String, String) dato;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final (IconData icono, String titulo, String texto) = dato;
    return DecoratedBox(
      decoration: context.estilo.tarjeta(c),
      child: Padding(
        padding: const EdgeInsets.all(NbSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(icono, color: c.accent, size: 24),
            const SizedBox(height: NbSpace.s),
            Text(
              titulo,
              style: TextStyle(
                fontFamily: NbFonts.display,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: c.text,
              ),
            ),
            const SizedBox(height: NbSpace.xs),
            Text(
              texto,
              style: TextStyle(
                fontFamily: NbFonts.ui,
                fontSize: 12.5,
                height: 1.4,
                color: c.text2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Paso extends StatelessWidget {
  const _Paso({required this.n, required this.texto});
  final int n;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        NbSpace.gutter,
        0,
        NbSpace.gutter,
        NbSpace.m,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.soft, shape: BoxShape.circle),
            child: Text(
              '$n',
              style: TextStyle(
                fontFamily: NbFonts.display,
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: c.accent,
              ),
            ),
          ),
          const SizedBox(width: NbSpace.m),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: NbSpace.xs),
              child: Text(
                texto,
                style: TextStyle(
                  fontFamily: NbFonts.ui,
                  fontSize: 14,
                  height: 1.45,
                  color: c.text2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Un QR en blanco y negro, dibujado módulo a módulo con el codificador local
/// (zxing). Sin red ni imágenes remotas.
class QrSuite extends StatelessWidget {
  const QrSuite({super.key, required this.texto, required this.lado});

  final String texto;
  final double lado;

  @override
  Widget build(BuildContext context) {
    final Encode e = zx.encodeBarcode(
      contents: texto,
      params: EncodeParams(
        format: Format.qrCode,
        width: 1,
        height: 1,
        margin: 0,
        eccLevel: EccLevel.medium,
      ),
    );
    final Uint8List? datos = e.data;
    final int ancho = e.width ?? 0;
    final int alto = e.height ?? 0;
    if (!e.isValid || datos == null || ancho <= 0 || alto <= 0) {
      return SizedBox.square(dimension: lado);
    }
    return Semantics(
      image: true,
      label: tr('Código QR'),
      child: CustomPaint(
        size: Size.square(lado),
        painter: _Qr(datos, ancho, alto),
      ),
    );
  }
}

class _Qr extends CustomPainter {
  _Qr(this.datos, this.ancho, this.alto);
  final Uint8List datos;
  final int ancho;
  final int alto;

  @override
  void paint(Canvas canvas, Size size) {
    final double m = size.width / ancho;
    // Un QR se lee en negro sobre blanco, sea cual sea el tema.
    final Paint negro = Paint()..color = Colors.black;
    for (int y = 0; y < alto; y++) {
      for (int x = 0; x < ancho; x++) {
        if (datos[y * ancho + x] < 128) {
          canvas.drawRect(Rect.fromLTWH(x * m, y * m, m + 0.5, m + 0.5), negro);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Qr old) => !identical(old.datos, datos);
}
