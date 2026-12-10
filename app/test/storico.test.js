import { describe, it, expect, vi, beforeEach } from 'vitest';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { el } from '../ui/js/dom.js';
import { creaFlusso } from '../ui/js/flusso.js';
import { vaiA } from '../ui/js/schermate-cliente.js';
import { impostaLingua } from '../ui/js/lingua.js';
import '../ui/js/storico.js';
import { etichettaSessione, conteggioSessione, titoliSessione } from '../ui/js/storico.js';

const CARTELLA = join(dirname(fileURLToPath(import.meta.url)), 'fixtures');
const fx = (nome) => JSON.parse(readFileSync(join(CARTELLA, `${nome}.json`), 'utf8'));
const busta = (dati, extra = {}) => ({
  strumento: 'VM ClearCheck', versione: '0.2.0', comando: 'x', ok: true, dati, errori: [], avvisi: [], ...extra,
});

let invoke;
let risposte;

function rispondi(cmd, args) {
  const r = risposte[args.richiesta.tipo];
  if (typeof r === 'function') return r(args.richiesta);
  return Promise.resolve(r);
}

const chiamate = (tipo) => invoke.mock.calls
  .filter(([c, a]) => c === 'motore' && a.richiesta.tipo === tipo).map(([, a]) => a.richiesta);
const schermo = () => document.getElementById('schermo');
const bottone = (testo, radice = schermo()) => [...radice.querySelectorAll('button')].find((b) => b.textContent.trim().startsWith(testo));
const sessioni = () => [...schermo().querySelectorAll('.sessione')];
const voce = (titolo) => [...schermo().querySelectorAll('.voce-storico')].find((v) => v.textContent.includes(titolo));

async function apriStorico() {
  const ctx = { flusso: creaFlusso(), stato: { modalita: 'cliente' }, dati: {} };
  vaiA(ctx, 'storico');
  await vi.waitFor(() => expect(sessioni()).toHaveLength(2));
  return ctx;
}

beforeEach(() => {
  document.body.replaceChildren(el('main', { id: 'schermo' }));
  // Il motore le restituisce in ordine qualsiasi: la piu' vecchia per prima.
  const dati = fx('sessioni');
  dati.sessioni.reverse();
  risposte = {
    sessioni: busta(dati),
    ripristina: busta([{ id_azione: 'popup-suggerimenti-start', titolo: 'Niente suggerimenti nel menu Start', esito: 'ripristinata', errore: null }]),
  };
  invoke = vi.fn(rispondi);
  window.__TAURI__ = { core: { invoke }, dialog: {} };
});

