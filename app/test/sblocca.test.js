import { describe, it, expect, vi, beforeEach } from 'vitest';
import { el } from '../ui/js/dom.js';
import { avvia } from '../ui/js/main.js';

const GRATIS = { livello: 'gratis', modalita: 'cliente', negozio: false, tecnico: null, intestatario: null, motivo_licenza: { codice: 'nessuna', data: null, dettaglio: null }, versione: '0.5.0' };
const CASA = {
  livello: 'casa', modalita: 'cliente', negozio: false, tecnico: null, motivo_licenza: null, versione: '0.5.0',
  intestatario: { nome: 'Anna Verdi', id: 'VM-0002', scadenza: '2027-06-30' },
};

let invoke;
let dialog;
let risposte;

const schermo = () => document.getElementById('schermo');
const bottone = (testo) => [...document.querySelectorAll('button')].find((b) => b.textContent.trim().startsWith(testo));

async function apriSblocca(stato) {
  risposte.stato_app = stato;
  const ctx = await avvia();
  bottone("Sblocca di piu'...").click();
  return ctx;
}

beforeEach(() => {
  document.body.replaceChildren(
    el('header', { class: 'barra' }, el('span', { id: 'modalita', class: 'badge' }, ''), el('span', { id: 'licenza' })),
    el('p', { id: 'avviso-licenza', hidden: true }),
    el('nav', { id: 'menu' }),
    el('main', { id: 'schermo' }));
  risposte = { stato_app: GRATIS, apri_link: null };
  invoke = vi.fn((cmd) => Promise.resolve(risposte[cmd]));
  dialog = { open: vi.fn(), save: vi.fn() };
  window.__TAURI__ = { core: { invoke }, dialog };
});

describe('schermata sblocca', () => {
  it('sblocca_senza_negozio_nasconde_compra', async () => {
    const ctx = await apriSblocca(GRATIS);
    expect(ctx.flusso.stato.passo).toBe('sblocca');
    expect(schermo().textContent).toContain('Gratis');
    expect(schermo().textContent).toContain('Casa');
    expect(schermo().textContent).toContain('Tecnico');
    expect(bottone('Compra Casa')).toBeUndefined();
    expect(bottone('Compra Tecnico')).toBeUndefined();
    expect(bottone("Ho gia' una licenza")).toBeTruthy();
  });

  it('sblocca_elenca_durata_uso_e_storico_solo_in_gratis', async () => {
    await apriSblocca(GRATIS);
    const schede = [...schermo().querySelectorAll('.livello-scheda')];
    const per = (nome) => schede.find((x) => x.querySelector('h2').textContent === nome).textContent;
    expect(per('Casa')).toContain('senza scadenza');
    expect(per('Casa')).toContain('solo sui PC di casa');
    expect(per('Casa')).not.toContain('Storico');
    expect(per('Gratis')).toContain('storico');
    expect(per('Tecnico')).toContain('12 mesi');
    expect(per('Tecnico')).toContain('PC dei clienti');
    expect(schermo().textContent).not.toMatch(/€|euro/i);
  });

  it('sblocca_con_negozio_chiama_apri_link', async () => {
    await apriSblocca({ ...GRATIS, negozio: true });
    bottone('Compra Casa').click();
    await vi.waitFor(() => expect(invoke).toHaveBeenCalledWith('apri_link', { id: 'negozio-casa' }));
    bottone('Compra Tecnico').click();
    await vi.waitFor(() => expect(invoke).toHaveBeenCalledWith('apri_link', { id: 'negozio-tecnico' }));
  });

  it('importa_casa_porta_alla_home_strumenti', async () => {
    dialog.open.mockResolvedValue('E:\\casa.lic');
    risposte.importa_licenza = CASA;
    const ctx = await apriSblocca(GRATIS);
    bottone("Ho gia' una licenza").click();
    await vi.waitFor(() => expect(ctx.flusso.stato.passo).toBe('tecnico'));
    expect(document.getElementById('modalita').textContent).toBe('Casa: Anna Verdi');
    expect(schermo().querySelector('h1').textContent).toBe('Strumenti');
  });

  it('indietro_riporta_alla_home_del_livello', async () => {
    const ctx = await apriSblocca(CASA);
    bottone('Indietro').click();
    expect(ctx.flusso.stato.passo).toBe('tecnico');
  });
});
