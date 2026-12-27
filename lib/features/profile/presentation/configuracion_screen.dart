import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/theme/nb_colors.dart';
import '../../../shared/theme/nb_estilo.dart';
import '../../../shared/theme/nb_theme.dart';
import '../../../shared/theme/theme_controller.dart';
import '../../../shared/widgets/app_icons.dart';
import '../../../shared/widgets/sub_header.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/i18n/idioma_controller.dart';
import '../../../shared/widgets/sheet.dart';
import '../../../core/plataforma.dart';
import '../../../core/security/secure_store.dart';
import '../../sync/application/conexion_provider.dart';
import '../../sync/application/sync_controller.dart';

/// Configuración, en el orden de la suite: dominio (ecualizador, Modo seguro),
/// temas, idioma, ícono de la app, la categoría fija NB Hub, Privacidad y
/// Acerca de. Los datos personales viven en Perfil.
class ConfiguracionScreen extends ConsumerWidget {
  const ConfiguracionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: <Widget>[
            SubHeader(title: tr('Configuración')),
            if (esAndroid)
              _Tile(
                icon: AppIcons.equalizer,
                label: tr('Ecualizador'),
                subtitle: tr(
                  'Presets, bandas, normalizador y omitir silencios',
                ),
                onTap: () => context.push('/ecualizador'),
              ),
            _Tile(
              icon: AppIcons.escudo,
              label: tr('Modo seguro'),
              subtitle: tr('Qué tapar y cómo, con la letra preparada en tu PC'),
              onTap: () => context.push('/modo-seguro'),
            ),
            _Tile(
              icon: AppIcons.palette2,
              label: tr('Temas'),
              subtitle: tr('Los 100 temas de la suite'),
              onTap: () => context.push('/temas'),
            ),
            _Tile(
              icon: AppIcons.layout,
              label: tr('Lenguaje de diseño'),
              subtitle: nombreLenguaje(ref.watch(lenguajeProvider)),
              onTap: () => _elegirLenguaje(context, ref),
            ),
            _Tile(
              icon: AppIcons.globe,
              label: tr('Idioma'),
              subtitle: _nombreIdioma(ref.watch(idiomaControllerProvider)),
              onTap: () => _elegirIdioma(context, ref),
            ),
            if (esAndroid)
              _Tile(
                icon: AppIcons.image,
                label: tr('Ícono de la app'),
                subtitle: tr('Cambia el ícono de tu pantalla de inicio'),
                onTap: () => context.push('/icono-app'),
              ),
            // Categoría fija de la suite: la continuidad con el PC no se esconde
            // dentro de otra sección.
            _Tile(
              icon: AppIcons.laptop,
              label: 'NB Hub',
              subtitle: _estadoHub(
                ref.watch(conexionPcProvider),
                ref.watch(syncControllerProvider.select((SyncState s) => s.pc)),
              ),
              onTap: () => _abrirHub(context),
            ),
            _Tile(
              icon: AppIcons.sparkles,
              label: tr('Suite NB Digital'),
              subtitle: tr('Tablero, continuidad y copias automáticas'),
              onTap: () => context.push('/suite'),
            ),
            _Tile(
              icon: AppIcons.candado,
              label: tr('Privacidad'),
              subtitle: tr('Qué sale de este dispositivo y cuándo'),
              onTap: () => context.push('/privacidad'),
            ),
            _Tile(
              icon: AppIcons.info,
              label: tr('Acerca de'),
              subtitle: actualizadorDirecto
                  ? tr('Versión y actualizaciones')
                  : tr('Versión y código fuente'),
              onTap: () => context.push('/acerca'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Estado real del vínculo con NB Hub, para que la fila diga si hay PC y si
/// responde en vez de ser un simple acceso al emparejamiento.
String _estadoHub(ConexionEstado estado, PairedPc? pc) => switch (estado) {
  ConexionEstado.sinEnlace => tr('Sin vincular con NB Sound en tu PC'),
  ConexionEstado.conectado => tr('Conectado vía NB Hub con {pc}', {
    'pc': pc?.nombre ?? '',
  }),
  ConexionEstado.desconectado => tr('Vinculado con {pc} · sin conexión ahora', {
    'pc': pc?.nombre ?? '',
  }),
};

/// Hoja de NB Hub: estado del vínculo y acciones claras (sincronizar ahora o
/// gestionar el vínculo), en vez de saltar directo al emparejamiento.
Future<void> _abrirHub(BuildContext context) => mostrarHojaMenu<void>(
  context,
  builder: (BuildContext ctx) => const _HojaHub(),
);

class _HojaHub extends ConsumerWidget {
  const _HojaHub();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final NbColors c = context.nb;
    final ConexionEstado estado = ref.watch(conexionPcProvider);
    final SyncState sync = ref.watch(syncControllerProvider);
    final bool vinculado = sync.pc != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'NB Hub',
            style: TextStyle(
              fontFamily: NbFonts.display,
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: c.text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _estadoHub(estado, sync.pc),
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 13.5,
              color: estado == ConexionEstado.conectado ? c.accent : c.text2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              'NB Hub une este teléfono con NB Sound en tu PC por la red local: biblioteca, descargas y control remoto.',
            ),
            style: TextStyle(
              fontFamily: NbFonts.ui,
              fontSize: 12.5,
              height: 1.4,
              color: c.text3,
            ),
          ),
          const SizedBox(height: 16),
          if (vinculado)
            ListTile(
              contentPadding: EdgeInsets.zero,
              enabled: estado == ConexionEstado.conectado && !sync.syncing,
              leading: Icon(AppIcons.refresh, color: c.text2, size: 22),
              title: Text(
                sync.syncing ? tr('Sincronizando…') : tr('Sincronizar ahora'),
              ),
              onTap: () {
                ref.read(syncControllerProvider.notifier).syncNow();
                Navigator.of(context).pop();
              },
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(AppIcons.laptop, color: c.text2, size: 22),
            title: Text(
              vinculado
                  ? tr('Gestionar vínculo')
                  : tr('Vincular con NB Sound en tu PC'),
            ),
            trailing: Icon(AppIcons.chevronRight, color: c.text3, size: 20),
            onTap: () {
              Navigator.of(context).pop();
              context.push('/sync');
            },
          ),
        ],
      ),
    );
  }
}