describe('storico', () => {
  it('storico_mostra_verifica_ip_post_riavvio', async () => {
    const dati = fx('sessioni');
    dati.sessioni[0].verifica_ip = {
      esito: 'ripristinato',
      messaggio: "L'indirizzo manuale non era presente dopo il riavvio: ripristinato dai valori salvati.",
      data: '2026-12-09T15:05:00',
    };
    dati.sessioni[1].verifica_ip_attesa = true;
    risposte.sessioni = busta(dati);
    await apriStorico();
    expect(schermo().textContent).toContain('ripristinato dai valori salvati');
    expect(schermo().textContent).toContain('Verifica dell\'indirizzo manuale dopo il riavvio: verrà fatta al prossimo accesso.');
  });
  it('storico_elenca_sessioni_dalla_piu_recente', async () => {
    await apriStorico();
    const [prima, seconda] = sessioni();
    expect(prima.textContent).toContain('05/12/2026 10:20');
    expect(prima.textContent).toContain('3 modifiche fatte, 1 errore');
    expect(prima.textContent).not.toContain('applica:');
    expect(seconda.textContent).toContain('01/12/2026 09:15');
    expect(seconda.textContent).toContain('2 modifiche');
  });

  it('storico_in_inglese_mostra_undo', async () => {
    // Sdoppiamento 2026-12-09: nello Storico l'annullamento resta «Undo» (mai «Cancel»).
    impostaLingua('en');
    try {
      await apriStorico();
      const v = voce('Niente suggerimenti nel menu Start');
      expect(bottone('Undo', v)).toBeTruthy();
      expect(bottone('Undo the whole session', sessioni()[0])).toBeTruthy();
      expect(bottone('Cancel', schermo())).toBeUndefined();
    } finally {
      impostaLingua('it');
    }
  });

  it('storico_marca_non_annullabili', async () => {
    await apriStorico();
    const pulizia = voce("Svuota i file temporanei dell'utente");
    expect(pulizia.textContent).toContain('non annullabile');
    expect(bottone('Annulla', pulizia)).toBeUndefined();
    const popup = voce('Niente suggerimenti nel menu Start');
    expect(popup.textContent).not.toContain('non annullabile');
    expect(bottone('Annulla', popup)).toBeTruthy();
    // Non applicata: niente bottone per la voce.
    expect(bottone('Annulla', voce('Svuota la memoria dei nomi di siti (DNS)'))).toBeUndefined();
    // Gia' annullata: niente bottone.
    expect(bottone('Annulla', voce("Non avviare OneDrive all'accensione"))).toBeUndefined();
    expect(schermo().textContent).toContain('<b>x</b>');
    expect(schermo().querySelector('b')).toBeNull();
  });

  it('storico_annulla_voce_chiede_conferma', async () => {
    await apriStorico();
    bottone('Annulla', voce('Niente suggerimenti nel menu Start')).click();
    expect(schermo().textContent).toContain(
      'Vuoi annullare "Niente suggerimenti nel menu Start"? Il PC torna come prima per queste voci.',
    );
    expect(chiamate('ripristina')).toHaveLength(0);
    bottone('No').click();
    expect(schermo().textContent).not.toContain('Vuoi annullare');
    expect(chiamate('ripristina')).toHaveLength(0);
    bottone('Annulla', voce('Niente suggerimenti nel menu Start')).click();
    bottone("Sì").click();
    await vi.waitFor(() => expect(chiamate('ripristina')).toHaveLength(1));
    expect(chiamate('ripristina')[0]).toEqual({ tipo: 'ripristina', lingua: 'it', sessione: '20261205-102030-a1b2', voce: 'popup-suggerimenti-start' });
    await vi.waitFor(() => expect(chiamate('sessioni')).toHaveLength(2));
    await vi.waitFor(() => expect(schermo().querySelector('.esiti-ripristino').textContent).toContain('annullata'));
    expect(schermo().querySelector('.esiti-ripristino').textContent).toContain('Niente suggerimenti nel menu Start');
  });

  it('storico_annulla_sessione_senza_voce', async () => {
    await apriStorico();
    bottone('Annulla tutta la sessione', sessioni()[0]).click();
    expect(schermo().textContent).toContain('Vuoi annullare tutta la sessione del 05/12/2026 10:20? Il PC torna come prima per queste voci.');
    expect(chiamate('ripristina')).toHaveLength(0);
    bottone("Sì").click();
    await vi.waitFor(() => expect(chiamate('ripristina')).toHaveLength(1));
    const r = chiamate('ripristina')[0];
    expect(r).toEqual({ tipo: 'ripristina', lingua: 'it', sessione: '20261205-102030-a1b2' });
    expect('voce' in r).toBe(false);
  });

  it('storico_ripristina_errori_in_allarme', async () => {
    risposte.ripristina = busta(null, { ok: false, errori: ['Serve il permesso di amministratore: nessuna modifica fatta.'] });
    await apriStorico();
    bottone('Annulla', voce('Niente suggerimenti nel menu Start')).click();
    bottone("Sì").click();
    await vi.waitFor(() => expect(schermo().querySelector('[role="alert"]')).toBeTruthy());
    expect(schermo().querySelector('[role="alert"]').textContent).toContain('Serve il permesso di amministratore');
  });

  it('storico_bottoni_spenti_mentre_ripristina', async () => {
    let concludi;
    risposte.ripristina = () => new Promise((r) => { concludi = r; });
    await apriStorico();
    bottone('Annulla', voce('Niente suggerimenti nel menu Start')).click();
    bottone("Sì").click();
    await vi.waitFor(() => expect(chiamate('ripristina')).toHaveLength(1));
    const annulla = [...schermo().querySelectorAll('.elenco-storico button')];
    expect(annulla.length).toBeGreaterThan(0);
    for (const b of annulla) expect(b.disabled).toBe(true);
    concludi(busta([]));
    await vi.waitFor(() => expect(chiamate('sessioni')).toHaveLength(2));
    await vi.waitFor(() => expect(bottone('Annulla', voce('Niente suggerimenti nel menu Start')).disabled).toBe(false));
  });

  it('storico_un_ripristino_alla_volta', async () => {
    let concludi;
    risposte.ripristina = () => new Promise((r) => { concludi = r; });
    const ctx = await apriStorico();
    bottone('Annulla', voce('Niente suggerimenti nel menu Start')).click();
    bottone("Sì").click();
    await vi.waitFor(() => expect(chiamate('ripristina')).toHaveLength(1));
    // Indietro compreso: niente uscita e rientro con una lista nuova e Annulla accesi.
    for (const b of schermo().querySelectorAll('button')) expect(b.disabled, b.textContent).toBe(true);
    vaiA(ctx, 'storico');
    await vi.waitFor(() => expect(bottone('Annulla', voce('Niente suggerimenti nel menu Start'))).toBeTruthy());
    expect(bottone('Annulla', voce('Niente suggerimenti nel menu Start')).disabled).toBe(true);
    concludi(busta([]));
    await vi.waitFor(() => expect(bottone('Indietro').disabled).toBe(false));
    expect(chiamate('ripristina')).toHaveLength(1);
  });

  it('storico_voce_in_corso_si_annulla_e_non_e_non_applicata', async () => {
    const dati = fx('sessioni');
    Object.assign(dati.sessioni[0].voci[2], { esito: 'in-corso', etichetta: 'annullabile' });
    risposte.sessioni = busta(dati);
    await apriStorico();
    const v = voce("Disattiva l'invio dei dati di utilizzo a Microsoft");
    expect(v.textContent).not.toContain('non applicata');
    expect(bottone('Annulla', v)).toBeTruthy();
  });

  it('storico_voce_fermata_e_saltata', async () => {
    const dati = fx('sessioni');
    Object.assign(dati.sessioni[0].voci[2], { esito: 'saltato', errore: 'Fermato da te' });
    risposte.sessioni = busta(dati);
    await apriStorico();
    const v = voce("Disattiva l'invio dei dati di utilizzo a Microsoft");
    expect(v.querySelector('.nota').textContent).toBe(' saltata: Fermato da te');
    expect(v.textContent).not.toContain('non applicata');
    expect(bottone('Annulla', v)).toBeUndefined();
  });

  it('storico_dopo_riavvio_apre_confronto', async () => {
    await apriStorico();
    const [recente, vecchia] = sessioni();
    expect(recente.textContent).not.toContain('Confronto dopo il riavvio disponibile');
    expect(vecchia.textContent).toContain('Confronto dopo il riavvio disponibile');
    bottone('Confronto dopo il riavvio disponibile', vecchia).click();
    const grafico = schermo().querySelector('svg.grafico-confronto');
    expect(grafico).toBeTruthy();
    expect(grafico.getAttribute('aria-label')).toContain('RAM usata: prima 78,2 %, dopo 61 %');
    bottone('Torna allo storico').click();
    expect(sessioni()).toHaveLength(2);
  });

  it('storico_vuoto_e_errori', async () => {
    risposte.sessioni = busta({ sessioni: [], avvisi: [] });
    const ctx = { flusso: creaFlusso(), stato: { modalita: 'cliente' }, dati: {} };
    vaiA(ctx, 'storico');
    await vi.waitFor(() => expect(schermo().textContent).toContain('Nessuna modifica fatta finora.'));
    risposte.sessioni = busta(null, { ok: false, errori: ['<b>x</b>'] });
    vaiA(ctx, 'storico');
    await vi.waitFor(() => expect(schermo().querySelector('[role="alert"]')).toBeTruthy());
    expect(schermo().querySelector('b')).toBeNull();
  });

  it('storico_indietro_torna_da_dove_si_veniva', async () => {
    const ctx = await apriStorico();
    bottone('Indietro').click();
    expect(ctx.flusso.stato.passo).toBe('benvenuto');
  });

  it('etichetta_sessione_senza_id_tecnici', () => {
    const s = fx('sessioni').sessioni[0];
    expect(etichettaSessione(s)).toBe('05/12/2026 10:20 · 3 modifiche fatte, 1 errore');
    expect(etichettaSessione(s)).not.toContain('applica:');
    expect(conteggioSessione({ azioni: 1, fatte: 1, errori: 0, voci: [] })).toBe('1 modifica');
    expect(conteggioSessione({ azioni: 0, fatte: 0, errori: 0, voci: [] })).toBe('nessuna modifica');
    // Senza conteggi dal motore si ricava dalle voci.
    expect(conteggioSessione({ voci: [{ esito: 'fatto' }, { esito: 'errore' }] })).toBe('1 modifica fatta, 1 errore');
    // La descrizione leggibile resta, quella con gli id no.
    expect(etichettaSessione({
      creata: '2026-12-02T08:00:00', descrizione: 'diagnosi senza modifiche', azioni: 0, fatte: 0, errori: 0, voci: [],
    })).toBe('02/12/2026 08:00 · nessuna modifica · diagnosi senza modifiche');
    expect(titoliSessione(s)).toEqual([
      "Svuota i file temporanei dell'utente",
      'Niente suggerimenti nel menu Start',
      "Disattiva l'invio dei dati di utilizzo a Microsoft",
      'Svuota la memoria dei nomi di siti (DNS)',
    ]);
  });
});
