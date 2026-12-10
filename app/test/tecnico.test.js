import { describe, it, expect, vi, beforeEach } from 'vitest';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { el } from '../ui/js/dom.js';
import { creaFlusso } from '../ui/js/flusso.js';
import { vaiA } from '../ui/js/schermate-cliente.js';
import { tabella } from '../ui/js/tabella.js';
import { prestazioniScelte, deveContinuareRiparazione, righeDischi, vociCorrezioniSsd } from '../ui/js/schermate-tecnico.js';
import { avvia } from '../ui/js/main.js';

const CARTELLA = join(dirname(fileURLToPath(import.meta.url)), 'fixtures');
const fx = (nome) => JSON.parse(readFileSync(join(CARTELLA, `${nome}.json`), 'utf8'));
const busta = (dati, extra = {}) => ({
  strumento: 'VM ClearCheck', versione: '0.2.0', comando: 'x', ok: true, dati, errori: [], avvisi: [], ...extra,
});

const TECNICO = { livello: 'tecnico', modalita: 'tecnico', negozio: false, tecnico: { nome: 'Mario Rossi', id: 'VM-0001', scadenza: '2027-12-31' }, intestatario: { nome: 'Mario Rossi', id: 'VM-0001', scadenza: '2027-12-31' }, motivo_licenza: null, versione: '0.2.0' };
const CLIENTE = { livello: 'gratis', modalita: 'cliente', negozio: false, intestatario: null, tecnico: null, motivo_licenza: { codice: 'nessuna', data: null, dettaglio: null }, versione: '0.2.0' };

let invoke;
let dialog;
let risposte;

function rispondi(cmd, args) {
  const r = cmd === 'motore' ? risposte[args.richiesta.tipo] : risposte[cmd];
  if (r instanceof Error) return Promise.reject(r);
  if (typeof r === 'function') return r(cmd === 'motore' ? args.richiesta : args);
  return Promise.resolve(r);
}

const chiamate = (tipo) => invoke.mock.calls
  .filter(([c, a]) => c === 'motore' && a.richiesta.tipo === tipo).map(([, a]) => a.richiesta);
const schermo = () => document.getElementById('schermo');
const bottoni = (radice = document) => [...radice.querySelectorAll('button')];
const bottone = (testo, radice = document) => bottoni(radice).find((b) => b.textContent.trim().startsWith(testo));
const allarme = () => schermo().querySelector('[role="alert"]');
const colonna = (tab, i) => [...tab.querySelectorAll('tbody tr')].map((r) => r.children[i].textContent);

function nuovoCtx(stato = TECNICO, dati = {}) {
  return { flusso: creaFlusso(), stato, dati };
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
    stato_app: CLIENTE,
    punteggio: busta(fx('punteggio')),
    piano: busta(fx('piano')),
    domande: busta(fx('domande')),
    applica: busta(fx('applica')),
    avvio: busta(fx('avvio')),
    programmi: busta(fx('programmi')),
    pulizia: busta(fx('pulizia')),
    registro: busta(fx('registro')),
    consigli: busta(fx('consigli')),
    rete: busta(fx('rete')),
    monitora: busta(fx('rete')),
    sessioni: busta(fx('sessioni')),
    report: busta(fx('report')),
    salute: busta(fx('salute')),
    migrazione: (r) => Promise.resolve(busta(fx(r.fase === 'dopo' ? 'migrazione-dopo' : 'migrazione-prima'))),
    apri_link: null,
  };
  invoke = vi.fn(rispondi);
  dialog = { open: vi.fn(), save: vi.fn() };
  window.__TAURI__ = { core: { invoke }, dialog };
});

describe('badge e licenza', () => {
  it('badge_tecnico_mostra_nome_e_scadenza', async () => {
    risposte.stato_app = TECNICO;
    const ctx = await avvia();
    expect(document.getElementById('modalita').textContent).toBe('Tecnico: Mario Rossi (fino al 31/12/2027)');
    expect(bottone("Sblocca di piu'...")).toBeUndefined();
    expect(ctx.flusso.stato.passo).toBe('tecnico');
    const menu = document.getElementById('menu');
    expect(bottoni(menu).map((b) => b.textContent)).toEqual(['Home tecnico', 'Percorso guidato', 'Storico']);
    expect(document.getElementById('avviso-licenza').hidden).toBe(true);
  });

  it('cliente_vede_avviso_licenza_scaduta', async () => {
    risposte.stato_app = { ...CLIENTE, motivo_licenza: { codice: 'formato', data: null, dettaglio: '<b>x</b>' } };
    const ctx = await avvia();
    expect(document.getElementById('modalita').textContent).toBe('Gratis');
    const avviso = document.getElementById('avviso-licenza');
    expect(avviso.hidden).toBe(false);
    expect(avviso.textContent).toContain('File di licenza non valido: <b>x</b>.');
    expect(avviso.querySelector('b')).toBeNull();
    expect(ctx.flusso.stato.passo).toBe('benvenuto');
    expect(bottoni(document.getElementById('menu')).map((b) => b.textContent)).toEqual(['Storico']);
  });

  it('cliente_senza_licenza_nessun_avviso', async () => {
    await avvia();
    expect(document.getElementById('avviso-licenza').hidden).toBe(true);
    expect(bottone("Sblocca di piu'...")).toBeTruthy();
  });

  it('importa_licenza_aggiorna_badge', async () => {
    dialog.open.mockResolvedValue('E:\\tecnico.lic');
    risposte.importa_licenza = TECNICO;
    const ctx = await avvia();
    bottone("Sblocca di piu'...").click();
    const sblocca = bottone("Ho gia' una licenza", schermo());
    sblocca.click();
    await vi.waitFor(() => expect(document.getElementById('modalita').textContent).toBe('Tecnico: Mario Rossi (fino al 31/12/2027)'));
    expect(dialog.open).toHaveBeenCalledWith({ filters: [{ name: 'Licenza', extensions: ['lic'] }] });
    expect(invoke).toHaveBeenCalledWith('importa_licenza', { percorso: 'E:\\tecnico.lic' });
    expect(ctx.stato.modalita).toBe('tecnico');
    expect(ctx.flusso.stato.passo).toBe('tecnico');
    expect(bottone("Sblocca di piu'...")).toBeUndefined();
  });

  it('importa_licenza_non_valida_mostra_motivo', async () => {
    dialog.open.mockResolvedValue('E:\\tecnico.lic');
    risposte.importa_licenza = { ...CLIENTE, motivo_licenza: { codice: 'firma', data: null, dettaglio: null } };
    await avvia();
    bottone("Sblocca di piu'...").click();
    const sblocca = bottone("Ho gia' una licenza", schermo());
    sblocca.click();
    await vi.waitFor(() => expect(document.getElementById('avviso-licenza').textContent).toContain('Firma della licenza non valida.'));
    expect(document.getElementById('modalita').textContent).toBe('Gratis');
  });

  it('importa_licenza_rifiutata_mostra_errore', async () => {
    dialog.open.mockResolvedValue('E:\\tecnico.lic');
    risposte.importa_licenza = new Error('uac_rifiutato::Serve il permesso di amministratore: nessuna modifica fatta.');
    await avvia();
    bottone("Sblocca di piu'...").click();
    const sblocca = bottone("Ho gia' una licenza", schermo());
    sblocca.click();
    await vi.waitFor(() => expect(document.getElementById('avviso-licenza').textContent)
      .toContain('Serve il permesso di amministratore: nessuna modifica fatta.'));
  });

  it('sblocca_doppio_clic_una_sola_richiesta', async () => {
    let scegli;
    dialog.open.mockImplementation(() => new Promise((r) => { scegli = r; }));
    let concludi;
    risposte.importa_licenza = () => new Promise((r) => { concludi = r; });
    await avvia();
    bottone("Sblocca di piu'...").click();
    const sblocca = bottone("Ho gia' una licenza", schermo());
    sblocca.click();
    sblocca.click();
    expect(dialog.open).toHaveBeenCalledTimes(1);
    expect(sblocca.disabled).toBe(true);
    expect(bottone('Storico', document.getElementById('menu')).disabled).toBe(true);
    scegli('E:\\tecnico.lic');
    await vi.waitFor(() => expect(invoke.mock.calls.filter(([c]) => c === 'importa_licenza')).toHaveLength(1));
    sblocca.click();
    expect(dialog.open).toHaveBeenCalledTimes(1);
    concludi(TECNICO);
    await vi.waitFor(() => expect(document.getElementById('modalita').textContent).toBe('Tecnico: Mario Rossi (fino al 31/12/2027)'));
    expect(document.body.hasAttribute('data-occupato')).toBe(false);
    expect(bottone('Home tecnico', document.getElementById('menu')).disabled).toBe(false);
  });

  it('importa_licenza_annullata_non_chiama', async () => {
    dialog.open.mockResolvedValue(null);
    await avvia();
    bottone("Sblocca di piu'...").click();
    const sblocca = bottone("Ho gia' una licenza", schermo());
    sblocca.click();
    await vi.waitFor(() => expect(dialog.open).toHaveBeenCalled());
    await Promise.resolve();
    expect(invoke.mock.calls.some(([c]) => c === 'importa_licenza')).toBe(false);
  });
});

