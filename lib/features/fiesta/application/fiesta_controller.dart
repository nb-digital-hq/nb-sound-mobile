import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/salidas.dart';
import '../../profile/application/profile_providers.dart';
import '../../suite/domain/contrato_suite.dart';
import '../domain/sala.dart';

/// Las cuatro partes de la sala, como las pestañas de la página de invitados.
enum VistaFiesta { pedir, karaoke, letra, ciegas }

/// Por qué terminó una sesión: la persona salió o la fiesta se apagó en el PC.
enum FinFiesta { saliste, termino }

/// Resultado de intentar unirse con un enlace.
enum ResultadoUnirse { ok, enlaceInvalido, caducado, sinConexion }

/// Resultado de un envío a la sala (pedir, cantar, adivinar).
enum ResultadoEnvio { ok, espera, yaTienes, sinKaraoke, nombreFalta, error }

/// Resultado de un intento de A ciegas.
enum ResultadoIntento { acierto, cerca, fallo, espera, error }

/// La sesión en curso. Vive solo en memoria: la fiesta es global y temporal,
/// así que ni el enlace ni nada de la sala se guarda en el teléfono.
@immutable
class SesionFiesta {
  const SesionFiesta({
    required this.enlace,
    required this.invitado,
    required this.alias,
    this.vista = VistaFiesta.pedir,
    this.estado = const EstadoFiesta(),
    this.sala = const SalaFiesta(),
    this.letra = const LetraFiesta(),
    this.ciegas = const CiegasFiesta(),
  });

  final Uri enlace;

  /// Identificador de este teléfono dentro de la sala (16 hex, solo de esta
  /// sesión): con él el PC le mantiene el color y el turno.
  final String invitado;
  final String alias;
  final VistaFiesta vista;
  final EstadoFiesta estado;
  final SalaFiesta sala;
  final LetraFiesta letra;
  final CiegasFiesta ciegas;

  SesionFiesta copyWith({
    String? alias,
    VistaFiesta? vista,
    EstadoFiesta? estado,
    SalaFiesta? sala,
    LetraFiesta? letra,
    CiegasFiesta? ciegas,
  }) => SesionFiesta(
    enlace: enlace,
    invitado: invitado,
    alias: alias ?? this.alias,
    vista: vista ?? this.vista,
    estado: estado ?? this.estado,
    sala: sala ?? this.sala,
    letra: letra ?? this.letra,
    ciegas: ciegas ?? this.ciegas,
  );
}

/// Id de invitado como los que reparte la página web (16 hex).
String nuevoInvitado([Random? r]) {
  final Random g = r ?? Random.secure();
  return List<String>.generate(
    16,
    (_) => g.nextInt(16).toRadixString(16),
  ).join();
}

/// La fiesta a la que está unido este teléfono (o null). Sondea la sala como la
/// página web (sala cada 2 s, estado cada 5 s, A ciegas cada 6 s mientras se
/// mira) y se cierra sola cuando el PC apaga la fiesta o deja de responder.
class FiestaController extends Notifier<SesionFiesta?> {
  Dio? _dio;
  Timer? _reloj;
  int _tics = 0;
  int _fallos = 0;
  bool _ocupado = false;
  AppLifecycleListener? _ciclo;

  /// Reloj local para interpolar la posición entre dos lecturas de la sala.
  final Stopwatch _desde = Stopwatch();
  String? _claveLetra;
  int? _turnoAbierto;

  /// Último fin de sesión, para avisarlo una vez en la vista de bienvenida.
  FinFiesta? ultimoFin;

  @override
  SesionFiesta? build() {
    ref.onDispose(_detener);
    return null;
  }

