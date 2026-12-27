import 'package:material_ui/material_ui.dart';

import '../theme/nb_colors.dart';
import '../theme/nb_estilo.dart';
import '../theme/nb_theme.dart';

/// Chip/píldora de filtro. Espejo de `Chip` del diseño. La forma la da el
/// lenguaje: píldora con contorno y relleno tonal (Tonal), cápsula de acento
/// sólido (Suave) o ficha recta con subrayado de acento (Nítido).
class ChipPill extends StatelessWidget {
  const ChipPill({
    super.key,
    required this.label,
    this.active = false,
    this.icon,
    this.onTap,
  });

  final String label;
  final bool active;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final NbEstilo e = context.estilo;
    final bool solido = active && e.lenguaje == NbLenguaje.suave;
    final Color tinta = solido ? c.ink : (active ? c.accent : c.text2);
    final Widget chip = Material(
      color: solido
          ? c.accent
          : (active && !e.chipSubrayado ? c.soft : Colors.transparent),
      shape: e.formaChip(
        side: e.chipSubrayado || solido
            ? BorderSide.none
            : BorderSide(color: active ? c.accent : c.line2, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(icon != null ? 11 : 15, 8, 15, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 15, color: tinta),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: NbFonts.ui,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: e.chipSubrayado && active ? c.text : tinta,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!e.chipSubrayado) {
      return chip;
    }
    // Nítido: la ficha activa se marca con un trazo de acento debajo.
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: active ? c.accent : Colors.transparent,
            width: 2,
          ),
        ),
      ),
      child: chip,
    );
  }
}
