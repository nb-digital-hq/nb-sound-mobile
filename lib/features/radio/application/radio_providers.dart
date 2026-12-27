import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/network/salidas.dart';
import '../../../data/db/daos/sync_state_dao.dart';
import '../../../data/db/database.dart';
import '../../library/application/library_providers.dart';
import '../../player/application/playback.dart';
import '../../player/application/player_controller.dart';
import '../../remote_control/application/remote_controller.dart';
import '../../sync/data/sync_repository.dart';
import '../domain/emisoras.dart';
import '../domain/reloj.dart';
import '../domain/vivo.dart';

// Claves de `sync_state` de la radio. Todo es del teléfono: nada se manda al PC.
const String kRadioConvertidas = 'radio_convertidas';
const String kRadioVivoFavoritas = 'radio_vivo_favoritas';
const String kRadioVivoGuardadas = 'radio_vivo_guardadas';
const String kRedRadioBrowser = 'red_radio_browser';
const String kRedRadioVivo = 'red_radio_vivo';

/// La estática al girar el dial (como el PC; encendida de fábrica).
const String kRadioEstatica = 'radio_estatica';

/// Cuántas emisiones se cargan por delante al sintonizar (unas dos horas).
const int emisionesPorDelante = 40;

List<Object?> _lista(String? json) {
  if (json == null || json.isEmpty) {
    return const <Object?>[];
  }
  try {
    final Object? v = jsonDecode(json);
    return v is List ? v : const <Object?>[];
  } on FormatException {
    return const <Object?>[];
  }
}

/// El catálogo del PC tal como lo usa la radio.
final StreamProvider<List<PistaCatalogo>> catalogoRadioProvider =
    StreamProvider<List<PistaCatalogo>>((Ref ref) {
      return ref
          .watch(catalogDaoProvider)
          .watchPistasPc()
          .map(
            (List<Pista> ps) => <PistaCatalogo>[
              for (final Pista p in ps)
                PistaCatalogo(
                  id: p.id,
                  duracionSeg: p.duracionSeg,
                  genero: p.genero,
                  anio: p.anio,
                  artistaId: p.artistaId,
                ),
            ],
          );
    });

/// Las conversiones «Convertir en emisora» hechas en el teléfono.
final StreamProvider<List<Conversion>> convertidasProvider =
    StreamProvider<List<Conversion>>((Ref ref) {
      return ref
          .watch(syncStateDaoProvider)
          .watchValor(kRadioConvertidas)
          .map(
            (String? json) => <Conversion>[
              for (final Object? o in _lista(json))
                if (o is Map<String, dynamic> &&
                    OrigenEmisora.desde('${o['origen']}') != null &&
                    o['id'] is int)
                  Conversion(
                    OrigenEmisora.desde('${o['origen']}')!,
                    o['id'] as int,
                    '${o['tema'] ?? ''}',
                  ),
            ],
          );
    });

/// Las emisoras propias del teléfono.
final FutureProvider<List<EmisoraPropia>> emisorasProvider =
    FutureProvider<List<EmisoraPropia>>((Ref ref) async {
      final List<PistaCatalogo> catalogo = await ref.watch(
        catalogoRadioProvider.future,
      );
      final Set<int> favoritas = await ref.watch(favoritasIdsProvider.future);
      final List<Conversion> convertidas = await ref.watch(
        convertidasProvider.future,
      );
      final Map<int, List<int>> pistasDePlaylist = <int, List<int>>{};
      for (final Conversion c in convertidas) {
        if (c.origen == OrigenEmisora.playlist) {
          final List<Pista> ps = await ref
              .read(catalogDaoProvider)
              .watchPistasDePlaylist(c.id)
              .first;
          pistasDePlaylist[c.id] = <int>[for (final Pista p in ps) p.id];
        }
      }
      final List<EmisoraPropia> locales = calcularEmisoras(
        catalogo: catalogo,
        favoritas: favoritas,
        convertidas: convertidas,
        pistasDePlaylist: pistasDePlaylist,
      );
      // Con un PC 1.1, sus emisoras (incluidas energía, calma,
      // redescubrimiento y por horario) mandan: suenan idénticas allí. Las
      // conversiones hechas solo en el teléfono se añaden.
      final String? crudo = await ref.watch(radioPcProvider.future);
      List<EmisoraPropia>? pc;
      if (crudo != null) {
        try {
          pc = emisorasDelPc(jsonDecode(crudo));
        } on FormatException {
          pc = null;
        }
      }
      if (pc == null || pc.isEmpty) {
        return locales;
      }
      final Set<String> claves = <String>{
        for (final EmisoraPropia e in pc) e.clave,
      };
      return <EmisoraPropia>[
        ...pc,
        for (final EmisoraPropia e in locales)
          if (!e.automatica && !claves.contains(e.clave)) e,
      ]..sort((EmisoraPropia a, EmisoraPropia b) => a.dial.compareTo(b.dial));
    });

