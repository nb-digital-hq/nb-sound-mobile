import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:just_audio/just_audio.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'tls_pinning.dart';

// Única puerta de red de la app. Todo lo que abre una conexión se construye
// aquí, y `tool/guardianes/red.dart` rechaza cualquier cliente HTTP, socket o
// imagen remota fuera de `lib/core/network/`. Todos los destinos los pide la
// persona:
//  - el PC emparejado (lo autoriza al escanear su QR; TLS fijado por huella);
//  - la API pública de publicaciones de GitHub, solo al pulsar "Buscar
//    actualizaciones" (Android);
//  - el directorio abierto Radio Browser, solo con el servicio «Directorio de
//    radio» activado en Privacidad (apagado de fábrica);
//  - el servidor de una emisora en vivo, solo con «Radio en vivo» activado y
//    solo si la URL salió del directorio en esta sesión o de las guardadas
//    ([PermisosRed.admitirEmisora]);
//  - el Modo fiesta de un PC de la red local, solo con el enlace de invitados
//    que la persona escaneó, pegó o aceptó desde su PC ([clienteFiesta]).
// No existe telemetría ni ningún otro destino.

/// Imagen servida por el PC emparejado (portadas y fotos), con caché en disco.
ImageProvider imagenDelPc(
  String url, {
  Map<String, String>? cabeceras,
  BaseCacheManager? cache,
}) => CachedNetworkImageProvider(url, headers: cabeceras, cacheManager: cache);

/// Audio en streaming desde el PC emparejado. El certificado lo valida
/// `NbHttpOverrides`, porque el proxy de just_audio usa el `HttpClient` global.
AudioSource audioDelPc(
  String url, {
  Map<String, String>? cabeceras,
  Object? tag,
}) => AudioSource.uri(Uri.parse(url), headers: cabeceras, tag: tag);

/// Canal de control remoto (WebSocket) con el PC, con la huella fijada.
WebSocketChannel conectarControl(
  Uri url, {
  String? fingerprint,
  String? token,
}) => IOWebSocketChannel.connect(
  url,
  customClient: pinnedHttpClient(fingerprint),
  headers: <String, dynamic>{
    if (token != null) 'Authorization': 'Bearer $token',
  },
  // Un PC suspendido, apagado de golpe o en otra red no cierra el canal: sin este
  // latido el teléfono creería que sigue ahí.
  pingInterval: const Duration(seconds: 5),
);

/// Cliente de sondeo de un posible PC durante el descubrimiento. En TLS acepta
/// cualquier certificado solo para aprender su huella (TOFU); la huella se
/// confirma después contra la del QR.
({Dio dio, String? Function() huella}) clienteDeSondeo(
  String host,
  int puerto, {
  required bool tls,
  required Duration espera,
}) {
  String? huella;
  final HttpClient client = HttpClient()..connectionTimeout = espera;
  if (tls) {
    client.badCertificateCallback = (X509Certificate cert, String h, int p) {
      huella = sha256.convert(cert.der).toString();
      return true;
    };
  }
  final Dio dio = Dio(
    BaseOptions(
      baseUrl: '${tls ? 'https' : 'http'}://$host:$puerto',
      connectTimeout: espera,
      receiveTimeout: espera,
      sendTimeout: espera,
    ),
  );
  dio.httpClientAdapter = IOHttpClientAdapter(createHttpClient: () => client);
  return (dio: dio, huella: () => huella);
}

/// Cliente de la API de publicaciones de GitHub (comprobación manual de
/// actualizaciones). Sin credenciales ni identificadores del dispositivo.
Dio clienteDePublicaciones() => Dio(
  BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 60),
    headers: <String, String>{
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'NB-Sound-Mobile',
    },
  ),
);

/// Interruptores de los servicios de red opcionales (radio). Los fija la
/// persona en Privacidad; de fábrica están apagados. Las URLs de emisoras en
/// vivo se admiten una a una: solo las que vienen del directorio o de las
/// guardadas, nunca una escrita a mano por otra parte de la app.
class PermisosRed {
  PermisosRed._();

  static bool radioBrowser = false;
  static bool radioEnVivo = false;
  static final Set<String> _emisoras = <String>{};

  static void admitirEmisora(String url) {
    if (_emisoras.length < 2000) {
      _emisoras.add(url);
    }
  }

  static bool emisoraAdmitida(String url) => _emisoras.contains(url);
}

/// Servicio de red apagado o destino no admitido.
class RedNoPermitida implements Exception {
  const RedNoPermitida(this.servicio);
  final String servicio;
  @override
  String toString() => 'RedNoPermitida($servicio)';
}

/// Cliente del directorio Radio Browser (búsqueda de emisoras en vivo). Sin
/// cookies ni identificadores del dispositivo.
Dio clienteRadioBrowser() {
  if (!PermisosRed.radioBrowser) {
    throw const RedNoPermitida('radioBrowser');
  }
  return Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
      responseType: ResponseType.plain,
      headers: <String, String>{'User-Agent': 'NB-Sound-Mobile'},
    ),
  );
}

/// El audio de una emisora en vivo. Solo con «Radio en vivo» activado y con
/// una URL admitida.
AudioSource audioDeEmisora(String url, {Object? tag}) {
  if (!PermisosRed.radioEnVivo) {
    throw const RedNoPermitida('radioEnVivo');
  }
  if (!PermisosRed.emisoraAdmitida(url)) {
    throw const RedNoPermitida('emisora');
  }
  return AudioSource.uri(Uri.parse(url), tag: tag);
}

/// Cliente del Modo fiesta de un PC de la red local. El PC sirve la sala de
/// invitados en HTTP dentro de la LAN (como la página web de invitados) y la
/// autoriza con el token de la sesión; [invitado] identifica a este teléfono
/// dentro de la sala para que conserve su color y su turno. Solo se construye
/// con un enlace validado por `enlaceFiesta` (IP privada y ruta `/f/<token>`).
Dio clienteFiesta(Uri enlace, {required String invitado}) => Dio(
  BaseOptions(
    baseUrl: '${enlace.scheme}://${enlace.host}:${enlace.port}',
    connectTimeout: const Duration(seconds: 5),
    receiveTimeout: const Duration(seconds: 8),
    sendTimeout: const Duration(seconds: 8),
    // Los códigos de estado los interpreta la sala (409, 422, 429…).
    validateStatus: (int? _) => true,
    headers: <String, String>{
      'x-fiesta-token': enlace.pathSegments.last,
      'Cookie': 'ns_fiesta_inv=$invitado',
    },
  ),
);

/// Portada de lo que suena en la fiesta. Sin caché en disco: la sala es
/// efímera y no debe quedar rastro de ella al salir.
ImageProvider portadaDeFiesta(
  Uri enlace,
  int pista, {
  required String invitado,
}) => NetworkImage(
  '${enlace.scheme}://${enlace.host}:${enlace.port}/api/portada/$pista',
  headers: <String, String>{
    'x-fiesta-token': enlace.pathSegments.last,
    'Cookie': 'ns_fiesta_inv=$invitado',
  },
);