const CASA = {
  livello: 'casa', modalita: 'cliente', negozio: false, tecnico: null, motivo_licenza: null, versione: '0.5.0',
  intestatario: { nome: 'Anna Verdi', id: 'VM-0002', scadenza: '2099-12-31' },
};

describe('livelli', () => {
  it('badge_gratis_casa_tecnico', async () => {
    const badge = () => document.getElementById('modalita').textContent;
    risposte.stato_app = CLIENTE;
    await avvia();
    expect(badge()).toBe('Gratis');
    expect(bottone("Sblocca di piu'...")).toBeTruthy();
    risposte.stato_app = CASA;
    await avvia();
    expect(badge()).toBe('Casa: Anna Verdi');
    expect(bottone("Sblocca di piu'...")).toBeTruthy();
    risposte.stato_app = TECNICO;
    await avvia();
    expect(badge()).toBe('Tecnico: Mario Rossi (fino al 31/12/2027)');
    expect(bottone("Sblocca di piu'...")).toBeUndefined();
  });

  it('home_casa_mostra_strumenti_e_blocca_registro', async () => {
    risposte.stato_app = CASA;
    const ctx = await avvia();
    expect(ctx.flusso.stato.passo).toBe('tecnico');
    expect(schermo().querySelector('h1').textContent).toBe('Strumenti');
    // Casa non scade: la scadenza tecnica 2099 non si mostra.
    expect(schermo().textContent).toContain('Licenza di Anna Verdi (VM-0002), senza scadenza.');
    expect(schermo().textContent).not.toContain('2099');
    expect(bottoni(document.getElementById('menu')).map((b) => b.textContent)).toEqual(['Strumenti', 'Percorso guidato', 'Storico']);
    const registro = bottone('Registro', schermo());
    expect(registro.closest('li').classList.contains('tessera-bloccata')).toBe(true);
    expect(registro.closest('li').textContent).toContain('Disponibile con Tecnico');
    for (const t of ['Misura e punteggio', 'Servizi e piano completo', 'Rete', 'Consigli', 'Report']) {
      expect(bottone(t, schermo()).closest('li').classList.contains('tessera-bloccata')).toBe(true);
    }
    for (const t of ['Avvio', 'Programmi', 'Pulizia', 'Prestazioni', 'Salute dischi', 'Ripara Windows', 'Passaggio a SSD', 'Storico']) {
      expect(bottone(t, schermo()).closest('li').classList.contains('tessera-bloccata')).toBe(false);
    }
    // La tessera bloccata e' raggiungibile e porta a "Sblocca di piu'".
    registro.click();
    expect(ctx.flusso.stato.passo).toBe('sblocca');
    bottone('Indietro', schermo()).click();
    expect(ctx.flusso.stato.passo).toBe('tecnico');
    bottone('Pulizia', schermo()).click();
    expect(ctx.flusso.stato.passo).toBe('tecnico-pulizia');
    expect(bottone('Strumenti', schermo())).toBeTruthy();
  });

  async function applicaPulizia(stato) {
    const ctx = nuovoCtx(stato);
    vaiA(ctx, 'tecnico-pulizia');
    await vi.waitFor(() => expect(bottone('Libera spazio', schermo())).toBeTruthy());
    bottone('Libera spazio', schermo()).click();
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(schermo().textContent).toContain('Fatto'));
    return ctx;
  }

  it('casa_dopo_applica_niente_crea_il_report', async () => {
    await applicaPulizia(CASA);
    expect(bottone('Crea il report', schermo())).toBeUndefined();
    expect(bottone('Storico', schermo())).toBeTruthy();
  });

  it('tecnico_dopo_applica_ha_crea_il_report', async () => {
    await applicaPulizia(TECNICO);
    expect(bottone('Crea il report', schermo())).toBeTruthy();
  });

  it('guardia_casa_non_apre_registro', () => {
    const ctx = nuovoCtx(CASA);
    vaiA(ctx, 'tecnico-registro');
    expect(ctx.flusso.stato.passo).toBe('tecnico');
    expect(schermo().querySelector('h1').textContent).toBe('Strumenti');
    vaiA(ctx, 'tecnico-applico');
    expect(ctx.flusso.stato.passo).toBe('tecnico');
  });

  it('guardia_gratis_non_apre_pulizia', () => {
    const ctx = nuovoCtx(CLIENTE);
    vaiA(ctx, 'tecnico-pulizia');
    expect(ctx.flusso.stato.passo).toBe('benvenuto');
  });

  it('guardia_gratis_non_apre_la_home_tecnico', () => {
    const ctx = nuovoCtx(CLIENTE);
    vaiA(ctx, 'tecnico');
    expect(ctx.flusso.stato.passo).toBe('benvenuto');
  });

  it('home_tecnico_tutte_attive', async () => {
    risposte.stato_app = TECNICO;
    await avvia();
    expect(schermo().querySelector('h1').textContent).toBe('Home tecnico');
    expect(bottoni(schermo()).every((b) => !b.disabled)).toBe(true);
    expect(schermo().textContent).not.toContain('Disponibile con Tecnico');
  });
});

describe('tabella', () => {
  it('tabella_ordina_numeri_e_testo_con_aria_sort', () => {
    const t = tabella(
      [{ titolo: 'Nome', campo: 'nome' }, { titolo: 'Valore', campo: 'v' }],
      [{ nome: 'beta', v: 10 }, { nome: 'Alfa', v: 9 }, { nome: 'èco', v: null }, { nome: 'delta', v: 100 }],
    );
    const th = t.querySelectorAll('th');
    expect(th[0].getAttribute('aria-sort')).toBe('none');
    th[1].querySelector('button').click();
    expect(colonna(t, 1)).toEqual(['9', '10', '100', '-']);
    expect(th[1].getAttribute('aria-sort')).toBe('ascending');
    th[1].querySelector('button').click();
    expect(colonna(t, 1)).toEqual(['100', '10', '9', '-']);
    expect(th[1].getAttribute('aria-sort')).toBe('descending');
    th[0].querySelector('button').click();
    expect(colonna(t, 0)).toEqual(['Alfa', 'beta', 'delta', 'èco']);
    expect(th[0].getAttribute('aria-sort')).toBe('ascending');
    expect(th[1].getAttribute('aria-sort')).toBe('none');
  });

  it('tabella_vuota_lo_dice', () => {
    const t = tabella([{ titolo: 'Nome', campo: 'nome' }], []);
    expect(t.textContent).toContain('Nessun elemento.');
  });
});

