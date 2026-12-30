# NB Sound Mobile

<p align="center">
  <img src="docs/assets/branding/NB_Sound_Mobile.svg" alt="NB Sound Mobile" width="112" height="112">
</p>

<p align="center">
  <strong>Tu propia biblioteca de música, del PC al teléfono. Por tu red local, y por ningún otro sitio.</strong>
</p>

<p align="center">
  <a href="LICENSE"><img alt="Licencia: Apache 2.0" src="https://img.shields.io/badge/licencia-Apache%202.0-blue.svg"></a>
  <img alt="Versión 1.1" src="https://img.shields.io/badge/versi%C3%B3n-1.1-informational.svg">
  <img alt="Plataformas: Android, iOS (sin probar)" src="https://img.shields.io/badge/plataformas-Android%20%7C%20iOS%20(sin%20probar)-lightgrey.svg">
  <img alt="Hecho con Flutter" src="https://img.shields.io/badge/Flutter-Drift%20%2B%20Riverpod-02569B.svg">
  <img alt="Sin telemetría" src="https://img.shields.io/badge/telemetr%C3%ADa-ninguna-success.svg">
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>Español</strong>
</p>

---

## En resumen

NB Sound Mobile es el acompañante gratuito y de código abierto de [NB Sound](https://github.com/nb-digital-hq/nb-sound)
en el teléfono. Escanea un QR en tu PC y tu biblioteca (álbumes, artistas, playlists, portadas, letras sincronizadas
e instrumentales de karaoke) llega al teléfono por tu Wi-Fi. Escúchala en segundo plano, descárgala para oírla sin
conexión, o convierte el teléfono en el mando de tu PC y pasa la música de uno a otro sin perder el punto. Sin
cuenta, sin nube, sin telemetría. Forma parte de la suite comunitaria de NB Digital, con licencia Apache 2.0.

## Funciones

| Área | Qué ofrece |
|---|---|
| **Emparejamiento y sincronización** | QR o dirección y código, certificado del PC fijado por su huella, sincronización delta paginada por la red local |
| **Biblioteca** | Inicio con secciones según tu historial, búsqueda tolerante a errores, álbumes, artistas y pistas con orden y vistas, playlists del PC y propias |
| **Reproducción** | En segundo plano, cola con "a continuación", aleatorio, repetición, autoplay, letra sincronizada, karaoke, velocidad, temporizador, controles en la notificación y la pantalla de bloqueo |
| **Reproducir en el PC** | Control completo del reproductor del PC y traspaso en ambos sentidos de cola, pista y posición; las teclas de volumen del teléfono mandan sobre el PC |
| **Radio** | Tus emisoras, siempre al aire y a la vez que en el PC, con sintonizador; radio AM, FM y web en vivo, apagada de fábrica |
| **Fiesta** | Únete desde la app a la fiesta del PC: peticiones, dedicatorias, karaoke, letra, reacciones y A ciegas |
| **Letras** | Nueve formas de verlas, incluida la bilingüe con la traducción hecha en el PC |
| **Sin conexión** | Descargas completas (audio, portada, letra, instrumental), playlists guardadas al día y copia completa opcional |
| **Música del teléfono** | La música guardada en el teléfono aparece junto a la del PC (Android) |
| **Personalización** | Los 100 temas de la suite, los lenguajes Tonal, Suave y Nítido, ecualizador, ícono alternativo y cuatro widgets de pantalla de inicio (Android) |
| **Idiomas** | Español, inglés y portugués |

## Garantías de privacidad

Las garantías las hacen cumplir el código y comprobaciones automáticas; la declaración completa está en
[PRIVACY.md](PRIVACY.md) y en [privacidad](docs/audit/privacy.md).

* **Cero telemetría y cero registros.** Sin analítica, sin informes de fallos, sin seguimiento, sin archivos de
  registro.
* **Una sola salida de red.** Toda conexión se construye en `lib/core/network/`: el PC que emparejaste y su fiesta. Fuera
  de tu red, solo la radio en vivo si la activas, y GitHub al pulsar "Buscar actualizaciones" en Android. Un cliente en cualquier otro sitio hace fallar las
  comprobaciones.
* **Sin cuenta ni nube.** Tu música no sale de tu red.
* **Secretos en el llavero.** El token de emparejamiento y la huella del PC viven en el Keystore de Android o el
  Keychain de iOS.

## Arquitectura de un vistazo

```mermaid
flowchart LR
  UI["Interfaz<br/>Flutter"] --> ST["Estado<br/>Riverpod"]
  ST --> DB[("Drift / SQLite<br/>catálogo, historial,<br/>descargas")]
  ST --> AU["Audio<br/>just_audio + audio_service"]
  ST --> NET{{"lib/core/network<br/>única salida de red"}}
  NET -- "HTTPS + WSS, huella fijada" --> PC["NB Sound en tu PC"]
  NET -. "solo si lo pides" .-> GH(("Publicaciones de GitHub"))
```

Más detalle en [docs/architecture](docs/architecture/README.md).

## Capturas y video

[![NB Sound Mobile 1.1](docs/assets/screenshots/es/demo-poster.webp)](docs/assets/video/nb-sound-mobile-demo-es.mp4)

*Un recorrido visual de la versión 1.1 con un perfil ficticio. ([MP4](docs/assets/video/nb-sound-mobile-demo-es.mp4)).*

| Inicio | Buscar | Biblioteca |
|---|---|---|
| ![Inicio: accesos rápidos, lo reciente y las favoritas](docs/assets/screenshots/es/home.webp) | ![Buscar: resultados agrupados con filtros](docs/assets/screenshots/es/search.webp) | ![Biblioteca: álbumes en cuadrícula](docs/assets/screenshots/es/library.webp) |

| Álbum | Reproductor | Letra |
|---|---|---|
| ![Álbum con sus pistas](docs/assets/screenshots/es/album.webp) | ![Reproductor con portada y controles](docs/assets/screenshots/es/player.webp) | ![Letra sincronizada que sigue la canción](docs/assets/screenshots/es/lyrics.webp) |

| Cola | Descargas | Temas |
|---|---|---|
| ![Cola con lo que suena a continuación](docs/assets/screenshots/es/queue.webp) | ![Descargas y espacio ocupado](docs/assets/screenshots/es/downloads.webp) | ![Selector de temas](docs/assets/screenshots/es/themes.webp) |

| Perfil | Ajustes | NB Hub |
|---|---|---|
| ![Perfil](docs/assets/screenshots/es/profile.webp) | ![Ajustes](docs/assets/screenshots/es/settings.webp) | ![NB Hub](docs/assets/screenshots/es/hub.webp) |

| Modos de letra | Karaoke | Playlists |
|---|---|---|
| ![Modos de letra: clásico, énfasis, karaoke y más](docs/assets/screenshots/es/lyrics-modes.webp) | ![Karaoke con la voz bajada y las palabras que se encienden](docs/assets/screenshots/es/karaoke.webp) | ![Playlists del PC y las tuyas](docs/assets/screenshots/es/playlists.webp) |

| DJ Privado | Actuación en marcha | Reproducir en |
|---|---|---|
| ![Una sesión del DJ Privado guardada como playlist](docs/assets/screenshots/es/dj.webp) | ![Una actuación del DJ Privado sonando con sus mezclas](docs/assets/screenshots/es/dj-player.webp) | ![Elegir dónde suena: este teléfono o tu PC](docs/assets/screenshots/es/play-on.webp) |

| Radio | Radio sonando | Ecualizador |
|---|---|---|
| ![Radio: el sintonizador y tus emisoras](docs/assets/screenshots/es/radio.webp) | ![Una emisora sonando en el reproductor](docs/assets/screenshots/es/radio-player.webp) | ![Ecualizador, presets y normalizador](docs/assets/screenshots/es/equalizer.webp) |

| Fiesta | Letra en la fiesta | Karaoke en la fiesta |
|---|---|---|
| ![Fiesta: pedir canciones desde el teléfono](docs/assets/screenshots/es/party.webp) | ![La letra de la fiesta sigue la canción que suena en el PC](docs/assets/screenshots/es/party-lyrics.webp) | ![Apuntarse a cantar en la fiesta](docs/assets/screenshots/es/party-karaoke.webp) |

Los artistas, álbumes, portadas, audio y letras de estas imágenes son ficticios y los genera la edición de
demostración de la app.

## Instalación rápida

Descarga desde la página de publicaciones y comprueba con `SHA256SUMS` y su firma Ed25519 `SHA256SUMS.sig` (ver
[cadena de suministro](docs/audit/supply-chain.md)).

| Dispositivo | Paquete |
|---|---|
| Casi todos los teléfonos Android (64 bits) | `NB-Sound-Mobile-1.1.1-arm64-v8a.apk` |
| Teléfonos Android antiguos de 32 bits | `NB-Sound-Mobile-1.1.1-armeabi-v7a.apk` |
| Emuladores, Chromebook con Intel o AMD | `NB-Sound-Mobile-1.1.1-x86_64.apk` |
| Cualquier dispositivo Android | `NB-Sound-Mobile-1.1.1-universal.apk` |
| iPhone y iPad | `NB-Sound-Mobile-1.1.1-ios-unsigned.ipa` (**sin probar**) |

Android 7.0 o posterior es la plataforma verificada. La edición de iOS se publica **sin probar en un dispositivo
real** y sin firma de Apple: hay que firmarla para instalarla, e iOS mostrará avisos. La música del teléfono, el
ecualizador, el ícono alternativo, los widgets y el actualizador son solo de Android. Los informes desde iOS son
bienvenidos.

Necesitas además [NB Sound](https://github.com/nb-digital-hq/nb-sound) 1.0 o posterior en tu PC, en la misma red.

Para compilar desde el código:

```bash
just setup      # flutter pub get y código generado
just demo       # con la biblioteca ficticia de demostración, sin PC
just apk
```

Detalles: [puesta en marcha](docs/developer/setup.md).

## Documentación

| Si quieres... | Lee |
|---|---|
| Usar la aplicación | [Manual de uso](docs/user/README.md) |
| Evaluarla para una institución | [Instituciones](docs/institution/README.md) |
| Entender cómo está hecha | [Arquitectura](docs/architecture/README.md) |
| Saber por qué está hecha así | [ADR](docs/adr/README.md) |
| Contribuir | [CONTRIBUTING.md](CONTRIBUTING.md) y [guía de desarrollo](docs/developer/README.md) |
| Trabajar con un agente de IA | [AGENTS.md](AGENTS.md) |

## Contribuciones, seguridad y conducta

Las contribuciones son bienvenidas con el certificado de origen del desarrollador (`git commit -s`); ver
[CONTRIBUTING.md](CONTRIBUTING.md). Las vulnerabilidades se reportan en privado como indica
[SECURITY.md](SECURITY.md). La participación se rige por el [Código de conducta](CODE_OF_CONDUCT.md).

## Licencia y marcas

Apache License 2.0; ver [LICENSE](LICENSE) y [NOTICE](NOTICE). Los nombres "NB", "NB Digital", "NB Sound" y "NB
Sound Mobile" y sus logotipos no se licencian bajo Apache 2.0; ver [TRADEMARKS.md](TRADEMARKS.md). Para citar el
proyecto, usa [CITATION.cff](CITATION.cff).
