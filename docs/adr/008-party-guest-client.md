# ADR-008: Invitado nativo de la fiesta del PC

> **Estado:** Aceptado. Amplía los destinos de [ADR-004](004-network-exit.md).

**Fecha:** 2026-12-23

## Contexto

NB Sound en el PC sirve una fiesta por la red local: una página web para invitados con peticiones, Turno de karaoke,
letra, A ciegas y reacciones, y una API JSON propia (`/api/estado`, `/api/sala`, `/api/letra`, `/api/ciegas`, …)
protegida por el token del enlace. En el teléfono, esa experiencia abría el navegador: otra interfaz, otro tema y
otra sesión.

## Alternativas consideradas

1. **Abrir la página en el navegador.** Nada nuevo sale del teléfono, pero la fiesta no se integra con la app.
2. **Una vista web dentro de la app.** Añade una dependencia y sigue siendo otra interfaz.
3. **Un cliente nativo de la API de invitados**, construido en `lib/core/network/` como las demás salidas.

## Decisión

* Se adopta la tercera. `clienteFiesta` y `portadaDeFiesta` (en `lib/core/network/salidas.dart`) son las únicas
  puertas hacia la fiesta, y el guardián de red las comprueba como el resto.
* El destino es solo el PC del enlace, que debe ser una dirección de red local; la persona lo elige al escanear el QR
  o pegar el enlace. El PC sirve la fiesta en HTTP en la red local, como su página web: no hay certificado que fijar.
* La sesión es global y efímera: el enlace, el identificador de invitado (16 hexadecimales aleatorios por cada vez
  que alguien se une) y el estado de la sala viven en memoria. No se guardan en la base de datos ni en preferencias.
* La sala se consulta cada 2 s, el estado cada 6 s y A ciegas cada 6 s mientras se ve; nada con la app en segundo
  plano. La vista se cierra sola si el PC responde 401 o 403, o tras cuatro fallos de red seguidos.

## Consecuencias

* La fiesta se ve y se maneja como el resto de la app, en su idioma, su tema y su lenguaje de diseño.
* Un destino más en [privacidad](../audit/privacy.md), solo mientras la persona está dentro de una fiesta.
* Si el PC cambia su API de invitados, el cliente debe seguirla; los modelos de `lib/features/fiesta/domain/` leen
  con tolerancia y no fallan ante campos nuevos.
