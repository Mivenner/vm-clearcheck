import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { el } from '../ui/js/dom.js';
import { creaFlusso } from '../ui/js/flusso.js';
import { vaiA } from '../ui/js/schermate-cliente.js';
import { schermataConfronto } from '../ui/js/confronto.js';
import { avvia } from '../ui/js/main.js';

const CARTELLA = join(dirname(fileURLToPath(import.meta.url)), 'fixtures');
const fx = (nome) => JSON.parse(readFileSync(join(CARTELLA, `${nome}.json`), 'utf8'));
const busta = (dati, extra = {}) => ({
  strumento: 'VM ClearCheck', versione: '0.3.0', comando: 'sessioni', ok: true, dati, errori: [], avvisi: [], ...extra,
});

const ID = '20261205-102030-a1b2';
const ATTESA = 'Sto completando il confronto dopo il riavvio...';
const NON_PRONTO = "Il confronto non e' ancora pronto: lo trovi nello Storico appena la misura dopo il riavvio sara' completata.";
const DOPO = {
  data: '2026-12-06T08:01:00', ram_usata_pct: 52.5, processi: 160, avvio_attivi: 6, servizi_automatici_attivi: 90, spazio_libero_gb: 19.3,
};

let invoke;
let elenco;

const schermo = () => document.getElementById('schermo');
const bottone = (testo, radice = schermo()) => [...radice.querySelectorAll('button')].find((b) => b.textContent.trim().startsWith(testo));
const chiamate = () => invoke.mock.calls.filter(([c, a]) => c === 'motore' && a.richiesta.tipo === 'sessioni');

// Orologio finto: ogni(f, ms) registra il giro, scatta() lo esegue come farebbe setInterval.
function orologioFinto() {
  const o = {
    giri: [],
    fermati: [],
    ogni(f, ms) { o.giri.push({ f, ms }); return o.giri.length; },
    ferma(id) { o.fermati.push(id); },
    attivi: () => o.giri.map((_, i) => i + 1).filter((id) => !o.fermati.includes(id)),
    // Prima lascia finire la lettura in corso (un giro che la trova ancora in corso la salta).
    async scatta() {
      await new Promise((r) => { setTimeout(r, 0); });
      for (const id of o.attivi()) o.giri[id - 1].f();
    },
  };
  return o;
}

// Le sessioni della fixture: la prima e' quella in attesa della misura dopo il riavvio.
function sessioni({ pronta = false } = {}) {
  const s = fx('sessioni').sessioni;
  if (pronta) Object.assign(s[0], { misura_dopo: true, misura_dopo_attesa: false, misura_dopo_riavvio: true, misura_dopo_valori: DOPO });
  return s;
}

function apri(sessione = ID, orologio = orologioFinto()) {
  const ctx = { flusso: creaFlusso(), stato: { modalita: 'cliente', confronto: sessione }, dati: {}, orologio };
  vaiA(ctx, 'confronto');
  return { ctx, orologio };
}

beforeEach(() => {
  document.body.replaceChildren(el('nav', { id: 'menu' }), el('main', { id: 'schermo' }));
  elenco = sessioni();
  invoke = vi.fn((cmd, args) => {
    if (cmd === 'stato_app') return Promise.resolve({ modalita: 'cliente', tecnico: null, motivo_licenza: null, confronto: ID });
    if (args?.richiesta?.tipo === 'sessioni') return Promise.resolve(busta({ sessioni: elenco, avvisi: [] }));
    return Promise.resolve(busta(null));
  });
  window.__TAURI__ = { core: { invoke }, dialog: {} };
});

afterEach(() => {
  vi.useRealTimers();
});

