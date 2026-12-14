import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/i18n.dart';
import '../../../shared/theme/nb_colors.dart';
import '../../../shared/theme/nb_theme.dart';
import '../../../shared/widgets/sub_header.dart';
import '../application/modos.dart';

/// Ajustes del Modo seguro en el teléfono. Las palabras propias y las
/// excepciones se eligen en el PC: llegan ya marcadas en la letra.
class ModoSeguroScreen extends ConsumerStatefulWidget {
  const ModoSeguroScreen({super.key});

  @override
  ConsumerState<ModoSeguroScreen> createState() => _ModoSeguroScreenState();
}

class _ModoSeguroScreenState extends ConsumerState<ModoSeguroScreen> {
  int? _atenuacionEnEdicion;

  static String _nombre(CategoriaSegura c) => switch (c) {
    CategoriaSegura.groserias => tr('Groserías'),
    CategoriaSegura.insultos => tr('Insultos'),
    CategoriaSegura.sexual => tr('Contenido sexual'),
    CategoriaSegura.drogas => tr('Drogas'),
    CategoriaSegura.violencia => tr('Violencia'),
    CategoriaSegura.religion => tr('Expresiones religiosas'),
    CategoriaSegura.personalizada => tr('Mis palabras (las del PC)'),
  };

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    final ModosState m = ref.watch(modosProvider);
    final int atenuacion = _atenuacionEnEdicion ?? m.atenuacionDb;
    final ModosController ctrl = ref.read(modosProvider.notifier);
    final TextStyle nota = TextStyle(
      fontFamily: NbFonts.ui,
      fontSize: 12.5,
      color: c.text3,
    );
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: <Widget>[
            SubHeader(title: tr('Modo seguro')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                tr(
                  'Tapa los tramos marcados por palabra o por línea en la letra que preparó tu PC. Aquí no se analiza nada y nada sale del teléfono.',
                ),
                style: nota,
              ),
            ),
            for (final CategoriaSegura cat in CategoriaSegura.values)
              SwitchListTile(
                title: Text(_nombre(cat)),
                value: m.categorias & cat.bit != 0,
                onChanged: (bool si) => ctrl.fijarAjustes(
                  categorias: si
                      ? m.categorias | cat.bit
                      : m.categorias & ~cat.bit,
                ),
              ),
            const Divider(),
            RadioGroup<EfectoSeguro>(
              groupValue: m.efecto,
              onChanged: (EfectoSeguro? e) => ctrl.fijarAjustes(efecto: e),
              child: Column(
                children: <Widget>[
                  RadioListTile<EfectoSeguro>(
                    title: Text(tr('Silencio')),
                    value: EfectoSeguro.silencio,
                  ),
                  RadioListTile<EfectoSeguro>(
                    title: Text(tr('Bajar el volumen')),
                    value: EfectoSeguro.atenuar,
                  ),
                ],
              ),
            ),
            if (m.efecto == EfectoSeguro.atenuar)
              ListTile(
                title: Text(tr('Cuánto baja')),
                subtitle: Slider(
                  min: -40,
                  max: -6,
                  divisions: 34,
                  value: atenuacion.toDouble(),
                  label: '$atenuacion dB',
                  onChanged: (double v) =>
                      setState(() => _atenuacionEnEdicion = v.round()),
                  onChangeEnd: (double v) {
                    setState(() => _atenuacionEnEdicion = null);
                    ctrl.fijarAjustes(atenuacionDb: v.round());
                  },
                ),
              ),
            SwitchListTile(
              title: Text(tr('Saltar las canciones sin letra preparada')),
              subtitle: Text(
                tr('Si no, suenan sin filtrar y el escudo lo avisa en rojo.'),
              ),
              value: m.saltarSinPreparar,
              onChanged: (bool v) => ctrl.fijarAjustes(saltarSinPreparar: v),
            ),
            SwitchListTile(
              title: Text(
                tr('Recordar "en todas las canciones" al volver a abrir'),
              ),
              value: m.recordar,
              onChanged: (bool v) => ctrl.fijarAjustes(recordar: v),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                tr(
                  'En el teléfono se tapa bajando el volumen del reproductor, con una precisión de unas decenas de milisegundos: los márgenes son algo mayores que en el PC y no hay pitido.',
                ),
                style: nota,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
