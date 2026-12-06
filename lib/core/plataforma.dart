import 'package:flutter/foundation.dart';

/// Funciones que dependen de servicios propios de Android (MediaStore, alias
/// del lanzador, widgets de pantalla de inicio, instalador de paquetes y
/// efectos de audio). En iOS esas entradas no se muestran en lugar de fallar.
bool get esAndroid =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Versión de la app. La comprueba `tool/guardianes/version.dart` contra
/// `pubspec.yaml`, `CHANGELOG.md` y `CITATION.cff`.
const String kVersionApp = '1.0.0';

/// Edición para tiendas (`--dart-define=NB_STORE=true`): la tienda entrega las
/// actualizaciones, así que el comprobador y el descargador de APK no existen.
const bool edicionTienda = bool.fromEnvironment('NB_STORE');

/// El actualizador directo solo vive en la distribución directa para Android.
bool get actualizadorDirecto => esAndroid && !edicionTienda;