  /// Une el teléfono a la fiesta de [texto] (enlace `http://<pc>/f/<token>`).
  Future<ResultadoUnirse> unirse(String texto) async {
    final Uri? enlace = enlaceFiesta(texto);
    if (enlace == null) {
      return ResultadoUnirse.enlaceInvalido;
    }
    final SesionFiesta? actual = state;
    if (actual != null && actual.enlace == enlace) {
      return ResultadoUnirse.ok;
    }
    final String invitado = nuevoInvitado();
    final Dio dio = clienteFiesta(enlace, invitado: invitado);
    final Response<Object?> r;
    try {
      r = await dio.get<Object?>('/api/estado');
    } on DioException {
      dio.close(force: true);
      return ResultadoUnirse.sinConexion;
    }
    if (r.statusCode != 200 || r.data is! Map) {
      dio.close(force: true);
      return r.statusCode == 401 || r.statusCode == 403
          ? ResultadoUnirse.caducado
          : ResultadoUnirse.sinConexion;
    }
    _detener();
    _dio = dio;
    ultimoFin = null;
    _claveLetra = null;
    _turnoAbierto = null;
    state = SesionFiesta(
      enlace: enlace,
      invitado: invitado,
      alias: ref.read(nombrePerfilProvider).trim(),
      estado: EstadoFiesta.deJson((r.data! as Map).cast<String, Object?>()),
    );
    _ciclo = AppLifecycleListener(
      onHide: _pausar,
      onShow: () {
        _arrancar();
        unawaited(_tic(todo: true));
      },
    );
    _arrancar();
    unawaited(_tic(todo: true));
    return ResultadoUnirse.ok;
  }

  /// Salir de la fiesta: deja el turno de karaoke si lo había y cierra.
  Future<void> salir() async {
    final Dio? dio = _dio;
    if (dio != null && state?.sala.miTurno != null) {
      try {
        await dio.post<Object?>('/api/turno/salir');
      } on DioException {
        // Sin red: el turno caduca solo en el PC.
      }
    }
    _cerrar(FinFiesta.saliste);
  }

  void elegirVista(VistaFiesta v) {
    final SesionFiesta? s = state;
    if (s == null || s.vista == v) {
      return;
    }
    state = s.copyWith(vista: v);
    if (v == VistaFiesta.ciegas) {
      unawaited(_cargarCiegas());
    }
  }

  void cambiarAlias(String alias) {
    final SesionFiesta? s = state;
    if (s != null) {
      state = s.copyWith(alias: alias.trim());
    }
  }

  /// Posición de lo que suena, en milisegundos. En pausa no avanza sola: si
  /// avanzara, entre dos lecturas se pintarían palabras que luego se borran.
  double msAhora() {
    final SalaFiesta? sala = state?.sala;
    final double? seg = sala?.posicionSeg;
    if (sala == null || seg == null) {
      return 0;
    }
    final double base = seg * 1000;
    return sala.sonando ? base + _desde.elapsedMilliseconds : base;
  }

  Future<List<PistaFiesta>> buscar(String q, {bool soloKaraoke = false}) async {
    final Dio? dio = _dio;
    if (dio == null) {
      return const <PistaFiesta>[];
    }
    try {
      final Response<Object?> r = await dio.get<Object?>(
        '/api/buscar',
        queryParameters: <String, String>{'q': q.trim()},
      );
      final Object? d = r.data;
      if (r.statusCode != 200 || d is! Map || d['pistas'] is! List) {
        return const <PistaFiesta>[];
      }
      return <PistaFiesta>[
        for (final Object? p in d['pistas'] as List)
          if (p is Map) PistaFiesta.deJson(p.cast<String, Object?>()),
      ].where((PistaFiesta p) => !soloKaraoke || p.karaoke).toList();
    } on DioException {
      return const <PistaFiesta>[];
    }
  }

  Future<ResultadoEnvio> pedir(int pista, {String? dedicatoria}) async {
    final SesionFiesta? s = state;
    final String? d = dedicatoria?.trim();
    final ResultadoEnvio r = await _enviar('/api/sugerir', <String, Object?>{
      'pistaId': pista,
      'alias': (s?.alias.isEmpty ?? true) ? null : s!.alias,
      'dedicatoria': (d == null || d.isEmpty) ? null : d,
    });
    if (r == ResultadoEnvio.ok) {
      unawaited(_cargarEstado());
    }
    return r;
  }

