import 'package:freezed_annotation/freezed_annotation.dart';

part 'remote_dtos.freezed.dart';
part 'remote_dtos.g.dart';

// Frames del WebSocket de control (docs/architecture/pc-contract.md §5). El PC publica
// `estado` (esquema plano) y, ante `queue`, un frame `cola`.

/// Vocabulario del PC para `modo_repeticion`
/// (`ninguno`/`uno`/`todo`). Es la ÚNICA fuente de
/// verdad para el móvil: el PC valida el comando `repeat` contra estos valores y
/// descarta los desconocidos, así que enviar/comparar otra cosa (p. ej. `una`/
/// `todas`) rompía el ciclo y el icono. No reutilizar las cadenas del reproductor
/// local (`RepeatMode`), que son independientes.
abstract final class ModoRepeticionPc {
  static const String ninguno = 'ninguno';
  static const String uno = 'uno';
  static const String todo = 'todo';

  /// Orden del ciclo en la UI: apagado → todas → una → apagado.
  static const List<String> ciclo = <String>[ninguno, todo, uno];
}

/// Pista activa que publica el PC.
@freezed
abstract class RemotePistaDto with _$RemotePistaDto {
  const factory RemotePistaDto({
    @Default(0) int id,
    @Default('') String titulo,
    @Default('') String artista,
    @Default('') String album,
    @Default(0) double duracionSeg,
    String? coverUrl,
  }) = _RemotePistaDto;

  factory RemotePistaDto.fromJson(Map<String, dynamic> json) =>
      _$RemotePistaDtoFromJson(json);
}

/// Por dónde va la sesión del DJ en el PC: la canción (su posición en la
/// sesión) y lo que lleva oyéndose desde que entró en la mezcla.
@freezed
abstract class RemoteDjDto with _$RemoteDjDto {
  const factory RemoteDjDto({
    required int sesionId,
    @Default(0) int posicion,
    @Default(0) double enCancionSeg,
  }) = _RemoteDjDto;

  factory RemoteDjDto.fromJson(Map<String, dynamic> json) =>
      _$RemoteDjDtoFromJson(json);
}

/// Frame de estado del reproductor del PC (push → móvil).
@freezed
abstract class RemoteEstadoDto with _$RemoteEstadoDto {
  const factory RemoteEstadoDto({
    @Default(false) bool reproduciendo,
    RemotePistaDto? pista,
    @Default(0) double posicionSeg,
    @Default(0) int volumen,
    @Default('ninguno') String modoRepeticion,
    @Default(false) bool aleatorio,
    @Default(false) bool karaokeActivo,
    // Si la pista en curso del PC tiene instrumental listo (estado='lista' con
    // ruta). El móvil habilita el botón de karaoke solo cuando es true. Aditivo:
    // si el PC no lo envía, true (el botón queda usable y el PC ignora la
    // orden si no hay stems).
    @Default(true) bool karaokeDisponible,
    @Default(0) int indiceCola,
    // El PC está en sesión de DJ Privado: tiene el control global del audio y los
    // comandos del móvil quedan bloqueados hasta que la sesión termine. El campo
    // es aditivo; si el PC no lo envía (versión vieja), por defecto false.
    @Default(false) bool djActivo,
    // Qué suena en el PC (aditivo; un PC anterior no lo envía y vale `normal`):
    // `normal`, `radio`, `vivo`, `dj`, `mashup` o `ciego`, el nombre de la
    // emisora, la sesión o el mashup, y en vivo lo que anuncia la emisora.
    @Default('normal') String modo,
    String? modoTitulo,
    String? tituloVivo,
    // Con el DJ Privado, dónde va su sesión: el teléfono la retoma en su
    // actuación al volver a sonar aquí.
    RemoteDjDto? dj,
  }) = _RemoteEstadoDto;

  factory RemoteEstadoDto.fromJson(Map<String, dynamic> json) =>
      _$RemoteEstadoDtoFromJson(json);
}

/// Frame de cola (respuesta a `queue`).
@freezed
abstract class RemoteColaDto with _$RemoteColaDto {
  const factory RemoteColaDto({
    @Default(<RemotePistaDto>[]) List<RemotePistaDto> items,
    @Default(0) int indice,
  }) = _RemoteColaDto;

  factory RemoteColaDto.fromJson(Map<String, dynamic> json) =>
      _$RemoteColaDtoFromJson(json);
}