describe('schermate tecnico', () => {
  async function apri(passo, ctx = nuovoCtx()) {
    vaiA(ctx, passo);
    await vi.waitFor(() => expect(schermo().querySelector('table')).toBeTruthy());
    return ctx;
  }

  it('home_tecnico_ha_le_tessere', () => {
    const ctx = nuovoCtx();
    vaiA(ctx, 'tecnico');
    const testi = bottoni(schermo()).map((b) => b.textContent);
    expect(testi).toEqual(expect.arrayContaining([
      'Misura e punteggio', 'Servizi e piano completo', 'Avvio', 'Programmi', 'Pulizia', 'Registro', 'Rete', 'Consigli', 'Report', 'Storico',
      'Prestazioni', 'Salute dischi', 'Ripara Windows', 'Passaggio a SSD',
    ]));
    // Le quattro nuove vengono subito dopo Pulizia.
    const iPulizia = testi.indexOf('Pulizia');
    expect(testi.slice(iPulizia + 1, iPulizia + 5)).toEqual(['Prestazioni', 'Salute dischi', 'Ripara Windows', 'Passaggio a SSD']);
    bottone('Programmi', schermo()).click();
    expect(ctx.flusso.stato.passo).toBe('tecnico-programmi');
  });

  it('tabella_programmi_ordinabile', async () => {
    await apri('tecnico-programmi');
    expect(chiamate('programmi')).toEqual([{ tipo: 'programmi', lingua: 'it' }]);
    const t = schermo().querySelector('table');
    const intestazioni = [...t.querySelectorAll('th')].map((h) => h.textContent);
    const iNome = intestazioni.indexOf('Nome');
    const iDim = intestazioni.indexOf('Dimensione (MB)');
    bottone('Nome', t).click();
    expect(colonna(t, iNome)).toEqual(['<b>x</b>', '7-Zip 23.01 (x64)', 'Microsoft.BingNews', 'Zoom Workplace']);
    bottone('Nome', t).click();
    expect(colonna(t, iNome)).toEqual(['Zoom Workplace', 'Microsoft.BingNews', '7-Zip 23.01 (x64)', '<b>x</b>']);
    bottone('Dimensione (MB)', t).click();
    expect(colonna(t, iDim)).toEqual(['5,4', '9,8', '120', '-']);
    expect(t.querySelectorAll('th')[iDim].getAttribute('aria-sort')).toBe('ascending');
  });

  it('programmi_nome_ostile_resta_testo', async () => {
    await apri('tecnico-programmi');
    expect(schermo().textContent).toContain('<b>x</b>');
    expect(schermo().querySelector('b')).toBeNull();
    expect(schermo().textContent).toContain('da-evitare, antivirus-doppio');
  });

  it('avvio_pulizia_consigli_mostrano_i_dati', async () => {
    await apri('tecnico-avvio');
    expect(schermo().textContent).toContain('OneDrive');
    expect(schermo().querySelector('b')).toBeNull();
    await apri('tecnico-pulizia');
    expect(schermo().textContent).toContain('1,5 GB');
    expect(schermo().textContent).toContain('Totale: 2,2 GB in 2089 file');
    expect(schermo().querySelector('b')).toBeNull();
    await apri('tecnico-consigli');
    expect(schermo().textContent).toContain('Disco lento');
    expect(schermo().querySelector('b')).toBeNull();
  });

  it('pulizia_libera_spazio_applica_le_voci_segnate', async () => {
    const ctx = await apri('tecnico-pulizia');
    await vi.waitFor(() => expect(bottone('Libera spazio', schermo())).toBeTruthy());
    const caselle = [...schermo().querySelectorAll('input[name="scelta"]')];
    // Solo le voci che il piano sa pulire; il Cestino c'e' ma non e' segnato.
    expect(caselle.map((c) => [c.value, c.checked])).toEqual([
      ['pulizia-temp-utente', true], ['pulizia-cestino', false]]);
    bottone('Libera spazio', schermo()).click();
    expect(chiamate('applica')).toHaveLength(0);
    expect(schermo().textContent).toContain("non si puo' annullare");
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(schermo().textContent).toContain('Fatto'));
    expect(chiamate('applica')).toEqual([{ tipo: 'applica', lingua: 'it', azioni: ['pulizia-temp-utente'], profilo: { etichette: [], sintomi: [] } }]);
    expect(ctx.dati.sessione.id).toBe('20261205-102030-a1b2');
    // Dopo l'applicazione l'elenco si rilegge.
    await vi.waitFor(() => expect(chiamate('pulizia')).toHaveLength(2));
  });

  it('pulizia_niente_segnato_non_chiama', async () => {
    await apri('tecnico-pulizia');
    await vi.waitFor(() => expect(bottone('Libera spazio', schermo())).toBeTruthy());
    schermo().querySelectorAll('input[name="scelta"]').forEach((c) => { c.checked = false; });
    bottone('Libera spazio', schermo()).click();
    expect(allarme().textContent).toContain('Segna almeno una voce');
    expect(chiamate('applica')).toHaveLength(0);
  });

  it('pulizia_annulla_non_chiama_e_uac_rifiutato_lo_dice', async () => {
    risposte.applica = busta(null, { ok: false, errori: ['Serve il permesso di amministratore: nessuna modifica fatta.'] });
    await apri('tecnico-pulizia');
    await vi.waitFor(() => expect(bottone('Libera spazio', schermo())).toBeTruthy());
    bottone('Libera spazio', schermo()).click();
    bottone('Annulla', schermo()).click();
    expect(chiamate('applica')).toHaveLength(0);
    bottone('Libera spazio', schermo()).click();
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(allarme()).toBeTruthy());
    expect(allarme().textContent).toContain('permesso di amministratore');
  });

  it('applicaIn mostra la fase e Ferma', async () => {
    let concludi;
    risposte.applica = () => new Promise((r) => { concludi = r; });
    risposte.avanzamento_applica = null;
    risposte.ferma_applica = true;
    await apri('tecnico-pulizia');
    await vi.waitFor(() => expect(bottone('Libera spazio', schermo())).toBeTruthy());
    vi.useFakeTimers();
    try {
      bottone('Libera spazio', schermo()).click();
      bottone('Procedi', schermo()).click();
      await vi.advanceTimersByTimeAsync(1000);
      expect(chiamate('applica')).toHaveLength(1);
      // Il titolo dell'attesa resta quello del modulo, la fase sotto.
      expect(schermo().querySelector('.attesa-titolo').textContent).toContain('Applico le modifiche scelte');
      expect(schermo().querySelector('.fase-applica').textContent).toBe('Preparo le modifiche...');
      expect(bottone('Ferma', schermo())).toBeUndefined();
      risposte.avanzamento_applica = { fase: 'ripristino', indice: 0, totale: 1, titolo: '', tipo: '' };
      await vi.advanceTimersByTimeAsync(1000);
      expect(schermo().querySelector('.fase-applica').textContent).toBe('Creo il punto di ripristino...');
      expect(bottone('Ferma', schermo()).disabled).toBe(false);
      expect(bottone('Home tecnico', schermo()).disabled).toBe(true);
      bottone('Ferma', schermo()).click();
      await vi.advanceTimersByTimeAsync(0);
      expect(invoke.mock.calls.filter(([c]) => c === 'ferma_applica')).toHaveLength(1);
      expect(schermo().querySelector('.stato-ferma').textContent).toBe('Mi fermo appena finisce la modifica in corso...');
      concludi(busta(fx('applica')));
      await vi.advanceTimersByTimeAsync(0);
      expect(schermo().textContent).toContain('Fatto');
      expect(schermo().querySelector('.fase-applica')).toBeNull();
      const letture = invoke.mock.calls.filter(([c]) => c === 'avanzamento_applica').length;
      await vi.advanceTimersByTimeAsync(3000);
      expect(invoke.mock.calls.filter(([c]) => c === 'avanzamento_applica')).toHaveLength(letture);
    } finally {
      vi.useRealTimers();
    }
  });

  it('tabella esiti: saltato diventa saltata', async () => {
    const s = fx('applica');
    s.voci = [
      { id_azione: 'pulizia-temp-utente', titolo: 'Svuota i file temporanei', esito: 'fatto', errore: null },
      { id_azione: 'pulizia-cestino', titolo: 'Svuota il Cestino', esito: 'saltato', errore: 'Fermato da te' },
    ];
    risposte.applica = busta(s);
    await apri('tecnico-pulizia');
    await vi.waitFor(() => expect(bottone('Libera spazio', schermo())).toBeTruthy());
    bottone('Libera spazio', schermo()).click();
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(schermo().textContent).toContain('Fatto'));
    const tab = [...schermo().querySelectorAll('table')].find((t) => t.textContent.includes('Esito'));
    const righe = [...tab.querySelectorAll('tbody tr')].map((r) => [...r.children].map((c) => c.textContent));
    expect(righe.find((r) => r[0] === 'Svuota il Cestino').slice(1, 3)).toEqual(['saltata', 'Fermato da te']);
    expect(righe.find((r) => r[0] === 'Svuota i file temporanei')[1]).toBe('fatta');
  });

  it('avvio_mostra_parere_e_disattiva_i_segnati', async () => {
    risposte.piano = busta([
      { id: 'avvio-run-macchina-b-x-b', modulo: 'avvio', titolo: 'Non avviare <b>x</b> all\'accensione', livello: 'avanzata', tipo: 'avvio-run', annullabile: true },
      { id: 'avvio-attivita-adobe-acrobat-update-task', modulo: 'avvio', titolo: 'x', livello: 'sicura', tipo: 'attivita', annullabile: true },
    ]);
    await apri('tecnico-avvio');
    await vi.waitFor(() => expect(bottone('Disattiva i segnati', schermo())).toBeTruthy());
    const testo = schermo().textContent;
    expect(testo).toContain('Lascia attivo (serve a Windows o al PC)');
    expect(testo).toContain('Comando sospetto: controlla prima di disattivare');
    expect(testo).toContain("Gia' disattivato");
    expect(schermo().querySelector('b')).toBeNull();
    // La voce gia' spenta non ha casella anche se il piano la elenca; quella
    // sospetta ha la casella ma non parte segnata: la segna chi ha controllato.
    const caselle = [...schermo().querySelectorAll('input[name="scelta"]')];
    expect(caselle.map((c) => [c.value, c.checked])).toEqual([['avvio-run-macchina-b-x-b', false]]);
    caselle[0].checked = true;
    bottone('Disattiva i segnati', schermo()).click();
    expect(schermo().textContent).toContain('si riattivano dallo Storico');
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(1));
    expect(chiamate('applica')[0].azioni).toEqual(['avvio-run-macchina-b-x-b']);
  });

  it('avvio_senza_piano_mostra_la_tabella_e_l_errore', async () => {
    risposte.piano = busta(null, { ok: false, errori: ['piano non disponibile'] });
    await apri('tecnico-avvio');
    await vi.waitFor(() => expect(bottone('Disattiva i segnati', schermo())).toBeTruthy());
    expect(schermo().textContent).toContain('OneDrive');
    expect(schermo().textContent).toContain('piano non disponibile');
    expect(schermo().querySelectorAll('input[name="scelta"]')).toHaveLength(0);
  });

  it('rete_dopo_la_diagnosi_propone_le_soluzioni', async () => {
    risposte.piano = busta([
      { id: 'rete-flush-dns', modulo: 'rete', titolo: 'Svuota la memoria dei nomi di siti (DNS)', livello: 'sicura', riavvio: false, spiegazione: 'x' },
      { id: 'rete-reset-winsock', modulo: 'rete', titolo: 'Ripristina Winsock', livello: 'avanzata', riavvio: true, spiegazione: 'y' },
      { id: 'pulizia-temp-utente', modulo: 'pulizia', titolo: 'Temp', livello: 'sicura' },
    ]);
    vaiA(nuovoCtx(), 'tecnico-rete');
    bottone('Controlla la rete', schermo()).click();
    await vi.waitFor(() => expect(bottone('Applica le soluzioni segnate', schermo())).toBeTruthy());
    // La diagnosi ha problemi: la voce sicura e' segnata, il ripristino avanzato no, la pulizia non c'e'.
    const caselle = [...schermo().querySelectorAll('input[name="scelta"]')];
    expect(caselle.map((c) => [c.value, c.checked])).toEqual([['rete-flush-dns', true], ['rete-reset-winsock', false]]);
    expect(schermo().textContent).toContain('Cosa fare');
    bottone('Applica le soluzioni segnate', schermo()).click();
    expect(schermo().textContent).toContain('non si annullano');
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(1));
    expect(chiamate('applica')[0].azioni).toEqual(['rete-flush-dns']);
    await vi.waitFor(() => expect(schermo().textContent).toContain('Fatto'));
  });

  it('rete_senza_problemi_niente_segnato', async () => {
    risposte.rete = busta({ risultati: [{ stato: 'OK', categoria: 'DNS', titolo: 'ok', messaggio: 'ok' }] });
    risposte.piano = busta([{ id: 'rete-flush-dns', modulo: 'rete', titolo: 'DNS', livello: 'sicura' }]);
    vaiA(nuovoCtx(), 'tecnico-rete');
    bottone('Controlla la rete', schermo()).click();
    await vi.waitFor(() => expect(bottone('Applica le soluzioni segnate', schermo())).toBeTruthy());
    expect(schermo().querySelector('input[name="scelta"]').checked).toBe(false);
  });

  it('celle_in_blocchi_con_larghezza_limitata', async () => {
    await apri('tecnico-consigli');
    expect(schermo().querySelectorAll('td > .cella').length).toBeGreaterThan(0);
  });

  it('registro_orfane_segnate_sospette_no_ed_elimina', async () => {
    risposte.piano = busta(fx('registro').map((r) => ({ id: r.id, modulo: 'registro', titolo: r.nome, livello: 'avanzata', tipo: 'registro-elimina', annullabile: true })));
    await apri('tecnico-registro');
    await vi.waitFor(() => expect(bottone('Elimina le voci segnate', schermo())).toBeTruthy());
    expect(schermo().querySelector('b')).toBeNull();
    expect(schermo().textContent).toContain('Sospetta: controlla prima');
    expect(schermo().textContent).toContain('Programmi installati');
    const caselle = [...schermo().querySelectorAll('input[name="scelta"]')];
    expect(caselle.filter((c) => c.checked).map((c) => c.value).sort()).toEqual([
      'registro-avvio-hkcu-vecchio-84d2d0fb', 'registro-disinstalla-hklm-app1-dda344e5']);
    bottone('Elimina le voci segnate', schermo()).click();
    expect(schermo().textContent).toContain('si rimettono dallo Storico');
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(1));
    expect(chiamate('applica')[0].azioni.sort()).toEqual([
      'registro-avvio-hkcu-vecchio-84d2d0fb', 'registro-disinstalla-hklm-app1-dda344e5']);
  });

  it('registro_vuoto_lo_dice', async () => {
    risposte.registro = busta([]);
    vaiA(nuovoCtx(), 'tecnico-registro');
    await vi.waitFor(() => expect(schermo().textContent).toContain('il registro e\' a posto'));
  });

  it('consigli_portano_alla_pulizia', async () => {
    const ctx = await apri('tecnico-consigli');
    // La voce col codice disco_quasi_pieno porta alla pulizia.
    bottone('Libera spazio', schermo()).click();
    expect(ctx.flusso.stato.passo).toBe('tecnico-pulizia');
  });

  it('consigli_senza_codice_disco_niente_libera_spazio', async () => {
    // Decide il codice, non il testo: titolo e messaggio sul disco non bastano.
    risposte.consigli = busta([
      { categoria: 'Spazio', titolo: 'Disco quasi pieno', stato: 'WARN', messaggio: 'Resta poco spazio libero.', dettagli: '', azione: '' },
    ]);
    const ctx = await apri('tecnico-consigli');
    expect(bottone('Libera spazio', schermo())).toBeUndefined();
    bottone("Programmi all'avvio", schermo()).click();
    expect(ctx.flusso.stato.passo).toBe('tecnico-avvio');
  });

  it('misura_mostra_punteggio_numeri_e_penalita', async () => {
    await apri('tecnico-misura');
    expect(schermo().textContent).toContain('48');
    expect(schermo().textContent).toContain('71,4');
    expect(schermo().textContent).toContain('Il PC impiega 48.3 secondi ad avviarsi (oltre 30).');
    expect(schermo().querySelectorAll('table').length).toBe(2);
    expect(schermo().querySelector('b')).toBeNull();
  });

  it('modulo_busta_con_errori_mostra_allarme', async () => {
    risposte.avvio = busta(null, { ok: false, errori: ['Errore dello strumento: <b>x</b>'] });
    vaiA(nuovoCtx(), 'tecnico-avvio');
    await vi.waitFor(() => expect(allarme()).toBeTruthy());
    expect(allarme().textContent).toContain('Errore dello strumento: <b>x</b>');
    expect(bottone('Riprova', schermo())).toBeTruthy();
  });

  it('rete_completa_e_monitora_con_parametri', async () => {
    const ctx = nuovoCtx();
    vaiA(ctx, 'tecnico-rete');
    const completa = schermo().querySelector('input[type="checkbox"]');
    expect(completa.closest('label').textContent).toContain('Diagnosi completa');
    expect(schermo().querySelector('input[name="minuti"]').value).toBe('5');
    expect(schermo().querySelector('input[name="intervallo"]').value).toBe('30');
    completa.checked = true;
    bottone('Controlla la rete', schermo()).click();
    await vi.waitFor(() => expect(schermo().querySelector('table')).toBeTruthy());
    expect(chiamate('rete')).toEqual([{ tipo: 'rete', lingua: 'it', completa: true }]);
    schermo().querySelector('input[name="minuti"]').value = '10';
    schermo().querySelector('input[name="intervallo"]').value = '60';
    bottone('Monitora', schermo()).click();
    await vi.waitFor(() => expect(chiamate('monitora')).toEqual([{ tipo: 'monitora', lingua: 'it', minuti: 10, intervallo: 60 }]));
  });

  it('rete_in_corso_blocca_gli_altri_bottoni', async () => {
    let concludi;
    risposte.monitora = () => new Promise((r) => { concludi = r; });
    vaiA(nuovoCtx(), 'tecnico-rete');
    bottone('Monitora', schermo()).click();
    expect(bottone('Controlla la rete', schermo()).disabled).toBe(true);
    expect(bottone('Monitora', schermo()).disabled).toBe(true);
    // Anche l'uscita dalla schermata: nessuna applicazione mentre il monitoraggio e' in corso.
    expect(bottone('Home tecnico', schermo()).disabled).toBe(true);
    concludi(busta(fx('rete')));
    await vi.waitFor(() => expect(bottone('Controlla la rete', schermo()).disabled).toBe(false));
    expect(bottone('Home tecnico', schermo()).disabled).toBe(false);
  });

  it('rete_monitora_valori_non_validi_non_chiama', () => {
    vaiA(nuovoCtx(), 'tecnico-rete');
    schermo().querySelector('input[name="minuti"]').value = '0';
    bottone('Monitora', schermo()).click();
    expect(allarme().textContent).toContain('minuti');
    expect(chiamate('monitora')).toHaveLength(0);
  });

  it('piano_tecnico_profilo_da_caselle_e_livello', async () => {
    const ctx = nuovoCtx();
    vaiA(ctx, 'tecnico-piano');
    await vi.waitFor(() => expect(bottone('Prepara il piano', schermo())).toBeTruthy());
    const casella = (valore) => schermo().querySelector(`input[type="checkbox"][value="${valore}"]`);
    casella('stampa').checked = true;
    casella('internet').checked = true;
    bottone('Prepara il piano', schermo()).click();
    await vi.waitFor(() => expect(schermo().querySelector('.elenco-piano')).toBeTruthy());
    expect(chiamate('piano')[0]).toEqual({ tipo: 'piano', lingua: 'it', profilo: { etichette: ['stampa'], sintomi: ['internet'] } });
    expect(schermo().querySelector('.livello')).toBeTruthy();
    expect(schermo().textContent).toContain('sicura');
  });

  it('piano_tecnico_domande_in_schede_con_conteggi', async () => {
    vaiA(nuovoCtx(), 'tecnico-piano');
    await vi.waitFor(() => expect(bottone('Prepara il piano', schermo())).toBeTruthy());
    // Due schede con titolo interno e aiuto, niente fieldset/legend.
    expect(schermo().querySelector('fieldset')).toBeNull();
    const gruppi = [...schermo().querySelectorAll('.gruppo-domande')];
    expect(gruppi).toHaveLength(2);
    expect(gruppi[0].querySelector('h2').textContent).toBe('Il PC');
    expect(gruppi[0].querySelector('.gruppo-aiuto').textContent).toContain('non toccare ciò che usi');
    expect(gruppi[1].querySelector('h2').textContent).toBe('I problemi');
    // Ogni opzione e' una riga-label con casella e testo; i conteggi partono da zero e seguono le scelte.
    const conteggi = () => [...schermo().querySelectorAll('.gruppo-conteggio')].map((n) => n.textContent);
    expect(conteggi()).toEqual(['0 selezionate', '0 selezionati']);
    const riga = schermo().querySelector('label.opzione input[value="stampa"]').closest('label.opzione');
    expect(riga.querySelector('.testo-opzione').textContent).toContain('stampante');
    const segna = (valore) => {
      const input = schermo().querySelector(`input[type="checkbox"][value="${valore}"]`);
      input.checked = true;
      input.dispatchEvent(new Event('change', { bubbles: true }));
    };
    segna('stampa');
    expect(conteggi()).toEqual(['1 selezionata', '0 selezionati']);
    segna('bluetooth');
    segna('internet');
    expect(conteggi()).toEqual(['2 selezionate', '1 selezionato']);
    // Nessuna chiave grezza a schermo.
    expect(schermo().textContent).not.toContain('pianoTecnico.');
  });

  it("piano tecnico mostra le lunghe con l'etichetta", async () => {
    risposte.piano = busta([
      voce('prestazioni-widget', 'prestazioni', 'sicura'),
      voce('riparazione-dism', 'riparazione', 'avanzata', { annullabile: false, lunga: true }),
    ]);
    vaiA(nuovoCtx(), 'tecnico-piano');
    await vi.waitFor(() => expect(bottone('Prepara il piano', schermo())).toBeTruthy());
    bottone('Prepara il piano', schermo()).click();
    await vi.waitFor(() => expect(schermo().querySelector('.elenco-piano')).toBeTruthy());
    const righe = [...schermo().querySelectorAll('.elenco-piano li')];
    expect(righe).toHaveLength(2);
    expect(righe[0].querySelector('.etichetta-lunga')).toBeNull();
    const et = righe[1].querySelector('.etichetta-lunga');
    expect(et).toBeTruthy();
    expect(et.textContent).toBe("Lunga: fino a un'ora");
  });

  it('piano_tecnico_applica_e_mostra_esiti', async () => {
    const ctx = nuovoCtx();
    vaiA(ctx, 'tecnico-piano');
    await vi.waitFor(() => expect(bottone('Prepara il piano', schermo())).toBeTruthy());
    bottone('Prepara il piano', schermo()).click();
    await vi.waitFor(() => expect(bottone('Applica le modifiche scelte', schermo())).toBeTruthy());
    bottone('Applica le modifiche scelte', schermo()).click();
    // Ci sono voci non annullabili: serve la seconda conferma.
    expect(chiamate('applica')).toHaveLength(0);
    bottone('Ho capito, procedi', schermo()).click();
    await vi.waitFor(() => expect(ctx.flusso.stato.passo).toBe('tecnico-applico'));
    await vi.waitFor(() => expect(schermo().querySelector('table')).toBeTruthy());
    expect(chiamate('applica')).toHaveLength(1);
    expect(chiamate('punteggio')).toHaveLength(0);
    expect(schermo().textContent).toContain('Svuota i file temporanei');
    bottone('Crea il report', schermo()).click();
    expect(ctx.flusso.stato.passo).toBe('tecnico-report');
  });

  async function applicaDalPianoTecnico(ctx) {
    vaiA(ctx, 'tecnico-piano');
    await vi.waitFor(() => expect(bottone('Prepara il piano', schermo())).toBeTruthy());
    bottone('Prepara il piano', schermo()).click();
    await vi.waitFor(() => expect(bottone('Applica le modifiche scelte', schermo())).toBeTruthy());
    bottone('Applica le modifiche scelte', schermo()).click();
    bottone('Ho capito, procedi', schermo()).click();
  }

  it('tecnico_storico_e_indietro_non_riapplica', async () => {
    const ctx = nuovoCtx();
    await applicaDalPianoTecnico(ctx);
    await vi.waitFor(() => expect(bottone('Crea il report', schermo())).toBeTruthy());
    bottone('Storico', schermo()).click();
    expect(ctx.flusso.stato.passo).toBe('storico');
    await vi.waitFor(() => expect(bottone('Indietro', schermo())).toBeTruthy());
    bottone('Indietro', schermo()).click();
    await Promise.resolve();
    await new Promise((r) => setTimeout(r, 20));
    expect(chiamate('applica')).toHaveLength(1);
    expect(ctx.flusso.stato.passo).not.toBe('tecnico-applico');
    // Ridisegnare il risultato non riapplica.
    vaiA(ctx, 'tecnico-applico');
    await new Promise((r) => setTimeout(r, 20));
    expect(chiamate('applica')).toHaveLength(1);
  });

  it('tecnico_dopo_applica_il_piano_si_ricarica', async () => {
    const ctx = nuovoCtx();
    await applicaDalPianoTecnico(ctx);
    await vi.waitFor(() => expect(bottone('Crea il report', schermo())).toBeTruthy());
    expect(ctx.dati.piano).toBeUndefined();
    expect(ctx.dati.scelte).toBeUndefined();
    vaiA(ctx, 'tecnico-piano');
    await vi.waitFor(() => expect(bottone('Prepara il piano', schermo())).toBeTruthy());
    expect(schermo().querySelector('.elenco-piano')).toBeNull();
    // Un nuovo piano confermato si applica di nuovo.
    bottone('Prepara il piano', schermo()).click();
    await vi.waitFor(() => expect(bottone('Applica le modifiche scelte', schermo())).toBeTruthy());
    bottone('Applica le modifiche scelte', schermo()).click();
    bottone('Ho capito, procedi', schermo()).click();
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(2));
  });

  it('menu_spento_mentre_applica', async () => {
    risposte.stato_app = TECNICO;
    let concludi;
    risposte.applica = () => new Promise((r) => { concludi = r; });
    const ctx = await avvia();
    await applicaDalPianoTecnico(ctx);
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(1));
    const menu = bottoni(document.getElementById('menu'));
    expect(menu.length).toBe(3);
    for (const b of menu) expect(b.disabled).toBe(true);
    concludi(busta(fx('applica')));
    await vi.waitFor(() => expect(bottone('Crea il report', schermo())).toBeTruthy());
    for (const b of bottoni(document.getElementById('menu'))) expect(b.disabled).toBe(false);
  });

  it('cliente_storico_dal_menu_e_indietro_non_riapplica', async () => {
    let concludi;
    risposte.applica = () => new Promise((r) => { concludi = r; });
    const ctx = await avvia();
    Object.assign(ctx.dati, { piano: fx('piano'), scelte: new Set(['rete-flush-dns']), profilo: { etichette: [], sintomi: [] } });
    ctx.flusso.vai('piano');
    vaiA(ctx, 'applico');
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(1));
    // Mentre applica il menu e lo sblocco sono spenti.
    expect(bottone('Storico', document.getElementById('menu')).disabled).toBe(true);
    expect(bottone("Sblocca di piu'...").disabled).toBe(true);
    // Un secondo disegno della schermata non lancia un'altra applicazione.
    vaiA(ctx, 'applico');
    concludi(busta(fx('applica')));
    await vi.waitFor(() => expect(ctx.flusso.stato.passo).toBe('prima-dopo'));
    expect(bottone('Storico', document.getElementById('menu')).disabled).toBe(false);
    bottone('Storico', document.getElementById('menu')).click();
    await vi.waitFor(() => expect(bottone('Indietro', schermo())).toBeTruthy());
    bottone('Indietro', schermo()).click();
    expect(ctx.flusso.stato.passo).toBe('prima-dopo');
    await new Promise((r) => setTimeout(r, 20));
    expect(chiamate('applica')).toHaveLength(1);
  });

  it('durante_applica_ogni_bottone_e_spento', async () => {
    risposte.stato_app = TECNICO;
    let concludi;
    risposte.applica = () => new Promise((r) => { concludi = r; });
    const ctx = await avvia();
    await applicaDalPianoTecnico(ctx);
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(1));
    // Anche il "Home tecnico" della pagina, non solo il menu.
    expect(bottone('Home tecnico', schermo()).disabled).toBe(true);
    for (const b of bottoni()) expect(b.disabled, b.textContent).toBe(true);
    // Le schermate disegnate nel frattempo nascono con i bottoni spenti (tessere, Annulla e Indietro dello storico).
    vaiA(ctx, 'tecnico');
    expect(bottoni(schermo()).length).toBeGreaterThan(0);
    for (const b of bottoni(schermo())) expect(b.disabled, b.textContent).toBe(true);
    vaiA(ctx, 'storico');
    await vi.waitFor(() => expect(bottone('Annulla', schermo())).toBeTruthy());
    for (const b of bottoni(schermo())) expect(b.disabled, b.textContent).toBe(true);
    bottone('Annulla', schermo()).click();
    expect(bottone("Sì", schermo())).toBeUndefined();
    expect(chiamate('ripristina')).toHaveLength(0);
    concludi(busta(fx('applica')));
    await vi.waitFor(() => expect(bottone('Indietro', schermo()).disabled).toBe(false));
    expect(bottone('Annulla', schermo()).disabled).toBe(false);
    for (const b of bottoni(document.getElementById('menu'))) expect(b.disabled).toBe(false);
  });

  it('applica_riuscita_azzera_il_piano_anche_lontano_dal_risultato', async () => {
    let concludi;
    risposte.applica = () => new Promise((r) => { concludi = r; });
    const ctx = nuovoCtx();
    await applicaDalPianoTecnico(ctx);
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(1));
    // Mentre applica, il piano mostra l'attesa invece di un Applica che non fa niente.
    vaiA(ctx, 'tecnico-piano');
    expect(schermo().textContent).toContain('Sto ancora applicando le modifiche precedenti...');
    expect(bottone('Applica le modifiche scelte', schermo()).disabled).toBe(true);
    concludi(busta(fx('applica')));
    await vi.waitFor(() => expect(ctx.dati.piano).toBeUndefined());
    expect(ctx.dati.scelte).toBeUndefined();
    vaiA(ctx, 'tecnico-piano');
    await vi.waitFor(() => expect(bottone('Prepara il piano', schermo())).toBeTruthy());
    expect(schermo().querySelector('.elenco-piano')).toBeNull();
    expect(chiamate('applica')).toHaveLength(1);
  });

  it('report_tecnico_nome_non_modificabile', async () => {
    const ctx = nuovoCtx();
    vaiA(ctx, 'tecnico-report');
    await vi.waitFor(() => expect(schermo().querySelectorAll('select option')).toHaveLength(2));
    const opzioni = [...schermo().querySelectorAll('select option')].map((o) => o.value);
    expect(opzioni).toEqual(['20261205-102030-a1b2', '20261201-091500-c3d4']);
    // Etichette leggibili: data e conteggio, mai gli id tecnici della descrizione.
    const testi = [...schermo().querySelectorAll('select option')].map((o) => o.textContent);
    expect(testi).toEqual([
      '05/12/2026 10:20 · 3 modifiche fatte, 1 errore',
      '01/12/2026 09:15 · 2 modifiche',
    ]);
    expect(schermo().querySelector('select').textContent).not.toContain('applica:');
    // Dettaglio espandibile con i nomi leggibili della sessione scelta.
    const dettaglio = schermo().querySelector('.dettaglio-sessione');
    expect(dettaglio.textContent).toContain('Modifiche della sessione scelta (4)');
    expect(dettaglio.textContent).toContain('Svuota la memoria dei nomi di siti (DNS)');
    const select = schermo().querySelector('select');
    select.value = '20261201-091500-c3d4';
    select.dispatchEvent(new Event('change'));
    expect(dettaglio.textContent).toContain('Modifiche della sessione scelta (2)');
    expect(dettaglio.textContent).toContain('Ferma il servizio SysMain');
    select.value = '20261205-102030-a1b2';
    select.dispatchEvent(new Event('change'));
    const tecnico = schermo().querySelector('input[name="tecnico"]');
    expect(tecnico.readOnly).toBe(true);
    expect(tecnico.value).toBe('Mario Rossi');
    const cliente = schermo().querySelector('input[name="cliente"]');
    expect(cliente.getAttribute('maxlength')).toBe('80');
    cliente.value = 'Rossi Srl';
    bottone('Crea il report', schermo()).click();
    await vi.waitFor(() => expect(bottone('Apri il report', schermo())).toBeTruthy());
    expect(chiamate('report')).toEqual([{ tipo: 'report', lingua: 'it', sessione: '20261205-102030-a1b2', cliente: 'Rossi Srl' }]);
    expect(bottone('Salva una copia...', schermo())).toBeTruthy();
  });

  it('report_tecnico_in_corso_spegne_ogni_bottone', async () => {
    let concludi;
    risposte.report = () => new Promise((r) => { concludi = r; });
    vaiA(nuovoCtx(), 'tecnico-report');
    await vi.waitFor(() => expect(schermo().querySelectorAll('select option')).toHaveLength(2));
    const crea = bottone('Crea il report', schermo());
    crea.click();
    crea.click();
    expect(chiamate('report')).toHaveLength(1);
    expect(bottone('Home tecnico', schermo()).disabled).toBe(true);
    expect(document.body.hasAttribute('data-occupato')).toBe(true);
    concludi(busta(fx('report')));
    await vi.waitFor(() => expect(bottone('Apri il report', schermo())).toBeTruthy());
    expect(crea.disabled).toBe(false);
    expect(bottone('Home tecnico', schermo()).disabled).toBe(false);
  });

  it('report_cliente_oltre_80_rifiutato_prima_di_chiamare', async () => {
    vaiA(nuovoCtx(), 'tecnico-report');
    await vi.waitFor(() => expect(schermo().querySelectorAll('select option')).toHaveLength(2));
    schermo().querySelector('input[name="cliente"]').value = 'x'.repeat(81);
    bottone('Crea il report', schermo()).click();
    expect(allarme().textContent).toContain('80');
    expect(chiamate('report')).toHaveLength(0);
  });

  it('report_senza_sessioni', async () => {
    risposte.sessioni = busta({ sessioni: [], avvisi: [] });
    vaiA(nuovoCtx(), 'tecnico-report');
    await vi.waitFor(() => expect(schermo().textContent).toContain('Nessuna sessione: applica prima qualche modifica.'));
    expect(bottone('Crea il report', schermo())).toBeUndefined();
  });
});

