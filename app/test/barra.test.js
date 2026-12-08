import { describe, it, expect, vi, beforeEach } from 'vitest';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { el } from '../ui/js/dom.js';
import { creaFlusso } from '../ui/js/flusso.js';
import { vaiA, barraAvanzamento } from '../ui/js/schermate-cliente.js';
import { disegnaBarra } from '../ui/js/main.js';

const CARTELLA = join(dirname(fileURLToPath(import.meta.url)), 'fixtures');
const fx = (nome) => JSON.parse(readFileSync(join(CARTELLA, `${nome}.json`), 'utf8'));
const busta = (dati) => ({ strumento: 'VM ClearCheck', versione: '0.2.0', comando: 'x', ok: true, dati, errori: [], avvisi: [] });
const TECNICO = { livello: 'tecnico', modalita: 'tecnico', negozio: false, tecnico: { nome: 'Mario Rossi', id: 'VM-0001', scadenza: '2027-12-31' }, intestatario: { nome: 'Mario Rossi', id: 'VM-0001', scadenza: '2027-12-31' }, motivo_licenza: null, versione: '0.5.1' };
const GRATIS = { livello: 'gratis', modalita: 'cliente', negozio: false, tecnico: null, intestatario: null, motivo_licenza: null, versione: '0.5.1' };

const sezioniAttive = () => [...document.querySelectorAll('#menu button[aria-current="page"]')].map((b) => b.dataset.sezione);

beforeEach(() => {
  document.body.replaceChildren(
    el('header', { class: 'barra' }, el('span', { id: 'modalita', class: 'badge' }, ''), el('span', { id: 'licenza' })),
    el('p', { id: 'avviso-licenza', hidden: true }),
    el('nav', { id: 'menu' }),
    el('main', { id: 'schermo' }));
  const invoke = vi.fn((cmd, args) => Promise.resolve(cmd === 'motore' && args.richiesta.tipo === 'sessioni' ? busta(fx('sessioni')) : busta({})));
  window.__TAURI__ = { core: { invoke }, dialog: { open: vi.fn(), save: vi.fn() } };
});

describe('barra e menu', () => {
  it('menu_segna_la_sezione_aperta', () => {
    const ctx = { flusso: creaFlusso(), stato: TECNICO, dati: {} };
    disegnaBarra(ctx);
    vaiA(ctx, 'storico');
    expect(sezioniAttive()).toEqual(['storico']);
    vaiA(ctx, 'tecnico-pulizia');
    expect(sezioniAttive()).toEqual(['home']);
    vaiA(ctx, 'colloquio');
    expect(sezioniAttive()).toEqual(['percorso']);
  });

  it('barra_avanzamento_usa_progresso_barra', () => {
    expect(barraAvanzamento().nodo.classList.contains('progresso-barra')).toBe(true);
    const ind = barraAvanzamento({ indeterminata: true }).nodo;
    expect(ind.classList.contains('progresso-barra')).toBe(true);
    expect(ind.classList.contains('indeterminata')).toBe(true);
    expect(ind.classList.contains('barra')).toBe(false);
  });

  it('badge_ha_data_livello', () => {
    disegnaBarra({ flusso: creaFlusso(), stato: TECNICO, dati: {} });
    expect(document.getElementById('modalita').dataset.livello).toBe('tecnico');
    disegnaBarra({ flusso: creaFlusso(), stato: GRATIS, dati: {} });
    expect(document.getElementById('modalita').dataset.livello).toBe('gratis');
  });
});