  Future<ResultadoEnvio> cantar(int pista, {String? pareja}) async {
    final SesionFiesta? s = state;
    if (s == null || s.alias.isEmpty) {
      return ResultadoEnvio.nombreFalta;
    }
    final String? p = pareja?.trim();
    final ResultadoEnvio r = await _enviar('/api/turno', <String, Object?>{
      'pistaId': pista,
      'alias': s.alias,
      'pareja': (p == null || p.isEmpty) ? null : p,
    });
    unawaited(_cargarSala());
    return r;
  }

  Future<void> dejarTurno() async {
    await _enviar('/api/turno/salir', null);
    unawaited(_cargarSala());
  }

  Future<void> reaccionar(ReaccionFiesta tipo) async {
    final int linea = state?.letra.lineaEn(msAhora()) ?? -1;
    await _enviar('/api/reaccion', <String, Object?>{
      'tipo': tipo.id,
      'linea': linea >= 0 ? linea : null,
    });
  }

  Future<ResultadoIntento> intentar(String intento) async {
    final Dio? dio = _dio;
    final SesionFiesta? s = state;
    if (dio == null || s == null || intento.trim().isEmpty) {
      return ResultadoIntento.error;
    }
    try {
      final Response<Object?> r = await dio.post<Object?>(
        '/api/ciegas',
        data: <String, Object?>{'intento': intento.trim(), 'alias': s.alias},
      );
      if (r.statusCode == 429) {
        return ResultadoIntento.espera;
      }
      final Object? d = r.data;
      if (r.statusCode != 200 || d is! Map) {
        return ResultadoIntento.error;
      }
      unawaited(_cargarCiegas());
      return d['acierto'] == true
          ? ResultadoIntento.acierto
          : d['cerca'] == true
          ? ResultadoIntento.cerca
          : ResultadoIntento.fallo;
    } on DioException {
      return ResultadoIntento.error;
    }
  }

  // ── Sondeo ──────────────────────────────────────────────────────────

  void _arrancar() {
    _reloj?.cancel();
    _reloj = Timer.periodic(const Duration(seconds: 2), (_) => _tic());
  }

  void _pausar() {
    _reloj?.cancel();
    _reloj = null;
  }

  Future<void> _tic({bool todo = false}) async {
    if (_ocupado || state == null) {
      return;
    }
    _ocupado = true;
    try {
      _tics++;
      await _cargarSala();
      if (todo || _tics % 3 == 0) {
        await _cargarEstado();
      }
      if (state?.vista == VistaFiesta.ciegas && (todo || _tics % 3 == 0)) {
        await _cargarCiegas();
      }
    } finally {
      _ocupado = false;
    }
  }

  /// Lee [ruta]; un 401/403 o varios fallos de red seguidos cierran la sesión
  /// (la fiesta se apagó en el PC o el teléfono salió de su red).
  Future<Map<String, Object?>?> _leer(String ruta) async {
    final Dio? dio = _dio;
    if (dio == null) {
      return null;
    }
    try {
      final Response<Object?> r = await dio.get<Object?>(ruta);
      if (r.statusCode == 401 || r.statusCode == 403) {
        _cerrar(FinFiesta.termino);
        return null;
      }
      _fallos = 0;
      final Object? d = r.data;
      return r.statusCode == 200 && d is Map ? d.cast<String, Object?>() : null;
    } on DioException {
      if (++_fallos >= 4) {
        _cerrar(FinFiesta.termino);
      }
      return null;
    }
  }

