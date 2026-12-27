# ADR-009: Destinos de la radio en vivo

> **Estado:** Aceptado. Amplía los destinos de [ADR-004](004-network-exit.md).

**Fecha:** 2026-12-23

## Contexto

ADR-004 fijó dos destinos de red: el PC emparejado y la API de publicaciones de GitHub. La radio en vivo de 1.1.0
añadió dos más: el directorio abierto Radio Browser y el servidor de cada emisora. Ya estaban en
`lib/core/network/salidas.dart` y en la auditoría de [privacidad](../audit/privacy.md), pero ninguna decisión los
registraba, y un ADR aceptado solo cambia con otro ADR.

## Alternativas consideradas

1. **Sin radio en vivo.** Nada nuevo sale del teléfono, pero falta una función que ya tiene el PC.
2. **Pasar la radio en vivo por el PC.** Depende de que el PC esté encendido y cerca, y el PC igualmente conecta con
   los mismos destinos.
3. **Conectar el teléfono directamente, solo si la persona lo activa** y con la misma puerta de red única.

## Decisión

* Se adopta la tercera. Son dos destinos, cada uno con su propio interruptor en Privacidad y en la pantalla Radio,
  apagados de fábrica:

| Destino | Cuándo | Consentimiento |
|---|---|---|
| `all.api.radio-browser.info` | Al buscar emisoras, por país o por etiqueta | Interruptor «Directorio de radio» |
| El servidor de la emisora elegida | Al escucharla | Interruptor «Radio en vivo» |

* `clienteRadioBrowser` y `audioDeEmisora` (en `lib/core/network/salidas.dart`) son las únicas puertas, y fallan con
  `RedNoPermitida` si su interruptor está apagado.
* El audio solo se pide a una URL admitida en `PermisosRed`, que sale del directorio en esta sesión o de las
  emisoras guardadas; ninguna otra parte de la app puede construir una URL de emisora.
* Solo `https`: la configuración de red de Android bloquea el texto plano fuera del proxy local del reproductor.
* Las peticiones al directorio llevan el agente `NB-Sound-Mobile`, sin cookies ni identificadores del dispositivo.

## Consecuencias

* Con los dos interruptores apagados, la app no se conecta a nada que no esté en ADR-004 y ADR-008.
* Al escuchar una emisora, su servidor ve la IP de la conexión. Lo dice la auditoría de privacidad.
* El guardián `tool/guardianes/red.dart` sigue rechazando cualquier conexión fuera de `lib/core/network/`.
