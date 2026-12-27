import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/di/providers.dart';
import '../../../core/i18n/idioma_controller.dart';
import '../../../core/plataforma.dart';
import '../../../data/db/daos/local_playlists_dao.dart';
import '../../../data/db/daos/sync_state_dao.dart';
import '../../../data/db/database.dart';
import '../../../shared/theme/theme_controller.dart';
import '../../lyrics/application/modo_letra.dart';
import '../../player/application/nb_audio_handler.dart';
import '../../player/application/playback.dart';
import '../../player/application/player_controller.dart';
import '../../radio/application/radio_providers.dart';
import '../../remote_control/application/remote_controller.dart';
import '../domain/contrato_suite.dart';
import '../domain/copias.dart';

const MethodChannel _canal = MethodChannel('com.nbsound/suite');

/// Llama al lado nativo sin fallar fuera de Android (pruebas, escritorio).
Future<T?> _nativo<T>(String metodo, [Map<String, Object?>? args]) async {
  if (!esAndroid) {
    return null;
  }
  try {
    return await _canal.invokeMethod<T>(metodo, args);
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

// ── NB Hub Mobile y el QR único ──────────────────────────────────────────

/// ¿Está NB Hub Mobile instalado?
final FutureProvider<bool> hubInstaladoProvider = FutureProvider<bool>(
  (Ref ref) async => await _nativo<bool>('hubInstalado') ?? false,
);

/// Abre NB Hub Mobile; con [mesh] le entrega el código de vínculo de NB Mesh
/// leído en el lector de NB Sound (un único QR para toda la suite).
Future<bool> abrirHub({String? mesh}) async {
  if (mesh != null) {
    requerirModulo(ModuloSuite.mesh);
  }
  return await _nativo<bool>('abrirHub', <String, Object?>{'mesh': mesh}) ??
      false;
}

// ── Funciones entre apps (NB SelfCare, NB Books) ─────────────────────────

const String kAppsSuite = 'apps_suite';

/// ¿Está instalada una app hermana? (`com.nbbooks.nb_books_mobile`,
/// `com.nb.selfcare`).
// ignore: specify_nonobvious_property_types
final appInstaladaProvider = FutureProvider.family<bool, String>(
  (Ref ref, String paquete) async =>
      await _nativo<bool>('instalada', <String, Object?>{'paquete': paquete}) ??
      false,
);

/// Compartir playlists con NB SelfCare y NB Books (apagado de fábrica). Si la
/// otra app no está, no pasa nada: el puente simplemente no recibe preguntas.
class AppsSuiteController extends Notifier<bool> {
  @override
  bool build() {
    final StreamSubscription<String?> s = ref
        .watch(syncStateDaoProvider)
        .watchValor(kAppsSuite)
        .listen((String? v) {
          state = v == '1';
          unawaited(_nativo<bool>('apps', <String, Object?>{'activo': state}));
        });
    ref.onDispose(s.cancel);
    return false;
  }

  Future<void> fijar(bool v) async {
    state = v;
    await _nativo<bool>('apps', <String, Object?>{'activo': v});
    await ref.read(syncStateDaoProvider).setValor(kAppsSuite, v ? '1' : '0');
  }
}

final NotifierProvider<AppsSuiteController, bool> appsSuiteProvider =
    NotifierProvider<AppsSuiteController, bool>(AppsSuiteController.new);

/// Qué hacer con un texto leído en el lector de NB Sound que no es el QR de
/// emparejamiento de NB Sound.
enum LecturaSuite { mesh, fiesta, ninguna }

LecturaSuite clasificarLectura(String raw) {
  if (pareceInvitacionMesh(raw)) {
    return LecturaSuite.mesh;
  }
  if (enlaceFiesta(raw) != null) {
    return LecturaSuite.fiesta;
  }
  return LecturaSuite.ninguna;
}

// ── Copias automáticas ──────────────────────────────────────────────────

const String kCopiasFrecuencia = 'copias_frecuencia';
const String kCopiasConservar = 'copias_conservar';
const String kCopiasUltima = 'copias_ultima';

/// Preferencias del teléfono que entran en la copia. La red y el vínculo con
/// el PC no: se vuelven a conceder a mano.
const List<String> clavesEnCopia = <String>[
  kTemaPrefKey,
  kLenguajePrefKey,
  kIdiomaPrefKey,
  kLetraModo,
  kRadioConvertidas,
  kRadioVivoFavoritas,
  kRadioVivoGuardadas,
  kRadioEstatica,
  kCopiasFrecuencia,
  kCopiasConservar,
];

class CopiasState {
  const CopiasState({
    this.politica = const PoliticaCopias(),
    this.ultima,
    this.copias = const <String>[],
    this.trabajando = false,
  });

  final PoliticaCopias politica;
  final DateTime? ultima;
  final List<String> copias;
  final bool trabajando;

  CopiasState copyWith({
    PoliticaCopias? politica,
    DateTime? ultima,
    List<String>? copias,
    bool? trabajando,
  }) => CopiasState(
    politica: politica ?? this.politica,
    ultima: ultima ?? this.ultima,
    copias: copias ?? this.copias,
    trabajando: trabajando ?? this.trabajando,
  );
}

/// Carpeta de las copias (`<documentos>/copias`). Se puede sustituir en
/// pruebas.
final Provider<Future<Directory> Function()> carpetaCopiasProvider =
    Provider<Future<Directory> Function()>(
      (Ref ref) => () async {
        final Directory docs = await getApplicationDocumentsDirectory();
        return Directory(p.join(docs.path, 'copias'));
      },
    );

/// Construye la exportación `user_export` de lo que solo existe en el
/// teléfono.
Future<Map<String, dynamic>> exportarTelefono(
  LocalPlaylistsDao playlists,
  SyncStateDao estado,
  DateTime ahora,
) async {
  final List<PlaylistLocal> pls = await playlists.watchPlaylists().first;
  final List<Map<String, dynamic>> salida = <Map<String, dynamic>>[];
  for (final PlaylistLocal pl in pls) {
    final List<Pista> ps = await playlists.watchPistas(pl.id).first;
    salida.add(<String, dynamic>{
      'nombre': pl.nombre,
      if (pl.descripcion != null) 'descripcion': pl.descripcion,
      // Solo canciones del PC (id > 0): la música local depende del teléfono.
      'pistas': <int>[
        for (final Pista x in ps)
          if (x.id > 0) x.id,
      ],
    });
  }
  final Map<String, String> prefs = <String, String>{};
  for (final String k in clavesEnCopia) {
    final String? v = await estado.getValor(k);
    if (v != null) {
      prefs[k] = v;
    }
  }
  return <String, dynamic>{
    'schema': 1,
    'app': appSuite,
    'kind': 'user_export',
    'export_version': versionExportacion,
    'creada': ahora.toUtc().toIso8601String(),
    'version_app': kVersionApp,
    'playlists': salida,
    'preferencias': prefs,
  };
}

/// Restaura una exportación sin borrar nada: crea las playlists que falten
/// (por nombre) y repone las preferencias guardadas.
Future<int> restaurarTelefono(
  Map<String, dynamic> datos,
  LocalPlaylistsDao playlists,
  SyncStateDao estado,
) async {
  if (datos['app'] != appSuite || datos['kind'] != 'user_export') {
    throw const FormatException('copia');
  }
  final Set<String> existentes = <String>{
    for (final PlaylistLocal pl in await playlists.watchPlaylists().first)
      pl.nombre,
  };
  int creadas = 0;
  final Object? pls = datos['playlists'];
  if (pls is List) {
    for (final Object? o in pls) {
      if (o is! Map<String, dynamic> || o['nombre'] is! String) {
        continue;
      }
      final String nombre = o['nombre'] as String;
      if (existentes.contains(nombre)) {
        continue;
      }
      final int id = await playlists.crear(nombre);
      final Object? ds = o['descripcion'];
      if (ds is String) {
        await playlists.actualizarDetalles(id, nombre, ds);
      }
      final Object? ids = o['pistas'];
      if (ids is List) {
        for (final Object? x in ids) {
          if (x is int && x > 0) {
            await playlists.anadirPista(id, x);
          }
        }
      }
      creadas++;
    }
  }
  final Object? prefs = datos['preferencias'];
  if (prefs is Map<String, dynamic>) {
    for (final String k in clavesEnCopia) {
      final Object? v = prefs[k];
      if (v is String) {
        await estado.setValor(k, v);
      }
    }
  }
  return creadas;
}

class CopiasController extends Notifier<CopiasState> {
  @override
  CopiasState build() {
    Future<void>(_cargar);
    return const CopiasState();
  }

  SyncStateDao get _estado => ref.read(syncStateDaoProvider);

  Future<Directory> _carpeta() => ref.read(carpetaCopiasProvider)();

  Future<void> _cargar() async {
    final FrecuenciaCopia f = FrecuenciaCopia.desde(
      await _estado.getValor(kCopiasFrecuencia),
    );
    final int conservar =
        int.tryParse(await _estado.getValor(kCopiasConservar) ?? '') ?? 4;
    final DateTime? ultima = DateTime.tryParse(
      await _estado.getValor(kCopiasUltima) ?? '',
    );
    if (!ref.mounted) {
      return;
    }
    state = CopiasState(
      politica: PoliticaCopias(frecuencia: f, conservar: conservar),
      ultima: ultima,
      copias: await _listar(),
    );
  }

  Future<List<String>> _listar() async {
    final Directory d = await _carpeta();
    if (!d.existsSync()) {
      return const <String>[];
    }
    final List<String> n = <String>[
      for (final FileSystemEntity e in d.listSync())
        if (e is File && fechaDeCopia(appSuite, p.basename(e.path)) != null)
          p.basename(e.path),
    ]..sort();
    return n.reversed.toList();
  }

  /// Al abrir la app y al volver a primer plano: copia si toca.
  Future<void> comprobar({DateTime? ahora}) async {
    if (!modulosCompilados.contains(ModuloSuite.copias)) {
      return;
    }
    await _cargar();
    if (state.politica.toca(state.ultima, ahora ?? DateTime.now())) {
      await crear(ahora: ahora);
    }
  }

  Future<String?> crear({DateTime? ahora}) async {
    requerirModulo(ModuloSuite.copias);
    if (state.trabajando) {
      return null;
    }
    state = state.copyWith(trabajando: true);
    try {
      final DateTime t = ahora ?? DateTime.now();
      final Map<String, dynamic> datos = await exportarTelefono(
        ref.read(localPlaylistsDaoProvider),
        _estado,
        t,
      );
      final Directory d = await _carpeta();
      await d.create(recursive: true);
      final String nombre = nombreCopia(appSuite, t);
      final File destino = File(p.join(d.path, nombre));
      final File parcial = File('${destino.path}.part');
      await parcial.writeAsString(jsonEncode(datos), flush: true);
      await parcial.rename(destino.path);
      final List<String> todas = <String>[
        for (final FileSystemEntity e in d.listSync())
          if (e is File) p.basename(e.path),
      ];
      for (final String n in sobrantes(
        appSuite,
        todas,
        state.politica.conservar,
      )) {
        final File f = File(p.join(d.path, n));
        if (f.existsSync()) {
          await f.delete();
        }
      }
      await _estado.setValor(kCopiasUltima, t.toUtc().toIso8601String());
      state = state.copyWith(ultima: t.toUtc(), copias: await _listar());
      return nombre;
    } finally {
      state = state.copyWith(trabajando: false);
    }
  }

  Future<int> restaurar(String nombre) async {
    requerirModulo(ModuloSuite.copias);
    if (fechaDeCopia(appSuite, nombre) == null) {
      throw const FormatException('copia');
    }
    final File f = File(p.join((await _carpeta()).path, nombre));
    final Object? datos = jsonDecode(await f.readAsString());
    if (datos is! Map<String, dynamic>) {
      throw const FormatException('copia');
    }
    return restaurarTelefono(
      datos,
      ref.read(localPlaylistsDaoProvider),
      _estado,
    );
  }

  Future<void> fijarPolitica(PoliticaCopias politica) async {
    state = state.copyWith(politica: politica);
    await _estado.setValor(kCopiasFrecuencia, politica.frecuencia.name);
    await _estado.setValor(kCopiasConservar, '${politica.conservar}');
  }
}

final NotifierProvider<CopiasController, CopiasState> copiasProvider =
    NotifierProvider<CopiasController, CopiasState>(CopiasController.new);

// ── Puente con NB Hub Mobile: tablero, órdenes y continuidad ─────────────

/// Mantiene el puente local: publica la instantánea del tablero (como mucho
/// una vez por segundo), el destino de la sesión de medios (para que la
/// continuidad de NB Hub Mobile no confunda el mando del PC con música del
/// teléfono) y atiende las órdenes anunciadas. Se activa desde la raíz.
final Provider<void> puenteSuiteProvider = Provider<void>((Ref ref) {
  if (!esAndroid) {
    return;
  }
  final NbAudioHandler handler = ref.watch(audioHandlerProvider);
  unawaited(
    _nativo<bool>('contrato', <String, Object?>{
      'json': jsonEncode(<String, Object?>{
        'app': appSuite,
        'contrato': contratoSuite,
        'version': kVersionApp,
        'modulos': <String>[
          for (final ModuloSuite m in modulosCompilados) m.name,
        ],
        'ambitos': ambitosSuite,
        'acciones': accionesSuite,
      }),
    }),
  );

  // Continuidad: el destino se publica siempre que cambia.
  void destino(bool pc) =>
      unawaited(_nativo<bool>('destino', <String, Object?>{'pc': pc}));
  destino(handler.modoConnect);
  final StreamSubscription<bool> sDestino = handler.destinoPcStream.listen(
    destino,
  );

  // Tablero: instantánea con límite de una por segundo.
  int revision = 0;
  Timer? pendiente;
  DateTime ultimaVez = DateTime.fromMillisecondsSinceEpoch(0);
  void publicar() {
    pendiente?.cancel();
    final Duration espera =
        const Duration(seconds: 1) - DateTime.now().difference(ultimaVez);
    pendiente = Timer(espera.isNegative ? Duration.zero : espera, () {
      ultimaVez = DateTime.now();
      final bool enPc = handler.modoConnect;
      final PlayerState local = ref.read(playerControllerProvider);
      final RemoteState remoto = ref.read(remoteControllerProvider);
      final CopiasState copias = ref.read(copiasProvider);
      final RadioState radio = ref.read(radioControllerProvider);
      final Map<String, dynamic> i = instantaneaTablero(
        revision: ++revision,
        actualizado: DateTime.now(),
        titulo: enPc ? remoto.estado.pista?.titulo : local.current?.titulo,
        artista: enPc
            ? remoto.estado.pista?.artista
            : local.current?.artistaNombre,
        reproduciendo: enPc ? remoto.estado.reproduciendo : local.playing,
        posicionMs: enPc
            ? (remoto.estado.posicionSeg * 1000).round()
            : local.position.inMilliseconds,
        duracionMs: enPc
            ? ((remoto.estado.pista?.duracionSeg ?? 0) * 1000).round()
            : local.duration.inMilliseconds,
        copia: copias.ultima == null
            ? null
            : CopiaTablero(
                ultima: copias.ultima!.millisecondsSinceEpoch ~/ 1000,
                frecuencia: copias.politica.frecuencia.name,
              ),
        destinoPc: enPc,
        radio: radio.vivo?.nombre ?? radio.clave,
      );
      final String? json = codificarInstantanea(i);
      if (json != null) {
        unawaited(_nativo<bool>('publicar', <String, Object?>{'json': json}));
      }
    });
  }

  ref.listen<PlayerState>(playerControllerProvider, (
    PlayerState? a,
    PlayerState b,
  ) {
    if (a?.current?.id != b.current?.id ||
        a?.playing != b.playing ||
        (a != null && (b.position - a.position).inMilliseconds.abs() > 1500)) {
      publicar();
    }
  });
  ref.listen<RemoteState>(remoteControllerProvider, (_, _) => publicar());
  ref.listen<CopiasState>(copiasProvider, (_, _) => publicar());
  ref.listen<RadioState>(radioControllerProvider, (_, _) => publicar());
  publicar();

  // Órdenes del tablero (las que necesitan a Dart; el resto las resuelve el
  // lado nativo con los botones de medios).
  _canal.setMethodCallHandler((MethodCall call) async {
    if (call.method != 'orden') {
      return null;
    }
    final Object? a = call.arguments;
    if (a is! Map) {
      return null;
    }
    final OrdenSuite? orden = validarOrden('${a['accion']}', <String, Object?>{
      for (final MapEntry<Object?, Object?> e in a.entries) '${e.key}': e.value,
    });
    if (orden is OrdenBuscar) {
      if (ref.read(playbackTargetProvider) == PlaybackTarget.remote) {
        ref.read(remoteControllerProvider.notifier).buscarSeg(orden.ms / 1000);
      } else {
        ref
            .read(playerControllerProvider.notifier)
            .buscarPosicion(Duration(milliseconds: orden.ms));
      }
    }
    return null;
  });

  ref.onDispose(() {
    pendiente?.cancel();
    sDestino.cancel();
    _canal.setMethodCallHandler(null);
  });
});