  Future<void> _cargarSala() async {
    final Map<String, Object?>? j = await _leer('/api/sala');
    final SesionFiesta? s = state;
    if (j == null || s == null) {
      return;
    }
    final double antes = msAhora();
    final SalaFiesta sala = SalaFiesta.deJson(j);
    _desde
      ..reset()
      ..start();
    VistaFiesta vista = s.vista;
    // Al empezar mi turno, la letra se abre sola, una vez por turno.
    final int? canto = sala.yoCantoId;
    if (canto != null && canto != _turnoAbierto) {
      _turnoAbierto = canto;
      vista = VistaFiesta.letra;
    }
    state = s.copyWith(sala: sala, vista: vista);
    final TurnoFiesta? t = sala.cantando;
    final String clave = <Object?>[
      sala.pistaId,
      t?.id,
      t?.cantantes.map((CantanteFiesta c) => c.color).join('.'),
    ].join('|');
    // Otra canción, otro turno o la misma que vuelve a empezar: letra nueva.
    final double? seg = sala.posicionSeg;
    final bool volvio = seg != null && seg + 3 < antes / 1000 && seg < 5;
    if (clave != _claveLetra || volvio) {
      _claveLetra = clave;
      await _cargarLetra();
    }
    if (sala.pistaId != s.estado.sonando?.id) {
      await _cargarEstado();
    }
  }

  Future<void> _cargarEstado() async {
    final Map<String, Object?>? j = await _leer('/api/estado');
    final SesionFiesta? s = state;
    if (j != null && s != null) {
      state = s.copyWith(estado: EstadoFiesta.deJson(j));
    }
  }

  Future<void> _cargarLetra() async {
    final Map<String, Object?>? j = await _leer('/api/letra');
    final SesionFiesta? s = state;
    if (j != null && s != null) {
      state = s.copyWith(letra: LetraFiesta.deJson(j));
    }
  }

  Future<void> _cargarCiegas() async {
    final Map<String, Object?>? j = await _leer('/api/ciegas');
    final SesionFiesta? s = state;
    if (j != null && s != null) {
      state = s.copyWith(ciegas: CiegasFiesta.deJson(j));
    }
  }

  Future<ResultadoEnvio> _enviar(
    String ruta,
    Map<String, Object?>? cuerpo,
  ) async {
    final Dio? dio = _dio;
    if (dio == null) {
      return ResultadoEnvio.error;
    }
    try {
      final Response<Object?> r = await dio.post<Object?>(ruta, data: cuerpo);
      return switch (r.statusCode) {
        200 || 201 || 204 => ResultadoEnvio.ok,
        409 => ResultadoEnvio.yaTienes,
        422 => ResultadoEnvio.sinKaraoke,
        429 => ResultadoEnvio.espera,
        _ => ResultadoEnvio.error,
      };
    } on DioException {
      return ResultadoEnvio.error;
    }
  }

  void _cerrar(FinFiesta fin) {
    if (state == null) {
      return;
    }
    _detener();
    ultimoFin = fin;
    state = null;
  }

  void _detener() {
    _pausar();
    _ciclo?.dispose();
    _ciclo = null;
    _dio?.close(force: true);
    _dio = null;
    _fallos = 0;
    _tics = 0;
    _desde.stop();
  }
}

final NotifierProvider<FiestaController, SesionFiesta?> fiestaProvider =
    NotifierProvider<FiestaController, SesionFiesta?>(FiestaController.new);

/// El enlace de la fiesta que anuncia ahora el PC vinculado (campo aditivo
/// `fiesta_url` de su estado). Solo en memoria: se olvida cuando el PC deja de
/// anunciarlo. Permite unirse con un toque sin escanear nada.
class FiestaDelPc extends Notifier<Uri?> {
  @override
  Uri? build() => null;

  void anunciar(String? texto) {
    final Uri? u = texto == null ? null : enlaceFiesta(texto);
    if (u == state) {
      return;
    }
    state = u;
    // Si el teléfono estaba en esa fiesta y el PC dejó de anunciarla, se cierra.
    final SesionFiesta? s = ref.read(fiestaProvider);
    if (u == null && s != null) {
      unawaited(ref.read(fiestaProvider.notifier)._leer('/api/estado'));
    }
  }
}

final NotifierProvider<FiestaDelPc, Uri?> fiestaDelPcProvider =
    NotifierProvider<FiestaDelPc, Uri?>(FiestaDelPc.new);
