# Sin conexión

> **Estado:** Implementado. `lib/features/offline/`.

## Descargas

* Se descarga por pista, álbum, playlist, selección o la biblioteca entera ("Descargar todo automáticamente").
* Cada pista se descarga completa: audio, portada, foto del artista, letra e instrumental. Las partes son
  independientes; el fallo de una no aborta las demás y se reintenta en la siguiente sincronización.
* El audio se reanuda con `Range`. Al terminar se comprueba el tamaño y la huella ([contrato](pc-contract.md)
  §4.5).
* Las playlists guardadas se mantienen al día: lo que el PC añade se descarga en la siguiente sincronización.
* Antes de encolar, la app comprueba el enlace con el PC: sin PC emparejado propone emparejar; con el PC
  desconectado encola y avisa de que bajará al reconectar.
* Lo que el PC borra se elimina también del teléfono, salvo la descarga, que se conserva hasta que la persona la
  quite.
* La música local del teléfono (`origen = 'local'`, ids negativos) nunca entra en la cola: ya está en el
  dispositivo y el PC respondería 404. Las filas que versiones anteriores dejaron se borran al arrancar la cola.
* La cola lee el catálogo y los estados por lotes, no con varias consultas por pista.

## Fluidez durante una descarga

* El progreso de una transferencia se publica como mucho cada 200 ms (o ante un avance del 5 %, y siempre al
  terminar), no por cada paquete de red. La pantalla de Descargas solo escucha de la cola lo que muestra.
* El estado intermedio se persiste cada 4 MB. La huella de identidad (SHA-256 de cabeza y cola) se calcula en
  otro isolate.
* El espacio en disco se recalcula, en otro isolate, solo cuando un recurso se completa o se borra.

## Métricas

Descargas y Perfil leen las mismas métricas (`metricasDescargasProvider`). Cada total es lo que el PC tiene: un
recurso `unavailable` (404) no cuenta como pendiente, así que las barras llegan al 100 %. Letras y karaoke se
miden sobre las pistas con el audio descargado.

## Portadas estables

* `CoverResolver` sirve una imagen descargada desde disco y, si no, la del PC con caché en disco de larga vida.
* Antes del primer frame se precargan los ids de portadas y fotos en disco y el PC emparejado, de modo que cada
  portada se resuelve una sola vez, a su fuente definitiva.
* Toda imagen se decodifica al tamaño en que se muestra.
* Las carátulas de la música local se generan en un grupo de tres hilos nativos, en JPEG, y se guardan en la caché
  de la app: en arranques siguientes son una lectura de archivo.

## Espacio

Descargas muestra el espacio ocupado por audio, karaoke, imágenes, letras y actuaciones del DJ. La suma del
desglose es exactamente el total que muestra también Perfil.
