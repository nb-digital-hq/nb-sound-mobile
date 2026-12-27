import 'dart:async';

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/network/salidas.dart';
import '../../../shared/theme/nb_colors.dart';
import '../../../shared/theme/nb_estilo.dart';
import '../../../shared/theme/nb_theme.dart';
import '../../../shared/theme/nb_tokens.dart';
import '../../../shared/widgets/app_icons.dart';
import '../../../shared/widgets/aviso.dart';
import '../../../shared/widgets/chip_pill.dart';
import '../../../shared/widgets/sheet.dart';
import '../../../shared/widgets/top_bar.dart';
import '../../profile/application/profile_providers.dart';
import '../application/fiesta_controller.dart';
import '../domain/sala.dart';
import 'fiesta_screen.dart' show QrSuite;

/// La sala de invitados en nativo. Arriba lo que suena y quién eres en la
/// fiesta; en medio, Pedir, Karaoke, Letra y A ciegas; abajo, las reacciones.
class SalaView extends ConsumerWidget {
  const SalaView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final VistaFiesta vista = ref.watch(
      fiestaProvider.select((SesionFiesta? s) => s?.vista ?? VistaFiesta.pedir),
    );
    final FiestaController f = ref.read(fiestaProvider.notifier);
    return Column(
      children: <Widget>[
        TopBar(
          title: tr('Fiesta'),
          onProfile: () => context.push('/profile'),
          avatarInicial: ref.watch(inicialPerfilProvider),
          avatarFoto: ref.watch(avatarPerfilProvider),
          trailing: const _BotonSalir(),
        ),
        const _Sonando(),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(
              NbSpace.gutter,
              NbSpace.s,
              NbSpace.gutter,
              NbSpace.s,
            ),
            children: <Widget>[
              for (final (VistaFiesta v, IconData i, String t)
                  in <(VistaFiesta, IconData, String)>[
                    (VistaFiesta.pedir, AppIcons.queue, tr('Pedir')),
                    (VistaFiesta.karaoke, AppIcons.mic, tr('Karaoke')),
                    (VistaFiesta.letra, AppIcons.lyrics, tr('Letra')),
                    (VistaFiesta.ciegas, AppIcons.juego, tr('A ciegas')),
                  ]) ...<Widget>[
                ChipPill(
                  label: t,
                  icon: i,
                  active: vista == v,
                  onTap: () => f.elegirVista(v),
                ),
                const SizedBox(width: NbSpace.s),
              ],
            ],
          ),
        ),
        Expanded(
          child: switch (vista) {
            VistaFiesta.pedir => const _VistaPedir(),
            VistaFiesta.karaoke => const _VistaKaraoke(),
            VistaFiesta.letra => const LetraSala(),
            VistaFiesta.ciegas => const _VistaCiegas(),
          },
        ),
        const _Reacciones(),
      ],
    );
  }
}

/// «Salir» siempre a la vista: la persona decide cuándo deja la fiesta.
class _BotonSalir extends ConsumerWidget {
  const _BotonSalir();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    return TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: c.text,
        backgroundColor: c.bg2,
        padding: const EdgeInsets.symmetric(horizontal: NbSpace.m),
        shape: context.estilo.formaChip(side: BorderSide(color: c.line)),
      ),
      onPressed: () => ref.read(fiestaProvider.notifier).salir(),
      icon: const Icon(AppIcons.salir, size: 18),
      label: Text(tr('Salir de la fiesta')),
    );
  }
}

