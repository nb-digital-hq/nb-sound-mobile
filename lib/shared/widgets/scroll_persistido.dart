import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/providers.dart';
import '../../data/db/daos/sync_state_dao.dart';

/// Posiciones conocidas en esta ejecución. Se cargan una vez de la base de
/// datos y se escriben de vuelta al terminar cada desplazamiento.
final Map<String, double> _posiciones = <String, double>{};
Future<void>? _carga;

Future<void> _cargar(SyncStateDao dao) => _carga ??= () async {
  try {
    final String? raw = await dao.getValor(SyncStateDao.kPosicionesScroll);
    if (raw == null) {
      return;
    }
    final Object? m = jsonDecode(raw);
    if (m is Map<String, dynamic>) {
      for (final MapEntry<String, dynamic> e in m.entries) {
        final Object? v = e.value;
        if (v is num && !_posiciones.containsKey(e.key)) {
          _posiciones[e.key] = v.toDouble();
        }
      }
    }
  } catch (_) {
    // Un valor ilegible equivale a no tener posiciones guardadas.
  }
}();

/// Olvida lo cargado (solo para pruebas).
@visibleForTesting
void reiniciarScrollsPersistidos() {
  _posiciones.clear();
  _carga = null;
}

/// Conserva la posición de scroll de la lista vertical principal de [child]
/// entre cambios de pestaña y entre reinicios de la app. Funciona con las
/// listas que heredan el [PrimaryScrollController] (las que no pasan su propio
/// controlador), así que basta con envolverlas.
///
/// La posición guardada se aplica cuando la lista ya es lo bastante larga para
/// alcanzarla (el catálogo llega de la base de datos un poco después del primer
/// frame), y se abandona si la persona empieza a desplazarse antes.
class ScrollPersistido extends ConsumerStatefulWidget {
  const ScrollPersistido({super.key, required this.clave, required this.child});

  /// Identificador estable de la lista (p. ej. `biblioteca.albumes`).
  final String clave;
  final Widget child;

  @override
  ConsumerState<ScrollPersistido> createState() => _ScrollPersistidoState();
}

class _ScrollPersistidoState extends ConsumerState<ScrollPersistido> {
  late final ScrollController _controller;
  double? _pendiente;

  @override
  void initState() {
    super.initState();
    final double? conocida = _posiciones[widget.clave];
    _controller = ScrollController(initialScrollOffset: conocida ?? 0);
    if (conocida != null && conocida > 0) {
      // Si la lista aún no es tan larga, se reintenta al crecer.
      _pendiente = conocida;
    } else if (conocida == null) {
      _cargar(ref.read(syncStateDaoProvider)).then((_) {
        final double? guardada = _posiciones[widget.clave];
        if (!mounted || guardada == null || guardada <= 0) {
          return;
        }
        _pendiente = guardada;
        _intentarRestaurar();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _intentarRestaurar() {
    final double? objetivo = _pendiente;
    if (objetivo == null || !_controller.hasClients) {
      return;
    }
    final ScrollPosition pos = _controller.position;
    if (!pos.hasContentDimensions) {
      return;
    }
    if (pos.maxScrollExtent >= objetivo) {
      _pendiente = null;
      pos.jumpTo(objetivo);
    }
  }

  bool _onNotificacion(ScrollNotification n) {
    // Solo la lista principal: los carriles horizontales anidados no cuentan.
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) {
      return false;
    }
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _pendiente = null;
    } else if (n is ScrollEndNotification && _pendiente == null) {
      _guardar(n.metrics.pixels);
    }
    return false;
  }

  bool _onMetricas(ScrollMetricsNotification n) {
    if (n.depth == 0 && _pendiente != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => mounted ? _intentarRestaurar() : null,
      );
    }
    return false;
  }

  void _guardar(double px) {
    final double valor = px < 0 ? 0 : px.roundToDouble();
    if (_posiciones[widget.clave] == valor) {
      return;
    }
    _posiciones[widget.clave] = valor;
    ref
        .read(syncStateDaoProvider)
        .setValor(SyncStateDao.kPosicionesScroll, jsonEncode(_posiciones))
        .catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    return PrimaryScrollController(
      controller: _controller,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _onMetricas,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onNotificacion,
          child: widget.child,
        ),
      ),
    );
  }
}
