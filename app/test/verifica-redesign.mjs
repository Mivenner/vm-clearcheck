// Verifica del redesign domande (schede con elenco allineato): rende la schermata
// tecnico-piano in italiano e in inglese via jsdom, controlla struttura, conteggi,
// assenza di chiavi grezze e domande inglesi; salva anteprime HTML con lo stile vero.
import { JSDOM } from 'jsdom';
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const QUI = dirname(fileURLToPath(import.meta.url));
const UI = join(QUI, '..', 'ui');
const FX = join(QUI, 'fixtures');
const OUT = join(process.env.HOME, 'workspace/your_files/vm-redesign-domande');
const leggi = (p) => readFileSync(p, 'utf8');
const fx = (n) => JSON.parse(leggi(join(FX, `${n}.json`)));
const itJson = JSON.parse(leggi(join(UI, 'lingue/it.json')));
const testiEn = JSON.parse(leggi(join(QUI, '..', '..', 'engine/catalog/testi.en.json')));

const dom = new JSDOM('<!DOCTYPE html><html><head></head><body><header class="barra"><span id="modalita" class="badge">Cliente</span><span id="licenza"></span></header><p id="avviso-licenza" hidden></p><nav id="menu"></nav><main id="schermo"></main></body></html>', { url: 'http://localhost/' });
globalThis.window = dom.window;
globalThis.document = dom.window.document;
globalThis.localStorage = dom.window.localStorage;
Object.defineProperty(globalThis, 'navigator', { value: dom.window.navigator, configurable: true });

const busta = (dati) => ({ strumento: 'VM ClearCheck', versione: '0.6.0', comando: 'x', ok: true, dati, errori: [], avvisi: [] });
const domandeIt = fx('domande');
const domandeEn = domandeIt.map((d) => {
  const t = testiEn.domande[d.id];
  return t ? { ...d, testo: t.testo, aiuto: t.aiuto, opzioni: (d.opzioni ?? []).map((o) => ({ ...o, testo: t.opzioni?.[o.id] ?? o.testo })) } : d;
// I sintomi inglesi devono arrivare dai testi di catalogo, non restare italiani.
});
let domandeCorrenti = domandeIt;
window.__TAURI__ = {
  core: { invoke: (cmd, args) => Promise.resolve(cmd === 'motore' && args.richiesta.tipo === 'domande' ? busta(domandeCorrenti) : busta([])) },
  dialog: { open: () => Promise.resolve(null), save: () => Promise.resolve(null) },
};

const { creaFlusso } = await import('../ui/js/flusso.js');
const { vaiA } = await import('../ui/js/schermate-cliente.js');
await import('../ui/js/schermate-tecnico.js');
const { impostaLingua } = await import('../ui/js/lingua.js');
const schermo = () => document.getElementById('schermo');
const chiaveGrezza = /\b[a-z][a-zA-Z0-9]*(\.[a-zA-Z][a-zA-Z0-9]*){1,3}\b/g;
let problemi = 0;
const controlla = (nome, cond, dettaglio = '') => {
  console.log(`${cond ? 'OK  ' : 'KO  '} ${nome}${dettaglio ? ` — ${dettaglio}` : ''}`);
  if (!cond) problemi++;
};

async function rendi(lingua, domande, attesi) {
  impostaLingua(lingua);
  domandeCorrenti = domande;
  const stato = { livello: 'tecnico', modalita: 'tecnico', negozio: false, tecnico: { nome: 'Mario Rossi', id: 'VM-0001', scadenza: '2027-12-31' }, intestatario: { nome: 'Mario Rossi', id: 'VM-0001', scadenza: '2027-12-31' }, motivo_licenza: null, versione: '0.6.0' };
  const ctx = { flusso: creaFlusso(), stato, dati: { profilo: { etichette: ['stampa', 'bluetooth'], sintomi: [] } } };
  vaiA(ctx, 'tecnico-piano');
  await new Promise((r) => setTimeout(r, 50));
  const s = schermo();
  const gruppi = [...s.querySelectorAll('.gruppo-domande')];
  controlla(`${lingua}: due schede domande`, gruppi.length === 2, `${gruppi.length}`);
  controlla(`${lingua}: nessun fieldset`, s.querySelector('fieldset') === null);
  controlla(`${lingua}: titoli schede`, gruppi[0]?.querySelector('h2')?.textContent === attesi.titoloPc
    && gruppi[1]?.querySelector('h2')?.textContent === attesi.titoloProblemi,
  `${gruppi[0]?.querySelector('h2')?.textContent} / ${gruppi[1]?.querySelector('h2')?.textContent}`);
  controlla(`${lingua}: aiuti presenti`, gruppi.every((g) => (g.querySelector('.gruppo-aiuto')?.textContent ?? '').length > 10));
  const conteggi = [...s.querySelectorAll('.gruppo-conteggio')].map((n) => n.textContent);
  controlla(`${lingua}: conteggi iniziali`, conteggi[0] === attesi.conteggioPc && conteggi[1] === attesi.conteggioProblemi, conteggi.join(' | '));
  const opzioni = [...s.querySelectorAll('label.opzione')];
  controlla(`${lingua}: opzioni come righe label`, opzioni.length === attesi.opzioni && opzioni.every((o) => o.querySelector('input[type="checkbox"]') && o.querySelector('.testo-opzione')), `${opzioni.length}`);
  controlla(`${lingua}: prima domanda`, opzioni[0]?.querySelector('.testo-opzione')?.textContent === attesi.primaDomanda, opzioni[0]?.querySelector('.testo-opzione')?.textContent);
  controlla(`${lingua}: primo sintomo`, opzioni[7]?.querySelector('.testo-opzione')?.textContent === attesi.primoSintomo, opzioni[7]?.querySelector('.testo-opzione')?.textContent);
  const testo = s.textContent;
  const grezze = [...new Set(testo.match(chiaveGrezza) || [])].filter((k) => Object.hasOwn(itJson, k));
  controlla(`${lingua}: nessuna chiave grezza`, grezze.length === 0, grezze.join(', '));
  mkdirSync(OUT, { recursive: true });
  const html = `<!DOCTYPE html><html lang="${lingua}"><head><meta charset="utf-8"><style>${leggi(join(UI, 'stile.css'))}</style></head><body><main id="schermo">${s.innerHTML}</main></body></html>`;
  writeFileSync(join(OUT, `anteprima-${lingua}.html`), html);
}

await rendi('it', domandeIt, {
  titoloPc: 'Il PC', titoloProblemi: 'I problemi',
  conteggioPc: '2 selezionate', conteggioProblemi: '0 selezionati',
  opzioni: 13, primaDomanda: 'Usi una stampante con questo computer?',
  primoSintomo: 'Il computer è lento ad accendersi',
});
await rendi('en', domandeEn, {
  titoloPc: 'The PC', titoloProblemi: 'The problems',
  conteggioPc: '2 selected', conteggioProblemi: '0 selected',
  opzioni: 13, primaDomanda: testiEn.domande.stampa.testo,
  primoSintomo: testiEn.domande.fastidi.opzioni.avvio,
});
console.log(`\nProblemi totali: ${problemi}`);
process.exit(problemi ? 1 : 0);
