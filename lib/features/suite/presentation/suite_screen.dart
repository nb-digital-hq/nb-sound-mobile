import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../shared/theme/nb_estilo.dart';

import '../../../core/i18n/i18n.dart';
import '../../../shared/theme/nb_colors.dart';
import '../../../shared/theme/nb_theme.dart';
import '../../../shared/widgets/app_icons.dart';
import '../../../shared/widgets/aviso.dart';
import '../../../shared/widgets/sub_header.dart';
import '../../player/application/playback.dart';
import '../application/suite_providers.dart';
import '../domain/contrato_suite.dart';
import '../domain/copias.dart';

/// NB Sound dentro de la suite NB Digital: NB Hub Mobile y el QR único,
/// continuidad, tablero, copias automáticas y modelos de IA (el Modo fiesta
/// tiene su propia pestaña).
class SuiteScreen extends ConsumerWidget {
  const SuiteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final bool hub = ref.watch(hubInstaladoProvider).value ?? false;
    final bool enPc =
        ref.watch(playbackTargetProvider) == PlaybackTarget.remote;
    final Set<ModuloSuite> m = modulosCompilados;
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: <Widget>[
            SubHeader(title: tr('Suite NB Digital')),
            _Seccion(
              titulo: 'NB Hub',
              texto: hub
                  ? tr(
                      'NB Hub está instalado. Un único código QR vincula este teléfono con toda la suite: escanéalo con NB Hub o con el lector de NB Sound, que te lleva a NB Hub.',
                    )
                  : tr(
                      'Instala NB Hub en este teléfono para vincularlo con toda la suite con un único código QR, ver el tablero y usar la continuidad con tu PC.',
                    ),
              accion: hub && m.contains(ModuloSuite.mesh)
                  ? FilledButton.tonal(
                      onPressed: () => abrirHub(),
                      child: Text(tr('Abrir NB Hub')),
                    )
                  : null,
            ),
            if (m.contains(ModuloSuite.continuidad))
              _Seccion(
                titulo: tr('Continuidad'),
                texto: enPc
                    ? tr(
                        'Ahora la notificación de NB Sound es el mando de tu PC. NB Hub lo sabe y no la trata como música de este teléfono, así no hay dos mandos para lo mismo.',
                      )
                    : tr(
                        'La música suena en este teléfono. NB Hub puede mostrarla y controlarla desde tu PC.',
                      ),
              ),
            _Seccion(
              titulo: tr('Tablero'),
              texto: tr(
                'NB Hub muestra lo que suena, la última copia y la radio en su tablero, y puede pausar, saltar o buscar. Solo NB Hub, firmado como NB Sound, puede leerlo.',
              ),
            ),
            if (m.contains(ModuloSuite.copias)) const _Copias(),
            if (m.contains(ModuloSuite.modelos))
              _Seccion(
                titulo: tr('Modelos de IA'),
                texto: tr(
                  'La letra por palabra, el análisis musical y el locutor usan los modelos de la carpeta única de la suite en tu PC. El teléfono no descarga modelos: recibe el resultado al sincronizar.',
                ),
              ),
            const _Apps(),
            _Seccion(
              titulo: tr('Módulos de esta versión'),
              texto: m.isEmpty
                  ? tr('Ninguno: NB Sound funciona por su cuenta.')
                  : m.map((ModuloSuite x) => x.name).join(' · '),
            ),
          ],
        ),
      ),
    );
  }
}

class _Seccion extends StatelessWidget {
  const _Seccion({required this.titulo, required this.texto, this.accion});

  final String titulo;
  final String texto;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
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
            titulo,
            style: TextStyle(
              fontFamily: NbFonts.display,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: c.text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            texto,
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 13,
              height: 1.4,
              color: c.text2,
            ),
          ),
          if (accion != null) ...<Widget>[const SizedBox(height: 10), accion!],
        ],
      ),
    );
  }
}

