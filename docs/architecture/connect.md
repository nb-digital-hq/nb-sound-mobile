# Connect

> **Estado:** Implementado. `lib/features/remote_control/` y `lib/features/player/application/playback.dart`.

Con el PC emparejado y en la misma red, la persona elige dónde suena la música: "Este teléfono" o "Mi PC".

## Controlar el PC

`RemoteController` abre el WebSocket `/api/v1/control` ([contrato](pc-contract.md) §5), refleja el estado y la cola
del PC y envía órdenes. Se reconecta con espera creciente y, si el PC no vuelve, pasa a "sin conexión" sin dejar de
reintentar.

Siguiente y anterior son optimistas: la interfaz muestra al instante la pista vecina de la cola del PC y, si se
pulsa varias veces seguidas, solo se envía al PC el destino final (`play_index`). Los mensajes del PC que aún hablan
de la pista anterior no hacen retroceder la interfaz. Con aleatorio activo, con la cola desalineada o en un
extremo se envía la orden clásica y manda el PC.

## El sistema refleja al PC

Mientras se controla el PC, la notificación, la pantalla de bloqueo, los auriculares y los widgets muestran lo que
suena allí, sus botones mandan sobre el PC, y las teclas de volumen del teléfono cambian el volumen del PC (sesión de
reproducción remota de Android).

El destino tiene **una sola fuente de verdad: `NbAudioHandler`**, que vive en el servicio de audio y sobrevive a la
actividad y al árbol de providers.

* `PlaybackTargetController` lee el destino del handler al construirse. Si el handler sigue en el PC (actividad
  recreada, providers reconstruidos), vuelve a conectar con el PC en vez de volver a local; si ya no hay PC
  emparejado, vuelve al teléfono.
* `connectSistemaProvider` solo vincula las acciones sobre el PC y le pasa su estado al handler. Al deshacerse suelta
  esas acciones, pero no cambia el destino: mientras no se vinculen de nuevo, las órdenes del sistema se descartan.
* Sacan al handler del PC la decisión de volver a "Este teléfono" (`usarLocal`) y la ausencia del PC (abajo).
* El destino se guarda en la base local (`destino_reproduccion`): si el sistema cierra el proceso, el handler
  arranca ya en el PC y un botón de medios temprano no hace sonar el teléfono.
* Mientras el destino es el PC, el teléfono no suena: el motor local se pausa al entrar, cualquier arranque posterior
  (fin de una interrupción del sistema, reintentos, cargas tardías de la cola) se corta, y la carga de la cola local
  no toca la notificación.
* Si el PC aún no ha publicado qué suena, o se perdió la conexión, la notificación muestra "NB Sound en el PC" en
  vez de la pista del teléfono.

## Cuando el PC no está

`VigilanciaPc` evita que la app se quede muda con el destino en un PC apagado, con NB Sound cerrado o en otra red.

* El canal solo cuenta como conectado tras el saludo del PC, y late cada 5 s: un PC suspendido o apagado de golpe se
  nota aunque no cierre la conexión.
* Con la app en pantalla y 8 s sin PC, la sesión vuelve a este teléfono y un aviso lo dice. Al abrir la app o volver a
  ella se prueba de nuevo al instante. En segundo plano no se decide nada: el sistema corta la red a ratos y el PC puede
  seguir sonando.
* Al tocar reproducir, en la app o en la notificación, se le dan 2,5 s al PC; si no aparece, suena en el teléfono.
* Vuelve la última cola conocida del PC, en su posición y en pausa. Si se acababa de elegir el PC y nunca respondió,
  sigue sonando lo que ya sonaba en el teléfono.

## Traspaso

* **Al PC:** se envía la cola completa del teléfono (sin la música local, que el PC no tiene), la pista y la
  posición. Si el teléfono estaba en pausa, el PC queda en pausa. El aleatorio se reactiva después de cargar la
  cola para que el PC arranque en la pista correcta.
* **Al teléfono:** se toma la cola del PC, se mapea a la biblioteca local y se continúa en la misma posición; el PC
  se pausa.
* Aleatorio y repetición viajan con la sesión en ambos sentidos.

## DJ Privado

Si el PC está en una sesión de DJ Privado, el teléfono lo muestra y deshabilita sus órdenes hasta que termine.
