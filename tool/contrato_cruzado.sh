#!/usr/bin/env bash
# Prueba cruzada con el PC: el arnés de respuestas doradas de NB Sound exporta lo
# que su servidor responde de verdad (también un estado por cada modo de la
# barra) y test/contrato/pc_real_test.dart lo lee con los modelos del teléfono.
#
# Uso: tool/contrato_cruzado.sh [carpeta de NB Sound]   (por defecto ../NB_Sound)
set -euo pipefail

MOVIL="$(cd "$(dirname "$0")/.." && pwd)"
PC="$(cd "${1:-$MOVIL/../NB_Sound}" && pwd)"
SALIDA="$(mktemp -d)"
trap 'rm -rf "$SALIDA"' EXIT

(cd "$PC/src-tauri" && NB_CONTRATO_CRUZADO="$SALIDA" \
  cargo test --test contrato_movil -- --test-threads=1)
for f in respuestas modos; do
  [ -s "$SALIDA/$f.json" ] || { echo "El PC no exportó $f.json" >&2; exit 1; }
done
(cd "$MOVIL" && NB_CONTRATO_CRUZADO="$SALIDA" flutter test test/contrato/pc_real_test.dart)