/// El JSON de emisoras del PC guardado en la última sincronización.
final StreamProvider<String?> radioPcProvider = StreamProvider<String?>(
  (Ref ref) =>
      ref.watch(syncStateDaoProvider).watchValor(SyncRepository.kRadioPc),
);

/// El nombre visible de una emisora, en el idioma de la app.
String nombreEmisora(EmisoraPropia e) => switch (e.origen) {
  OrigenEmisora.genero => e.tema,
  OrigenEmisora.epoca => tr('Años {decada}', <String, Object?>{
    'decada': e.tema,
  }),
  OrigenEmisora.favoritas => tr('Tus favoritas'),
  OrigenEmisora.energia => tr('Energía'),
  OrigenEmisora.calma => tr('Calma'),
  OrigenEmisora.redescubrimiento => tr('Redescubrimiento'),
  OrigenEmisora.playlist || OrigenEmisora.artista => e.tema,
};

/// Convierte una playlist o un artista en emisora (mínimo 20 canciones).
Future<void> convertirEnEmisora(
  SyncStateDao dao,
  OrigenEmisora origen,
  int id,
  String tema,
) async {
  final List<Object?> actuales = _lista(await dao.getValor(kRadioConvertidas));
  final String clave = '${origen.name}:$id';
  final List<Object?> nuevas = <Object?>[
    for (final Object? o in actuales)
      if (!(o is Map && '${o['origen']}:${o['id']}' == clave)) o,
    <String, Object?>{'origen': origen.name, 'id': id, 'tema': tema},
  ];
  await dao.setValor(kRadioConvertidas, jsonEncode(nuevas));
}

/// Quita una emisora convertida.
Future<void> quitarEmisora(SyncStateDao dao, String clave) async {
  final List<Object?> actuales = _lista(await dao.getValor(kRadioConvertidas));
  await dao.setValor(
    kRadioConvertidas,
    jsonEncode(<Object?>[
      for (final Object? o in actuales)
        if (!(o is Map && '${o['origen']}:${o['id']}' == clave)) o,
    ]),
  );
}

// ── Sintonía ────────────────────────────────────────────────────────────────

/// Lo que suena en la radio.
class RadioState {
  const RadioState({this.clave, this.vivo, this.tituloVivo, this.enPc = false});

  /// La emisora propia sintonizada.
  final String? clave;

  /// La emisora propia suena en el PC (se sintonizó con el PC de destino).
  final bool enPc;

  /// La emisora en vivo sintonizada.
  final EmisoraVivo? vivo;

  /// Lo que la emisora en vivo dice que suena.
  final String? tituloVivo;

  bool get activa => clave != null || vivo != null;
}

/// Motivo por el que no se pudo sintonizar.
enum FalloRadio { sinPistas, vivoEnPc, redApagada, sinPc }

class RadioController extends Notifier<RadioState> {
  StreamSubscription<String?>? _icy;

  /// La emisora propia al aire, para volver al directo al reanudar.
  EmisoraPropia? _emisora;

  /// Lo que sonaba al sintonizar: la carga del reproductor del teléfono y las
  /// pistas de la emisión. Si suena otra cosa, la radio deja de estar al aire.
  int? _carga;
  Set<int> _ids = const <int>{};

