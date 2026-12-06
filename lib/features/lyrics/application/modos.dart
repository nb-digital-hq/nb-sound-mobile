import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../offline/application/download_providers.dart';
import '../../player/application/nb_audio_handler.dart';
import '../../player/application/player_controller.dart';
import '../../sync/application/sync_controller.dart';
import '../data/lyrics_models.dart';
import '../data/lyrics_repository.dart';
import 'lyrics_providers.dart';

/// Los tres estados de los botones de karaoke y Modo seguro, como en el PC
/// (docs/architecture/pc-contract.md §4.7): desactivado, solo esta canción y
/// todas las canciones.
enum EstadoModo {
  desactivado,
  cancion,
  persistente;

  EstadoModo get siguiente => switch (this) {
    EstadoModo.desactivado => EstadoModo.cancion,
    EstadoModo.cancion => EstadoModo.persistente,
    EstadoModo.persistente => EstadoModo.desactivado,
  };

  bool get activo => this != EstadoModo.desactivado;

  /// Al cambiar de canción, "solo esta" se apaga.
  EstadoModo get alCambiarDeCancion =>
      this == EstadoModo.cancion ? EstadoModo.desactivado : this;

  static EstadoModo desdeTexto(String? t) => EstadoModo.values.firstWhere(
    (EstadoModo e) => e.name == t,
    orElse: () => EstadoModo.desactivado,
  );
}

/// Las categorías del Modo seguro, con los mismos bits que el PC
/// (`modo_seguro::Categoria::bit`).
enum CategoriaSegura {
  groserias(1),
  insultos(2),
  sexual(4),
  drogas(8),
  violencia(16),
  religion(32),
  personalizada(64);

  const CategoriaSegura(this.bit);
  final int bit;
}

/// Cómo se tapa en el teléfono. No hay pitido: el reproductor del teléfono no
/// mezcla un tono con la música, y fingirlo con otro reproductor no quedaría
/// alineado.
enum EfectoSeguro { silencio, atenuar }

/// Qué se sabe de lo que suena con el Modo seguro activo.
enum CoberturaSegura {
  /// Letra por palabra con sus marcas: se tapa lo que toca.
  completa,

  /// Su letra no tiene nada que tapar con las categorías elegidas.
  limpia,

  /// Instrumental: nada que tapar.
  instrumental,

  /// Sin letra por palabra preparada en el PC: suena sin filtrar.
  sinPreparar,
}

/// Margen antes y después de cada palabra. Algo mayores que en el PC: aquí el
/// volumen se cambia desde un temporizador y no muestra a muestra.
const Duration margenAntes = Duration(milliseconds: 140);
const Duration margenDespues = Duration(milliseconds: 160);
const Duration unirMenosDe = Duration(milliseconds: 200);

/// Los tramos a tapar de una letra con las categorías de [mascara]. Una palabra
/// marcada sin tiempo propio tapa su línea entera (hasta la siguiente), y si ni
/// eso se sabe, la cobertura deja de ser completa. Pura.
({List<(Duration, Duration)> tramos, bool completa}) tramosSeguros(
  Lyrics l,
  int mascara,
) {
  final List<List<PalabraTiempo>>? palabras =
      l.tapables ?? (l.crudo == null ? l.palabras : null);
  if (palabras == null) {
    return (tramos: const <(Duration, Duration)>[], completa: false);
  }
  final List<(Duration, Duration)> tramos = <(Duration, Duration)>[];
  bool completa = true;
  for (int i = 0; i < palabras.length; i++) {
    for (final PalabraTiempo p in palabras[i]) {
      if (p.mascara & mascara == 0) {
        continue;
      }
      final Duration? a = p.inicio;
      final Duration? b = p.fin ?? p.inicio;
      if (l.porPalabra && a != null && b != null) {
        tramos.add((a - margenAntes, b + margenDespues));
        continue;
      }
      final Duration inicio = l.synced[i].time;
      final Duration? finLinea = i < l.fines.length ? l.fines[i] : null;
      final Duration? fin =
          finLinea ??
          (l.porPalabra && i + 1 < l.synced.length
              ? l.synced[i + 1].time
              : null);
      if (fin == null || fin <= inicio) {
        completa = false;
        continue;
      }
      tramos.add((inicio - margenAntes, fin));
      break;
    }
  }
  tramos.sort(
    ((Duration, Duration) x, (Duration, Duration) y) => x.$1.compareTo(y.$1),
  );
  final List<(Duration, Duration)> unidos = <(Duration, Duration)>[];
  for (final (Duration, Duration) t in tramos) {
    if (unidos.isNotEmpty && t.$1 <= unidos.last.$2 + unirMenosDe) {
      final (Duration, Duration) u = unidos.removeLast();
      unidos.add((u.$1, t.$2 > u.$2 ? t.$2 : u.$2));
    } else {
      unidos.add(t);
    }
  }
  return (tramos: unidos, completa: completa);
}

