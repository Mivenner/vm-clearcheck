import { describe, it, expect, vi, beforeEach } from 'vitest';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { el } from '../ui/js/dom.js';
import { creaFlusso } from '../ui/js/flusso.js';
import { vaiA } from '../ui/js/schermate-cliente.js';
import { tabella } from '../ui/js/tabella.js';
import '../ui/js/schermate-tecnico.js';
import { avvia } from '../ui/js/main.js';

const CARTELLA = join(dirname(fileURLToPath(import.meta.url)), 'fixtures');
const fx = (nome) => JSON.parse(readFileSync(join(CARTELLA, `${nome}.json`), 'utf8'));
const busta = (dati, extra = {}) => ({
  strumento: 'VM ClearCheck', versione: '0.2.0', comando: 'x', ok: true, dati, errori: [], avvisi: [], ...extra,
});

const TECNICO = { modalita: 'tecnico', tecnico: { nome: 'Mario Rossi', id: 'VM-0001', scadenza: '2027-12-31' }, motivo_licenza: null, versione: '0.2.0' };
const CLIENTE = { modalita: 'cliente', tecnico: null, motivo_licenza: 'Nessuna licenza tecnico trovata.', versione: '0.2.0' };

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
    expect(bottone("Sblocca modalita' Tecnico...")).toBeUndefined();
    expect(ctx.flusso.stato.passo).toBe('tecnico');
    const menu = document.getElementById('menu');
    expect(bottoni(menu).map((b) => b.textContent)).toEqual(['Home tecnico', 'Percorso guidato', 'Storico']);
    expect(document.getElementById('avviso-licenza').hidden).toBe(true);
  });

  it('cliente_vede_avviso_licenza_scaduta', async () => {
    risposte.stato_app = { ...CLIENTE, motivo_licenza: 'Licenza scaduta il <b>x</b>.' };
    const ctx = await avvia();
    expect(document.getElementById('modalita').textContent).toBe('Cliente');
    const avviso = document.getElementById('avviso-licenza');
    expect(avviso.hidden).toBe(false);
    expect(avviso.textContent).toContain('Licenza scaduta il <b>x</b>.');
    expect(avviso.querySelector('b')).toBeNull();
    expect(ctx.flusso.stato.passo).toBe('benvenuto');
    expect(bottoni(document.getElementById('menu')).map((b) => b.textContent)).toEqual(['Storico']);
  });

  it('cliente_senza_licenza_nessun_avviso', async () => {
    await avvia();
    expect(document.getElementById('avviso-licenza').hidden).toBe(true);
    expect(bottone("Sblocca modalita' Tecnico...")).toBeTruthy();
  });

  it('importa_licenza_aggiorna_badge', async () => {
    dialog.open.mockResolvedValue('E:\\tecnico.lic');
    risposte.importa_licenza = TECNICO;
    const ctx = await avvia();
    bottone("Sblocca modalita' Tecnico...").click();
    await vi.waitFor(() => expect(document.getElementById('modalita').textContent).toBe('Tecnico: Mario Rossi (fino al 31/12/2027)'));
    expect(dialog.open).toHaveBeenCalledWith({ filters: [{ name: 'Licenza', extensions: ['lic'] }] });
    expect(invoke).toHaveBeenCalledWith('importa_licenza', { percorso: 'E:\\tecnico.lic' });
    expect(ctx.stato.modalita).toBe('tecnico');
    expect(ctx.flusso.stato.passo).toBe('tecnico');
    expect(bottone("Sblocca modalita' Tecnico...")).toBeUndefined();
  });

  it('importa_licenza_non_valida_mostra_motivo', async () => {
    dialog.open.mockResolvedValue('E:\\tecnico.lic');
    risposte.importa_licenza = { ...CLIENTE, motivo_licenza: 'Firma della licenza non valida.' };
    await avvia();
    bottone("Sblocca modalita' Tecnico...").click();
    await vi.waitFor(() => expect(document.getElementById('avviso-licenza').textContent).toContain('Firma della licenza non valida.'));
    expect(document.getElementById('modalita').textContent).toBe('Cliente');
  });

  it('importa_licenza_rifiutata_mostra_errore', async () => {
    dialog.open.mockResolvedValue('E:\\tecnico.lic');
    risposte.importa_licenza = new Error('Serve il permesso di amministratore: nessuna modifica fatta.');
    await avvia();
    bottone("Sblocca modalita' Tecnico...").click();
    await vi.waitFor(() => expect(document.getElementById('avviso-licenza').textContent)
      .toContain('Serve il permesso di amministratore: nessuna modifica fatta.'));
  });

  it('sblocca_doppio_clic_una_sola_richiesta', async () => {
    let scegli;
    dialog.open.mockImplementation(() => new Promise((r) => { scegli = r; }));
    let concludi;
    risposte.importa_licenza = () => new Promise((r) => { concludi = r; });
    await avvia();
    const sblocca = bottone("Sblocca modalita' Tecnico...");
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
    bottone("Sblocca modalita' Tecnico...").click();
    await vi.waitFor(() => expect(dialog.open).toHaveBeenCalled());
    await Promise.resolve();
    expect(invoke.mock.calls.some(([c]) => c === 'importa_licenza')).toBe(false);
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
    ]));
    bottone('Programmi', schermo()).click();
    expect(ctx.flusso.stato.passo).toBe('tecnico-programmi');
  });

  it('tabella_programmi_ordinabile', async () => {
    await apri('tecnico-programmi');
    expect(chiamate('programmi')).toEqual([{ tipo: 'programmi' }]);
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
    expect(chiamate('applica')).toEqual([{ tipo: 'applica', azioni: ['pulizia-temp-utente'], profilo: { etichette: [], sintomi: [] } }]);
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

  it('avvio_mostra_parere_e_disattiva_i_segnati', async () => {
    risposte.piano = busta([
      { id: 'avvio-run-macchina-b-x-b', modulo: 'avvio', titolo: 'Non avviare <b>x</b> all\'accensione', livello: 'avanzata', tipo: 'avvio-run', annullabile: true },
      { id: 'avvio-attivita-adobe-acrobat-update-task', modulo: 'avvio', titolo: 'x', livello: 'sicura', tipo: 'attivita', annullabile: true },
    ]);
    await apri('tecnico-avvio');
    await vi.waitFor(() => expect(bottone('Disattiva i segnati', schermo())).toBeTruthy());
    const testo = schermo().textContent;
    expect(testo).toContain('Lascia attivo (serve a Windows o al PC)');
    expect(testo).toContain('Comando sospetto: controlla e disattiva');
    expect(testo).toContain("Gia' disattivato");
    expect(schermo().querySelector('b')).toBeNull();
    // La voce gia' spenta non ha casella anche se il piano la elenca.
    const caselle = [...schermo().querySelectorAll('input[name="scelta"]')];
    expect(caselle.map((c) => [c.value, c.checked])).toEqual([['avvio-run-macchina-b-x-b', true]]);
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
    expect(chiamate('rete')).toEqual([{ tipo: 'rete', completa: true }]);
    schermo().querySelector('input[name="minuti"]').value = '10';
    schermo().querySelector('input[name="intervallo"]').value = '60';
    bottone('Monitora', schermo()).click();
    await vi.waitFor(() => expect(chiamate('monitora')).toEqual([{ tipo: 'monitora', minuti: 10, intervallo: 60 }]));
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
    expect(chiamate('piano')[0]).toEqual({ tipo: 'piano', profilo: { etichette: ['stampa'], sintomi: ['internet'] } });
    expect(schermo().querySelector('.livello')).toBeTruthy();
    expect(schermo().textContent).toContain('sicura');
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
    expect(bottone("Sblocca modalita' Tecnico...").disabled).toBe(true);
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
    expect(bottone("Si'", schermo())).toBeUndefined();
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
    const tecnico = schermo().querySelector('input[name="tecnico"]');
    expect(tecnico.readOnly).toBe(true);
    expect(tecnico.value).toBe('Mario Rossi');
    const cliente = schermo().querySelector('input[name="cliente"]');
    expect(cliente.getAttribute('maxlength')).toBe('80');
    cliente.value = 'Rossi Srl';
    bottone('Crea il report', schermo()).click();
    await vi.waitFor(() => expect(bottone('Apri il report', schermo())).toBeTruthy());
    expect(chiamate('report')).toEqual([{ tipo: 'report', sessione: '20261205-102030-a1b2', cliente: 'Rossi Srl' }]);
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