// ---------------------------------------------------------------- prestazioni, dischi, riparazione, SSD ---------

const voce = (id, modulo, livello, extra = {}) => ({
  id, modulo, livello, titolo: `Titolo ${id}`, spiegazione: `Spiegazione ${id}`, annullabile: livello === 'sicura', riavvio: false, ...extra,
});

const PIANO_PRESTAZIONI = [
  voce('prestazioni-effetti-visivi-animazione-finestre', 'prestazioni', 'sicura'),
  voce('prestazioni-widget', 'prestazioni', 'sicura'),
  voce('prestazioni-piano-energia', 'prestazioni', 'avanzata', { annullabile: true }),
  voce('lentezza-app-in-background', 'prestazioni', 'avanzata', { annullabile: true }),
  voce('prestazioni-ibernazione', 'prestazioni', 'avanzata', { annullabile: true }),
  voce('pulizia-componenti', 'prestazioni', 'avanzata', { annullabile: false }),
  voce('servizio-diagtrack', 'servizi', 'sicura'),
];

// La sessione di applica come la scrive il motore: una voce per azione, con id_azione ed esito.
const sessioneDi = (ids, esito = 'fatto', errore = null) => ({
  ...fx('applica'),
  voci: ids.map((id) => ({ id_azione: id, titolo: `Titolo ${id}`, esito, errore, dettaglio: null })),
});

