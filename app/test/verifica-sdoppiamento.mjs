// Verifica visiva sdoppiamento Annulla (Undo/Cancel) via jsdom.
import { JSDOM } from 'jsdom';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const QUI = dirname(fileURLToPath(import.meta.url));
const UI = join(QUI, '..', 'ui');
const FX = join(QUI, 'fixtures');
const fx = (n) => JSON.parse(readFileSync(join(FX, `${n}.json`), 'utf8'));

const dom = new JSDOM('<!DOCTYPE html><html><head></head><body><main id="schermo"></main></body></html>', { url: 'http://localhost/' });
globalThis.window = dom.window;
globalThis.document = dom.window.document;
globalThis.localStorage = dom.window.localStorage;
Object.defineProperty(globalThis, 'navigator', { value: dom.window.navigator, configurable: true });
localStorage.setItem('vm-clearcheck-lingua', 'en');

const busta = (dati, extra = {}) => ({ strumento: 'VM ClearCheck', versione: '0.6.0', comando: 'x', ok: true, dati, errori: [], avvisi: [], ...extra });
const risposte = { sessioni: busta(fx('sessioni')) };
window.__TAURI__ = {
  core: {
    invoke: (cmd, args) => Promise.resolve(cmd === 'motore' ? risposte[args.richiesta.tipo] : null),
  },
  dialog: {},
};

const { impostaLingua } = await import('../ui/js/lingua.js');
const { pannelloConferma } = await import('../ui/js/schermate-tecnico.js');
const { creaFlusso } = await import('../ui/js/flusso.js');
const { vaiA } = await import('../ui/js/schermate-cliente.js');
await import('../ui/js/storico.js');

const schermo = () => document.getElementById('schermo');
const bottoni = (radice) => [...radice.querySelectorAll('button')].map((b) => b.textContent.trim());
const chiaveGrezza = /[a-z]+\.[a-zA-Z]+/;
let esiti = [];
const controlla = (nome, cond) => { esiti.push([nome, !!cond]); console.log(`${cond ? 'OK  ' : 'FAIL'} ${nome}`); };

// 1. Dialogo Procedi/Annulla in inglese -> Continue / Cancel
impostaLingua('en');
const nodo = document.createElement('div');
schermo().replaceChildren(nodo);
pannelloConferma(nodo, 'Apply the selected changes?', () => {});
controlla('dialogo EN: pulsanti Continue/Cancel', JSON.stringify(bottoni(nodo)) === JSON.stringify(['Continue', 'Cancel']));
controlla('dialogo EN: nessuna chiave grezza', !chiaveGrezza.test(nodo.textContent));

// 2. Storico in inglese -> Undo (mai Cancel)
const ctx = { flusso: creaFlusso(), stato: { modalita: 'cliente' }, dati: {} };
vaiA(ctx, 'storico');
await new Promise((r) => setTimeout(r, 300));
const testi = bottoni(schermo());
controlla('storico EN: pulsante Undo presente', testi.includes('Undo'));
controlla('storico EN: Undo the whole session presente', testi.includes('Undo the whole session'));
controlla('storico EN: nessun Cancel', !testi.includes('Cancel'));
controlla('storico EN: nessuna chiave grezza', !chiaveGrezza.test(schermo().textContent));

// 3. Italiano invariato in entrambi i contesti
impostaLingua('it');
const nodoIt = document.createElement('div');
schermo().replaceChildren(nodoIt);
pannelloConferma(nodoIt, 'Applico le modifiche scelte?', () => {});
controlla('dialogo IT: pulsanti Procedi/Annulla', JSON.stringify(bottoni(nodoIt)) === JSON.stringify(['Procedi', 'Annulla']));
const ctxIt = { flusso: creaFlusso(), stato: { modalita: 'cliente' }, dati: {} };
vaiA(ctxIt, 'storico');
await new Promise((r) => setTimeout(r, 300));
controlla('storico IT: pulsante Annulla presente', bottoni(schermo()).includes('Annulla'));

const falliti = esiti.filter(([, ok]) => !ok).length;
console.log(`\nVerifica sdoppiamento: ${esiti.length - falliti}/${esiti.length} controlli superati`);
process.exit(falliti ? 1 : 0);