/// Lo que suena en el PC, mi color y mi nombre en la fiesta, e Invitar.
class _Sonando extends ConsumerWidget {
  const _Sonando();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final NbEstilo e = context.estilo;
    final SesionFiesta? s = ref.watch(fiestaProvider);
    if (s == null) {
      return const SizedBox.shrink();
    }
    final SonandoFiesta? p = s.estado.sonando;
    final String etiqueta = s.sala.emisora != null || s.sala.tituloVivo != null
        ? '${tr('En la radio')} · ${s.sala.emisora ?? ''}'
        : (p == null ? tr('En pausa') : tr('Sonando ahora'));
    final String titulo = p?.titulo ?? s.sala.tituloVivo ?? tr('En pausa');
    final Color mio = NbPaletaFiesta.de(s.sala.miColor);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: NbSpace.gutter),
      child: DecoratedBox(
        decoration: e.tarjeta(c),
        child: Padding(
          padding: const EdgeInsets.all(NbSpace.m),
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(e.radioControl),
                    child: SizedBox.square(
                      dimension: 64,
                      child: p != null && p.tienePortada
                          ? Image(
                              image: portadaDeFiesta(
                                s.enlace,
                                p.id,
                                invitado: s.invitado,
                              ),
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              errorBuilder: (_, _, _) => _SinPortada(c: c),
                            )
                          : _SinPortada(c: c),
                    ),
                  ),
                  const SizedBox(width: NbSpace.m),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          etiqueta.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: NbFonts.ui,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                            color: c.accent,
                          ),
                        ),
                        const SizedBox(height: NbSpace.xxs),
                        Text(
                          titulo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: NbFonts.display,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: c.text,
                          ),
                        ),
                        if (p != null)
                          Text(
                            p.album == null
                                ? p.artista
                                : '${p.artista} · ${p.album}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: NbFonts.ui,
                              fontSize: 13,
                              color: c.text2,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              Divider(height: NbSpace.xl, color: c.line),
              Row(
                children: <Widget>[
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(e.radioControl),
                      onTap: () => _cambiarNombre(context, ref, s.alias),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: NbSpace.xs,
                        ),
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: mio,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: NbSpace.s),
                            Flexible(
                              child: Text(
                                s.alias.isEmpty ? tr('Pon tu nombre') : s.alias,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: NbFonts.ui,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: s.alias.isEmpty ? c.accent : c.text,
                                ),
                              ),
                            ),
                            const SizedBox(width: NbSpace.xs),
                            Icon(AppIcons.edit, size: 16, color: c.text3),
                          ],
                        ),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _invitar(context, s.enlace),
                    icon: const Icon(AppIcons.qr, size: 18),
                    label: Text(tr('Invitar')),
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

class _SinPortada extends StatelessWidget {
  const _SinPortada({required this.c});
  final NbColors c;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: c.bg3,
    child: Icon(AppIcons.trackFallback, color: c.text3, size: 28),
  );
}

/// El nombre con el que pides, cantas y juegas. Empieza con el de tu perfil y
/// solo vale para esta fiesta.
Future<void> _cambiarNombre(
  BuildContext context,
  WidgetRef ref,
  String actual,
) async {
  final TextEditingController t = TextEditingController(text: actual);
  final String? nuevo = await mostrarHojaMenu<String>(
    context,
    builder: (BuildContext ctx) => Padding(
      padding: EdgeInsets.fromLTRB(
        NbSpace.gutter,
        0,
        NbSpace.gutter,
        NbSpace.gutter + MediaQuery.viewInsetsOf(ctx).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            tr('Tu nombre en la fiesta'),
            style: TextStyle(
              fontFamily: NbFonts.display,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: ctx.nb.text,
            ),
          ),
          const SizedBox(height: NbSpace.m),
          TextField(
            controller: t,
            autofocus: true,
            maxLength: 24,
            textInputAction: TextInputAction.done,
            onSubmitted: (String v) => Navigator.of(ctx).pop(v),
            decoration: InputDecoration(
              hintText: tr('Tu nombre (para pedir, cantar y jugar)'),
            ),
          ),
          const SizedBox(height: NbSpace.s),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(t.text),
            child: Text(tr('Guardar')),
          ),
        ],
      ),
    ),
  );
  t.dispose();
  if (nuevo != null) {
    ref.read(fiestaProvider.notifier).cambiarAlias(nuevo);
  }
}

