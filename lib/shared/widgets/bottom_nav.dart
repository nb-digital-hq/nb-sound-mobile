import 'package:material_ui/material_ui.dart';

import '../theme/nb_colors.dart';
import '../theme/nb_estilo.dart';
import '../theme/nb_theme.dart';
import '../theme/nb_tokens.dart';
import 'app_icons.dart';
import '../../core/i18n/i18n.dart';

/// Un destino de la barra de navegación inferior.
class NavDestinationData {
  const NavDestinationData(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Destinos de la barra inferior. Buscar no ocupa sitio: vive como lupa en la
/// barra superior de cada vista raíz; Radio y Fiesta son funciones grandes y
/// por eso tienen destino propio (nunca escondidas).
// Getter y no constante: los textos se traducen al idioma activo en cada uso.
List<NavDestinationData> get kNavDestinations => <NavDestinationData>[
  NavDestinationData(tr('Inicio'), AppIcons.home),
  NavDestinationData(tr('Biblioteca'), AppIcons.library),
  NavDestinationData(tr('Playlists'), AppIcons.note),
  NavDestinationData(tr('Radio'), AppIcons.radio),
  NavDestinationData(tr('Fiesta'), AppIcons.fiesta),
];

/// Barra inferior sólida (sin desenfoque: el blur continuo sobre listas da tirones
/// en teléfonos modestos). Mismo peso en activo e inactivo para que no salte el ancho.
/// El destino activo se marca según el lenguaje de diseño: píldora tonal (Tonal),
/// píldora sólida de acento (Suave) o barra fina de acento (Nítido).
class BottomNav extends StatelessWidget {
  const BottomNav({super.key, required this.currentIndex, required this.onTap});

  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final NbEstilo e = context.estilo;
    final List<NavDestinationData> destinos = kNavDestinations;
    return Container(
      decoration: BoxDecoration(
        // En Nítido el fondo es continuo: la barra no se separa con una línea.
        color: e.fondoAmbiente ? Colors.transparent : c.bg,
        border: e.fondoAmbiente
            ? null
            : Border(top: BorderSide(color: e.papel ? c.line2 : c.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            NbSpace.xs,
            NbSpace.s,
            NbSpace.xs,
            NbSpace.xs,
          ),
          child: Row(
            children: <Widget>[
              for (int i = 0; i < destinos.length; i++)
                Expanded(
                  child: _NavItem(
                    data: destinos[i],
                    active: i == currentIndex,
                    onTap: () => onTap(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.data,
    required this.active,
    required this.onTap,
  });

  final NavDestinationData data;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final NbEstilo e = context.estilo;
    final bool solido = active && e.indicadorNav == NbIndicadorNav.solido;
    final Color colorIcono = solido ? c.ink : (active ? c.accent : c.text3);
    final Color colorTexto = active ? c.accent : c.text3;
    final Duration t = NbMotion.of(context, NbMotion.quick);
    final Color fondoIcono = !active || e.indicadorNav == NbIndicadorNav.barra
        ? Colors.transparent
        : (solido ? c.accent : c.soft);
    return Semantics(
      selected: active,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(e.radioControl),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              // Indicador direccional de Nítido: barra corta de acento arriba.
              AnimatedContainer(
                duration: t,
                curve: NbMotion.ease,
                height: 3,
                width: active && e.indicadorNav == NbIndicadorNav.barra
                    ? 20
                    : 0,
                margin: const EdgeInsets.only(bottom: 3),
                decoration: BoxDecoration(
                  color: c.accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              AnimatedContainer(
                duration: t,
                curve: NbMotion.ease,
                width: 52,
                height: 30,
                decoration: BoxDecoration(
                  color: fondoIcono,
                  borderRadius: BorderRadius.circular(
                    e.indicadorNav == NbIndicadorNav.solido ? 10 : 999,
                  ),
                ),
                child: Icon(data.icon, size: 23, color: colorIcono),
              ),
              const SizedBox(height: 3),
              Text(
                data.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: NbFonts.ui,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: colorTexto,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