  @override
  RadioState build() {
    ref.onDispose(() => _icy?.cancel());
    // En el teléfono: poner otra colección (otra carga) saca de la radio.
    ref.listen<int>(
      playerControllerProvider.select((PlayerState s) => s.reproduccion),
      (int? _, int carga) {
        if (state.activa && !state.enPc && _carga != null && carga != _carga) {
          salir();
        }
      },
    );
    // En el PC: si el PC no dice «radio» y suena una pista que no es de la
    // emisión, ya no es la radio. Las dos cosas: el PC tarda un instante en
    // entrar en la radio, y su emisión puede no coincidir con la del teléfono
    // si las bibliotecas difieren.
    ref.listen<({int? id, String modo})>(
      remoteControllerProvider.select(
        (RemoteState s) => (id: s.pista?.id, modo: s.estado.modo),
      ),
      (_, ({int? id, String modo}) pc) {
        if (state.clave != null &&
            state.enPc &&
            pc.modo != 'radio' &&
            pc.id != null &&
            !_ids.contains(pc.id)) {
          _olvidar();
        }
      },
    );
    return const RadioState();
  }

  /// La emisora propia al aire, si la hay.
  EmisoraPropia? get emisora => state.clave == null ? null : _emisora;

  /// Al reanudar una emisora propia se vuelve al directo, como en una radio
  /// de verdad y en el PC: la emisión que toca ahora, en su segundo.
  Future<bool> volverAlDirecto() async {
    final EmisoraPropia? e = emisora;
    if (e == null) {
      return false;
    }
    return await sintonizar(e) == null;
  }

  bool get _enPc => ref.read(playbackTargetProvider) == PlaybackTarget.remote;

  /// Sintoniza una emisora propia: entra en la emisión al segundo que toca, en
  /// el teléfono o en el PC según el destino. Con la misma biblioteca, el PC
  /// calcularía lo mismo.
  Future<FalloRadio?> sintonizar(EmisoraPropia e, {int? ahoraMs}) {
    // Una sola sintonía a la vez por emisora: el botón y la aguja al reposar
    // pedían la misma y las dos cargas se pisaban.
    final ({String clave, Future<FalloRadio?> carga})? enCurso = _enCurso;
    if (enCurso != null && enCurso.clave == e.clave) {
      return enCurso.carga;
    }
    final Future<FalloRadio?> carga = _sintonizar(e, ahoraMs: ahoraMs);
    _enCurso = (clave: e.clave, carga: carga);
    return carga.whenComplete(() {
      if (identical(_enCurso?.carga, carga)) {
        _enCurso = null;
      }
    });
  }

  ({String clave, Future<FalloRadio?> carga})? _enCurso;

  Future<FalloRadio?> _sintonizar(EmisoraPropia e, {int? ahoraMs}) async {
    final Reloj? r = e.reloj;
    if (r == null) {
      return FalloRadio.sinPistas;
    }
    final int ahora = ahoraMs ?? DateTime.now().millisecondsSinceEpoch;
    final ({Emision emision, int dentroMs}) actual = r.en(ahora);
    final List<int> ids = <int>[
      actual.emision.pistaId,
      for (final Emision x in r.siguientes(ahora, emisionesPorDelante))
        x.pistaId,
    ];
    final double posicionSeg = actual.dentroMs / 1000.0;
    _icy?.cancel();
    if (_enPc) {
      final RemoteController remoto = ref.read(
        remoteControllerProvider.notifier,
      );
      remoto.sintonizarRadio(e.clave, ids, posicionSeg: posicionSeg);
    } else {
      final PlayerController p = ref.read(playerControllerProvider.notifier);
      if (ref.read(playerControllerProvider).shuffle) {
        await p.alternarAleatorio();
      }
      await p.reproducirColaRemota(ids, 0, posicionSeg: posicionSeg);
      _carga = ref.read(playerControllerProvider).reproduccion;
    }
    _emisora = e;
    _ids = ids.toSet();
    state = RadioState(clave: e.clave, enPc: _enPc);
    return null;
  }

