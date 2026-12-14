import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/i18n.dart';
import '../../../shared/theme/nb_colors.dart';
import '../../../shared/theme/nb_theme.dart';
import '../../../shared/theme/nb_tokens.dart';
import '../../../shared/theme/theme_controller.dart';
import '../../../shared/widgets/auto_fit_text.dart';
import '../../../shared/widgets/chip_pill.dart';
import '../../../shared/widgets/sub_header.dart';

/// Grupo propio de esta app en el catálogo de la suite.
const String kGrupoPropio = 'nb_sound';

/// Orden canónico de las apps de la suite.
const List<String> kOrdenSuite = <String>[
  'nb_hub',
  'nb_books',
  'nb_selfcare',
  'nb_sound',
  'nb_capital',
  'nb_vault',
  'nb_memory',
];

/// Nombre visible de cada grupo: las apps siempre con su prefijo `NB`.
String nombreGrupo(String grupo) => switch (grupo) {
  'nb_hub' => 'NB Hub',
  'nb_books' => 'NB Books',
  'nb_selfcare' => 'NB SelfCare',
  'nb_sound' => 'NB Sound',
  'nb_capital' => 'NB Capital',
  'nb_vault' => 'NB Vault',
  'nb_memory' => 'NB Memory',
  _ => tr('Personales'),
};

/// Pantalla de Temas: los cien temas de la suite en dos columnas, con filtros
/// por grupo. Primero los de esta app, luego el resto en orden canónico y al
/// final los estilos personales. Tocar uno lo aplica al instante y lo persiste.
class TemasScreen extends ConsumerStatefulWidget {
  const TemasScreen({super.key});

  @override
  ConsumerState<TemasScreen> createState() => _TemasScreenState();
}

class _TemasScreenState extends ConsumerState<TemasScreen> {
  String _filtro = kGrupoPropio;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final String activa = nbThemeKeyFromStored(
      ref.watch(themeControllerProvider),
    );
    final List<String> grupos = <String>[
      kGrupoPropio,
      for (final String g in kOrdenSuite)
        if (g != kGrupoPropio) g,
      'personal',
    ];
    final List<NbThemeDef> visibles = _filtro == 'todos'
        ? kNbThemes
        : kNbThemes.where((NbThemeDef d) => d.grupo == _filtro).toList();
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            SubHeader(title: tr('Temas')),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: NbSpace.gutter),
                children: <Widget>[
                  for (final String g in grupos) ...<Widget>[
                    ChipPill(
                      label: nombreGrupo(g),
                      active: _filtro == g,
                      onTap: () => setState(() => _filtro = g),
                    ),
                    const SizedBox(width: 8),
                  ],
                  ChipPill(
                    label: tr('Todos ({n})', <String, Object?>{
                      'n': kNbThemes.length,
                    }),
                    active: _filtro == 'todos',
                    onTap: () => setState(() => _filtro = 'todos'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(
                  NbSpace.gutter,
                  NbSpace.xs,
                  NbSpace.gutter,
                  NbSpace.xxl,
                ),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent: 48,
                ),
                itemCount: visibles.length,
                itemBuilder: (BuildContext context, int i) {
                  final NbThemeDef def = visibles[i];
                  return _ThemeChip(
                    def: def,
                    active: def.key == activa,
                    onTap: () => ref
                        .read(themeControllerProvider.notifier)
                        .select(def.key),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeChip extends StatelessWidget {
  const _ThemeChip({
    required this.def,
    required this.active,
    required this.onTap,
  });

  final NbThemeDef def;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Semantics(
      selected: active,
      button: true,
      label: def.label,
      excludeSemantics: true,
      child: Material(
        // Sin borde en reposo: la jerarquía la da el tono de la superficie.
        color: active ? c.soft : c.bg2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            NbRadius.tileOf(papel: def.papel),
          ),
          side: active
              ? BorderSide(color: c.accent, width: 1.5)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            // Vertical justo: deja sitio a 2 líneas de nombre dentro de los 48 px.
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: Row(
              children: <Widget>[
                Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: def.colors.accent,
                    shape: BoxShape.circle,
                    border: Border.all(color: def.colors.bg, width: 2),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  // El nombre del tema es propio y no se traduce.
                  child: AutoFitText(
                    def.label,
                    minFontSize: 11,
                    stepGranularity: 0.5,
                    style: TextStyle(
                      fontFamily: NbFonts.ui,
                      fontSize: 12.5,
                      height: 1.15,
                      fontWeight: FontWeight.w600,
                      color: active ? c.accent : c.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