/// Si [pos] cae en algún tramo (ordenados).
bool dentroDe(List<(Duration, Duration)> tramos, Duration pos) {
  for (final (Duration, Duration) t in tramos) {
    if (pos < t.$1) {
      return false;
    }
    if (pos < t.$2) {
      return true;
    }
  }
  return false;
}

@immutable
class ModosState {
  const ModosState({
    this.karaoke = EstadoModo.desactivado,
    this.seguro = EstadoModo.desactivado,
    this.categorias = 7,
    this.efecto = EfectoSeguro.silencio,
    this.atenuacionDb = -24,
    this.saltarSinPreparar = false,
    this.recordar = true,
    this.cobertura,
  });

  final EstadoModo karaoke;
  final EstadoModo seguro;

  /// Bits de [CategoriaSegura]. De fábrica, groserías, insultos y sexual.
  final int categorias;
  final EfectoSeguro efecto;
  final int atenuacionDb;

  /// Saltar las canciones que no se pueden filtrar, en lugar de sonarlas
  /// avisando.
  final bool saltarSinPreparar;
  final bool recordar;

  /// La de lo que suena con el Modo seguro activo; null si está apagado.
  final CoberturaSegura? cobertura;

  ModosState copyWith({
    EstadoModo? karaoke,
    EstadoModo? seguro,
    int? categorias,
    EfectoSeguro? efecto,
    int? atenuacionDb,
    bool? saltarSinPreparar,
    bool? recordar,
    CoberturaSegura? Function()? cobertura,
  }) => ModosState(
    karaoke: karaoke ?? this.karaoke,
    seguro: seguro ?? this.seguro,
    categorias: categorias ?? this.categorias,
    efecto: efecto ?? this.efecto,
    atenuacionDb: atenuacionDb ?? this.atenuacionDb,
    saltarSinPreparar: saltarSinPreparar ?? this.saltarSinPreparar,
    recordar: recordar ?? this.recordar,
    cobertura: cobertura != null ? cobertura() : this.cobertura,
  );
}

const String _kKaraoke = 'modo_karaoke';
const String _kSeguro = 'modo_seguro';
const String _kCategorias = 'seguro_categorias';
const String _kEfecto = 'seguro_efecto';
const String _kAtenuacion = 'seguro_atenuacion';
const String _kSaltar = 'seguro_saltar';
const String _kRecordar = 'modos_recordar';

/// Karaoke y Modo seguro en el teléfono. Solo usa lo que el PC ya preparó: la
/// letra por palabra con su máscara y los instrumentales descargados. Aquí no
/// se infiere nada.
///
/// El Modo seguro baja el volumen del reproductor durante los tramos marcados,
/// con un temporizador de 25 ms que lee la posición interpolada: la precisión es
/// de unas decenas de milisegundos, no de muestra como en el PC, y por eso los
/// márgenes son mayores.
class ModosController extends Notifier<ModosState> {
  Timer? _reloj;
  List<(Duration, Duration)> _tramos = const <(Duration, Duration)>[];
  int? _pista;
  ProviderSubscription<AsyncValue<ResultadoLetra>>? _suscripcionLetra;
  int _turnoPista = 0;

