import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/i18n/i18n.dart';
import '../../../shared/theme/nb_colors.dart';
import '../../../shared/theme/nb_theme.dart';
import '../../../shared/widgets/app_icons.dart';
import '../../../shared/widgets/sheet.dart';
import '../../player/application/player_controller.dart';
import '../../remote_control/application/remote_controller.dart';
import '../application/modo_letra.dart';
import '../data/lyrics_models.dart';

/// Botón que abre el selector de modos de letra.
/// Los botones de la letra: «Traducir» (pasa a Bilingüe y, otra vez, vuelve
/// al modo de antes, como en el PC) y el selector de modo.
class BotonesLetra extends ConsumerWidget {
  const BotonesLetra({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final bool bilingue = ref.watch(modoLetraProvider) == ModoLetra.bilingue;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          tooltip: bilingue ? tr('Quitar la traducción') : tr('Traducir'),
          isSelected: bilingue,
          onPressed: () =>
              ref.read(modoLetraProvider.notifier).alternarTraduccion(),
          icon: Icon(
            AppIcons.traducir,
            color: bilingue ? c.accent : c.text2,
            size: 20,
          ),
        ),
        const BotonModoLetra(),
      ],
    );
  }
}

class BotonModoLetra extends ConsumerWidget {
  const BotonModoLetra({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    return IconButton(
      tooltip: tr('Modo de letra'),
      icon: Icon(AppIcons.sliders, color: c.text2, size: 20),
      onPressed: () => mostrarHojaMenu<void>(
        context,
        builder: (BuildContext ctx) => Consumer(
          builder: (BuildContext ctx, WidgetRef ref, Widget? _) {
            final ModoLetra actual = ref.watch(modoLetraProvider);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final ModoLetra m in ModoLetra.values)
                  ListTile(
                    title: Text(m.nombre),
                    subtitle: Text(m.descripcion),
                    trailing: m == actual ? const Icon(AppIcons.check) : null,
                    onTap: () {
                      ref.read(modoLetraProvider.notifier).elegir(m);
                      Navigator.of(ctx).pop();
                    },
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Los modos de una sola línea o de desplazamiento continuo. Se repintan con
/// cada fotograma a partir de la posición interpolada, así el karaoke y el
/// teleprompter avanzan suaves aunque la posición llegue a saltos.
class LetraEnfocada extends ConsumerStatefulWidget {
  const LetraEnfocada({
    super.key,
    required this.lyrics,
    required this.modo,
    this.remota = false,
  });

  final Lyrics lyrics;
  final ModoLetra modo;
  final bool remota;

  @override
  ConsumerState<LetraEnfocada> createState() => _LetraEnfocadaState();
}

class _LetraEnfocadaState extends ConsumerState<LetraEnfocada>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _pos = Duration.zero;

  // Interpolación de la posición remota: el PC la publica a saltos.
  double _remotaSeg = -1;
  DateTime _remotaEn = DateTime.now();

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) {
      final Duration p = _posicion();
      if (p != _pos && mounted) {
        setState(() => _pos = p);
      }
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  Duration _posicion() {
    if (!widget.remota) {
      return ref.read(audioHandlerProvider).posicionAhora;
    }
    final RemoteState s = ref.read(remoteControllerProvider);
    if (s.estado.posicionSeg != _remotaSeg) {
      _remotaSeg = s.estado.posicionSeg;
      _remotaEn = DateTime.now();
    }
    final int extra = s.estado.reproduciendo
        ? DateTime.now().difference(_remotaEn).inMilliseconds.clamp(0, 3000)
        : 0;
    return Duration(milliseconds: (_remotaSeg * 1000).round() + extra);
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final Lyrics l = widget.lyrics;
    final int activa = l.activeIndex(_pos);
    final double? bpm = widget.remota
        ? null
        : ref.watch(
            playerControllerProvider.select((PlayerState s) => s.current?.bpm),
          );
    switch (widget.modo) {
      case ModoLetra.teleprompter:
        return _Teleprompter(lyrics: l, pos: _pos, activa: activa);
      case ModoLetra.clasico || ModoLetra.enfasis || ModoLetra.bilingue:
        return const SizedBox.shrink();
      case ModoLetra.soloLinea ||
          ModoLetra.doble ||
          ModoLetra.karaoke ||
          ModoLetra.pulso ||
          ModoLetra.sinLetra:
        break;
    }
    final String actual = activa >= 0 ? l.synced[activa].text : '';
    final String siguiente = activa + 1 < l.synced.length
        ? l.synced[activa + 1].text
        : '';
    final double escala = widget.modo == ModoLetra.pulso
        ? 1 + 0.06 * fasePulso(bpm, _pos)
        : 1;
    Widget linea;
    if (widget.modo == ModoLetra.karaoke && activa >= 0) {
      linea = _LineaPintada(
        palabras: l.palabras?[activa],
        texto: actual,
        pos: _pos,
        color: c.text3,
        colorPintado: c.accent,
      );
    } else if (widget.modo == ModoLetra.sinLetra && activa >= 0) {
      final double avance = avanceDeLinea(l, activa, _pos);
      linea = _Texto(
        avance >= 1 ? actual : _oculta(actual),
        color: c.text,
        tamano: 30,
      );
    } else {
      linea = _Texto(
        actual.isEmpty ? '· · ·' : actual,
        color: c.text,
        tamano: 30,
      );
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (widget.modo == ModoLetra.sinLetra && activa > 0)
                _Texto(l.synced[activa - 1].text, color: c.text3, tamano: 18),
              const SizedBox(height: 12),
              Transform.scale(scale: escala, child: linea),
              const SizedBox(height: 18),
              if (widget.modo == ModoLetra.doble && siguiente.isNotEmpty)
                _Texto(siguiente, color: c.text3, tamano: 22),
            ],
          ),
        );
      },
    );
  }
}

/// Un verso oculto: cada letra cambia por un punto y se conservan los espacios.
String _oculta(String s) => s
    .split(' ')
    .map((String p) => '•' * math.min(p.runes.length, 10))
    .join(' ');

class _Texto extends StatelessWidget {
  const _Texto(this.texto, {required this.color, required this.tamano});
  final String texto;
  final Color color;
  final double tamano;

  @override
  Widget build(BuildContext context) => Text(
    texto,
    textAlign: TextAlign.center,
    style: TextStyle(
      fontFamily: NbFonts.display,
      fontSize: tamano,
      height: 1.25,
      fontWeight: FontWeight.w800,
      color: color,
    ),
  );
}

/// Una línea que se pinta palabra por palabra. Sin tiempos por palabra se
/// muestra completa y resaltada.
class _LineaPintada extends StatelessWidget {
  const _LineaPintada({
    required this.palabras,
    required this.texto,
    required this.pos,
    required this.color,
    required this.colorPintado,
  });

  final List<PalabraTiempo>? palabras;
  final String texto;
  final Duration pos;
  final Color color;
  final Color colorPintado;

  @override
  Widget build(BuildContext context) {
    final double? sonadas = palabrasSonadas(palabras, pos);
    if (sonadas == null) {
      return _Texto(texto, color: colorPintado, tamano: 30);
    }
    final List<PalabraTiempo> ps = palabras!;
    final TextStyle base = TextStyle(
      fontFamily: NbFonts.display,
      fontSize: 30,
      height: 1.25,
      fontWeight: FontWeight.w800,
      color: color,
    );
    return Text.rich(
      TextSpan(
        children: <InlineSpan>[
          for (int k = 0; k < ps.length; k++)
            TextSpan(
              text: k == ps.length - 1 ? ps[k].texto : '${ps[k].texto} ',
              style: base.copyWith(
                color: k < sonadas.floor()
                    ? colorPintado
                    : (k == sonadas.floor()
                          ? Color.lerp(color, colorPintado, sonadas - k)
                          : color),
              ),
            ),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}

class _Teleprompter extends StatelessWidget {
  const _Teleprompter({
    required this.lyrics,
    required this.pos,
    required this.activa,
  });

  final Lyrics lyrics;
  final Duration pos;
  final int activa;

  static const double _alto = 64;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final double fraccion = activa < 0
        ? 0
        : activa + avanceDeLinea(lyrics, activa, pos);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double centro = box.maxHeight / 2 - _alto / 2;
        return ClipRect(
          child: Stack(
            children: <Widget>[
              for (int i = 0; i < lyrics.synced.length; i++)
                if (((i - fraccion) * _alto).abs() < box.maxHeight)
                  Positioned(
                    left: 16,
                    right: 16,
                    top: centro + (i - fraccion) * _alto,
                    height: _alto,
                    child: Center(
                      child: Text(
                        lyrics.synced[i].text,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: TextStyle(
                          fontFamily: NbFonts.display,
                          fontSize: 22,
                          fontWeight: i == activa
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: i == activa ? c.text : c.text3,
                        ),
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