  /// Sintoniza una emisora en vivo. Suena solo en el teléfono.
  Future<FalloRadio?> sintonizarVivo(EmisoraVivo v) async {
    if (_enPc) {
      return FalloRadio.vivoEnPc;
    }
    if (!PermisosRed.radioEnVivo) {
      return FalloRadio.redApagada;
    }
    PermisosRed.admitirEmisora(v.url);
    final String detalle = <String>[
      if (v.frecuencia != null)
        '${_frecuencia(v.frecuencia!, v.banda)} ${v.banda.name.toUpperCase()}',
      if (v.pais.isNotEmpty) v.pais,
    ].join(' · ');
    await ref
        .read(playerControllerProvider.notifier)
        .reproducirEnVivo(
          uuid: v.uuid,
          nombre: v.nombre,
          url: v.url,
          detalle: detalle.isEmpty ? tr('Radio en vivo') : detalle,
        );
    _carga = ref.read(playerControllerProvider).reproduccion;
    _emisora = null;
    _icy?.cancel();
    _icy = ref.read(audioHandlerProvider).tituloEnVivoStream.listen((
      String? t,
    ) {
      if (state.vivo?.uuid == v.uuid) {
        state = RadioState(vivo: v, tituloVivo: t);
      }
    });
    state = RadioState(vivo: v);
    return null;
  }

  /// Deja la radio (la música sigue; solo deja de estar «al aire»).
  void salir() {
    // Controlando el PC, dejar la radio también la deja allí.
    if (state.enPc && state.clave != null) {
      ref.read(remoteControllerProvider.notifier).salirDeLaRadio();
    }
    _olvidar();
  }

  void _olvidar() {
    _icy?.cancel();
    _emisora = null;
    _carga = null;
    _ids = const <int>{};
    state = const RadioState();
  }
}

String _frecuencia(double f, Banda b) =>
    b == Banda.am ? f.toStringAsFixed(0) : f.toStringAsFixed(1);

String frecuenciaVisible(EmisoraVivo v) => v.frecuencia == null
    ? ''
    : '${_frecuencia(v.frecuencia!, v.banda)} ${v.banda == Banda.am ? 'kHz' : 'MHz'}';

final NotifierProvider<RadioController, RadioState> radioControllerProvider =
    NotifierProvider<RadioController, RadioState>(RadioController.new);

/// El nombre de la emisora propia al aire, con su dial («98.5 · Rock»).
final Provider<String?> nombreAlAireProvider = Provider<String?>((Ref ref) {
  final String? clave = ref.watch(radioControllerProvider).clave;
  if (clave == null) {
    return null;
  }
  final List<EmisoraPropia> todas =
      ref.watch(emisorasProvider).value ?? const <EmisoraPropia>[];
  for (final EmisoraPropia e in todas) {
    if (e.clave == clave) {
      return '${e.dial.toStringAsFixed(1)} · ${nombreEmisora(e)}';
    }
  }
  return null;
});

// ── Red: interruptores de Privacidad ──────────────────────────────────────

/// Un servicio de red opcional de la radio (apagado de fábrica).
class ServicioRedController extends Notifier<bool> {
  ServicioRedController(this.clave);
  final String clave;

  @override
  bool build() {
    final StreamSubscription<String?> s = ref
        .watch(syncStateDaoProvider)
        .watchValor(clave)
        .listen((String? v) {
          final bool activo = v == '1';
          _aplicar(activo);
          state = activo;
        });
    ref.onDispose(s.cancel);
    return _actual();
  }

  bool _actual() => clave == kRedRadioBrowser
      ? PermisosRed.radioBrowser
      : PermisosRed.radioEnVivo;

  void _aplicar(bool v) {
    if (clave == kRedRadioBrowser) {
      PermisosRed.radioBrowser = v;
    } else {
      PermisosRed.radioEnVivo = v;
    }
  }

  Future<void> fijar(bool activo) async {
    _aplicar(activo);
    state = activo;
    await ref.read(syncStateDaoProvider).setValor(clave, activo ? '1' : '0');
  }
}

final NotifierProvider<ServicioRedController, bool> radioBrowserProvider =
    NotifierProvider<ServicioRedController, bool>(
      () => ServicioRedController(kRedRadioBrowser),
    );
final NotifierProvider<ServicioRedController, bool> radioEnVivoProvider =
    NotifierProvider<ServicioRedController, bool>(
      () => ServicioRedController(kRedRadioVivo),
    );

