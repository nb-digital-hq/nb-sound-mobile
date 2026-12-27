import 'package:material_ui/material_ui.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/plataforma.dart';
import '../../../shared/theme/nb_colors.dart';
import '../../../shared/theme/nb_theme.dart';
import '../../../shared/widgets/app_icons.dart';
import '../../../shared/widgets/sub_header.dart';
import '../../radio/presentation/radio_screen.dart';

/// Privacidad: categoría propia de Configuración (contrato de la suite). La app
/// no tiene interruptores que ofrecer aquí porque no envía nada por su cuenta:
/// la pantalla explica a dónde puede salir algo y solo cuando la persona lo
/// pide.
class PrivacidadScreen extends StatelessWidget {
  const PrivacidadScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: <Widget>[
            SubHeader(title: tr('Privacidad')),
            _Punto(
              icon: AppIcons.candado,
              titulo: tr('Nada sale sin que lo pidas'),
              texto: tr(
                'Sin telemetría, analíticas ni informes de errores. Tu música, tu historial y tus favoritos se quedan en este teléfono.',
              ),
            ),
            _Punto(
              icon: AppIcons.laptop,
              titulo: tr('Solo con NB Sound en tu PC'),
              texto: tr(
                'La sincronización, las descargas y el control remoto hablan únicamente con el PC que vinculaste, por tu red local y cifrado.',
              ),
            ),
            _Punto(
              icon: AppIcons.note,
              titulo: tr('Tu música local no se envía'),
              texto: tr(
                'La música guardada en este dispositivo nunca se sube al PC.',
              ),
            ),
            _Punto(
              icon: AppIcons.wifi,
              titulo: tr('Radio en vivo, solo si la activas'),
              texto: tr(
                'Buscar emisoras usa el directorio abierto Radio Browser y escuchar una emisora conecta con su servidor. Los dos están apagados de fábrica.',
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: RedRadioInterruptores(),
            ),
            _Punto(
              icon: AppIcons.sparkles,
              titulo: tr('NB Hub, en este mismo teléfono'),
              texto: tr(
                'El tablero y la continuidad se comparten solo con NB Hub instalado aquí y firmado igual que NB Sound. NB Hub los lleva a tu PC cifrados por tu red local.',
              ),
            ),
            if (actualizadorDirecto)
              _Punto(
                icon: AppIcons.refresh,
                titulo: tr('Actualizaciones solo a petición'),
                texto: tr(
                  'NB Sound busca una versión nueva únicamente cuando tocas "Buscar actualizaciones" en Acerca de.',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Punto extends StatelessWidget {
  const _Punto({required this.icon, required this.titulo, required this.texto});

  final IconData icon;
  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return ListTile(
      leading: Icon(icon, color: c.text2, size: 22),
      title: Text(
        titulo,
        style: TextStyle(
          fontFamily: NbFonts.ui,
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: c.text,
        ),
      ),
      subtitle: Text(
        texto,
        style: TextStyle(
          fontFamily: NbFonts.ui,
          fontSize: 12.5,
          height: 1.4,
          color: c.text3,
        ),
      ),
    );
  }
}
