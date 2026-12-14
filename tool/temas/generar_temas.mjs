#!/usr/bin/env node
/**
 * Genera `lib/shared/theme/temas_suite.dart` desde el catálogo único de cien temas
 * de la suite (`tool/temas/temas_suite.json`, copia de la especificación de la
 * suite) y la tabla de equivalencias de las claves anteriores
 * (`tool/temas/migracion_temas.json`). Orden: los diez de esta app, las demás
 * apps en orden canónico y, al final, los treinta estilos personales.
 * Uso: node tool/temas/generar_temas.mjs [--comprobar]
 */
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

const GRUPO = 'nb_sound';
const raiz = resolve(import.meta.dirname, '../..');
const destino = resolve(raiz, 'lib/shared/theme/temas_suite.dart');
const { temas } = JSON.parse(readFileSync(resolve(import.meta.dirname, 'temas_suite.json'), 'utf8'));
const migracion = JSON.parse(readFileSync(resolve(import.meta.dirname, 'migracion_temas.json'), 'utf8'));
const canon = ['nb_hub', 'nb_books', 'nb_selfcare', 'nb_sound', 'nb_capital', 'nb_vault', 'nb_memory'];
const orden = [GRUPO, ...canon.filter((g) => g !== GRUPO), 'personal'];
const ids = new Set(temas.map((t) => t.id));
for (const [antes, ahora] of Object.entries(migracion)) {
  if (!ids.has(ahora)) throw new Error(`La clave ${antes} migra a un tema inexistente: ${ahora}`);
}
const hex = (c) => `0xFF${c.slice(1).toUpperCase()}`;
const texto = (s) => `'${s.replace(/\\/g, '\\\\').replace(/'/g, "\\'")}'`;
const lista = orden.flatMap((g) => temas.filter((t) => t.grupo === g));
if (lista.length !== 100) throw new Error(`Se esperaban 100 temas y hay ${lista.length}`);
let dart = `// GENERADO por tool/temas/generar_temas.mjs. NO SE EDITA A MANO.
// Catálogo único de la suite NB Digital: ${lista.length} temas.
part of 'nb_theme.dart';

/// Los cien temas: primero los de esta app, luego el resto de la suite en orden
/// canónico y al final los estilos personales.
final List<NbThemeDef> kNbThemes = <NbThemeDef>[
`;
for (const t of lista) {
  const c = t.colores;
  dart += `  _def(
    ${texto(t.id)},
    ${texto(t.nombre)},
    grupo: ${texto(t.grupo)},${t.papel ? '\n    papel: true,' : ''}
    fondo: ${hex(c.fondo)},
    fondoElevado: ${hex(c.fondoElevado)},
    superficieAlt: ${hex(c.superficieAlt)},
    borde: ${hex(c.borde)},
    texto: ${hex(c.texto)},
    textoSec: ${hex(c.textoSec)},
    textoMuted: ${hex(c.textoMuted)},
    acento: ${hex(c.acento)},
    acentoFuerte: ${hex(c.acentoFuerte)},
  ),
`;
}
dart += `];

/// Claves del catálogo anterior y su equivalente en el de la suite: una
/// preferencia guardada antes abre con el tema más parecido.
const Map<String, String> kTemasAnteriores = <String, String>{
`;
for (const [antes, ahora] of Object.entries(migracion).sort(([a], [b]) => a.localeCompare(b))) {
  dart += `  ${texto(antes)}: ${texto(ahora)},\n`;
}
dart += '};\n';
const carpeta = mkdtempSync(join(tmpdir(), 'temas-'));
const temporal = join(carpeta, 'temas_suite.dart');
writeFileSync(temporal, dart);
execFileSync('dart', ['format', temporal], { stdio: 'ignore' });
const formateado = readFileSync(temporal, 'utf8');
rmSync(carpeta, { recursive: true, force: true });
if (process.argv.includes('--comprobar')) {
  if (readFileSync(destino, 'utf8') !== formateado) {
    console.error('temas_suite.dart está desactualizado: node tool/temas/generar_temas.mjs');
    process.exit(1);
  }
  console.log('Temas: al día.');
} else {
  writeFileSync(destino, formateado);
  console.log(`Temas: ${lista.length} generados en lib/shared/theme/temas_suite.dart.`);
}
