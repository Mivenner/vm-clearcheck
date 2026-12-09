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

  it('avviso_mostra_il_ripiego_su_casa', () => {
    const casa = {
      livello: 'casa', modalita: 'cliente', negozio: false, tecnico: null,
      intestatario: { nome: 'Anna Verdi', id: 'VM-0002', scadenza: '2099-12-31' },
      motivo_licenza: { codice: 'tecnico_scaduta_casa_attiva', data: '2026-12-04', dettaglio: null },
      versione: '0.5.1',
    };
    disegnaBarra({ flusso: creaFlusso(), stato: casa, dati: {} });
    const avviso = document.getElementById('avviso-licenza');
    expect(avviso.hidden).toBe(false);
    expect(avviso.textContent).toBe("La licenza Tecnico e' scaduta il 04/12/2026: ora e' attiva la licenza Casa.");
  });

  it('avviso_mostra_la_licenza_scaduta_dal_codice', () => {
    const scaduta = {
      livello: 'gratis', modalita: 'cliente', negozio: false, tecnico: null, intestatario: null,
      motivo_licenza: { codice: 'scaduta', data: '2026-12-04', dettaglio: null },
      versione: '0.5.1',
    };
    disegnaBarra({ flusso: creaFlusso(), stato: scaduta, dati: {} });
    const avviso = document.getElementById('avviso-licenza');
    expect(avviso.hidden).toBe(false);
    expect(avviso.textContent).toBe('Licenza scaduta il 04/12/2026.');
    // Nessuna licenza: nessun avviso.
    disegnaBarra({
      flusso: creaFlusso(),
      stato: { ...scaduta, motivo_licenza: { codice: 'nessuna', data: null, dettaglio: null } },
      dati: {},
    });
    expect(document.getElementById('avviso-licenza').hidden).toBe(true);
  });

  it('ogni_schermata_mette_il_fuoco_sul_titolo', () => {
    const ctx = { flusso: creaFlusso(), stato: TECNICO, dati: {} };
    disegnaBarra(ctx);
    vaiA(ctx, 'storico');
    const h1 = document.querySelector('#schermo h1');
    expect(document.activeElement).toBe(h1);
    expect(h1.tabIndex).toBe(-1);
  });
});
