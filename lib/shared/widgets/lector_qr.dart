import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n/i18n.dart';
import '../theme/nb_colors.dart';
import '../theme/nb_theme.dart';
import '../theme/nb_tokens.dart';
import 'app_icons.dart';

/// Abre la cámara a pantalla completa y devuelve el primer QR que lea (o null
/// si la persona cierra). ZXing por FFI, sin servicios de Google: el lector es
/// de código abierto, compatible con Apache-2.0.
Future<String?> leerQr(BuildContext context, {required String indicacion}) =>
    Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute<String>(
        fullscreenDialog: true,
        builder: (BuildContext _) => _LectorQr(indicacion: indicacion),
      ),
    );

class _LectorQr extends StatefulWidget {
  const _LectorQr({required this.indicacion});

  final String indicacion;

  @override
  State<_LectorQr> createState() => _LectorQrState();
}

class _LectorQrState extends State<_LectorQr> {
  bool _leido = false;
  bool _sinCamara = false;

  void _alLeer(Code code) {
    final String? texto = code.text;
    if (_leido || !code.isValid || texto == null || texto.isEmpty) {
      return;
    }
    _leido = true;
    Navigator.of(context).pop(texto);
  }

  @override
  Widget build(BuildContext context) {
    final NbColors c = context.nb;
    return Scaffold(
      // La vista de cámara es negra en cualquier tema.
      backgroundColor: Colors.black,
      body: Stack(
        children: <Widget>[
          if (_sinCamara)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(NbSpace.xxl),
                child: Text(
                  tr(
                    'Sin permiso de cámara. Habilítalo para escanear el código QR.',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: NbFonts.ui,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    height: 1.5,
                    color: Colors.white,
                  ),
                ),
              ),
            )
          else
            Positioned.fill(
              child: ReaderWidget(
                codeFormat: Format.qrCode,
                onScan: _alLeer,
                onControllerCreated: (_, Exception? error) {
                  if (error != null && mounted) {
                    setState(() => _sinCamara = true);
                  }
                },
                showGallery: false,
                showToggleCamera: false,
                showScannerOverlay: false,
                cropPercent: 0.7,
                scanDelay: const Duration(milliseconds: 250),
                loading: const ColoredBox(color: Colors.black),
              ),
            ),
          if (!_sinCamara)
            IgnorePointer(
              child: Center(
                child: Container(
                  width: 240,
                  height: 240,
                  decoration: BoxDecoration(
                    border: Border.all(color: c.accent, width: 3),
                    borderRadius: BorderRadius.circular(NbRadius.tile),
                  ),
                ),
              ),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(NbSpace.s),
              child: IconButton(
                tooltip: tr('Cerrar'),
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(AppIcons.close, color: Colors.white, size: 26),
              ),
            ),
          ),
          Positioned(
            left: NbSpace.xl,
            right: NbSpace.xl,
            bottom: 96,
            child: IgnorePointer(
              child: Text(
                widget.indicacion,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: NbFonts.ui,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