/// Nombre de cada opción en su propio idioma (salvo "del sistema"), para que
/// quien no entiende el idioma actual reconozca el suyo.
String _nombreIdioma(Idioma i) => switch (i) {
  Idioma.sistema => tr('Idioma del sistema'),
  Idioma.es => 'Español',
  Idioma.en => 'English',
  Idioma.pt => 'Português',
};

Future<void> _elegirIdioma(BuildContext context, WidgetRef ref) async {
  final Idioma actual = ref.read(idiomaControllerProvider);
  final Idioma? elegido = await mostrarHojaMenu<Idioma>(
    context,
    builder: (BuildContext ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final Idioma i in Idioma.values)
          ListTile(
            title: Text(_nombreIdioma(i)),
            trailing: i == actual ? const Icon(AppIcons.check) : null,
            onTap: () => Navigator.of(ctx).pop(i),
          ),
      ],
    ),
  );
  if (elegido != null && elegido != actual) {
    ref.read(idiomaControllerProvider.notifier).elegir(elegido);
  }
}

/// Nombre neutro de cada lenguaje (igual que en el escritorio).
String nombreLenguaje(NbLenguaje l) => switch (l) {
  NbLenguaje.tonal => tr('Tonal'),
  NbLenguaje.suave => tr('Suave'),
  NbLenguaje.nitido => tr('Nítido'),
};

String _descripcionLenguaje(NbLenguaje l) => switch (l) {
  NbLenguaje.tonal => tr('Píldoras, lienzo flotante y superficies tonales.'),
  NbLenguaje.suave => tr('Cápsulas suaves y tarjetas agrupadas.'),
  NbLenguaje.nitido => tr('Fondo continuo, trazos rectos y barra de acento.'),
};

/// Cambia la forma de la app sin tocar los colores del tema; se aplica y se
/// guarda al instante, sin botón «Guardar».
Future<void> _elegirLenguaje(BuildContext context, WidgetRef ref) async {
  final NbLenguaje actual = ref.read(lenguajeProvider);
  final NbLenguaje? elegido = await mostrarHojaMenu<NbLenguaje>(
    context,
    builder: (BuildContext ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final NbLenguaje l in NbLenguaje.values)
          ListTile(
            title: Text(nombreLenguaje(l)),
            subtitle: Text(_descripcionLenguaje(l)),
            trailing: l == actual ? const Icon(AppIcons.check) : null,
            onTap: () => Navigator.of(ctx).pop(l),
          ),
      ],
    ),
  );
  if (elegido != null && elegido != actual) {
    ref.read(lenguajeProvider.notifier).elegir(elegido);
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: c.text2, size: 22),
      title: Text(
        label,
        style: TextStyle(
          fontFamily: NbFonts.ui,
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: c.text,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontFamily: NbFonts.ui,
          fontSize: 12.5,
          color: c.text3,
        ),
      ),
      trailing: Icon(AppIcons.chevronRight, color: c.text3, size: 20),
    );
  }
}