/// Hoja con el QR de la fiesta, para que otra persona se una desde su teléfono.
Future<void> _invitar(
  BuildContext context,
  Uri enlace,
) => mostrarHojaMenu<void>(
  context,
  builder: (BuildContext ctx) {
    final NbColors c = ctx.nb;
    return Padding(
      padding: const EdgeInsets.fromLTRB(NbSpace.xl, 0, NbSpace.xl, NbSpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            tr('Invita a la fiesta'),
            style: TextStyle(
              fontFamily: NbFonts.display,
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: c.text,
            ),
          ),
          const SizedBox(height: NbSpace.s),
          Text(
            tr(
              'Que lo escaneen con la cámara: entran desde el navegador o desde NB Sound, sin instalar nada más.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 13.5,
              height: 1.4,
              color: c.text2,
            ),
          ),
          const SizedBox(height: NbSpace.l),
          DecoratedBox(
            // El QR necesita fondo blanco para leerse con cualquier tema.
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(ctx.estilo.radioTarjeta),
            ),
            child: Padding(
              padding: const EdgeInsets.all(NbSpace.l),
              child: QrSuite(texto: enlace.toString(), lado: 220),
            ),
          ),
        ],
      ),
    );
  },
);

// ── Pedir ───────────────────────────────────────────────────────────────

class _VistaPedir extends ConsumerStatefulWidget {
  const _VistaPedir();

  @override
  ConsumerState<_VistaPedir> createState() => _VistaPedirState();
}

class _VistaPedirState extends ConsumerState<_VistaPedir> {
  final TextEditingController _q = TextEditingController();
  final TextEditingController _dedicatoria = TextEditingController();
  Timer? _espera;
  List<PistaFiesta> _resultados = const <PistaFiesta>[];
  final Set<int> _enviando = <int>{};

  @override
  void initState() {
    super.initState();
    _buscar('');
  }

  @override
  void dispose() {
    _espera?.cancel();
    _q.dispose();
    _dedicatoria.dispose();
    super.dispose();
  }

  Future<void> _buscar(String q) async {
    final List<PistaFiesta> r = await ref
        .read(fiestaProvider.notifier)
        .buscar(q);
    if (mounted) {
      setState(() => _resultados = r);
    }
  }

  Future<void> _pedir(PistaFiesta p) async {
    setState(() => _enviando.add(p.id));
    final ResultadoEnvio r = await ref
        .read(fiestaProvider.notifier)
        .pedir(p.id, dedicatoria: _dedicatoria.text);
    if (!mounted) {
      return;
    }
    switch (r) {
      case ResultadoEnvio.ok:
        _dedicatoria.clear();
        avisar(context, tr('Petición enviada.'));
      case ResultadoEnvio.espera:
        avisar(
          context,
          tr('Espera unos segundos o a que se acepten tus peticiones.'),
        );
      default:
        avisar(context, tr('No se pudo enviar. Inténtalo de nuevo.'));
    }
    // Pausa breve antes de poder volver a pedir, como en la página web.
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) {
      setState(() => _enviando.remove(p.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<PeticionFiesta> cola = ref.watch(
      fiestaProvider.select(
        (SesionFiesta? s) => s?.estado.peticiones ?? const <PeticionFiesta>[],
      ),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        NbSpace.gutter,
        NbSpace.xs,
        NbSpace.gutter,
        NbSpace.l,
      ),
      children: <Widget>[
        _Ayuda(
          tr(
            'Busca una canción y pídela. Si quieres, añade una dedicatoria: el locutor la leerá cuando suene.',
          ),
        ),
        TextField(
          controller: _q,
          textInputAction: TextInputAction.search,
          onChanged: (String v) {
            _espera?.cancel();
            _espera = Timer(
              const Duration(milliseconds: 300),
              () => _buscar(v),
            );
          },
          decoration: InputDecoration(
            hintText: tr('Buscar canción o artista…'),
            prefixIcon: const Icon(AppIcons.search, size: 20),
          ),
        ),
        const SizedBox(height: NbSpace.s),
        TextField(
          controller: _dedicatoria,
          maxLength: 140,
          decoration: InputDecoration(
            hintText: tr('Dedicatoria (opcional): la leerá el locutor'),
            prefixIcon: const Icon(AppIcons.corazon, size: 20),
            counterText: '',
          ),
        ),
        const SizedBox(height: NbSpace.s),
        for (final PistaFiesta p in _resultados)
          _FilaPista(
            pista: p,
            accion: tr('Pedir'),
            ocupado: _enviando.contains(p.id),
            onAccion: () => _pedir(p),
          ),
        if (cola.isNotEmpty) ...<Widget>[
          _Seccion(tr('Peticiones de la fiesta')),
          for (final PeticionFiesta s in cola)
            _FilaTexto(
              titulo: s.titulo,
              detalle: <String>[
                s.artista,
                if (s.alias != null) '${tr('por')} ${s.alias}',
              ].join(' · '),
              estado: s.aceptada ? tr('En cola') : tr('Pendiente'),
              resaltado: s.aceptada,
            ),
        ],
      ],
    );
  }
}

// ── Karaoke ─────────────────────────────────────────────────────────────

class _VistaKaraoke extends ConsumerStatefulWidget {
  const _VistaKaraoke();