class _Copias extends ConsumerWidget {
  const _Copias();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final CopiasState s = ref.watch(copiasProvider);
    final DateTime? u = s.ultima?.toLocal();
    return _Seccion(
      titulo: tr('Copias automáticas'),
      texto: tr(
        'Guardan lo que solo existe en este teléfono: tus playlists, la radio y tus preferencias. Tu biblioteca vuelve sola al sincronizar con el PC. NB Hub las cifra con tu Llave Soberana al llevarlas al PC.',
      ),
      accion: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 8,
            children: <Widget>[
              for (final FrecuenciaCopia f in FrecuenciaCopia.values)
                ChoiceChip(
                  label: Text(_nombre(f)),
                  selected: s.politica.frecuencia == f,
                  onSelected: (_) => ref
                      .read(copiasProvider.notifier)
                      .fijarPolitica(
                        PoliticaCopias(
                          frecuencia: f,
                          conservar: s.politica.conservar,
                        ),
                      ),
                ),
            ],
          ),
          Row(
            children: <Widget>[
              Text(
                tr('Conservar {n}', <String, Object?>{
                  'n': s.politica.conservar,
                }),
                style: TextStyle(
                  fontFamily: NbFonts.ui,
                  fontSize: 13,
                  color: c.text2,
                ),
              ),
              Expanded(
                child: Slider(
                  value: s.politica.conservar.toDouble(),
                  min: 1,
                  max: 30,
                  divisions: 29,
                  label: '${s.politica.conservar}',
                  onChanged: (double v) => ref
                      .read(copiasProvider.notifier)
                      .fijarPolitica(
                        PoliticaCopias(
                          frecuencia: s.politica.frecuencia,
                          conservar: v.round(),
                        ),
                      ),
                ),
              ),
            ],
          ),
          Text(
            u == null
                ? tr('Todavía no hay ninguna copia.')
                : tr('Última copia: {fecha}', <String, Object?>{
                    'fecha':
                        '${u.day.toString().padLeft(2, '0')}/${u.month.toString().padLeft(2, '0')}/${u.year} ${u.hour.toString().padLeft(2, '0')}:${u.minute.toString().padLeft(2, '0')}',
                  }),
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 12.5,
              color: c.text3,
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            onPressed: s.trabajando
                ? null
                : () async {
                    final String? n = await ref
                        .read(copiasProvider.notifier)
                        .crear();
                    if (n != null && context.mounted) {
                      avisar(context, tr('Copia guardada'));
                    }
                  },
            child: Text(tr('Hacer una copia ahora')),
          ),
          for (final String n in s.copias.take(10))
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(AppIcons.clock, color: c.text3, size: 20),
              title: Text(n, style: TextStyle(fontSize: 12.5, color: c.text2)),
              trailing: TextButton(
                onPressed: () async {
                  try {
                    final int creadas = await ref
                        .read(copiasProvider.notifier)
                        .restaurar(n);
                    if (context.mounted) {
                      avisar(
                        context,
                        tr(
                          'Copia restaurada: {n} playlists nuevas',
                          <String, Object?>{'n': creadas},
                        ),
                      );
                    }
                  } on Object {
                    if (context.mounted) {
                      avisar(context, tr('No se pudo leer esa copia.'));
                    }
                  }
                },
                child: Text(tr('Restaurar')),
              ),
            ),
        ],
      ),
    );
  }

  static String _nombre(FrecuenciaCopia f) => switch (f) {
    FrecuenciaCopia.diaria => tr('Diaria'),
    FrecuenciaCopia.semanal => tr('Semanal'),
    FrecuenciaCopia.mensual => tr('Mensual'),
    FrecuenciaCopia.nunca => tr('Nunca'),
  };
}

class _Apps extends ConsumerWidget {
  const _Apps();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool books =
        ref.watch(appInstaladaProvider('com.nbbooks.nb_books_mobile')).value ??
        false;
    final bool selfcare =
        ref.watch(appInstaladaProvider('com.nb.selfcare')).value ?? false;
    return _Seccion(
      titulo: tr('Con otras apps de la suite'),
      texto: tr(
        'NB SelfCare puede poner una de tus playlists en una rutina o una pausa activa, y NB Books, música para leer. Solo ven el nombre de tus playlists y piden reproducirlas aquí.',
      ),
      accion: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Compartir playlists con apps de la suite')),
            value: ref.watch(appsSuiteProvider),
            onChanged: (bool v) =>
                ref.read(appsSuiteProvider.notifier).fijar(v),
          ),
          Text(
            '${books ? tr('NB Books: instalada') : tr('NB Books: no instalada')} · '
            '${selfcare ? tr('NB SelfCare: instalada') : tr('NB SelfCare: no instalada')}',
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 12,
              color: context.nb.text3,
            ),
          ),
        ],
      ),
    );
  }
}