  NbAudioHandler get _handler => ref.read(audioHandlerProvider);

  @override
  ModosState build() {
    ref.onDispose(() => _reloj?.cancel());
    ref.listen(playerControllerProvider.select(_identidad), (antes, ahora) {
      _turnoPista++;
      if (antes?.$1 != ahora.$1) _saltadas.clear();
      unawaited(_alCambiarDePista(antes != null));
      _programarKaraoke(_reconciliarKaraoke);
    });
    ref.listen(syncControllerProvider.select((SyncState s) => s.pc), (
      antes,
      pc,
    ) {
      if (pc != null && pc.baseUrl == antes?.baseUrl && state.seguro.activo) {
        final int? id = ref.read(playerControllerProvider).current?.id;
        if (id != null) ref.invalidate(lyricsProvider(id));
      }
      unawaited(_prepararFiltro());
    });
    ref.listen<Set<int>>(
      stemsDescargadosProvider.select(
        (AsyncValue<Set<int>> v) => v.value ?? const <int>{},
      ),
      (_, _) => _programarKaraoke(_reconciliarKaraoke),
    );
    unawaited(_restaurar());
    return const ModosState();
  }

  /// Si el usuario toca un botón antes de que termine la restauración, manda
  /// lo que tocó.
  bool _tocado = false;

  Future<void> _restaurar() async {
    final dao = ref.read(syncStateDaoProvider);
    final List<String?> valores = await Future.wait(
      <String>[
        _kRecordar,
        _kKaraoke,
        _kSeguro,
        _kCategorias,
        _kEfecto,
        _kAtenuacion,
        _kSaltar,
      ].map(dao.getValor),
    );
    if (!ref.mounted || _tocado) return;
    final bool recordar = valores[0] != 'false';
    state = state.copyWith(
      recordar: recordar,
      karaoke: EstadoModo.desdeTexto(recordar ? valores[1] : null),
      seguro: EstadoModo.desdeTexto(recordar ? valores[2] : null),
      categorias: int.tryParse(valores[3] ?? '') ?? 7,
      efecto: valores[4] == 'atenuar'
          ? EfectoSeguro.atenuar
          : EfectoSeguro.silencio,
      atenuacionDb: (int.tryParse(valores[5] ?? '') ?? -24).clamp(-40, -6),
      saltarSinPreparar: valores[6] == 'true',
    );
    _programarKaraoke(_reconciliarKaraoke);
    await _prepararFiltro();
  }

  void _guardar() {
    final dao = ref.read(syncStateDaoProvider);
    // "Solo esta canción" nunca sobrevive a un cierre.
    String persistible(EstadoModo e) =>
        state.recordar && e == EstadoModo.persistente ? e.name : 'desactivado';
    unawaited(dao.setValor(_kKaraoke, persistible(state.karaoke)));
    unawaited(dao.setValor(_kSeguro, persistible(state.seguro)));
    unawaited(dao.setValor(_kCategorias, '${state.categorias}'));
    unawaited(dao.setValor(_kEfecto, state.efecto.name));
    unawaited(dao.setValor(_kAtenuacion, '${state.atenuacionDb}'));
    unawaited(dao.setValor(_kSaltar, '${state.saltarSinPreparar}'));
    unawaited(dao.setValor(_kRecordar, '${state.recordar}'));
  }

  // ── Karaoke ──────────────────────────────────────────────────────────────

  void _fijarKaraokePara([EstadoModo? modo]) {
    final Set<int> stems =
        ref.read(stemsDescargadosProvider).value ?? const <int>{};
    _handler.karaokePara = (modo ?? state.karaoke) == EstadoModo.persistente
        ? stems.contains
        : null;
  }

  static (int, int, int?) _identidad(PlayerState s) =>
      (s.reproduccion, s.index, s.current?.id);

  Future<void> _colaKaraoke = Future<void>.value();