describe('funzioni delle schermate nuove', () => {
  it('prestazioni_scelte_sicure_e_piano_energia', () => {
    const piano = new Map(PIANO_PRESTAZIONI.map((v) => [v.id, v]));
    const scelte = prestazioniScelte(piano);
    expect(scelte.sort()).toEqual([
      'prestazioni-effetti-visivi-animazione-finestre', 'prestazioni-piano-energia', 'prestazioni-widget']);
    expect(scelte).not.toContain('pulizia-componenti');
    expect(scelte).not.toContain('prestazioni-ibernazione');
    expect(scelte).not.toContain('servizio-diagtrack');
  });

  it('prestazioni_scelte_senza_piano_energia', () => {
    const piano = new Map([voce('prestazioni-copilot', 'prestazioni', 'sicura')].map((v) => [v.id, v]));
    expect(prestazioniScelte(piano)).toEqual(['prestazioni-copilot']);
    expect(prestazioniScelte(new Map())).toEqual([]);
  });

  it('deve_continuare_riparazione_solo_se_dism_fatto', () => {
    expect(deveContinuareRiparazione({ ok: true, dati: sessioneDi(['riparazione-dism']) })).toBe(true);
    expect(deveContinuareRiparazione({ ok: true, dati: sessioneDi(['riparazione-dism'], 'errore', 'Windows Update non raggiungibile') })).toBe(false);
    expect(deveContinuareRiparazione({ ok: true, dati: sessioneDi(['riparazione-sfc']) })).toBe(false);
    expect(deveContinuareRiparazione({ ok: false, errori: ['x'] })).toBe(false);
    expect(deveContinuareRiparazione(undefined)).toBe(false);
  });

  it('righe_dischi_una_per_disco_con_lo_stato_peggiore', () => {
    const righe = righeDischi(fx('salute'));
    expect(righe).toHaveLength(3);
    expect(righe.map((r) => r.disco)).toEqual(['Samsung SSD 870 EVO 500GB', '<b>x</b>', 'WD Elements 25A2']);
    expect(righe.map((r) => r.stato)).toEqual(['OK', 'CRIT', 'INFO']);
    expect(righe[0]).toMatchObject({ tipo: 'SSD', dimensione: 465.8, usura: 4, temperatura: 38 });
    expect(righe[2]).toMatchObject({ usura: null, temperatura: null });
    expect(righeDischi(null)).toEqual([]);
  });
});

