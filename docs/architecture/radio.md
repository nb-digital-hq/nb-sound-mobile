# Radio

> **Estado:** Implementado. Compatible bit a bit con el reloj de NB Sound en el PC.

## Emisoras propias

Cada emisora tiene una clave estable (`genero:<nombre>`, `epoca:<década>`, `favoritas`, `playlist:<id>`,
`artista:<id>`). De la clave sale una semilla FNV-1a de 64 bits y, con la época fija 2026-01-01 UTC, cada ciclo se
baraja con SplitMix64 y Fisher–Yates. Lo que suena en un instante depende solo de la hora, la clave y las pistas:
el teléfono y el PC suenan igual sin hablarse. `test/features/radio/reloj_test.dart` lo comprueba con vectores del
PC.

Aparecen solas los cinco géneros y tres décadas con más canciones y las favoritas, con 20 canciones o más y hasta
12 automáticas. Cualquier playlist o artista del PC con 20 canciones o más se puede convertir en emisora. El dial
es la FM del PC: 100 canales de 88,1 a 107,9 MHz (décimas impares). Cada emisora recibe su canal con las reglas del
PC (`elegir_dial` de `emisoras.rs`: semilla de su clave, separación de 0,6 MHz, luego 0,4 y 0,2, y nunca la
frecuencia imagen de 10,6 y 10,8 MHz por encima de otra), así que tiene la misma frecuencia en los dos.
`test/features/radio/emisoras_vivo_test.dart` lo comprueba con valores del PC. El sintonizador es continuo
(perilla y escala) con las tolerancias del PC (`sintonia.ts`): señal limpia a ±0,025 MHz, estática hasta ±0,1 e
imán a ±0,05 al soltar; la estática opcional es ruido generado en el teléfono que nunca quita el foco de audio. Al sintonizar en el PC se envía la cola y la posición calculadas; en el
teléfono se reproduce en local. Las emisoras por energía, calma, redescubrimiento y la programación por horario
llegan resueltas del PC.

## Emisoras del PC

Al sincronizar, el teléfono pide `GET /api/v1/radio/stations` (formato 1, ver `mobile-radio.md` de NB Sound) y
guarda la respuesta. Esas emisoras mandan: incluyen las de energía, calma, redescubrimiento y la programación por
horario (franjas `madrugada`, `manana`, `tarde` y `noche` en hora local, cada una con su semilla y sus pistas), y
usan las duraciones del PC, así que suenan idénticas a la misma hora. Las conversiones hechas solo en el teléfono
se añaden. Con un PC anterior, el teléfono calcula las suyas como arriba.

## Radio en vivo

Busca en el directorio abierto Radio Browser y reproduce solo emisoras `https` (la configuración de red de la app
bloquea el texto plano). Dos interruptores, apagados de fábrica, controlan el directorio y la escucha. Se guardan
emisoras favoritas y los títulos anunciados por la emisora.

## Modos de letra

Clásico, énfasis, solo la línea actual, doble línea, karaoke progresivo, teleprompter, pulso y sin letra (reto) y
bilingüe; el escenario del PC no está en el teléfono, y si estaba elegido abre en clásico. Énfasis sigue al PC: la
línea activa a 1,45 veces y el resto a 0,7 veces y casi transparente. El botón Traducir, junto al selector,
alterna el bilingüe y vuelve al modo de antes. El bilingüe pone debajo de cada línea la traducción que se pegó en el PC o, si no hay, la
romanización (`bilingual_source`, `translated_lines`, `romanized_lines`); sin ninguna, se ve como el clásico. El
modo se guarda en las preferencias y vale en el teléfono y al controlar el PC.