  @override
  ConsumerState<_VistaKaraoke> createState() => _VistaKaraokeState();
}

class _VistaKaraokeState extends ConsumerState<_VistaKaraoke> {
  final TextEditingController _q = TextEditingController();
  final TextEditingController _pareja = TextEditingController();
  Timer? _espera;
  List<PistaFiesta> _resultados = const <PistaFiesta>[];
  bool _buscado = false;
  bool _enviando = false;

  @override
  void dispose() {
    _espera?.cancel();
    _q.dispose();
    _pareja.dispose();
    super.dispose();
  }

  Future<void> _buscar(String q) async {
    final List<PistaFiesta> r = await ref
        .read(fiestaProvider.notifier)
        .buscar(q, soloKaraoke: true);
    if (mounted) {
      setState(() {
        _resultados = r;
        _buscado = q.trim().isNotEmpty;
      });
    }
  }

  Future<void> _cantar(PistaFiesta p) async {
    final FiestaController f = ref.read(fiestaProvider.notifier);
    if (ref.read(fiestaProvider)?.alias.isEmpty ?? true) {
      avisar(context, tr('Escribe tu nombre para apuntarte.'));
      await _cambiarNombre(context, ref, '');
      return;
    }
    setState(() => _enviando = true);
    final ResultadoEnvio r = await f.cantar(p.id, pareja: _pareja.text);
    if (!mounted) {
      return;
    }
    avisar(context, switch (r) {
      ResultadoEnvio.ok => tr('¡Apuntado! Mira la letra cuando te toque.'),
      ResultadoEnvio.yaTienes => tr('Ya tienes un turno en espera.'),
      ResultadoEnvio.sinKaraoke => tr(
        'Ninguna canción con karaoke preparado coincide. Pide al anfitrión que la prepare.',
      ),
      ResultadoEnvio.espera => tr(
        'Espera unos segundos o a que se acepten tus peticiones.',
      ),
      ResultadoEnvio.nombreFalta => tr('Escribe tu nombre para apuntarte.'),
      ResultadoEnvio.error => tr('No se pudo enviar. Inténtalo de nuevo.'),
    });
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) {
      setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final SalaFiesta sala = ref.watch(
      fiestaProvider.select((SesionFiesta? s) => s?.sala ?? const SalaFiesta()),
    );
    final List<TurnoFiesta> turnos = sala.turnos
        .where((TurnoFiesta t) => t.estado != EstadoTurnoFiesta.hecho)
        .toList();
    final TurnoFiesta? cantando = sala.cantando;
    final String estado = sala.yoCanto
        ? tr('¡Te toca cantar!')
        : sala.miTurno != null
        ? tr('Te toca en el puesto {n}.', <String, Object?>{'n': sala.miTurno})
        : tr('Apúntate a cantar: elige una canción.');
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        NbSpace.gutter,
        NbSpace.xs,
        NbSpace.gutter,
        NbSpace.l,
      ),
      children: <Widget>[
        DecoratedBox(
          decoration: context.estilo.tarjeta(
            c,
            color: sala.yoCanto ? c.soft : null,
          ),
          child: Padding(
            padding: const EdgeInsets.all(NbSpace.l),
            child: Row(
              children: <Widget>[
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: NbPaletaFiesta.de(sala.miColor),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    AppIcons.mic,
                    color: Colors.black87,
                    size: 20,
                  ),
                ),
                const SizedBox(width: NbSpace.m),
                Expanded(
                  child: Text(
                    estado,
                    style: TextStyle(
                      fontFamily: NbFonts.ui,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: c.text,
                    ),
                  ),
                ),
                if (sala.miTurno != null)
                  TextButton(
                    onPressed: () =>
                        ref.read(fiestaProvider.notifier).dejarTurno(),
                    child: Text(tr('Dejar mi turno')),
                  ),
              ],
            ),
          ),
        ),
        if (cantando != null && cantando.cantantes.length > 1)
          _Batalla(turno: cantando),
        const SizedBox(height: NbSpace.m),
        _Ayuda(
          tr(
            'Elige la canción que quieres cantar. Cuando te toque, la letra se abre sola con tu color.',
          ),
        ),
        TextField(
          controller: _pareja,
          maxLength: 24,
          decoration: InputDecoration(
            hintText: tr('Con quién cantas (opcional, para un dúo)'),
            prefixIcon: const Icon(AppIcons.user, size: 20),
            counterText: '',
          ),
        ),
        const SizedBox(height: NbSpace.s),
        TextField(
          controller: _q,
          textInputAction: TextInputAction.search,
          onChanged: (String v) {
            _espera?.cancel();
            _espera = Timer(
              const Duration(milliseconds: 300),
              () => _buscar(v),
            );
          },
          decoration: InputDecoration(
            hintText: tr('Busca la canción que quieres cantar…'),
            prefixIcon: const Icon(AppIcons.search, size: 20),
          ),
        ),
        const SizedBox(height: NbSpace.s),
        if (_buscado && _resultados.isEmpty)
          _Ayuda(
            tr(
              'Ninguna canción con karaoke preparado coincide. Pide al anfitrión que la prepare.',
            ),
          ),
        for (final PistaFiesta p in _resultados)
          _FilaPista(
            pista: p,
            accion: tr('Cantar'),
            ocupado: _enviando,
            onAccion: () => _cantar(p),
          ),
        _Seccion(tr('Turnos')),
        if (turnos.isEmpty)
          _Ayuda(tr('Nadie se ha apuntado todavía.'))
        else
          for (final TurnoFiesta t in turnos)
            _FilaTexto(
              titulo: t.cantantes
                  .map((CantanteFiesta x) => x.alias)
                  .join(' + '),
              detalle: <String>[
                if (t.estado == EstadoTurnoFiesta.cantando) tr('Cantando'),
                t.titulo,
                t.artista,
              ].join(' · '),
              colores: <int>[
                for (final CantanteFiesta x in t.cantantes) x.color,
              ],
              resaltado: t.estado == EstadoTurnoFiesta.cantando,
            ),
      ],
    );
  }
}