describe('schermate nuove', () => {
  it('prestazioni_due_gruppi_preselezione_e_applica', async () => {
    risposte.piano = busta(PIANO_PRESTAZIONI);
    vaiA(nuovoCtx(), 'tecnico-prestazioni');
    await vi.waitFor(() => expect(bottone('Applica il profilo prestazioni', schermo())).toBeTruthy());
    // Niente lettura di un modulo: solo il piano.
    expect(invoke.mock.calls.filter(([c]) => c === 'motore').map(([, a]) => a.richiesta.tipo)).toEqual(['piano']);
    const titoli = [...schermo().querySelectorAll('h2')].map((h) => h.textContent);
    expect(titoli).toEqual(['Profilo prestazioni', 'Pulizia profonda']);
    const caselle = [...schermo().querySelectorAll('input[name="scelta"]')];
    expect(caselle.map((c) => [c.value, c.checked])).toEqual([
      ['prestazioni-effetti-visivi-animazione-finestre', true],
      ['prestazioni-widget', true],
      ['prestazioni-piano-energia', true],
      ['lentezza-app-in-background', false],
      ['prestazioni-ibernazione', false],
      ['pulizia-componenti', false],
    ]);
    expect(schermo().textContent).not.toContain('servizio-diagtrack');
    let concludi;
    risposte.applica = () => new Promise((r) => { concludi = r; });
    caselle.find((c) => c.value === 'pulizia-componenti').checked = true;
    bottone('Applica il profilo prestazioni', schermo()).click();
    expect(chiamate('applica')).toHaveLength(0);
    expect(schermo().textContent).toContain("pulizia dei componenti di Windows non si puo' annullare (di solito 5-15 minuti)");
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(1));
    expect(schermo().querySelector('.attesa-titolo').textContent).toContain('la pulizia dei componenti richiede 5-15 minuti');
    concludi(busta(fx('applica')));
    expect(chiamate('applica')[0].azioni).toEqual([
      'prestazioni-effetti-visivi-animazione-finestre', 'prestazioni-widget', 'prestazioni-piano-energia', 'pulizia-componenti']);
    await vi.waitFor(() => expect(schermo().textContent).toContain('Fatto'));
  });

  it('prestazioni_senza_pulizia_componenti_non_ne_parla', async () => {
    risposte.piano = busta(PIANO_PRESTAZIONI);
    let concludi;
    risposte.applica = () => new Promise((r) => { concludi = r; });
    vaiA(nuovoCtx(), 'tecnico-prestazioni');
    await vi.waitFor(() => expect(bottone('Applica il profilo prestazioni', schermo())).toBeTruthy());
    bottone('Applica il profilo prestazioni', schermo()).click();
    const conferma = schermo().querySelector('.titolo-conferma').textContent;
    expect(conferma).toContain('Si annullano dallo Storico.');
    expect(conferma).not.toContain('componenti');
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(1));
    expect(chiamate('applica')[0].azioni).not.toContain('pulizia-componenti');
    const titolo = schermo().querySelector('.attesa-titolo').textContent;
    expect(titolo).toContain('Applico il profilo prestazioni');
    expect(titolo).not.toContain('Creo un punto');
    expect(titolo).not.toContain('componenti');
    concludi(busta(fx('applica')));
    await vi.waitFor(() => expect(schermo().textContent).toContain('Fatto'));
  });

  it('prestazioni_senza_voci_lo_dice', async () => {
    risposte.piano = busta([voce('servizio-diagtrack', 'servizi', 'sicura')]);
    vaiA(nuovoCtx(), 'tecnico-prestazioni');
    await vi.waitFor(() => expect(schermo().textContent).toContain('Nessuna azione di prestazioni'));
  });

  it("prestazioni: la pulizia dei componenti ha l'etichetta Lunga", async () => {
    risposte.piano = busta(PIANO_PRESTAZIONI.map((v) => (v.id === 'pulizia-componenti' ? { ...v, lunga: true } : v)));
    vaiA(nuovoCtx(), 'tecnico-prestazioni');
    await vi.waitFor(() => expect(bottone('Applica il profilo prestazioni', schermo())).toBeTruthy());
    const tab = [...schermo().querySelectorAll('table')].find((t) => t.textContent.includes('Titolo pulizia-componenti'));
    const intest = [...tab.querySelectorAll('thead th')].map((th) => th.textContent);
    const i = intest.indexOf('Durata');
    expect(i).toBeGreaterThan(-1);
    const riga = [...tab.querySelectorAll('tbody tr')].find((r) => r.textContent.includes('Titolo pulizia-componenti'));
    expect(riga.children[i].querySelector('.etichetta-lunga').textContent).toBe("Lunga: fino a un'ora");
    // Le altre voci non sono lunghe: trattino.
    const altra = [...schermo().querySelectorAll('tbody tr')].find((r) => r.textContent.includes('Titolo prestazioni-widget'));
    expect(altra.children[i].querySelector('.etichetta-lunga')).toBeNull();
    expect(altra.children[i].textContent).toBe('-');
  });

  it('salute_dischi_tabella_e_risultati', async () => {
    vaiA(nuovoCtx(), 'tecnico-dischi');
    await vi.waitFor(() => expect(schermo().querySelectorAll('table')).toHaveLength(2));
    expect(chiamate('salute')).toEqual([{ tipo: 'salute', lingua: 'it' }]);
    const t = schermo().querySelector('table');
    expect(colonna(t, 0)).toEqual(['Samsung SSD 870 EVO 500GB', '<b>x</b>', 'WD Elements 25A2']);
    expect(t.textContent).toContain('CRIT');
    expect(schermo().textContent).toContain('Il disco si sta guastando: copia subito i dati');
    expect(schermo().textContent).toContain('Windows ha file di sistema danneggiati');
    expect(schermo().querySelector('b')).toBeNull();
  });

  it('salute_dischi_errore_mostra_allarme', async () => {
    risposte.salute = busta(null, { ok: false, errori: ['Serve il permesso di amministratore.'] });
    vaiA(nuovoCtx(), 'tecnico-dischi');
    await vi.waitFor(() => expect(allarme()).toBeTruthy());
    expect(bottone('Riprova', schermo())).toBeTruthy();
  });

  it("ripara: il bottone ha accanto l'etichetta Lunga", async () => {
    vaiA(nuovoCtx(), 'tecnico-ripara');
    await vi.waitFor(() => expect(bottone('Ripara Windows (di solito 20-50 minuti)', schermo())).toBeTruthy());
    const b = bottone('Ripara Windows (di solito 20-50 minuti)', schermo());
    const et = b.parentElement.querySelector('.etichetta-lunga');
    expect(et).toBeTruthy();
    expect(et.textContent).toBe("Lunga: fino a un'ora");
  });

  it('ripara_windows_dism_poi_sfc', async () => {
    risposte.applica = (r) => Promise.resolve(busta(sessioneDi(r.azioni)));
    vaiA(nuovoCtx(), 'tecnico-ripara');
    await vi.waitFor(() => expect(schermo().textContent).toContain('Windows ha file di sistema danneggiati: usa Ripara Windows'));
    expect(chiamate('salute')).toEqual([{ tipo: 'salute', lingua: 'it' }]);
    bottone('Ripara Windows (di solito 20-50 minuti)', schermo()).click();
    expect(schermo().textContent).toContain("Non si puo' annullare. Non spegnere il PC.");
    expect(chiamate('applica')).toHaveLength(0);
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(2));
    expect(chiamate('applica').map((r) => r.azioni)).toEqual([['riparazione-dism'], ['riparazione-sfc']]);
    await vi.waitFor(() => expect(schermo().querySelectorAll('table')).toHaveLength(2));
    const tabelle = [...schermo().querySelectorAll('table')];
    expect(tabelle[0].textContent).toContain('Titolo riparazione-dism');
    expect(tabelle[1].textContent).toContain('Titolo riparazione-sfc');
  });

  it('ripara_windows_ferma_durante_dism_non_avvia_sfc', async () => {
    let concludi;
    risposte.applica = (r) => new Promise((ok) => { concludi = () => ok(busta(sessioneDi(r.azioni))); });
    risposte.avanzamento_applica = { fase: 'modifica', indice: 1, totale: 1, titolo: 'Ripara Windows con DISM', tipo: 'riparazione' };
    risposte.ferma_applica = true;
    vaiA(nuovoCtx(), 'tecnico-ripara');
    await vi.waitFor(() => expect(bottone('Ripara Windows (di solito 20-50 minuti)', schermo())).toBeTruthy());
    bottone('Ripara Windows (di solito 20-50 minuti)', schermo()).click();
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(bottone('Ferma', schermo())).toBeTruthy(), { timeout: 3000 });
    bottone('Ferma', schermo()).click();
    await vi.waitFor(() => expect(invoke.mock.calls.filter(([c]) => c === 'ferma_applica')).toHaveLength(1));
    concludi();
    await vi.waitFor(() => expect(schermo().textContent).toContain("Fermato da te: SFC non e' partito."));
    expect(chiamate('applica').map((r) => r.azioni)).toEqual([['riparazione-dism']]);
    await new Promise((r) => setTimeout(r, 50));
    expect(chiamate('applica')).toHaveLength(1);
  });

  it('ripara_windows_dism_in_errore_si_ferma', async () => {
    risposte.applica = (r) => Promise.resolve(busta(sessioneDi(r.azioni, 'errore', 'Windows Update non raggiungibile: collega Internet e riprova')));
    vaiA(nuovoCtx(), 'tecnico-ripara');
    await vi.waitFor(() => expect(bottone('Ripara Windows', schermo())).toBeTruthy());
    bottone('Ripara Windows', schermo()).click();
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(schermo().textContent).toContain('Mi fermo qui: SFC parte solo dopo un DISM riuscito.'));
    expect(schermo().textContent).toContain('Windows Update non raggiungibile');
    expect(chiamate('applica')).toHaveLength(1);
    expect(schermo().querySelectorAll('table')).toHaveLength(1);
  });

  it('ripara_windows_annulla_non_chiama', async () => {
    vaiA(nuovoCtx(), 'tecnico-ripara');
    await vi.waitFor(() => expect(bottone('Ripara Windows', schermo())).toBeTruthy());
    bottone('Ripara Windows', schermo()).click();
    bottone('Annulla', schermo()).click();
    expect(chiamate('applica')).toHaveLength(0);
  });

  it('ssd_prima_controlli_candidati_e_passi', async () => {
    vaiA(nuovoCtx(), 'tecnico-ssd');
    await vi.waitFor(() => expect(schermo().querySelector('ol')).toBeTruthy());
    expect(chiamate('migrazione')).toEqual([{ tipo: 'migrazione', lingua: 'it' }]);
    const passi = schermo().querySelectorAll('ol > li');
    expect(passi).toHaveLength(5);
    const apri = bottoni(schermo()).filter((b) => b.textContent === 'Apri la pagina');
    // I passi con un link sono Rescuezilla e Rufus, come li scrive il motore.
    expect(apri).toHaveLength(2);
    expect(passi[0].contains(apri[0])).toBe(true);
    apri[0].click();
    expect(invoke).toHaveBeenCalledWith('apri_link', { id: 'rescuezilla' });
    apri[1].click();
    expect(invoke).toHaveBeenLastCalledWith('apri_link', { id: 'rufus' });
    const testo = schermo().textContent;
    expect(testo).toContain('va bene solo riducendo prima C:');
    expect(testo).toContain('troppo piccolo');
    expect(testo).toContain('va bene');
    expect(testo).toContain('Tieni a portata di mano la chiave di ripristino');
    expect(schermo().querySelector('b')).toBeNull();
    expect(bottone('Prima del passaggio', schermo()).getAttribute('aria-pressed')).toBe('true');
    expect(bottone('Dopo il passaggio', schermo()).getAttribute('aria-pressed')).toBe('false');
    expect(schermo().querySelectorAll('input[name="scelta"]')).toHaveLength(0);
  });

  it('ssd_candidato_senza_giudizio_ha_un_trattino', async () => {
    const dati = fx('migrazione-prima');
    dati.disco_sistema = null;
    dati.candidati = [{ numero: 1, modello: 'Disco nuovo', dimensione_gb: 500, giudizio: null }];
    risposte.migrazione = busta(dati);
    vaiA(nuovoCtx(), 'tecnico-ssd');
    await vi.waitFor(() => expect(schermo().querySelector('ol')).toBeTruthy());
    const t = [...schermo().querySelectorAll('table')].find((x) => [...x.querySelectorAll('th')].some((h) => h.textContent === 'Giudizio'));
    const i = [...t.querySelectorAll('th')].map((h) => h.textContent).indexOf('Giudizio');
    expect(colonna(t, i)).toEqual(['-']);
  });

  it('ssd_link_rifiutato_mostra_errore', async () => {
    risposte.apri_link = new Error('Link non consentito.');
    vaiA(nuovoCtx(), 'tecnico-ssd');
    await vi.waitFor(() => expect(bottone('Apri la pagina', schermo())).toBeTruthy());
    bottone('Apri la pagina', schermo()).click();
    await vi.waitFor(() => expect(allarme()).toBeTruthy());
    expect(allarme().textContent).toContain('Link non consentito.');
  });

  it('ssd_dopo_correzioni_trim_ed_estendi', async () => {
    risposte.piano = busta([
      voce('ssd-trim', 'ssd', 'sicura', { annullabile: true }),
      voce('ssd-estendi-c', 'ssd', 'avanzata', { annullabile: false }),
      voce('prestazioni-widget', 'prestazioni', 'sicura'),
    ]);
    vaiA(nuovoCtx(), 'tecnico-ssd');
    await vi.waitFor(() => expect(schermo().querySelector('ol')).toBeTruthy());
    bottone('Dopo il passaggio', schermo()).click();
    await vi.waitFor(() => expect(bottone('Applica le correzioni segnate', schermo())).toBeTruthy());
    expect(chiamate('migrazione')).toEqual([{ tipo: 'migrazione', lingua: 'it' }, { tipo: 'migrazione', lingua: 'it', fase: 'dopo' }]);
    expect(schermo().querySelector('ol')).toBeNull();
    expect(schermo().textContent).toContain("C: non usa tutto l'SSD");
    expect(bottone('Dopo il passaggio', schermo()).getAttribute('aria-pressed')).toBe('true');
    const caselle = [...schermo().querySelectorAll('input[name="scelta"]')];
    expect(caselle.map((c) => [c.value, c.checked])).toEqual([['ssd-trim', true], ['ssd-estendi-c', false]]);
    caselle[1].checked = true;
    bottone('Applica le correzioni segnate', schermo()).click();
    expect(schermo().textContent).toContain("Allargare C: non si puo' annullare. Dura pochi secondi.");
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(1));
    expect(chiamate('applica')[0].azioni).toEqual(['ssd-trim', 'ssd-estendi-c']);
    // Dopo la correzione i controlli della stessa fase si rileggono; l'esito resta visibile.
    await vi.waitFor(() => expect(chiamate('migrazione')).toHaveLength(3));
    expect(chiamate('migrazione')[2]).toEqual({ tipo: 'migrazione', lingua: 'it', fase: 'dopo' });
    await vi.waitFor(() => expect(bottone('Applica le correzioni segnate', schermo())).toBeTruthy());
    expect(schermo().textContent).toContain('Fatto');
    expect(schermo().textContent).toContain("C: non usa tutto l'SSD");
  });

  it('ssd_solo_trim_non_parla_di_c', async () => {
    risposte.migrazione = busta(fx('migrazione-dopo'));
    risposte.piano = busta([voce('ssd-trim', 'ssd', 'sicura', { annullabile: true })]);
    vaiA(nuovoCtx(), 'tecnico-ssd');
    await vi.waitFor(() => expect(bottone('Applica le correzioni segnate', schermo())).toBeTruthy());
    bottone('Applica le correzioni segnate', schermo()).click();
    const conferma = schermo().querySelector('.titolo-conferma').textContent;
    expect(conferma).toContain('TRIM si annulla dallo Storico.');
    expect(conferma).not.toContain('Allargare C:');
  });

  it('ssd_correzioni_unione_di_piano_e_controlli', () => {
    const piano = new Map([['ssd-trim', { id: 'ssd-trim', titolo: 'Dal piano', livello: 'sicura', annullabile: true }]]);
    expect(vociCorrezioniSsd(piano, [{ id: 'ssd-trim', titolo: 'Dai controlli' }, { id: 'ssd-estendi-c', titolo: 'Estendi C:' }]))
      .toEqual([
        { id: 'ssd-trim', titolo: 'Dal piano', livello: 'sicura', annullabile: true },
        { id: 'ssd-estendi-c', titolo: 'Estendi C:', livello: 'avanzata', annullabile: false },
      ]);
    expect(vociCorrezioniSsd(new Map(), undefined)).toEqual([]);
    expect(vociCorrezioniSsd(new Map(), [{ id: 'altro', titolo: 'x' }])).toEqual([]);
  });

  it('ssd_dopo_correzioni_dai_controlli_senza_piano', async () => {
    risposte.migrazione = busta(fx('migrazione-dopo'));
    risposte.piano = busta([]);
    vaiA(nuovoCtx(), 'tecnico-ssd');
    await vi.waitFor(() => expect(bottone('Applica le correzioni segnate', schermo())).toBeTruthy());
    const caselle = [...schermo().querySelectorAll('input[name="scelta"]')];
    expect(caselle.map((c) => [c.value, c.checked])).toEqual([['ssd-trim', true], ['ssd-estendi-c', false]]);
    expect(schermo().textContent).toContain("Attiva TRIM sull'SSD");
    bottone('Applica le correzioni segnate', schermo()).click();
    bottone('Procedi', schermo()).click();
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(1));
    expect(chiamate('applica')[0].azioni).toEqual(['ssd-trim']);
  });

  it('ssd_fase_dal_motore_apre_dopo', async () => {
    risposte.migrazione = busta({ ...fx('migrazione-dopo'), correzioni: [] });
    risposte.piano = busta([]);
    vaiA(nuovoCtx(), 'tecnico-ssd');
    await vi.waitFor(() => expect(schermo().textContent).toContain('Nessuna correzione da applicare'));
    expect(bottone('Dopo il passaggio', schermo()).getAttribute('aria-pressed')).toBe('true');
  });
});