describe('confronto dopo il riavvio', () => {
  it('confronto_attende_poi_mostra_i_numeri', async () => {
    const { orologio } = apri();
    expect(schermo().textContent).toContain(ATTESA);
    expect(schermo().querySelector('[role="progressbar"]')).toBeTruthy();
    await vi.waitFor(() => expect(chiamate()).toHaveLength(1));
    expect(orologio.giri[0].ms).toBe(15000);
    expect(chiamate()[0][1].richiesta).toEqual({ tipo: 'sessioni', lingua: 'it' });
    await orologio.scatta();
    await vi.waitFor(() => expect(chiamate()).toHaveLength(2));
    expect(schermo().textContent).toContain(ATTESA);

    elenco = sessioni({ pronta: true });
    await orologio.scatta();
    await vi.waitFor(() => expect(schermo().querySelector('.grafico-confronto')).toBeTruthy());
    expect(schermo().textContent).not.toContain(ATTESA);
    expect(schermo().querySelector('[role="progressbar"]')).toBeNull();
    const etichetta = schermo().querySelector('.grafico-confronto').getAttribute('aria-label');
    expect(etichetta).toContain('RAM usata: prima 71,4 %, dopo 52,5 %');
    expect(etichetta).toContain('Processi: prima 212, dopo 160');
    expect(schermo().textContent).toContain('05/12/2026 10:20');
    // Pronto: il giro si ferma e non si chiede piu' nulla.
    expect(orologio.attivi()).toEqual([]);
    await orologio.scatta();
    expect(chiamate()).toHaveLength(3);
  });

  it('confronto_scaduto_porta_allo_storico', async () => {
    const { ctx, orologio } = apri();
    await vi.waitFor(() => expect(chiamate()).toHaveLength(1));
    // 15 minuti, un giro ogni 15 secondi.
    for (let i = 0; i < 60; i += 1) {
      expect(schermo().textContent).toContain(ATTESA);
      await orologio.scatta();
      await vi.waitFor(() => expect(chiamate()).toHaveLength(i + 2));
    }
    await vi.waitFor(() => expect(schermo().textContent).toContain(NON_PRONTO));
    expect(orologio.attivi()).toEqual([]);
    expect(schermo().querySelector('[role="progressbar"]')).toBeNull();
    bottone('Apri lo Storico').click();
    expect(ctx.flusso.stato.passo).toBe('storico');
  });

  it('sessione_sconosciuta_porta_allo_storico', async () => {
    const { ctx, orologio } = apri('20261206-090000-zz99');
    await vi.waitFor(() => expect(schermo().textContent).toContain(NON_PRONTO));
    expect(orologio.attivi()).toEqual([]);
    expect(chiamate()).toHaveLength(1);
    bottone('Apri lo Storico').click();
    expect(ctx.flusso.stato.passo).toBe('storico');
    // Dallo storico "Indietro" non riporta all'attesa del confronto.
    bottone('Indietro').click();
    expect(ctx.flusso.stato.passo).toBe('benvenuto');
  });

  it('altre_sessioni_pronte_elencate', async () => {
    elenco = sessioni({ pronta: true });
    // Misurata dalla stessa attivita' all'accesso: e' pronta anche lei.
    Object.assign(elenco[1], { misura_dopo: true, misura_dopo_riavvio: true, misura_dopo_valori: { ...DOPO, processi: 150 } });
    // Una vecchia, misurata dopo un riavvio di giorni fa: non e' una novita'.
    elenco.push({
      ...elenco[1], id: '20261120-080000-old1', creata: '2026-11-20T08:00:00.000',
      misura_dopo_valori: { ...DOPO, data: '2026-11-21T08:00:00', processi: 140 },
    });
    apri();
    await vi.waitFor(() => expect(schermo().querySelector('.grafico-confronto')).toBeTruthy());
    const altre = schermo().querySelector('.altre-sessioni');
    expect(altre).toBeTruthy();
    expect(altre.textContent).toContain('01/12/2026 09:15');
    expect(altre.textContent).not.toContain('20/11/2026');
    bottone('Confronto della sessione del 01/12/2026 09:15', altre).click();
    const etichetta = schermo().querySelector('.grafico-confronto').getAttribute('aria-label');
    expect(etichetta).toContain('dopo 150');
    expect(schermo().textContent).toContain('01/12/2026 09:15');
  });

  it('stringhe_ostili_restano_testo', async () => {
    elenco = sessioni({ pronta: true });
    elenco[0].descrizione = '<img src=x onerror=alert(1)>';
    Object.assign(elenco[1], {
      descrizione: '<b>ostile</b>', misura_dopo: true, misura_dopo_riavvio: true, misura_dopo_valori: { ...DOPO },
    });
    apri();
    await vi.waitFor(() => expect(schermo().querySelector('.altre-sessioni')).toBeTruthy());
    expect(schermo().textContent).toContain('<img src=x onerror=alert(1)>');
    expect(schermo().textContent).toContain('<b>ostile</b>');
    expect(schermo().querySelector('img')).toBeNull();
    expect(schermo().querySelector('b')).toBeNull();

    // Un id ostile non e' una sessione: si va allo storico, e il testo resta testo.
    document.body.replaceChildren(el('main', { id: 'schermo' }));
    apri('<b>x</b>');
    await vi.waitFor(() => expect(schermo().textContent).toContain(NON_PRONTO));
    expect(schermo().querySelector('b')).toBeNull();
  });

  it('confronto_si_ferma_lasciando_la_schermata', async () => {
    const { ctx, orologio } = apri();
    await vi.waitFor(() => expect(chiamate()).toHaveLength(1));
    vaiA(ctx, 'storico');
    await vi.waitFor(() => expect(chiamate()).toHaveLength(2)); // la lettura dello storico
    await orologio.scatta();
    expect(orologio.attivi()).toEqual([]);
    expect(chiamate()).toHaveLength(2);
    // Tornando indietro riparte un'attesa nuova, una sola.
    bottone('Indietro').click();
    expect(ctx.flusso.stato.passo).toBe('confronto');
    await vi.waitFor(() => expect(chiamate()).toHaveLength(3));
    expect(orologio.attivi()).toHaveLength(1);
  });

  it('sessioni_in_errore_si_riprova_al_giro_dopo', async () => {
    let n = 0;
    invoke.mockImplementation(() => {
      n += 1;
      return Promise.resolve(n === 1
        ? busta(null, { ok: false, errori: ['Errore dello strumento'] })
        : busta({ sessioni: sessioni({ pronta: true }), avvisi: [] }));
    });
    const { orologio } = apri();
    await vi.waitFor(() => expect(chiamate()).toHaveLength(1));
    expect(schermo().textContent).toContain(ATTESA);
    await orologio.scatta();
    await vi.waitFor(() => expect(schermo().querySelector('.grafico-confronto')).toBeTruthy());
  });

  it('schermata_senza_orologio_usa_quello_del_browser', () => {
    vi.useFakeTimers();
    const ctx = { flusso: creaFlusso(), stato: { modalita: 'cliente' }, dati: {} };
    ctx.flusso.vai('confronto');
    const nodo = schermataConfronto(ctx, ID);
    expect(nodo.textContent).toContain(ATTESA);
    expect(vi.getTimerCount()).toBe(1);
    ctx.flusso.vai('benvenuto');
    vi.advanceTimersByTime(15000);
    expect(vi.getTimerCount()).toBe(0);
  });

  it('avvio_con_confronto_apre_il_confronto', async () => {
    vi.useFakeTimers();
    const ctx = await avvia();
    expect(ctx.flusso.stato.passo).toBe('confronto');
    expect(schermo().textContent).toContain(ATTESA);
    vaiA(ctx, 'benvenuto');
    await vi.advanceTimersByTimeAsync(15000);
    expect(vi.getTimerCount()).toBe(0);
  });
});