  Future<bool> _programarKaraoke(Future<bool> Function() aplicar) {
    final Future<bool> tarea = _colaKaraoke.then((_) async {
      if (!ref.mounted) return false;
      return aplicar();
    });
    _colaKaraoke = tarea.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return tarea.onError((Object _, StackTrace _) => false);
  }

  Future<bool> _reconciliarKaraoke() async {
    _fijarKaraokePara();
    final int? id = ref.read(playerControllerProvider).current?.id;
    if (id == null || state.karaoke == EstadoModo.cancion) return true;
    final PlayerController player = ref.read(playerControllerProvider.notifier);
    if (state.karaoke == EstadoModo.desactivado) {
      return !_handler.suenaInstrumental(id) ||
          await player.recargarKaraoke(null);
    }
    if (_handler.karaokeId == id) return true;
    final bool debe =
        (_handler.karaokePara?.call(id) ?? false) &&
        (_handler.stemFileFor?.call(id).existsSync() ?? false);
    return debe == _handler.suenaInstrumental(id) ||
        await player.recargarFuentes();
  }

  int _toqueKaraoke = 0;

  /// Muestra el modo pedido al tocar y reconcilia la fuente en serie.
  Future<bool> ciclarKaraoke() {
    _tocado = true;
    final int toque = ++_toqueKaraoke;
    final EstadoModo previo = state.karaoke;
    final EstadoModo nuevo = previo.siguiente;
    state = state.copyWith(karaoke: nuevo);
    final int turno = _turnoPista;
    final int? id = ref.read(playerControllerProvider).current?.id;
    bool vigente() =>
        ref.mounted &&
        turno == _turnoPista &&
        id == ref.read(playerControllerProvider).current?.id;
    return _programarKaraoke(() async {
      if (!vigente()) return false;
      if (toque != _toqueKaraoke) return true;
      bool aplicado = false;
      try {
        final PlayerController p = ref.read(playerControllerProvider.notifier);
        final bool suena = id != null && _handler.suenaInstrumental(id);
        if (id != null && nuevo == EstadoModo.cancion && !suena) {
          final bool disponible = await p.karaokeDisponible();
          if (!vigente()) return false;
          if (toque != _toqueKaraoke) return true;
          if (!disponible) return false;
        }
        _fijarKaraokePara(nuevo);
        final bool debe = switch (nuevo) {
          EstadoModo.desactivado => false,
          EstadoModo.cancion => true,
          EstadoModo.persistente =>
            suena ||
                (id != null &&
                    (_handler.karaokePara?.call(id) ?? false) &&
                    (_handler.stemFileFor?.call(id).existsSync() ?? false)),
        };
        if (id != null && debe != suena) {
          final bool cargada = nuevo == EstadoModo.persistente
              ? await p.recargarFuentes()
              : await p.recargarKaraoke(debe ? id : null);
          if (!vigente()) return false;
          if (toque != _toqueKaraoke) return true;
          if (!cargada) return false;
        }
        if (!vigente()) return false;
        if (nuevo == EstadoModo.persistente &&
            id != null &&
            _handler.karaokeId == id &&
            (_handler.stemFileFor?.call(id).existsSync() ?? false)) {
          _handler.karaokeId = null;
        }
        aplicado = true;
        _guardar();
        return true;
      } catch (_) {
        return vigente() && toque != _toqueKaraoke;
      } finally {
        if (vigente() && toque == _toqueKaraoke) {
          if (!aplicado) {
            state = state.copyWith(karaoke: previo);
            _guardar();
          }
          _fijarKaraokePara();
        }
      }
    });
  }

  // ── Modo seguro ──────────────────────────────────────────────────────────

  void ciclarSeguro() {
    _saltadas.clear();
    _tocado = true;
    state = state.copyWith(seguro: state.seguro.siguiente);
    _guardar();
    unawaited(_prepararFiltro());
  }