/// Batalla de coros: qué lado del dúo se lleva más reacciones mientras canta.
class _Batalla extends StatelessWidget {
  const _Batalla({required this.turno});
  final TurnoFiesta turno;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final int total = turno.aplausos.fold<int>(0, (int a, int b) => a + b);
    return Padding(
      padding: const EdgeInsets.only(top: NbSpace.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            tr('Batalla de coros'),
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: c.text2,
            ),
          ),
          const SizedBox(height: NbSpace.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(NbRadius.pill),
            child: SizedBox(
              height: 10,
              child: Row(
                children: <Widget>[
                  for (int i = 0; i < turno.cantantes.length; i++)
                    Expanded(
                      flex: total == 0
                          ? 1
                          : (i < turno.aplausos.length
                                    ? turno.aplausos[i]
                                    : 0) +
                                1,
                      child: ColoredBox(
                        color: NbPaletaFiesta.de(turno.cantantes[i].color),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Letra ───────────────────────────────────────────────────────────────

/// Letra de lo que suena en la fiesta, pintada y seguida por palabra.
class LetraSala extends ConsumerStatefulWidget {
  const LetraSala({super.key});

  @override
  ConsumerState<LetraSala> createState() => _LetraSalaState();
}

class _LetraSalaState extends ConsumerState<LetraSala>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ScrollController _scroll = ScrollController();
  final Map<int, GlobalKey> _claves = <int, GlobalKey>{};
  double _ms = 0;
  int _linea = -1;

  @override
  void initState() {
    super.initState();
    // El reloj solo corre con la letra a la vista y mientras suena: en pausa
    // la posición no avanza y no hay nada que repintar.
    _ticker = createTicker((_) => _avanzar());
    _ms = ref.read(fiestaProvider.notifier).msAhora();
    // En pausa el reloj no corre: el verso actual se busca igual al abrir.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _linea = ref.read(fiestaProvider)?.letra.lineaEn(_ms) ?? -1;
        _llevarA(_linea);
      }
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _avanzar() {
    final double ms = ref.read(fiestaProvider.notifier).msAhora();
    final int linea = ref.read(fiestaProvider)?.letra.lineaEn(ms) ?? -1;
    if ((ms - _ms).abs() < 40 && linea == _linea) {
      return;
    }
    setState(() => _ms = ms);
    if (linea != _linea) {
      _linea = linea;
      _llevarA(linea);
    }
  }

  /// Lleva el verso [linea] a la vista. La lista solo construye lo que se ve:
  /// si se abre con la canción empezada, el verso aún no existe, así que se
  /// salta hacia él desde el más cercano que sí está y se vuelve a intentar.
  void _llevarA(int linea, [int intentos = 6]) {
    if (linea < 0 || !_scroll.hasClients) {
      return;
    }
    final BuildContext? ctx = _claves[linea]?.currentContext;
    if (ctx != null) {
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.4,
          duration: NbMotion.of(context, NbMotion.standard),
          curve: NbMotion.ease,
        ),
      );
      return;
    }
    final Iterable<int> puestos = _claves.entries
        .where((MapEntry<int, GlobalKey> e) => e.value.currentContext != null)
        .map((MapEntry<int, GlobalKey> e) => e.key);
    if (puestos.isEmpty || intentos == 0) {
      return;
    }
    final int cerca = puestos.reduce(
      (int a, int b) => (a - linea).abs() < (b - linea).abs() ? a : b,
    );
    final double alto =
        _claves[cerca]!.currentContext!.size?.height ?? NbSpace.xxl;
    final ScrollPosition pos = _scroll.position;
    _scroll.jumpTo(
      (pos.pixels + (linea - cerca) * alto).clamp(0, pos.maxScrollExtent),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && linea == _linea) {
        _llevarA(linea, intentos - 1);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final SesionFiesta? s = ref.watch(fiestaProvider);
    final bool suena = s?.sala.sonando ?? false;
    if (suena && !_ticker.isActive) {
      _ticker.start();
    } else if (!suena && _ticker.isActive) {
      _ticker.stop();
      _ms = ref.read(fiestaProvider.notifier).msAhora();
    }
    final LetraFiesta letra = s?.letra ?? const LetraFiesta();
    if (letra.lineas.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(NbSpace.xxl),
          child: Text(
            tr('Esta canción no tiene letra sincronizada.'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 14.5,
              color: c.text3,
            ),
          ),
        ),
      );
    }
    final int actual = letra.lineaEn(_ms);
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(
        NbSpace.gutter,
        NbSpace.l,
        NbSpace.gutter,
        NbSpace.xxl * 4,
      ),
      itemCount: letra.lineas.length,
      itemBuilder: (BuildContext context, int i) {
        final LineaFiesta l = letra.lineas[i];
        final List<int> quien = letra.coloresDe(i);
        final Color pintado = quien.isEmpty
            ? c.accent
            : NbPaletaFiesta.de(quien.first);
        final bool esActual = i == actual;
        return Padding(
          key: _claves.putIfAbsent(i, GlobalKey.new),
          padding: const EdgeInsets.symmetric(vertical: NbSpace.s),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // Quién canta la línea: uno o los dos colores del dúo.
              SizedBox(
                width: 14,
                child: Column(
                  children: <Widget>[
                    for (final int k in quien)
                      Container(
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(top: NbSpace.s),
                        decoration: BoxDecoration(
                          color: NbPaletaFiesta.de(k),
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      for (int k = 0; k < l.palabras.length; k++)
                        TextSpan(
                          text: (k > 0 ? ' ' : '') + l.palabras[k].texto,
                          style: TextStyle(
                            color:
                                i < actual ||
                                    (esActual &&
                                        (l.palabras[k].inicioMs ?? 1 << 40) <=
                                            _ms)
                                ? pintado
                                : (esActual ? c.text : c.text3),
                          ),
                        ),
                    ],
                  ),
                  style: TextStyle(
                    fontFamily: NbFonts.display,
                    fontSize: esActual ? 24 : 20,
                    height: 1.3,
                    fontWeight: esActual ? FontWeight.w800 : FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── A ciegas ────────────────────────────────────────────────────────────

class _VistaCiegas extends ConsumerStatefulWidget {
  const _VistaCiegas();

  @override
  ConsumerState<_VistaCiegas> createState() => _VistaCiegasState();
}

class _VistaCiegasState extends ConsumerState<_VistaCiegas> {
  final TextEditingController _intento = TextEditingController();
  bool _enviando = false;

  @override
  void dispose() {
    _intento.dispose();
    super.dispose();
  }

  Future<void> _probar() async {
    if (_enviando || _intento.text.trim().isEmpty) {
      return;
    }
    setState(() => _enviando = true);
    final ResultadoIntento r = await ref
        .read(fiestaProvider.notifier)
        .intentar(_intento.text);
    if (!mounted) {
      return;
    }
    if (r == ResultadoIntento.acierto) {
      _intento.clear();
    }
    avisar(context, switch (r) {
      ResultadoIntento.acierto => tr('¡Acertaste!'),
      ResultadoIntento.cerca => tr('Casi…'),
      ResultadoIntento.fallo => tr('No es esa.'),
      ResultadoIntento.espera => tr(
        'Espera unos segundos o a que se acepten tus peticiones.',
      ),
      ResultadoIntento.error => tr('No se pudo enviar. Inténtalo de nuevo.'),
    });
    setState(() => _enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final CiegasFiesta j = ref.watch(
      fiestaProvider.select(
        (SesionFiesta? s) => s?.ciegas ?? const CiegasFiesta(),
      ),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        NbSpace.gutter,
        NbSpace.xs,
        NbSpace.gutter,
        NbSpace.l,
      ),
      children: <Widget>[
        Text(
          j.activa
              ? tr('Canción {n} de {t}', <String, Object?>{
                  'n': j.indice + 1,
                  't': j.total,
                })
              : tr('El anfitrión no ha empezado una partida.'),
          style: TextStyle(
            fontFamily: NbFonts.display,
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: c.text,
          ),
        ),
        if (j.indicios.isNotEmpty) ...<Widget>[
          const SizedBox(height: NbSpace.m),
          Wrap(
            spacing: NbSpace.s,
            runSpacing: NbSpace.s,
            children: <Widget>[
              for (final String x in j.indicios) ChipPill(label: x),
            ],
          ),
        ],
        const SizedBox(height: NbSpace.l),
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _intento,
                enabled: j.activa,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _probar(),
                decoration: InputDecoration(hintText: tr('¿Qué canción es?')),
              ),
            ),
            const SizedBox(width: NbSpace.s),
            FilledButton(
              onPressed: j.activa && !_enviando ? _probar : null,
              child: Text(tr('Probar')),
            ),
          ],
        ),
        _Seccion(tr('Marcador')),
        if (j.marcador.isEmpty)
          _Ayuda(tr('Aún nadie ha puntuado.'))
        else
          for (final JugadorFiesta x in j.marcador)
            _FilaTexto(
              titulo: x.alias,
              colores: <int>[x.color],
              estado: '${x.puntos}',
              resaltado: true,
            ),
      ],
    );
  }
}

// ── Reacciones ──────────────────────────────────────────────────────────

class _Reacciones extends ConsumerStatefulWidget {
  const _Reacciones();

  @override
  ConsumerState<_Reacciones> createState() => _ReaccionesState();
}

class _ReaccionesState extends ConsumerState<_Reacciones> {
  final Set<ReaccionFiesta> _enfriando = <ReaccionFiesta>{};

  Future<void> _reaccionar(ReaccionFiesta r) async {
    setState(() => _enfriando.add(r));
    await ref.read(fiestaProvider.notifier).reaccionar(r);
    // El PC admite una reacción cada 1,5 s por invitado.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (mounted) {
      setState(() => _enfriando.remove(r));
    }
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final List<int> n = ref.watch(
      fiestaProvider.select(
        (SesionFiesta? s) => s?.sala.reacciones ?? const <int>[0, 0, 0, 0],
      ),
    );
    final List<(ReaccionFiesta, IconData, String)> r =
        <(ReaccionFiesta, IconData, String)>[
          (ReaccionFiesta.aplauso, AppIcons.aplauso, tr('Aplausos')),
          (ReaccionFiesta.fuego, AppIcons.fuego, tr('Fuego')),
          (ReaccionFiesta.corazon, AppIcons.corazon, tr('Corazones')),
          (ReaccionFiesta.risa, AppIcons.risa, tr('Risas')),
        ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.estilo.fondoAmbiente ? Colors.transparent : c.bg,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          NbSpace.m,
          NbSpace.s,
          NbSpace.m,
          NbSpace.s,
        ),
        child: Row(
          children: <Widget>[
            for (int i = 0; i < r.length; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: NbSpace.xs),
                  child: Semantics(
                    button: true,
                    label: r[i].$3,
                    child: OutlinedButton(
                      onPressed: _enfriando.contains(r[i].$1)
                          ? null
                          : () => _reaccionar(r[i].$1),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          vertical: NbSpace.s,
                        ),
                        foregroundColor: c.text,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(r[i].$2, size: 20, color: c.accent),
                          const SizedBox(width: NbSpace.xs),
                          Text(
                            '${i < n.length ? n[i] : 0}',
                            style: const TextStyle(
                              fontFamily: NbFonts.ui,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Piezas comunes ──────────────────────────────────────────────────────

class _Ayuda extends StatelessWidget {
  const _Ayuda(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: NbSpace.m),
    child: Text(
      texto,
      style: TextStyle(
        fontFamily: NbFonts.ui,
        fontSize: 13.5,
        height: 1.45,
        color: context.nb.text2,
      ),
    ),
  );
}

class _Seccion extends StatelessWidget {
  const _Seccion(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: NbSpace.xl, bottom: NbSpace.s),
    child: Text(
      texto,
      style: TextStyle(
        fontFamily: NbFonts.display,
        fontSize: 18,
        fontWeight: FontWeight.w800,
        color: context.nb.text,
      ),
    ),
  );
}

class _FilaPista extends StatelessWidget {
  const _FilaPista({
    required this.pista,
    required this.accion,
    required this.ocupado,
    required this.onAccion,
  });

  final PistaFiesta pista;
  final String accion;
  final bool ocupado;
  final VoidCallback onAccion;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: NbSpace.xs),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  pista.titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: NbFonts.ui,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: c.text,
                  ),
                ),
                Text(
                  pista.album == null
                      ? pista.artista
                      : '${pista.artista} · ${pista.album}',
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
          FilledButton.tonal(
            onPressed: ocupado ? null : onAccion,
            child: Text(accion),
          ),
        ],
      ),
    );
  }
}

class _FilaTexto extends StatelessWidget {
  const _FilaTexto({
    required this.titulo,
    this.detalle,
    this.estado,
    this.colores = const <int>[],
    this.resaltado = false,
  });

  final String titulo;
  final String? detalle;
  final String? estado;
  final List<int> colores;
  final bool resaltado;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: NbSpace.s),
      child: Row(
        children: <Widget>[
          for (final int k in colores)
            Container(
              width: 12,
              height: 12,
              margin: const EdgeInsets.only(right: NbSpace.xs),
              decoration: BoxDecoration(
                color: NbPaletaFiesta.de(k),
                shape: BoxShape.circle,
              ),
            ),
          if (colores.isNotEmpty) const SizedBox(width: NbSpace.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: NbFonts.ui,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: c.text,
                  ),
                ),
                if (detalle != null && detalle!.isNotEmpty)
                  Text(
                    detalle!,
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
          if (estado != null)
            Text(
              estado!,
              style: TextStyle(
                fontFamily: NbFonts.ui,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: resaltado ? c.accent : c.text3,
              ),
            ),
        ],
      ),
    );
  }
}
