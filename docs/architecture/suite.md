# Suite NB Digital

> **Estado:** Implementado. Sigue los contratos de NB Hub `integracion-suite.md`, `mesh.md` y `continuidad.md`
> (contrato de suite `1.1`, app `nb.sound`).

## Módulos removibles

Los módulos `mesh`, `copias`, `modelos` y `continuidad` se eligen al compilar con
`--dart-define=NB_SUITE_MODULOS=<lista>`: vacío compila todos y `ninguno`, ninguno. `continuidad` implica `mesh`.
Una función de un módulo ausente responde `SUITE_MODULE_ABSENT` y la app sigue funcionando por su cuenta. La lista
vive en `lib/features/suite/domain/contrato_suite.dart` y se muestra en Ajustes › Suite NB Digital.

## Puente con NB Hub Mobile

NB Sound expone el proveedor `com.nbsound.nb_sound_mobile.suite`, protegido con el permiso de firma
`com.nbsound.nb_sound_mobile.permission.SUITE` (`signature|knownSigner`, Android 12+): solo lo alcanza una app firmada
con uno de los certificados de la suite de `res/values/nb_suite_certs.xml` (cada app tiene su propia clave), y `call` y
`openFile` lo comprueban también (si no, responde `SUITE_FORBIDDEN`). Se usa con
`ContentResolver.call(método, argumento, extras)`:

| Método | Respuesta |
|---|---|
| `contrato` | Versión `1.1`, app, ámbitos, acciones anunciadas y módulos compilados |
| `tablero` | Instantánea JSON de hasta 64 KiB: lo que suena, posición, destino, última copia y radio |
| `destino` | `pc` cuando la sesión multimedia de NB Sound es el mando del PC; `local` en otro caso |
| `orden` | `alternar`, `siguiente`, `anterior`, `buscar` (`ms`) y `abrir` (`ruta` = `nb-sound://<vista>/<id>`, vista `pista`, `album`, `artista` o `playlist`; se acepta también la forma antigua sin prefijo); otras se rechazan |
| `consulta` | Búsqueda de Spotlight en títulos y artistas, de solo lectura; cada `accion` es `nb-sound://pista/<id>` |
| `copias` | Lista de copias; `openFile` entrega cada `.nbexport` para su relevo |
| `playlists`, `reproducir` | Solo con "Compartir playlists con apps de la suite" activado |

## Continuidad sin choques con Connect

Cuando el destino es el PC, la notificación de NB Sound es el mando del PC (Connect). NB Hub Mobile consulta
`destino` y, si vale `pc`, omite la sesión de NB Sound al publicar `media_state` y al ejecutar `media_control`: así
nunca hay dos mandos para la misma música. El cambio de destino se publica al instante.

## QR único de NB Mesh

El lector de NB Sound reconoce el código `nbmesh:v1:` de NB Mesh 1.1 y lo entrega a NB Hub con el extra
`nb.mesh.uri`; si NB Hub no está, lo explica. El emparejamiento propio con NB Sound en el PC no cambia.

## Copias automáticas

Guardan lo que solo existe en el teléfono (playlists locales, emisoras convertidas, radio en vivo y preferencias)
como `nb.sound-AAAAMMDDTHHMMSSZ.nbexport` en `copias/`, con frecuencia diaria, semanal, mensual o nunca y rotación
de 1 a 30 copias. Se escriben en un `.part` y se renombran al terminar. NB Hub las cifra con la Llave Soberana al
llevarlas al PC.

## Modelos compartidos

El teléfono no descarga modelos de IA: la letra por palabra, el análisis musical y el locutor los calcula el PC con
la carpeta única de modelos de la suite y llegan al sincronizar.

## Fiesta

La fiesta la sirve NB Sound en el PC por la red local; los invitados sin la app usan su página web. En el teléfono,
la pestaña Fiesta es un invitado nativo de la misma API ([ADR-008](../adr/008-party-guest-client.md)): pedir con
dedicatoria, Turno de karaoke (solo o en dúo, con el color del invitado), la letra pintada según quién canta,
A ciegas y reacciones.

* `http://<IPv4 privada>:<puerto>/f/<token>` (y `https`) abre la pestaña Fiesta y se une con ese enlace.
* `nbsound://fiesta?url=<enlace codificado>` es el esquema equivalente para lanzadores.
* El lector de QR de Sincronización reconoce también el QR de la fiesta.

La app valida que el enlace sea de red local. La sesión no se guarda: al salir, o cuando el PC termina la fiesta,
la vista vuelve a la bienvenida. Un PC emparejado puede anunciar su fiesta en el estado remoto con el campo aditivo
`fiesta_url`, y la bienvenida ofrece unirse con un toque.

## Apps hermanas

Con el interruptor "Compartir playlists con apps de la suite" activado (apagado de fábrica), NB SelfCare
(`com.nb.selfcare`) y NB Books (`com.nbbooks.nb_books_mobile`) usan el mismo proveedor. Necesitan
`<uses-permission android:name="com.nbsound.nb_sound_mobile.permission.SUITE" />`, un certificado de la suite y
`<queries><package android:name="com.nbsound.nb_sound_mobile" /></queries>`. Si NB Sound no está instalado, la
llamada no encuentra el proveedor y la otra app oculta la función.

**Contrato estable, versión 1.** Solo admite cambios aditivos: campos nuevos que el cliente ignora.

| Llamada | Argumento | Respuesta (`json` del `Bundle`) |
|---|---|---|
| `call("playlists", null, null)` | — | Lista JSON de `{"id": "pc:<n>" \| "local:<n>", "nombre": texto, "canciones": entero}`, ordenada por nombre: primero las del PC y después las del teléfono, hasta 200 de cada una |
| `call("reproducir", id, null)` | `pc:<n>` o `local:<n>` | `{}`; abre NB Sound y reproduce la playlist desde el principio en el destino actual |

Un error llega como `error` en el `Bundle` (sin `json`): `SUITE_APPS_OFF` (interruptor apagado),
`SUITE_BAD_ARGUMENT` (identificador mal formado), `SUITE_FORBIDDEN` (sin el permiso de firma). Una playlist que ya
no existe no suena y no da error. Las otras apps solo ven nombres y recuentos, nunca las canciones.
