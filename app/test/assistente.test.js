import { describe, it, expect, vi, beforeEach } from 'vitest';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { el } from '../ui/js/dom.js';
import { creaFlusso } from '../ui/js/flusso.js';
import { vaiA, schermataPiano } from '../ui/js/schermate-cliente.js';
import { riepilogoPc, conAssistente, FRASI_ASSISTENTE } from '../ui/js/assistente.js';

const CARTELLA = join(dirname(fileURLToPath(import.meta.url)), 'fixtures');
const fx = (nome) => JSON.parse(readFileSync(join(CARTELLA, `${nome}.json`), 'utf8'));
const busta = (dati) => ({ strumento: 'VM ClearCheck', versione: '0.2.0', comando: 'x', ok: true, dati, errori: [], avvisi: [] });
const voce = (r, nome) => r.find((x) => x.voce === nome).valore;

describe('riepilogoPc', () => {
  it('riepilogo_senza_misura_da_misurare', () => {
    const r = riepilogoPc(null);
    expect(r.map((x) => x.voce)).toEqual(['Memoria', 'Disco libero', 'Avvio', 'Punteggio']);
    expect(r.every((x) => x.valore === 'da misurare')).toBe(true);
  });

  it('riepilogo_con_misura', () => {
    const r = riepilogoPc(fx('punteggio').misura);
    expect(voce(r, 'Memoria')).toBe('7.9 GB (usata 71%)');
    expect(voce(r, 'Disco libero')).toBe('18.6 GB');
    expect(voce(r, 'Avvio')).toBe('48 s');
  });

  it('riepilogo_campo_mancante', () => {
    const r = riepilogoPc({ ram_totale_gb: 8, ram_usata_pct: 50, spazio_libero_gb: 'x' });
    expect(voce(r, 'Memoria')).toBe('8 GB (usata 50%)');
    expect(voce(r, 'Disco libero')).toBe('da misurare');
    expect(voce(r, 'Avvio')).toBe('da misurare');
  });
});

describe('pannello assistente', () => {
  beforeEach(() => {
    document.body.replaceChildren(el('main', { id: 'schermo' }));
    window.__TAURI__ = { core: { invoke: vi.fn(() => new Promise(() => {})) }, dialog: {} };
  });
  const ctx = (dati = {}) => ({ flusso: creaFlusso(), stato: { modalita: 'cliente' }, dati });

  it('colloquio_ha_pannello_assistente_con_frase', () => {
    const c = ctx({ domande: [{ id: 'a', testo: 'Domanda?', tipo: 'si-no' }] });
    vaiA(c, 'colloquio');
    const pannello = document.querySelector('.schermata.colloquio .con-assistente aside.assistente');
    expect(pannello).toBeTruthy();
    expect(pannello.querySelector('.fumetto').textContent).toBe(FRASI_ASSISTENTE.colloquio);
    expect(document.querySelector('.con-assistente .scheda-principale h1').textContent).toBe('Domanda?');
  });

  it('benvenuto_ha_avatar_nel_pannello', () => {
    vaiA(ctx(), 'benvenuto');
    const img = document.querySelector('aside.assistente img.avatar');
    expect(img.getAttribute('src')).toBe('img/avatar.png');
    expect(img.getAttribute('alt')).toBe('Mike');
    expect(document.querySelector('.mike')).toBeNull();
  });

  it('benvenuto_riparte_senza_i_numeri_della_volta_prima', () => {
    const p = fx('punteggio');
    const c = ctx({ punteggioPrima: p, misuraPrima: p.misura });
    vaiA(c, 'benvenuto');
    const valori = [...document.querySelectorAll('aside.assistente dl.riepilogo dd')].map((d) => d.textContent);
    expect(valori.length).toBe(4);
    expect(valori.every((v) => v === 'da misurare')).toBe(true);
    expect(c.dati).toEqual({});
  });

  it('punteggio_nel_riepilogo', () => {
    const n = conAssistente({ dati: { punteggioPrima: { punteggio: 48 } } }, 'piano');
    expect(n.querySelector('dl.riepilogo').textContent).toContain('48/100');
  });

  it('piano_cliente_con_assistente_piano_tecnico_senza', () => {
    const piano = fx('piano');
    const c = ctx({ piano, scelte: new Set(piano.map((v) => v.id)) });
    const cliente = schermataPiano(c);
    expect(cliente.querySelector('.con-assistente')).toBeTruthy();
    const tecnico = schermataPiano(ctx({ piano, scelte: new Set() }), { modalita: 'tecnico' });
    expect(tecnico.querySelector('.con-assistente')).toBeNull();
    expect(tecnico.querySelector('h1').textContent).toBe('Ecco cosa posso sistemare');
  });
});
