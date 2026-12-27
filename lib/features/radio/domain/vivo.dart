// Radio AM/FM en vivo por internet, con el directorio abierto Radio Browser.
// Mismas reglas que el PC (`radio/directorio.rs`): se descarta lo que no se
// puede escuchar, se limpia cada campo y la banda (AM o FM) y su frecuencia se
// deducen del nombre y de las etiquetas. No hay antena: todo es streaming.

import 'dart:convert';

/// Tope de resultados por búsqueda (igual que el PC).
const int maxResultadosVivo = 60;

/// Tope de emisoras en vivo guardadas.
const int maxFavoritasVivo = 500;

const String _directorio = 'https://all.api.radio-browser.info/json';

enum Banda { am, fm, web }

/// Una emisora en vivo.
class EmisoraVivo {
  const EmisoraVivo({
    required this.uuid,
    required this.nombre,
    required this.url,
    this.pais = '',
    this.idioma = '',
    this.etiquetas = '',
    this.codec = '',
    this.bitrate = 0,
    this.banda = Banda.web,
    this.frecuencia,
  });

  factory EmisoraVivo.fromJson(Map<String, dynamic> j) => EmisoraVivo(
    uuid: j['uuid'] as String? ?? '',
    nombre: j['nombre'] as String? ?? '',
    url: j['url'] as String? ?? '',
    pais: j['pais'] as String? ?? '',
    idioma: j['idioma'] as String? ?? '',
    etiquetas: j['etiquetas'] as String? ?? '',
    codec: j['codec'] as String? ?? '',
    bitrate: (j['bitrate'] as num?)?.toInt() ?? 0,
    banda: Banda.values.firstWhere(
      (Banda b) => b.name == j['banda'],
      orElse: () => Banda.web,
    ),
    frecuencia: (j['frecuencia'] as num?)?.toDouble(),
  );

  final String uuid;
  final String nombre;
  final String url;
  final String pais;
  final String idioma;
  final String etiquetas;
  final String codec;
  final int bitrate;
  final Banda banda;

  /// MHz en FM, kHz en AM.
  final double? frecuencia;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'uuid': uuid,
    'nombre': nombre,
    'url': url,
    'pais': pais,
    'idioma': idioma,
    'etiquetas': etiquetas,
    'codec': codec,
    'bitrate': bitrate,
    'banda': banda.name,
    if (frecuencia != null) 'frecuencia': frecuencia,
  };

  /// La URL es de audio por HTTP(S) y no una lista de reproducción.
  bool get valida => urlDeAudioValida(url) && uuid.isNotEmpty;
}

/// URL de audio admitida en el teléfono: solo HTTPS. Android bloquea el
/// tráfico sin cifrar (`network_security_config.xml`) y la app no lo abre para
/// la radio; las emisoras que solo emiten por HTTP se quedan fuera.
bool urlDeAudioValida(String url) {
  if (!url.startsWith('https://')) {
    return false;
  }
  final String m = url.toLowerCase();
  return !(m.endsWith('.m3u') || m.endsWith('.pls') || m.endsWith('.m3u8'));
}

bool _esCifra(String c) => c.codeUnitAt(0) >= 0x30 && c.codeUnitAt(0) <= 0x39;

/// La banda y la frecuencia de una emisora por su nombre y etiquetas.
({Banda banda, double? frecuencia}) bandaDe(String nombre, String etiquetas) {
  final List<String> crudo = '$nombre $etiquetas'.toLowerCase().split('');
  final StringBuffer t = StringBuffer();
  for (int i = 0; i < crudo.length; i++) {
    final String c = crudo[i];
    final bool entreCifras =
        i > 0 &&
        _esCifra(crudo[i - 1]) &&
        i + 1 < crudo.length &&
        _esCifra(crudo[i + 1]);
    t.write(c == ',' && entreCifras ? '.' : c);
  }
  final List<String> palabras = t
      .toString()
      .split(RegExp(r'[\s,\-|()]'))
      .where((String p) => p.isNotEmpty)
      .toList();
  for (int i = 0; i < palabras.length; i++) {
    final String p = palabras[i];
    String? num;
    Banda? banda;
    if (p.endsWith('fm') && p.length > 2) {
      num = p.substring(0, p.length - 2);
      banda = Banda.fm;
    } else if (p.endsWith('am') && p.length > 2) {
      num = p.substring(0, p.length - 2);
      banda = Banda.am;
    } else if (p == 'fm' || p == 'am') {
      banda = p == 'fm' ? Banda.fm : Banda.am;
      num = i > 0 ? palabras[i - 1] : null;
    }
    if (banda == null) {
      continue;
    }
    final double? f = num == null
        ? null
        : double.tryParse(num.replaceAll(',', '.'));
    if (banda == Banda.fm && f != null && f >= 87.5 && f <= 108.0) {
      return (banda: Banda.fm, frecuencia: f);
    }
    if (banda == Banda.am && f != null && f >= 530.0 && f <= 1710.0) {
      return (banda: Banda.am, frecuencia: f);
    }
    if (p == 'fm' || p == 'am') {
      return (banda: banda, frecuencia: null);
    }
  }
  return (banda: Banda.web, frecuencia: null);
}

