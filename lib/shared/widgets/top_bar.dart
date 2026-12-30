import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n/i18n.dart';

import '../theme/nb_colors.dart';
import '../theme/nb_theme.dart';
import '../util/responsive.dart';
import 'app_icons.dart';
import 'auto_fit_text.dart';

/// Barra superior de las vistas raíz. Espejo de `TopBar` del diseño: avatar de
/// perfil a la izquierda, título, acción opcional y, pegada a la derecha, la
/// lupa de Buscar (Buscar no ocupa sitio en la barra inferior). El título cede
/// el espacio: se reduce y, si aún no cabe, se parte en dos líneas.
class TopBar extends StatelessWidget {
  const TopBar({
    super.key,
    required this.title,
    this.subtitle,
    this.onProfile,
    this.trailing,
    this.large = false,
    this.avatarInicial = 'N',
    this.avatarFoto,
    this.buscar = true,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onProfile;
  final Widget? trailing;
  final bool large;

  /// Inicial mostrada en el avatar de perfil (la del nombre real si hay perfil).
  final String avatarInicial;

  /// Foto de perfil (si el usuario eligió una); reemplaza a la inicial.
  final ImageProvider? avatarFoto;

  /// Muestra la lupa que abre Buscar.
  final bool buscar;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final double scale = context.uiScale;
    final double titleSize = (large ? 26.0 : 22.0) * scale;
    final double avatar = 40 * scale;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
      child: Row(
        children: <Widget>[
          GestureDetector(
            onTap: onProfile,
            child: Semantics(
              button: true,
              label: tr('Perfil'),
              excludeSemantics: true,
              child: Container(
                width: avatar,
                height: avatar,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.bg3,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.line2, width: 1.5),
                  image: avatarFoto != null
                      ? DecorationImage(image: avatarFoto!, fit: BoxFit.cover)
                      : null,
                ),
                child: avatarFoto != null
                    ? null
                    : Text(
                        avatarInicial,
                        style: TextStyle(
                          fontFamily: NbFonts.display,
                          fontSize: 15 * scale,
                          fontWeight: FontWeight.w800,
                          color: c.accent,
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (subtitle != null)
                  Text(
                    subtitle!.toUpperCase(),
                    style: TextStyle(
                      fontFamily: NbFonts.ui,
                      fontSize: 12 * scale,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.3,
                      color: c.text3,
                    ),
                  ),
                // El título siempre se ve completo: primero reduce un poco la
                // letra y, solo si aún no cabe, lo parte en dos líneas (último
                // recurso, elipsis al mínimo). Así un saludo largo o el nombre de
                // un álbum no se corta ni rompe la estética.
                AutoFitText(
                  title,
                  maxLines: 2,
                  minFontSize: titleSize * 0.6,
                  style: TextStyle(
                    fontFamily: NbFonts.display,
                    fontSize: titleSize,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.02 * titleSize,
                    color: c.text,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 4),
            trailing!,
          ],
          if (buscar) ...<Widget>[
            const SizedBox(width: 8),
            const BotonBuscar(),
          ],
        ],
      ),
    );
  }
}

/// Lupa en un círculo que abre Buscar encima de la pestaña actual.
class BotonBuscar extends StatelessWidget {
  const BotonBuscar({super.key});

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final double lado = 40 * context.uiScale;
    return Tooltip(
      message: tr('Buscar'),
      child: Material(
        color: c.bg2,
        shape: CircleBorder(side: BorderSide(color: c.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/buscar'),
          child: SizedBox.square(
            dimension: lado,
            child: Icon(
              AppIcons.search,
              size: 22 * context.uiScale,
              color: c.text,
              semanticLabel: tr('Buscar'),
            ),
          ),
        ),
      ),
    );
  }
}