/// Lee los interruptores guardados al arrancar, antes de cualquier uso.
Future<void> cargarPermisosRadio(SyncStateDao dao) async {
  PermisosRed.radioBrowser = await dao.getValor(kRedRadioBrowser) == '1';
  PermisosRed.radioEnVivo = await dao.getValor(kRedRadioVivo) == '1';
  for (final EmisoraVivo v in favoritasVivoDe(
    await dao.getValor(kRadioVivoFavoritas),
  )) {
    PermisosRed.admitirEmisora(v.url);
  }
}

// ── En vivo: directorio, favoritas y títulos guardados ────────────────────

List<EmisoraVivo> favoritasVivoDe(String? json) => <EmisoraVivo>[
  for (final Object? o in _lista(json))
    if (o is Map<String, dynamic>) EmisoraVivo.fromJson(o),
].where((EmisoraVivo e) => e.valida).toList();

final StreamProvider<List<EmisoraVivo>> favoritasVivoProvider =
    StreamProvider<List<EmisoraVivo>>((Ref ref) {
      return ref
          .watch(syncStateDaoProvider)
          .watchValor(kRadioVivoFavoritas)
          .map(favoritasVivoDe);
    });

Future<void> alternarFavoritaVivo(SyncStateDao dao, EmisoraVivo v) async {
  final List<EmisoraVivo> actuales = favoritasVivoDe(
    await dao.getValor(kRadioVivoFavoritas),
  );
  final bool era = actuales.any((EmisoraVivo e) => e.uuid == v.uuid);
  final List<EmisoraVivo> nuevas = era
      ? actuales.where((EmisoraVivo e) => e.uuid != v.uuid).toList()
      : <EmisoraVivo>[...actuales, v].take(maxFavoritasVivo).toList();
  if (!era) {
    PermisosRed.admitirEmisora(v.url);
  }
  await dao.setValor(
    kRadioVivoFavoritas,
    jsonEncode(<Object?>[for (final EmisoraVivo e in nuevas) e.toJson()]),
  );
}

/// Un título guardado desde «¿Qué acaba de sonar?» de una emisora en vivo.
class TituloGuardado {
  const TituloGuardado(this.titulo, this.emisora, this.en);
  final String titulo;
  final String emisora;
  final DateTime en;
}

final StreamProvider<List<TituloGuardado>> titulosGuardadosProvider =
    StreamProvider<List<TituloGuardado>>((Ref ref) {
      return ref
          .watch(syncStateDaoProvider)
          .watchValor(kRadioVivoGuardadas)
          .map(
            (String? json) => <TituloGuardado>[
              for (final Object? o in _lista(json))
                if (o is Map<String, dynamic> && o['titulo'] is String)
                  TituloGuardado(
                    o['titulo'] as String,
                    '${o['emisora'] ?? ''}',
                    DateTime.tryParse('${o['en']}') ?? DateTime(2026),
                  ),
            ].reversed.toList(),
          );
    });

Future<void> guardarTitulo(
  SyncStateDao dao,
  String titulo,
  String emisora,
) async {
  final List<Object?> actuales = _lista(
    await dao.getValor(kRadioVivoGuardadas),
  );
  final List<Object?> nuevas = <Object?>[
    ...actuales,
    <String, Object?>{
      'titulo': titulo.length > 300 ? titulo.substring(0, 300) : titulo,
      'emisora': emisora,
      'en': DateTime.now().toUtc().toIso8601String(),
    },
  ];
  await dao.setValor(
    kRadioVivoGuardadas,
    jsonEncode(
      nuevas.length > 200 ? nuevas.sublist(nuevas.length - 200) : nuevas,
    ),
  );
}

/// Busca en el directorio Radio Browser. Lanza [RedNoPermitida] con el
/// servicio apagado.
Future<List<EmisoraVivo>> buscarEnDirectorio({
  String? texto,
  String? pais,
  Banda? banda,
}) async {
  final Dio dio = clienteRadioBrowser();
  try {
    final Response<String> r = await dio.get<String>(
      urlBusquedaVivo(texto: texto, pais: pais),
    );
    final List<EmisoraVivo> todas = interpretarDirectorio(r.data ?? '[]');
    for (final EmisoraVivo e in todas) {
      PermisosRed.admitirEmisora(e.url);
    }
    return banda == null
        ? todas
        : todas.where((EmisoraVivo e) => e.banda == banda).toList();
  } finally {
    dio.close();
  }
}