String _limpiar(Object? v, int tope) {
  final String s = v is String ? v : '';
  final String sinControl = String.fromCharCodes(
    s.runes.where((int r) => r >= 0x20 && !(r >= 0x7F && r < 0xA0)),
  );
  final List<int> r = sinControl.runes.take(tope).toList();
  return String.fromCharCodes(r).trim();
}

/// Interpreta la respuesta del directorio. Descarta lo que no se puede
/// escuchar. Lanza [FormatException] si no es la respuesta esperada.
List<EmisoraVivo> interpretarDirectorio(String json) {
  final Object? datos = jsonDecode(json);
  if (datos is! List) {
    throw const FormatException('directorio');
  }
  final List<EmisoraVivo> salida = <EmisoraVivo>[];
  for (final Object? c in datos) {
    if (c is! Map<String, dynamic>) {
      continue;
    }
    if ((c['lastcheckok'] as num?)?.toInt() != 1) {
      continue;
    }
    final String resuelta = c['url_resolved'] is String
        ? c['url_resolved'] as String
        : '';
    final String url = _limpiar(resuelta.isEmpty ? c['url'] : resuelta, 500);
    if (!urlDeAudioValida(url)) {
      continue;
    }
    final String nombre = _limpiar(c['name'], 120);
    final String uuid = c['stationuuid'] is String
        ? c['stationuuid'] as String
        : '';
    if (nombre.isEmpty || uuid.isEmpty || uuid.length > 64) {
      continue;
    }
    final String etiquetas = _limpiar(c['tags'], 200);
    final ({Banda banda, double? frecuencia}) b = bandaDe(nombre, etiquetas);
    final int bitrate = (c['bitrate'] as num?)?.toInt() ?? 0;
    salida.add(
      EmisoraVivo(
        uuid: uuid,
        nombre: nombre,
        url: url,
        pais: _limpiar(c['countrycode'], 2).toUpperCase(),
        idioma: _limpiar(c['language'], 60),
        etiquetas: etiquetas,
        codec: _limpiar(c['codec'], 16),
        bitrate: bitrate.clamp(0, 10000),
        banda: b.banda,
        frecuencia: b.frecuencia,
      ),
    );
  }
  return salida;
}

String _codificar(String s) {
  final StringBuffer out = StringBuffer();
  for (final int b in utf8.encode(s)) {
    final bool libre =
        (b >= 0x30 && b <= 0x39) ||
        (b >= 0x41 && b <= 0x5A) ||
        (b >= 0x61 && b <= 0x7A) ||
        b == 0x2D ||
        b == 0x5F ||
        b == 0x2E ||
        b == 0x7E;
    out.write(
      libre
          ? String.fromCharCode(b)
          : '%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}',
    );
  }
  return out.toString();
}

/// La URL de una búsqueda en el directorio (igual que el PC).
String urlBusquedaVivo({String? texto, String? pais, String? etiqueta}) {
  final StringBuffer url = StringBuffer(
    '$_directorio/stations/search?hidebroken=true&order=clickcount&reverse=true&limit=$maxResultadosVivo',
  );
  final String t = (texto ?? '').trim();
  if (t.isNotEmpty) {
    url
      ..write('&name=')
      ..write(_codificar(String.fromCharCodes(t.runes.take(80))));
  }
  final String p = (pais ?? '').trim();
  if (p.length == 2 && RegExp(r'^[A-Za-z]{2}$').hasMatch(p)) {
    url
      ..write('&countrycode=')
      ..write(p.toUpperCase());
  }
  final String e = (etiqueta ?? '').trim();
  if (e.isNotEmpty) {
    url
      ..write('&tag=')
      ..write(_codificar(String.fromCharCodes(e.runes.take(40))));
  }
  return url.toString();
}

/// Desde aquí hacia abajo, las emisoras en vivo. Las actuaciones del DJ
/// Privado viven entre `-(1 << 40)` y este límite: los dos rangos no se pisan.
const int baseVivo = -(1 << 41);

/// Id de reproducción de una emisora en vivo: negativo (nunca va al PC) y
/// lejos de los ids de la música local del teléfono y de las actuaciones.
int idDeReproduccionVivo(String uuid) {
  int h = 0x811C9DC5;
  for (final int b in utf8.encode(uuid)) {
    h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF;
  }
  return baseVivo - h;
}

/// ¿Es [id] el de una emisora en vivo?
bool esIdVivo(int id) => id <= baseVivo;
