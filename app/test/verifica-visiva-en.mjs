// Verifica visiva EN via jsdom: rende le schermate principali in inglese e controlla
// assenza di chiavi grezze e di testi italiani residui nel testo renderizzato.
import { JSDOM } from 'jsdom';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const QUI = dirname(fileURLToPath(import.meta.url));
const UI = join(QUI, '..', 'ui');
const FX = join(QUI, 'fixtures');
const leggi = (p) => readFileSync(p, 'utf8');
const fx = (n) => JSON.parse(leggi(join(FX, `${n}.json`)));
const itJson = JSON.parse(leggi(join(UI, 'lingue/it.json')));
const testiEn = JSON.parse(leggi(join(QUI, '..', '..', 'engine/catalog/testi.en.json')));

const dom = new JSDOM('<!DOCTYPE html><html><head></head><body><main id="schermo"></main></body></html>', { url: 'http://localhost/' });
globalThis.window = dom.window;
globalThis.document = dom.window.document;
globalThis.localStorage = dom.window.localStorage;
Object.defineProperty(globalThis, 'navigator', { value: dom.window.navigator, configurable: true });
localStorage.setItem('vm-clearcheck-lingua', 'en');

const busta = (dati, extra = {}) => ({ strumento: 'VM ClearCheck', versione: '0.6.0', comando: 'x', ok: true, dati, errori: [], avvisi: [], ...extra });
const piano = fx('piano').map((v) => {
  const t = testiEn.azioni[v.id];
  return t ? { ...v, titolo: t.titolo, spiegazione: t.spiegazione } : v;
});
const domande = fx('domande').map((d) => {
  const t = testiEn.domande[d.id];
  return t ? { ...d, testo: t.testo, aiuto: t.aiuto } : d;
});
const risposte = {
  domande: busta(domande), piano: busta(piano), punteggio: busta(fx('punteggio')),
  applica: busta(fx('applica')), report: busta(fx('report')), rete: busta(fx('rete')), monitora: busta(fx('rete')),
};
window.__TAURI__ = {
  core: {
    invoke: (cmd, args) => {
      if (cmd !== 'motore') return Promise.resolve(null);
      const r = risposte[args.richiesta.tipo];
      return Promise.resolve(typeof r === 'function' ? r(args.richiesta) : r);
    },
  },
  dialog: { open: () => Promise.resolve(null), save: () => Promise.resolve(null) },
};

const { creaFlusso } = await import('../ui/js/flusso.js');
const { vaiA } = await import('../ui/js/schermate-cliente.js');
await import('../ui/js/sblocca.js');
const { impostaLingua, linguaCorrente } = await import('../ui/js/lingua.js');
impostaLingua('en');

const schermo = () => document.getElementById('schermo');
// Testi italiani "visibili" di riferimento: valori it.json abbastanza lunghi da non essere nomi propri.
const testiIt = new Set(Object.values(itJson).flatMap((v) => (typeof v === 'string' ? [v] : [v.uno, v.altro])).filter((s) => s && s.length > 12));
const chiaveGrezza = /\b[a-z][a-zA-Z0-9]*(\.[a-zA-Z][a-zA-Z0-9]*){1,3}\b/g;

let problemi = 0;
function verifica(nome, ctx, passo) {
  vaiA(ctx, passo);
  const testo = schermo().textContent.replace(/\s+/g, ' ').trim();
  const grezze = [...new Set(testo.match(chiaveGrezza) || [])].filter((k) => Object.hasOwn(itJson, k));
  const residui = [...testiIt].filter((s) => testo.includes(s.replace(/\{[^}]+\}/g, '').trim().slice(0, 30)) && s.replace(/\{[^}]+\}/g, '').trim().length > 12);
  const ok = grezze.length === 0 && residui.length === 0;
  if (!ok) problemi++;
  console.log(`\n=== ${nome} (${passo}) lingua=${linguaCorrente()} ${ok ? 'OK' : 'PROBLEMI'} ===`);
  console.log(testo.slice(0, 600));
  if (grezze.length) console.log('CHIAVI GREZZE:', grezze);
  if (residui.length) console.log('RESIDUI IT:', residui.slice(0, 5));
}

const ctxBase = () => ({ flusso: creaFlusso(), stato: { modalita: 'cliente', livello: 'gratis' }, dati: {} });
verifica('Benvenuto', ctxBase(), 'benvenuto');
const ctxPiano = ctxBase();
ctxPiano.dati = { piano, punteggio: fx('punteggio'), misuraPrima: fx('punteggio').misura };
verifica('Piano', ctxPiano, 'piano');
const ctxSblocca = ctxBase();
verifica('Sblocca', ctxSblocca, 'sblocca');
const ctxReport = ctxBase();
ctxReport.dati = { sessione: fx('applica'), piano };
verifica('Report', ctxReport, 'report');

console.log(`\nProblemi totali: ${problemi}`);
process.exit(problemi ? 1 : 0);
