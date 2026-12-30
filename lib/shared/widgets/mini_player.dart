import 'package:material_ui/material_ui.dart';

import '../../core/i18n/i18n.dart';
import '../theme/nb_colors.dart';
import '../theme/nb_estilo.dart';
import '../theme/nb_theme.dart';
import '../theme/nb_tokens.dart';
import 'app_icons.dart';
import 'cover.dart';

/// Mini-reproductor flotante. Espejo de `MiniPlayer` del diseño; prop-based,
/// el cableado al controlador de reproducción ocurre en la capa de feature.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({
    super.key,
    required this.title,
    required this.subtitle,
    required this.playing,
    required this.progress,
    this.cover,
    this.coverSeed,
    this.onTap,
    this.onToggle,
    this.onPrev,
    this.onNext,
    this.onCast,
    this.etiqueta,
    this.etiquetaSemantica,
    this.iconoEtiqueta,
    this.mostrarProgreso = true,
  });

  /// Qué suena y dónde («Radio · 98.5 · Rock · En tu PC»), sobre el título.
  final String? etiqueta;

  /// Lo que oye el lector de pantalla en lugar de [etiqueta], que no ve el
  /// icono que la acompaña.
  final String? etiquetaSemantica;
  final IconData? iconoEtiqueta;

  /// Un flujo en vivo no tiene progreso que enseñar.
  final bool mostrarProgreso;

  final String title;
  final String subtitle;
  final bool playing;

  /// Progreso normalizado 0..1.
  final double progress;
  final ImageProvider? cover;

  /// Semilla estable (id de pista) para variar el respaldo cuando falta carátula.
  final Object? coverSeed;
  final VoidCallback? onTap;
  final VoidCallback? onToggle;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  /// Abre el selector de dispositivos (Connect). Si es null, no se muestra el
  /// icono cast (p. ej. sin PC conectado).
  final VoidCallback? onCast;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return GestureDetector(
      // Gestos: deslizar horizontal cambia de canción; deslizar
      // hacia arriba abre el reproductor a pantalla completa.
      onHorizontalDragEnd: (DragEndDetails d) {
        final double v = d.primaryVelocity ?? 0;
        if (v < -250) {
          onNext?.call();
        } else if (v > 250) {
          onPrev?.call();
        }
      },
      onVerticalDragEnd: (DragEndDetails d) {
        if ((d.primaryVelocity ?? 0) < -250) {
          onTap?.call();
        }
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(context.estilo.radioFila),
        child: Container(
          decoration: BoxDecoration(
            color: c.bg2,
            borderRadius: BorderRadius.circular(context.estilo.radioFila),
            border: Border.all(color: c.line2),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x73000000),
                blurRadius: 30,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      children: <Widget>[
                        Cover(
                          image: cover,
                          size: 44,
                          radius: 9,
                          shadow: false,
                          kind: CoverKind.track,
                          coverSeed: coverSeed,
                          animatedPlaceholder: true,
                          gapless: false,
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (etiqueta != null)
                                Row(
                                  children: <Widget>[
                                    if (iconoEtiqueta != null) ...<Widget>[
                                      Icon(
                                        iconoEtiqueta,
                                        size: 12,
                                        color: c.accent,
                                      ),
                                      const SizedBox(width: NbSpace.xs),
                                    ],
                                    Expanded(
                                      child: Text(
                                        etiqueta!,
                                        semanticsLabel: etiquetaSemantica,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: NbFonts.ui,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.3,
                                          color: c.accent,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: NbFonts.ui,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: c.text,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: NbFonts.ui,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: c.text2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 2),
                        if (onCast != null)
                          _MiniControl(
                            icon: AppIcons.cast,
                            nombre: tr('Reproducir en…'),
                            size: 18,
                            color: c.text2,
                            onPressed: onCast,
                          ),
                        if (onPrev != null)
                          _MiniControl(
                            icon: AppIcons.prev,
                            nombre: tr('Canción anterior'),
                            size: 18,
                            color: c.text2,
                            onPressed: onPrev,
                          ),
                        _MiniControl(
                          icon: playing ? AppIcons.pause : AppIcons.play,
                          nombre: playing ? tr('Pausar') : tr('Reproducir'),
                          size: 20,
                          color: c.text,
                          onPressed: onToggle,
                        ),
                        if (onNext != null)
                          _MiniControl(
                            icon: AppIcons.next,
                            nombre: tr('Canción siguiente'),
                            size: 18,
                            color: c.text2,
                            onPressed: onNext,
                          ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 2.5,
                    // Sin progreso (en vivo) queda el hueco: la barra no
                    // cambia de alto al pasar de un modo a otro.
                    child: !mostrarProgreso
                        ? null
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: progress.clamp(0.0, 1.0),
                              child: Container(color: c.accent),
                            ),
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

/// Botón de control compacto del mini-reproductor (anterior/play/siguiente).
/// Área táctil reducida para que quepan los tres sin desbordar en teléfonos.
class _MiniControl extends StatelessWidget {
  const _MiniControl({
    required this.icon,
    required this.nombre,
    required this.size,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;

  /// Lo que dice un lector de pantalla.
  final String nombre;
  final double size;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
      icon: Icon(icon, size: size, color: color, semanticLabel: nombre),
    );
  }
}
