# Privacidad

> **Estado:** Implementado. Lo hacen cumplir `lib/core/network/salidas.dart` con `tool/guardianes/red.dart`,
> `tool/guardianes/registro.dart` y el llavero del sistema.

## Principios

* **Sin cuenta.** Ninguna función pide iniciar sesión ni datos personales.
* **Sin telemetría.** No hay analítica, informes de fallos ni métricas de uso, ni anónimos ni opcionales.
* **Sin nube.** La música viaja del PC al teléfono por la red local; NB Digital no opera servidores que la vean.
* **Sin registros.** La app no escribe registros, ni en Dart ni en el código nativo.

## Qué sale del teléfono

| Destino | Qué se envía | Cuándo |
|---|---|---|
| El PC emparejado | Nombre y plataforma del teléfono al emparejar; historial de escuchas, favoritos y la selección; peticiones de catálogo, medios y órdenes del reproductor | Al emparejar, sincronizar, reproducir o controlar el PC |
| `all.api.radio-browser.info` | El texto buscado, el país o la etiqueta, con agente `NB-Sound-Mobile` | Solo con "Directorio de radio" activado (apagado de fábrica) y al buscar en Radio en vivo |
| El servidor de la emisora elegida | La petición del audio (la emisora ve la IP de la conexión); solo `https` | Solo con "Radio en vivo" activado (apagado de fábrica) y al escucharla |
| La fiesta del PC (su IP en la red local) | El nombre que la persona elige en la fiesta, sus peticiones y dedicatorias, su turno de karaoke, sus reacciones y sus intentos en A ciegas, con el token del enlace y un identificador de invitado aleatorio que se crea al unirse | Solo mientras la persona está dentro de una fiesta a la que se unió con el QR o el enlace del PC |
| `api.github.com` y `github.com` | Una petición sin credenciales ni identificadores del dispositivo, con agente `NB-Sound-Mobile` | Solo al pulsar "Buscar actualizaciones" o "Instalar" (Android) |

Dentro del mismo teléfono, NB Hub Mobile puede leer el tablero (lo que suena, la última copia, la radio y el
destino) y enviar órdenes del reproductor por un proveedor protegido con permiso de firma: solo lo alcanza una app
firmada con uno de los certificados de la suite NB que NB Sound lleva en su manifiesto. Si se activa "Compartir playlists con apps de la suite" (apagado de fábrica),
NB SelfCare y NB Books ven los nombres de las playlists y pueden pedir reproducirlas aquí. NB Hub lleva el tablero
y las copias al PC cifrados por NB Mesh; NB Sound no abre conexiones nuevas para ello.

Nada más. La música local del teléfono nunca se envía al PC: sus identificadores son negativos y el traspaso los
filtra.

## Qué se guarda en el teléfono

* Base de datos con el catálogo recibido, historial, favoritos, playlists, estado de descargas y preferencias.
* Archivos descargados y cachés de imágenes, dentro del espacio privado de la app.
* `device_token` y huella del PC en el llavero del sistema.
* Nombre y foto de perfil, si la persona los pone: no salen del teléfono, salvo el nombre que se propone (y se puede
  cambiar) al unirse a una fiesta.
* De una fiesta no se guarda nada: el enlace, el identificador de invitado y lo que se ve en la sala viven en memoria
  y se olvidan al salir o cuando la fiesta termina.
* El ruido de la estática de la radio se genera en el teléfono y se guarda como un archivo temporal en la caché.

Desinstalar la app borra todo lo anterior. "Desconectar" en Sincronización borra el emparejamiento y conserva la
música descargada.

## Permisos

Cada permiso se declara y se pide según la versión del sistema. No se piden ubicación, micrófono, contactos,
alarmas exactas ni acceso a todos los archivos.

| Permiso | Para qué | Versión |
|---|---|---|
| `INTERNET`, `ACCESS_NETWORK_STATE` | Hablar con el PC en la red local y descubrirlo (DNS-SD del sistema, sin bloqueo multicast) | Android, todas |
| `CAMERA` | Escanear el QR del PC o el de su fiesta; solo mientras el escáner está abierto | Android, todas; se pide al abrir el escáner |
| `READ_EXTERNAL_STORAGE` (máximo API 32) | Leer la música guardada en el teléfono | Android 12 y anteriores; se pide al revisar la música local |
| `READ_MEDIA_AUDIO` | Leer la música guardada en el teléfono | Android 13 y posteriores; se pide al revisar la música local |
| `POST_NOTIFICATIONS` | Avisos de la app; la notificación multimedia del sistema no depende de él | Android 13 y posteriores; se pide al abrir |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `WAKE_LOCK` | Reproducción en segundo plano y sus controles (servicio de tipo `mediaPlayback`) | Android, todas; el tipo es obligatorio desde Android 14 |
| `REQUEST_INSTALL_PACKAGES`, `UPDATE_PACKAGES_WITHOUT_USER_ACTION` | Instalar una actualización que la persona pidió | Android, solo la distribución directa |
| Red local (`NSLocalNetworkUsageDescription`, `_nbsound._tcp`) | Descubrir y conectar con el PC | iOS 14 y posteriores |
| Cámara (`NSCameraUsageDescription`) | Escanear el QR del PC | iOS |
| Galería (`NSPhotoLibraryUsageDescription`) | Elegir la foto de perfil | iOS |
| Audio en segundo plano (`UIBackgroundModes: audio`) | Seguir sonando con la pantalla apagada | iOS |

`RECORD_AUDIO` y `WRITE_EXTERNAL_STORAGE`, que declara el componente de cámara, se retiran del manifiesto final.

En Android 12 y anteriores el índice multimedia deja sin duración algunas canciones; la app las incluye cuando su
tamaño es el de una canción, y sigue ignorando las notas de voz.
