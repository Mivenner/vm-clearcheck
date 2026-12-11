// Guardia di compatibilita' WebView2 (proposta, da aggiungere in app/test/).
// La CI gira sotto Node/Vitest: una sintassi che Node accetta puo' bloccare
// l'intero grafo dei moduli su un WebView2 piu' vecchio (successo sulla 0.6.0
// con `with { type: 'json' }`, WebView2 123+). Questo test scandisce i file
// dell'interfaccia e fallisce se compare una sintassi/API sopra la baseline
// dichiarata (WebView2 105, la stessa che serve al selettore CSS :has()).
import { describe, it, expect } from 'vitest';
import { readFileSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const UI = join(dirname(fileURLToPath(import.meta.url)), '..', 'ui');
const fileJs = [
  ...readdirSync(join(UI, 'js')).filter((n) => n.endsWith('.js')).map((n) => join('js', n)),
  ...readdirSync(join(UI, 'lingue')).filter((n) => n.endsWith('.js')).map((n) => join('lingue', n)),
];

// [pattern, nome, WebView2 minimo]
const VIETATI = [
  [/\bwith\s*\{\s*type\s*:/, 'import attributes (with { type: ... })', 123],
  [/\bassert\s*\{\s*type\s*:/, 'import assertions (assert { type: ... })', 91],
  [/\.toSorted\s*\(/, 'Array.prototype.toSorted', 110],
  [/\.toReversed\s*\(/, 'Array.prototype.toReversed', 110],
  [/\.toSpliced\s*\(/, 'Array.prototype.toSpliced', 110],
  [/\.with\s*\(\s*-?\d/, 'Array.prototype.with', 110],
  [/\bObject\.groupBy\s*\(/, 'Object.groupBy', 117],
  [/\bPromise\.withResolvers\s*\(/, 'Promise.withResolvers', 119],
  [/\bArray\.fromAsync\s*\(/, 'Array.fromAsync', 121],
  [/\.(union|intersection|difference|symmetricDifference)\s*\(/, 'Set methods', 122],
  [/\bPromise\.try\s*\(/, 'Promise.try', 128],
  [/\bRegExp\.escape\s*\(/, 'RegExp.escape', 136],
];

// Toglie i commenti (blocchi /* */ e righe che iniziano con //): un pattern
// citato in un commento, come in lingua.js, non e' codice e non deve far
// fallire il test.
const senzaCommenti = (testo) =>
  testo
    .replace(/\/\*[\s\S]*?\*\//g, '')
    .split('\n')
    .filter((riga) => !riga.trimStart().startsWith('//'))
    .join('\n');

describe('compatibilita WebView2', () => {
  it('nessuna sintassi sopra la baseline WebView2 105 nei file dell interfaccia', () => {
    const violazioni = [];
    for (const percorso of fileJs) {
      const testo = senzaCommenti(readFileSync(join(UI, percorso), 'utf8'));
      for (const [pattern, nome, minimo] of VIETATI) {
        if (pattern.test(testo)) violazioni.push(`${percorso}: ${nome} (WebView2 ${minimo}+)`);
      }
    }
    expect(violazioni).toEqual([]);
  });
});