  void fijarAjustes({
    int? categorias,
    EfectoSeguro? efecto,
    int? atenuacionDb,
    bool? saltarSinPreparar,
    bool? recordar,
  }) {
    _tocado = true;
    _saltadas.clear();
    state = state.copyWith(
      categorias: categorias,
      efecto: efecto,
      atenuacionDb: atenuacionDb?.clamp(-40, -6),
      saltarSinPreparar: saltarSinPreparar,
      recordar: recordar,
    );
    _guardar();
    unawaited(_prepararFiltro());
  }

  Future<void> _alCambiarDePista(bool cambio) async {
    if (cambio) {
      final EstadoModo k = state.karaoke.alCambiarDeCancion;
      final EstadoModo s = state.seguro.alCambiarDeCancion;
      if (k != state.karaoke || s != state.seguro) {
        state = state.copyWith(karaoke: k, seguro: s);
        _fijarKaraokePara();
        _guardar();
      }
    }
    await _prepararFiltro();
  }

  /// Calcula los tramos de lo que suena y arranca o para el reloj.
  /// La suscripción sigue únicamente la letra de la pista actual.
  final Set<int> _saltadas = <int>{};

  int _turnoFiltro = 0;

  Future<void> _prepararFiltro() async {
    final int turno = ++_turnoFiltro;
    await Future<void>.value();
    if (!ref.mounted || turno != _turnoFiltro) return;
    _reloj?.cancel();
    _reloj = null;
    _handler.fijarGananciaSegura(1.0);
    final int? id = ref.read(playerControllerProvider).current?.id;
    if (_pista != id || !state.seguro.activo) {
      _suscripcionLetra?.close();
      _suscripcionLetra = null;
      _pista = id;
    }
    if (!state.seguro.activo || id == null) {
      state = state.copyWith(cobertura: () => null);
      return;
    }
    final provider = lyricsProvider(id);
    _suscripcionLetra ??= ref.listen(provider, (_, siguiente) {
      if (!siguiente.isLoading) unawaited(_prepararFiltro());
    });
    final AsyncValue<ResultadoLetra> letra = ref.read(provider);
    final ResultadoLetra? r = letra.isLoading ? null : letra.value;
    if (r == null) {
      state = state.copyWith(cobertura: () => null);
      return;
    }
    final Lyrics? l = r.lyrics;
    final CoberturaSegura cobertura;
    if (r.estado == EstadoLetra.instrumental) {
      cobertura = CoberturaSegura.instrumental;
      _tramos = const <(Duration, Duration)>[];
    } else if (l == null) {
      cobertura = CoberturaSegura.sinPreparar;
      _tramos = const <(Duration, Duration)>[];
    } else {
      final ({List<(Duration, Duration)> tramos, bool completa}) t =
          tramosSeguros(l, state.categorias);
      _tramos = t.tramos;
      cobertura = !t.completa
          ? CoberturaSegura.sinPreparar
          : t.tramos.isEmpty
          ? CoberturaSegura.limpia
          : CoberturaSegura.completa;
    }
    state = state.copyWith(cobertura: () => cobertura);
    if (cobertura == CoberturaSegura.sinPreparar && state.saltarSinPreparar) {
      final PlayerState actual = ref.read(playerControllerProvider);
      if (_saltadas.add(actual.index) &&
          _saltadas.length < actual.queue.length) {
        ref.read(playerControllerProvider.notifier).siguiente();
      }

      return;
    }
    _saltadas.clear();
    if (_tramos.isEmpty) {
      return;
    }
    final double tapada = state.efecto == EfectoSeguro.silencio
        ? 0
        : _desdeDb(state.atenuacionDb);
    _reloj = Timer.periodic(const Duration(milliseconds: 25), (_) {
      _handler.fijarGananciaSegura(
        dentroDe(_tramos, _handler.posicionAhora) ? tapada : 1.0,
      );
    });
  }

  static double _desdeDb(int db) {
    double g = 1;
    for (int i = 0; i < -db; i++) {
      g *= 0.891250938; // 10^(-1/20)
    }
    return g;
  }
}

final NotifierProvider<ModosController, ModosState> modosProvider =
    NotifierProvider<ModosController, ModosState>(ModosController.new);
