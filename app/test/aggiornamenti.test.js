import { describe, it, expect, vi, beforeEach } from 'vitest';
import { el } from '../ui/js/dom.js';
import '../ui/js/aggiornamenti.js';
import { avvia } from '../ui/js/main.js';

const TECNICO = {
  livello: 'tecnico',
  modalita: 'tecnico',
  tecnico: { nome: 'Mario Rossi', id: 'VM-0001', scadenza: '2027-12-31' },
  motivo_licenza: null,
  versione: '0.3.0',
  portatile: false,
  aggiornamenti_disponibili: true,
};
const ERRORE_RETE = 'Non riesco a controllare gli aggiornamenti: connessione non riuscita.';

let invoke;
let risposte;

function rispondi(cmd) {
  const r = risposte[cmd];
  if (r instanceof Error) return Promise.reject(r);
  if (typeof r === 'function') return r();
  return Promise.resolve(r);
}

const chiamate = (cmd) => invoke.mock.calls.filter(([c]) => c === cmd);
const schermo = () => document.getElementById('schermo');
const bottone = (testo, radice = schermo()) => [...radice.querySelectorAll('button')]
  .find((b) => b.textContent.trim().startsWith(testo));
const allarme = () => schermo().querySelector('[role="alert"]');

async function apriAggiornamenti(stato = TECNICO) {
  risposte.stato_app = stato;
  const ctx = await avvia();
  bottone('Aggiornamenti').click();
  return ctx;
}

beforeEach(() => {
  document.body.replaceChildren(
    el('header', { class: 'barra' },
      el('span', { id: 'modalita', class: 'badge' }, 'Cliente'),
      el('span', { id: 'licenza' })),
    el('p', { id: 'avviso-licenza', hidden: true }),
    el('nav', { id: 'menu' }),
    el('main', { id: 'schermo' }));
  risposte = {
    stato_app: TECNICO,
    cerca_aggiornamento: { disponibile: false, versione: null, note: null },
    installa_aggiornamento: null,
  };
  invoke = vi.fn(rispondi);
  window.__TAURI__ = { core: { invoke }, dialog: { open: vi.fn(), save: vi.fn() } };
});

describe('aggiornamenti', () => {
  it('tile_nascosta_senza_aggiornamenti', async () => {
    risposte.stato_app = { ...TECNICO, aggiornamenti_disponibili: false };
    await avvia();
    expect(bottone('Misura e punteggio')).toBeTruthy();
    expect(bottone('Aggiornamenti')).toBeUndefined();
    // Senza il campo (stato vecchio o incompleto) la tessera non c'e' lo stesso.
    const { aggiornamenti_disponibili: _, ...senzaCampo } = TECNICO;
    risposte.stato_app = senzaCampo;
    await avvia();
    expect(bottone('Aggiornamenti')).toBeUndefined();
  });

  it('tile_visibile_con_aggiornamenti', async () => {
    await avvia();
    expect(bottone('Aggiornamenti')).toBeTruthy();
  });

  it('nessun_controllo_senza_clic', async () => {
    const ctx = await apriAggiornamenti();
    expect(ctx.flusso.stato.passo).toBe('tecnico-aggiornamenti');
    expect(bottone('Cerca aggiornamenti')).toBeTruthy();
    await new Promise((r) => setTimeout(r, 0));
    expect(chiamate('cerca_aggiornamento')).toHaveLength(0);
    expect(chiamate('installa_aggiornamento')).toHaveLength(0);
    bottone('Cerca aggiornamenti').click();
    await vi.waitFor(() => expect(schermo().textContent).toContain("Hai gia' l'ultima versione (0.3.0)."));
    expect(chiamate('cerca_aggiornamento')).toHaveLength(1);
    expect(bottone('Installa e riavvia')).toBeUndefined();
  });

  it('errore_di_rete_mostrato_in_italiano', async () => {
    risposte.cerca_aggiornamento = new Error(ERRORE_RETE);
    await apriAggiornamenti();
    bottone('Cerca aggiornamenti').click();
    await vi.waitFor(() => expect(allarme()?.textContent).toBe(ERRORE_RETE));
    // Dopo l'errore si puo' riprovare.
    expect(bottone('Cerca aggiornamenti').disabled).toBe(false);
  });

  it('versione_disponibile_con_note_come_testo', async () => {
    risposte.cerca_aggiornamento = { disponibile: true, versione: '0.4.0', note: 'Correzioni <b>varie</b>.' };
    await apriAggiornamenti();
    bottone('Cerca aggiornamenti').click();
    await vi.waitFor(() => expect(schermo().textContent).toContain('Disponibile la versione 0.4.0.'));
    expect(schermo().textContent).toContain('Correzioni <b>varie</b>.');
    expect(schermo().querySelector('b')).toBeNull();
    expect(bottone('Installa e riavvia')).toBeTruthy();
  });

  it('cerca_spegne_i_bottoni_mentre_lavora', async () => {
    let concludi;
    risposte.cerca_aggiornamento = () => new Promise((r) => { concludi = r; });
    await apriAggiornamenti();
    const cerca = bottone('Cerca aggiornamenti');
    cerca.click();
    cerca.click();
    expect(cerca.disabled).toBe(true);
    expect(chiamate('cerca_aggiornamento')).toHaveLength(1);
    concludi({ disponibile: false, versione: null, note: null });
    await vi.waitFor(() => expect(cerca.disabled).toBe(false));
  });

  it('installa_chiede_conferma', async () => {
    risposte.cerca_aggiornamento = { disponibile: true, versione: '0.4.0', note: null };
    let concludi;
    risposte.installa_aggiornamento = () => new Promise((r) => { concludi = r; });
    await apriAggiornamenti();
    bottone('Cerca aggiornamenti').click();
    await vi.waitFor(() => expect(bottone('Installa e riavvia')).toBeTruthy());

    bottone('Installa e riavvia').click();
    const pannello = schermo().querySelector('.pannello-conferma');
    expect(pannello?.textContent).toContain('0.4.0');
    expect(chiamate('installa_aggiornamento')).toHaveLength(0);
    bottone('No', pannello).click();
    expect(schermo().querySelector('.pannello-conferma')).toBeNull();
    expect(chiamate('installa_aggiornamento')).toHaveLength(0);

    bottone('Installa e riavvia').click();
    bottone("Si'", schermo().querySelector('.pannello-conferma')).click();
    expect(chiamate('installa_aggiornamento')).toHaveLength(1);
    expect(bottone('Cerca aggiornamenti').disabled).toBe(true);
    concludi(null);
    await vi.waitFor(() => expect(bottone('Cerca aggiornamenti').disabled).toBe(false));
  });

  it('installazione_non_riuscita_mostrata', async () => {
    risposte.cerca_aggiornamento = { disponibile: true, versione: '0.4.0', note: null };
    risposte.installa_aggiornamento = new Error("Non riesco a installare l'aggiornamento: firma non valida.");
    await apriAggiornamenti();
    bottone('Cerca aggiornamenti').click();
    await vi.waitFor(() => expect(bottone('Installa e riavvia')).toBeTruthy());
    bottone('Installa e riavvia').click();
    bottone("Si'", schermo().querySelector('.pannello-conferma')).click();
    await vi.waitFor(() => expect(allarme()?.textContent).toBe("Non riesco a installare l'aggiornamento: firma non valida."));
  });
});
