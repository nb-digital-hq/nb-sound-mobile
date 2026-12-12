# Marca

> **Estado:** Aplicable. El uso de las marcas está en [marcas](../legal/trademark.md).

* Logotipo: [`NB_Sound_Mobile.svg`](../assets/branding/NB_Sound_Mobile.svg), un único SVG del que salen el ícono
  del lanzador, el adaptativo, las variantes por tema, las previsualizaciones y los íconos de iOS
  (`python3 tool/gen_app_icons.py`, que necesita `rsvg-convert` y Pillow).
* Temas: el catálogo único de 100 temas de la suite (`tool/temas/generar_temas.mjs` genera
  `lib/shared/theme/temas_suite.dart`), primero los diez de NB Sound. El tema elegido se guarda en el teléfono.
* Barra inferior y mini-reproductor sólidos, sin desenfoque: el blur continuo sobre listas da tirones en teléfonos
  modestos. Espaciado, radios y movimiento salen de `NbSpace`, `NbRadius` y `NbMotion`.
* Ícono alternativo (Android): el logotipo con el color de cualquier tema; se aplica al cerrar y volver a abrir.
* Tipografías: Space Grotesk para títulos y Manrope para la interfaz, empaquetadas en la app.
