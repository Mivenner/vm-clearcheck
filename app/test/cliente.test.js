import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { el } from '../ui/js/dom.js';
import { impostaLingua } from '../ui/js/lingua.js';
import { creaFlusso } from '../ui/js/flusso.js';
import {
  vaiA, costruisciProfilo, scelteNonAnnullabili, applicaScelte, righeConfronto,
  schermataPiano, etichettaLunga, SINTOMO_INTERNET, passiNumerati,
} from '../ui/js/schermate-cliente.js';

const CARTELLA = join(dirname(fileURLToPath(import.meta.url)), 'fixtures');
const fx = (nome) => JSON.parse(readFileSync(join(CARTELLA, `${nome}.json`), 'utf8'));
// Il piano come lo vede il percorso guidato: senza le azioni lunghe.
const fxGuidato = () => fx('piano').filter((v) => v.lunga !== true);
const busta = (dati, extra = {}) => ({
  strumento: 'VM ClearCheck', versione: '0.2.0', comando: 'x', ok: true, dati, errori: [], avvisi: [], ...extra,
});

let invoke;
let dialog;
let risposte;

// Il finto motore: per ogni tipo una busta, una funzione (richiesta) o un Error da rifiutare.
function rispondi(cmd, args) {
  if (cmd !== 'motore') return Promise.resolve(risposte[cmd]);
  const r = risposte[args.richiesta.tipo];
  if (r instanceof Error) return Promise.reject(r);
  if (typeof r === 'function') return r(args.richiesta);
  return Promise.resolve(r);
}

function chiamate(tipo) {
  return invoke.mock.calls.filter(([c, a]) => c === 'motore' && a.richiesta.tipo === tipo).map(([, a]) => a.richiesta);
}

const schermo = () => document.getElementById('schermo');
const bottone = (testo) => [...schermo().querySelectorAll('button')].find((b) => b.textContent.trim().startsWith(testo));
// Nodi di testo nati da un figlio null o undefined passato al DOM.
function testiVuoti() {
  const w = document.createTreeWalker(schermo(), NodeFilter.SHOW_TEXT);
  const trovati = [];
  while (w.nextNode()) if (/^(null|undefined)$/.test(w.currentNode.data)) trovati.push(w.currentNode.data);
  return trovati;
}
const allarme = () => schermo().querySelector('[role="alert"]');

function nuovoCtx(dati = {}) {
  return { flusso: creaFlusso(), stato: { modalita: 'cliente' }, dati };
}

beforeEach(() => {
  document.body.replaceChildren(el('main', { id: 'schermo' }));
  risposte = {
    domande: busta(fx('domande')),
    piano: busta(fx('piano')),
    punteggio: busta(fx('punteggio')),
    applica: busta(fx('applica')),
    report: busta(fx('report')),
    rete: busta(fx('rete')),
    monitora: busta(fx('rete')),
    profilo_salva: busta({ presente: true, scaduto: false }),
    profilo_salvato: busta({ presente: false, scaduto: false, risposte: null }),
  };
  invoke = vi.fn(rispondi);
  dialog = { open: vi.fn(), save: vi.fn() };
  window.__TAURI__ = { core: { invoke }, dialog };
});

afterEach(() => {
  vi.useRealTimers();
});

describe('benvenuto', () => {
  it('benvenuto_mostra_avatar_e_saluto', () => {
    // La misura resta in corso: niente cambi di schermata dopo la fine del test.
    risposte.punteggio = () => new Promise(() => {});
    const ctx = nuovoCtx();
    vaiA(ctx, 'benvenuto');
    const img = schermo().querySelector('img');
    expect(img.getAttribute('src')).toBe('img/avatar.png');
    expect(img.getAttribute('alt')).toBe('Mike');
    expect(schermo().textContent).toContain(
      'Ciao, sono Mike di vm technology. Ti aiuto a capire cosa rallenta questo PC e a sistemarlo, senza toccare i tuoi file.',
    );
    expect(bottone('Iniziamo')).toBeTruthy();
    // Due percorsi espliciti: problema preciso oppure manutenzione generica.
    expect(schermo().textContent).toContain('Il PC ha un problema');
    expect(schermo().textContent).toContain('Ottimizzazione generica / manutenzione');
    expect(schermo().textContent).toContain('Nessuna promessa miracolosa');
    // Lo Storico e' gia' nel menu in alto a ogni livello: nella scheda non si ripete.
    expect(bottone('Storico')).toBeUndefined();
    const principale = schermo().querySelector('.scheda-principale');
    expect(principale.querySelector('h1').textContent).toBe('Benvenuto');
    expect(principale.textContent).toContain(
      "Controllo il PC in pochi minuti e ti propongo cosa sistemare. Non tocco i tuoi file e ogni modifica si puo' annullare.",
    );
    bottone('Iniziamo').click();
    expect(ctx.flusso.stato.passo).toBe('misura');
    ctx.flusso.vai('benvenuto'); // ferma la barra della misura
  });
});

describe('misura', () => {
  it('misura_mostra_le_aree', () => {
    risposte.punteggio = () => new Promise(() => {});
    const ctx = nuovoCtx();
    vaiA(ctx, 'misura');
    const aree = [...schermo().querySelectorAll('ol.fasi > li.fase')].map((l) => l.textContent);
    expect(aree.length).toBe(5);
    expect(aree[0]).toContain('Sistema e memoria');
    expect(aree[3]).toContain('Rete');
    expect(schermo().querySelector('.attesa-fasi')).toBeTruthy();
    expect(schermo().querySelector('.monitor-scansione')).toBeTruthy();
    expect(schermo().textContent).toContain('Passo 2 di 7');
    expect(schermo().querySelector('h1').textContent).toBe('Misuro il PC');
    expect(schermo().textContent).toContain('Di solito ci vogliono 1-2 minuti');
    ctx.flusso.vai('benvenuto');
  });

  it('misura_fasi_e_domande_in_parallelo', async () => {
    vi.useFakeTimers();
    let concludi;
    risposte.punteggio = () => new Promise((r) => { concludi = r; });
    const ctx = nuovoCtx();
    vaiA(ctx, 'misura');
    expect(schermo().querySelector('.attesa-titolo').textContent).toContain('Sto misurando il PC...');
    // Barra solo sul conteggio reale delle aree finite, mai a tempo.
    const barra = schermo().querySelector('[role="progressbar"]');
    expect(barra.getAttribute('aria-valuemax')).toBe('5');
    expect(barra.getAttribute('aria-valuenow')).toBe('0');
    // 0.6.6: attiva solo domande; le aree PC si attivano/chiudono con gli
    // eventi reali del motore, non tutte insieme all'inizio.
    expect(schermo().querySelectorAll('.fase.attiva')).toHaveLength(1);
    // Le domande partono in parallelo alla misura.
    expect(chiamate('domande')).toHaveLength(1);
    concludi(busta(fx('punteggio')));
    await vi.advanceTimersByTimeAsync(0);
    expect(ctx.dati.punteggioPrima.punteggio).toBe(48);
    expect(ctx.dati.misuraPrima.processi).toBe(212);
    expect(schermo().textContent).toContain('RAM 71%');
    await vi.advanceTimersByTimeAsync(1500);
    expect(ctx.flusso.stato.passo).toBe('colloquio');
  });

  it('misura_progresso_reale_per_area', async () => {
    let suProgresso;
    window.__TAURI__.event = {
      listen: vi.fn(async (nome, cb) => { expect(nome).toBe('progresso-misura'); suProgresso = cb; return () => {}; }),
    };
    risposte.punteggio = () => new Promise(() => {});
    const ctx = nuovoCtx();
    vaiA(ctx, 'misura');
    await vi.waitFor(() => expect(suProgresso).toBeTruthy());
    suProgresso({ payload: { area: 'dischi', stato: 'attiva', valori: {} } });
    expect(schermo().querySelectorAll('.fase.attiva')).toHaveLength(2);
    suProgresso({ payload: { area: 'dischi', stato: 'fatta', valori: { spazio_libero_gb: 84 } } });
    expect(schermo().querySelectorAll('.fase.fatta')).toHaveLength(1);
    expect(schermo().textContent).toContain('84');
    expect(schermo().querySelector('[role="progressbar"]').getAttribute('aria-valuenow')).toBe('1');
    ctx.flusso.vai('benvenuto');
  });

  it('misura_busta_con_errori_mostra_errori', async () => {
    risposte.punteggio = busta(null, { ok: false, errori: ['Errore dello strumento: <b>x</b>'] });
    vaiA(nuovoCtx(), 'misura');
    await vi.waitFor(() => expect(allarme()).toBeTruthy());
    expect(allarme().textContent).toContain('Errore dello strumento: <b>x</b>');
    expect(allarme().querySelector('b')).toBeNull();
    expect(bottone('Riprova')).toBeTruthy();
  });
});

describe('colloquio', () => {
  async function apriColloquio(ctx = nuovoCtx()) {
    vaiA(ctx, 'colloquio');
    await vi.waitFor(() => expect(schermo().textContent).toContain('Domanda 1 di 8'));
    return ctx;
  }

  it('colloquio_una_domanda_per_schermata', async () => {
    await apriColloquio();
    const domande = fx('domande');
    expect(schermo().querySelectorAll('h1')).toHaveLength(1);
    expect(schermo().querySelector('h1').textContent).toBe(domande[0].testo);
    expect(schermo().textContent).not.toContain(domande[1].testo);
    bottone('No').click();
    expect(schermo().textContent).toContain('Domanda 2 di 8');
    expect(schermo().querySelector('h1').textContent).toBe(domande[1].testo);
    bottone('No').click();
    expect(schermo().textContent).toContain('Domanda 3 di 8');
    expect(testiVuoti()).toEqual([]);
  });

  it('colloquio_evidenzia_suggerimento', async () => {
    await apriColloquio();
    // stampa: suggerimento true -> si' evidenziato
    const si = bottone("Sì");
    expect(si.classList.contains('suggerita')).toBe(true);
    expect(si.textContent).toContain('(rilevato automaticamente)');
    expect(bottone('No').classList.contains('suggerita')).toBe(false);
    bottone("Sì").click();
    // bluetooth: suggerimento false -> no evidenziato
    expect(bottone('No').classList.contains('suggerita')).toBe(true);
    expect(bottone("Sì").classList.contains('suggerita')).toBe(false);
    bottone('No').click();
    // gioco: suggerimento null -> niente evidenziato
    expect(schermo().querySelector('.suggerita')).toBeNull();
    expect(schermo().textContent).not.toContain('(rilevato automaticamente)');
  });

  it('colloquio_costruisce_profilo', async () => {
    const ctx = await apriColloquio();
    bottone("Sì").click(); // stampa
    for (let i = 0; i < 6; i++) bottone('No').click();
    expect(schermo().textContent).toContain('Domanda 8 di 8');
    // scelta multipla: un bottone per opzione, poi Avanti
    const opzioni = fx('domande')[7].opzioni;
    for (const o of opzioni) expect(bottone(o.testo)).toBeTruthy();
    bottone('Internet è lento').click();
    expect(bottone('Internet è lento').getAttribute('aria-pressed')).toBe('true');
    bottone('Lo spazio sul disco').click();
    bottone('Avanti').click();
    expect(ctx.dati.profilo).toEqual({ etichette: ['stampa'], sintomi: ['internet', 'spazio'] });
    // Il salvataggio del profilo e' atteso prima del piano (0.6.6).
    await vi.waitFor(() => expect(ctx.flusso.stato.passo).toBe('piano'));
    expect(chiamate('profilo_salva')).toHaveLength(1);
    await vi.waitFor(() => expect(chiamate('piano')).toHaveLength(1));
    expect(chiamate('piano')[0].profilo).toEqual({ etichette: ['stampa'], sintomi: ['internet', 'spazio'] });
  });

  it('colloquio_generico_salta_i_fastidi', async () => {
    const ctx = nuovoCtx({ percorso: 'generica' });
    vaiA(ctx, 'colloquio');
    // Solo le 7 domande d'uso: la domanda sui fastidi non compare.
    await vi.waitFor(() => expect(schermo().textContent).toContain('Domanda 1 di 7'));
    // Anche il fumetto assistente: niente "fastidio" nel percorso generico.
    expect(schermo().textContent).not.toContain('fastidio');
    expect(schermo().textContent).toContain('come usi il PC');
    for (let i = 0; i < 7; i++) bottone('No').click();
    expect(ctx.dati.profilo).toEqual({ etichette: [], sintomi: [], percorso: 'generica' });
    await vi.waitFor(() => expect(ctx.flusso.stato.passo).toBe('piano'));
    await vi.waitFor(() => expect(chiamate('piano')).toHaveLength(1));
    expect(chiamate('piano')[0].profilo.percorso).toBe('generica');
    // Nel piano generico c'e' solo il gruppo manutenzione generica.
    await vi.waitFor(() => expect(schermo().textContent).toContain('Manutenzione generica'));
    expect(schermo().textContent).not.toContain('Per i problemi che hai dichiarato');
  });

  it('profilo_salva_riprova_se_fallisce', async () => {
    let tentativi = 0;
    risposte.profilo_salva = () => {
      tentativi += 1;
      return Promise.resolve(tentativi === 1
        ? { strumento: 'VM ClearCheck', ok: false, dati: null, errori: ['x'], avvisi: [] }
        : busta({ presente: true, scaduto: false }));
    };
    const ctx = nuovoCtx({ percorso: 'generica' });
    vaiA(ctx, 'colloquio');
    await vi.waitFor(() => expect(schermo().textContent).toContain('Domanda 1 di 7'));
    for (let i = 0; i < 7; i++) bottone('No').click();
    await vi.waitFor(() => expect(ctx.flusso.stato.passo).toBe('piano'));
    expect(tentativi).toBe(2);
  });

  it('passi_numerati_stati', () => {
    const ol = passiNumerati(7, 4);
    expect(ol.tagName).toBe('OL');
    const voci = [...ol.querySelectorAll('.passo')];
    expect(voci).toHaveLength(7);
    expect(ol.querySelectorAll('.fatto')).toHaveLength(4);
    const ora = ol.querySelectorAll('.ora');
    expect(ora).toHaveLength(1);
    expect(ora[0].textContent).toBe('5');
    expect(ora[0].getAttribute('aria-current')).toBe('step');
    expect(voci[0].textContent).toBe('✓');
    expect(voci.filter((v) => !v.classList.contains('fatto') && !v.classList.contains('ora'))).toHaveLength(2);
  });

  it('colloquio_mostra_i_passi', async () => {
    await apriColloquio();
    const passi = schermo().querySelector('ol.passi');
    expect(passi.querySelectorAll('.passo')).toHaveLength(8);
    expect(passi.querySelector('.ora').textContent).toBe('1');
    bottone('No').click();
    expect(schermo().querySelectorAll('ol.passi .fatto')).toHaveLength(1);
    expect(schermo().querySelector('ol.passi .ora').textContent).toBe('2');
  });

  it('domanda_opzioni_indietro_a_sinistra_avanti_a_destra', async () => {
    await apriColloquio();
    bottone("Sì").click();
    for (let i = 0; i < 6; i++) bottone('No').click();
    const nav = schermo().querySelector('.azioni-ai-lati');
    expect(nav.firstElementChild.textContent).toBe('Indietro');
    expect(nav.lastElementChild.textContent).toBe('Avanti');
  });

  it('domanda_si_no_senza_avanti', async () => {
    await apriColloquio();
    expect(bottone('Avanti')).toBeUndefined();
    expect(bottone('Indietro')).toBeUndefined();
    bottone('No').click();
    expect(bottone('Avanti')).toBeUndefined();
    expect(schermo().querySelector('.azioni-ai-lati').firstElementChild.textContent).toBe('Indietro');
  });

  it('risposta_si_con_accento', async () => {
    await apriColloquio();
    expect(bottone('Sì')).toBeTruthy();
  });

  it('costruisciProfilo_dalle_risposte', () => {
    const domande = fx('domande');
    expect(costruisciProfilo(domande, {})).toEqual({ etichette: [], sintomi: [] });
    expect(costruisciProfilo(domande, { stampa: true, gioco: true, touch: false, fastidi: ['avvio', 'popup'] }))
      .toEqual({ etichette: ['stampa', 'gaming'], sintomi: ['avvio', 'popup'] });
  });
});

describe('piano', () => {
  async function apriPiano(dati = {}, opzioni) {
    const ctx = nuovoCtx({ profilo: { etichette: [], sintomi: [] }, ...dati });
    if (opzioni) {
      ctx.flusso.vai('piano');
      document.getElementById('schermo').replaceChildren(schermataPiano(ctx, opzioni));
    } else {
      vaiA(ctx, 'piano');
    }
    await vi.waitFor(() => expect(bottone('Applica le modifiche scelte')).toBeTruthy());
    return ctx;
  }
  const interruttori = () => [...schermo().querySelectorAll('input[type="checkbox"]')];

  describe('livello delle voci nel percorso guidato', () => {
    const MISTO = [
      { id: 'pulizia-temp-utente', modulo: 'pulizia', titolo: 'Svuota i file temporanei', spiegazione: 'a', livello: 'sicura', tipo: 'pulizia', annullabile: false },
      { id: 'riparazione-sfc', modulo: 'riparazione', titolo: 'Ripara i file di Windows', spiegazione: 'b', livello: 'avanzata', tipo: 'riparazione', annullabile: false, lunga: true },
      { id: 'riparazione-dism', modulo: 'riparazione', titolo: 'Ripara l\'immagine di Windows', spiegazione: 'c', livello: 'avanzata', tipo: 'manutenzione', annullabile: false, lunga: true },
      { id: 'prestazioni-x', modulo: 'prestazioni', titolo: 'Regola le prestazioni', spiegazione: 'd', livello: 'avanzata', tipo: 'registro', annullabile: true, lunga: false },
    ];
    async function apriConLivello(livelloLicenza) {
      risposte.piano = busta(MISTO);
      const ctx = nuovoCtx({ profilo: { etichette: [], sintomi: [] } });
      ctx.stato = { livello: livelloLicenza, modalita: livelloLicenza === 'tecnico' ? 'tecnico' : 'cliente' };
      vaiA(ctx, 'piano');
      await vi.waitFor(() => expect(bottone('Applica le modifiche scelte')).toBeTruthy());
      return ctx;
    }

    it.each(['gratis', 'casa'])('%s: solo le voci sicure, scelte', async (lv) => {
      const ctx = await apriConLivello(lv);
      expect(interruttori()).toHaveLength(1);
      expect(interruttori()[0].checked).toBe(true);
      expect(schermo().textContent).toContain('Svuota i file temporanei');
      expect(schermo().textContent).not.toContain('Ripara i file di Windows');
      expect([...ctx.dati.scelte]).toEqual(['pulizia-temp-utente']);
    });

    it('tecnico: tutte le voci tranne le lunghe', async () => {
      const ctx = await apriConLivello('tecnico');
      expect(interruttori()).toHaveLength(2);
      expect(schermo().textContent).toContain('Svuota i file temporanei');
      expect(schermo().textContent).toContain('Regola le prestazioni');
      expect(schermo().textContent).not.toContain('Ripara i file di Windows');
      expect(schermo().textContent).not.toContain('Ripara l\'immagine di Windows');
      expect([...ctx.dati.scelte].sort()).toEqual(['prestazioni-x', 'pulizia-temp-utente']);
    });

    it('guidato: false mostra anche le lunghe', async () => {
      risposte.piano = busta(MISTO);
      const ctx = nuovoCtx({ profilo: { etichette: [], sintomi: [] } });
      ctx.stato = { livello: 'tecnico', modalita: 'tecnico' };
      ctx.flusso.vai('piano');
      document.getElementById('schermo').replaceChildren(schermataPiano(ctx, { modalita: 'tecnico', guidato: false }));
      await vi.waitFor(() => expect(bottone('Applica le modifiche scelte')).toBeTruthy());
      expect(interruttori()).toHaveLength(4);
      expect(schermo().querySelectorAll('.etichetta-lunga')).toHaveLength(2);
    });
  });

  it('etichettaLunga: solo per lunga === true', () => {
    const e = etichettaLunga({ lunga: true });
    expect(e.className).toBe('etichetta-lunga');
    expect(e.textContent).toBe('Lunga: fino a un\'ora');
    expect(etichettaLunga({ lunga: false })).toBeNull();
    expect(etichettaLunga({})).toBeNull();
    expect(etichettaLunga(undefined)).toBeNull();
  });

  it('piano_mostra_voci_e_pulizia', async () => {
    await apriPiano();
    const piano = fxGuidato();
    expect(interruttori()).toHaveLength(piano.length);
    expect(interruttori().every((i) => i.checked)).toBe(true);
    expect(schermo().textContent).toContain(piano[0].spiegazione);
    expect(schermo().textContent).toContain('700 MB');
    expect(schermo().textContent).toContain('1834 file');
    expect(schermo().textContent).not.toContain('sicura');
    // I figli vuoti non diventano testo.
    expect(testiVuoti()).toEqual([]);
  });

  it('piano_tecnico_mostra_livello', async () => {
    await apriPiano({}, { modalita: 'tecnico' });
    expect(schermo().querySelectorAll('.livello')).toHaveLength(fxGuidato().length);
    expect(schermo().textContent).toContain('sicura');
  });

  it('piano_toggle_cambia_conteggio', async () => {
    const ctx = await apriPiano();
    const n = fxGuidato().length;
    expect(bottone('Applica le modifiche scelte').textContent).toBe(`Applica le modifiche scelte (${n})`);
    interruttori()[2].click();
    expect(bottone('Applica le modifiche scelte').textContent).toBe(`Applica le modifiche scelte (${n - 1})`);
    expect(ctx.dati.scelte.has(fxGuidato()[2].id)).toBe(false);
    for (const i of interruttori()) if (i.checked) i.click();
    expect(bottone('Applica le modifiche scelte').textContent).toBe('Applica le modifiche scelte (0)');
    expect(bottone('Applica le modifiche scelte').disabled).toBe(true);
  });

  it('piano_non_annullabile_chiede_conferma', async () => {
    const ctx = await apriPiano();
    bottone('Applica le modifiche scelte').click();
    expect(schermo().textContent).toContain('Queste azioni non si possono annullare:');
    expect(schermo().textContent).toContain("Svuota i file temporanei dell'utente");
    expect(schermo().textContent).toContain('Svuota il Cestino');
    await Promise.resolve();
    expect(chiamate('applica')).toHaveLength(0);
    bottone('Ho capito, procedi').click();
    expect(ctx.flusso.stato.passo).toBe('applico');
    await vi.waitFor(() => expect(chiamate('applica')).toHaveLength(1));
    expect(chiamate('applica')[0].azioni).toEqual(fxGuidato().map((v) => v.id));
    expect(chiamate('applica')[0].profilo).toEqual({ etichette: [], sintomi: [] });
  });

  it('piano_senza_non_annullabili_applica_subito', async () => {
    const ctx = await apriPiano();
    interruttori()[0].click();
    interruttori()[1].click();
    bottone('Applica le modifiche scelte').click();
    expect(schermo().textContent).not.toContain('Queste azioni non si possono annullare:');
    expect(ctx.flusso.stato.passo).toBe('applico');
  });

  it('piano_uac_rifiutato_torna_al_piano_con_scelte', async () => {
    risposte.applica = new Error('uac_rifiutato::Serve il permesso di amministratore: nessuna modifica fatta.');
    const ctx = await apriPiano();
    interruttori()[2].click();
    bottone('Applica le modifiche scelte').click();
    bottone('Ho capito, procedi').click();
    await vi.waitFor(() => expect(ctx.flusso.stato.passo).toBe('piano'));
    await vi.waitFor(() => expect(allarme()).toBeTruthy());
    expect(allarme().textContent).toContain('Serve il permesso di amministratore: nessuna modifica fatta.');
    expect(interruttori()[2].checked).toBe(false);
    expect(interruttori().filter((i) => i.checked)).toHaveLength(fxGuidato().length - 1);
    expect(chiamate('piano')).toHaveLength(1);
  });

  it('piano_errore_motore_mostra_messaggio', async () => {
    // Rifiuto del caricamento del piano.
    risposte.piano = new Error('Il motore non risponde.');
    const ctx = nuovoCtx({ profilo: { etichette: [], sintomi: [] } });
    vaiA(ctx, 'piano');
    await vi.waitFor(() => expect(allarme()).toBeTruthy());
    expect(allarme().textContent).toContain('Il motore non risponde.');
    expect(bottone('Riprova')).toBeTruthy();
    // Busta con ok false.
    risposte.piano = busta(null, { ok: false, errori: ['Errore dello strumento: catalogo rotto'] });
    bottone('Riprova').click();
    await vi.waitFor(() => expect(allarme().textContent).toContain('catalogo rotto'));
    // Rifiuto di applica (non UAC): si torna al piano con il messaggio.
    risposte.piano = busta(fx('piano'), { avvisi: ['Fonte del piano non disponibile: <b>x</b>'] });
    risposte.applica = new Error('Il motore si e\' fermato.');
    bottone('Riprova').click();
    await vi.waitFor(() => expect(bottone('Applica le modifiche scelte')).toBeTruthy());
    expect(schermo().textContent).toContain('Fonte del piano non disponibile: <b>x</b>');
    bottone('Applica le modifiche scelte').click();
    bottone('Ho capito, procedi').click();
    await vi.waitFor(() => expect(ctx.flusso.stato.passo).toBe('piano'));
    await vi.waitFor(() => expect(allarme()?.textContent).toContain('Il motore si e\' fermato.'));
    // Applica con busta ok false.
    risposte.applica = busta(null, { ok: false, errori: ['Errore dello strumento: azioni non presenti'] });
    bottone('Applica le modifiche scelte').click();
    bottone('Ho capito, procedi').click();
    await vi.waitFor(() => expect(allarme()?.textContent).toContain('azioni non presenti'));
    expect(ctx.flusso.stato.passo).toBe('piano');
  });

  it('piano_sintomo_internet_mostra_controllo_rete', async () => {
    expect(SINTOMO_INTERNET).toBe('internet');
    await apriPiano({ profilo: { etichette: [], sintomi: ['spazio'] } });
    expect(schermo().textContent).not.toContain('Controllo approfondito di internet');

    await apriPiano({ profilo: { etichette: [], sintomi: ['internet'] } });
    expect(schermo().textContent).toContain('Controllo approfondito di internet');
    bottone('Diagnosi completa').click();
    await vi.waitFor(() => expect(schermo().querySelectorAll('.risultati-rete li')).toHaveLength(3));
    expect(chiamate('rete')[0]).toEqual({ tipo: 'rete', lingua: 'it', completa: true });
    const testo = schermo().querySelector('.risultati-rete').textContent;
    for (const s of ['OK', 'WARN', 'CRIT']) expect(testo).toContain(s);
    expect(testiVuoti()).toEqual([]);
    expect(testo).toContain('<b>x</b>');
    expect(schermo().querySelector('.risultati-rete b')).toBeNull();
    bottone('Controlla per 5 minuti').click();
    await vi.waitFor(() => expect(chiamate('monitora')).toHaveLength(1));
    expect(chiamate('monitora')[0]).toEqual({ tipo: 'monitora', lingua: 'it', minuti: 5, intervallo: 30 });
  });

  it('piano_controllo_rete_in_corso_spegne_applica_e_ogni_bottone', async () => {
    let concludi;
    risposte.monitora = () => new Promise((r) => { concludi = r; });
    const ctx = await apriPiano({ profilo: { etichette: [], sintomi: ['internet'] } });
    expect(bottone('Applica le modifiche scelte').disabled).toBe(false);
    bottone('Controlla per 5 minuti').click();
    for (const b of schermo().querySelectorAll('button')) expect(b.disabled).toBe(true);
    expect(document.body.hasAttribute('data-occupato')).toBe(true);
    concludi(busta(fx('rete')));
    await vi.waitFor(() => expect(bottone('Applica le modifiche scelte').disabled).toBe(false));
    expect(bottone('Diagnosi completa').disabled).toBe(false);
    expect(schermo().querySelectorAll('.risultati-rete li')).toHaveLength(3);
    expect(ctx.flusso.stato.passo).toBe('piano');
  });

  it('piano_controllo_rete_finito_altrove_non_scrive_sul_piano', async () => {
    let concludi;
    risposte.rete = () => new Promise((r) => { concludi = r; });
    const ctx = await apriPiano({ profilo: { etichette: [], sintomi: ['internet'] } });
    bottone('Diagnosi completa').click();
    const vecchio = schermo().querySelector('.stato-rete');
    ctx.flusso.vai('report');
    expect(document.body.hasAttribute('data-occupato')).toBe(true);
    concludi(busta(fx('rete')));
    await vi.waitFor(() => expect(document.body.hasAttribute('data-occupato')).toBe(false));
    await new Promise((r) => { setTimeout(r, 10); });
    expect(vecchio.querySelector('.risultati-rete')).toBeNull();
  });

  it('scelteNonAnnullabili_solo_le_scelte', () => {
    const piano = fxGuidato();
    expect(scelteNonAnnullabili(piano, new Set(piano.map((v) => v.id))).map((v) => v.id))
      .toEqual(['pulizia-temp-utente', 'pulizia-cestino']);
    expect(scelteNonAnnullabili(piano, new Set(['pulizia-cestino', 'rete-flush-dns'])).map((v) => v.id))
      .toEqual(['pulizia-cestino']);
    expect(scelteNonAnnullabili(piano, new Set())).toEqual([]);
  });
});

describe('applico', () => {
  it('applicaScelte_salva_sessione_e_punteggio_dopo', async () => {
    const piano = fxGuidato();
    const ctx = nuovoCtx({ piano, scelte: new Set(['rete-flush-dns', 'pulizia-cestino']), profilo: { etichette: ['stampa'], sintomi: [] } });
    const esito = await applicaScelte(ctx);
    expect(esito.ok).toBe(true);
    // Le azioni nell'ordine del piano.
    expect(chiamate('applica')[0]).toEqual({ tipo: 'applica', lingua: 'it', azioni: ['pulizia-cestino', 'rete-flush-dns'], profilo: { etichette: ['stampa'], sintomi: [] } });
    expect(ctx.dati.sessione.id).toBe('20261205-102030-a1b2');
    expect(ctx.dati.punteggioDopo.punteggio).toBe(48);
  });

  it('applicaScelte_passa_la_misura_prima_mostrata', async () => {
    const prima = fx('punteggio');
    const ctx = nuovoCtx({
      piano: fx('piano'), scelte: new Set(['rete-flush-dns']), profilo: { etichette: [], sintomi: [] },
      punteggioPrima: prima, misuraPrima: prima.misura,
    });
    await applicaScelte(ctx);
    expect(chiamate('applica')[0]).toEqual({
      tipo: 'applica', lingua: 'it', azioni: ['rete-flush-dns'], profilo: { etichette: [], sintomi: [] }, misura_prima: prima.misura,
    });
  });

  it('applicaScelte_senza_misura_prima_non_la_passa', async () => {
    const ctx = nuovoCtx({ piano: fx('piano'), scelte: new Set(['rete-flush-dns']), misuraPrima: null });
    await applicaScelte(ctx);
    expect('misura_prima' in chiamate('applica')[0]).toBe(false);
  });

  it('applicaScelte_uac', async () => {
    risposte.applica = new Error('uac_rifiutato::Serve il permesso di amministratore: nessuna modifica fatta.');
    const ctx = nuovoCtx({ piano: fx('piano'), scelte: new Set(['rete-flush-dns']), profilo: { etichette: [], sintomi: [] } });
    const esito = await applicaScelte(ctx);
    expect(esito).toMatchObject({ ok: false, uac: true, errori: ['Serve il permesso di amministratore: nessuna modifica fatta.'] });
    expect(ctx.dati.sessione).toBeUndefined();
  });

  it('applicaScelte_uac_da_busta_con_codice', async () => {
    // Anche se il codice arriva dentro gli errori della busta, decide il codice e il
    // testo mostrato e' quello dell'interfaccia, senza prefisso.
    risposte.applica = busta(null, { ok: false, errori: ['uac_rifiutato::Serve il permesso di amministratore: nessuna modifica fatta.'] });
    const ctx = nuovoCtx({ piano: fx('piano'), scelte: new Set(['rete-flush-dns']), profilo: { etichette: [], sintomi: [] } });
    const esito = await applicaScelte(ctx);
    expect(esito).toMatchObject({ ok: false, uac: true, errori: ['Serve il permesso di amministratore: nessuna modifica fatta.'] });
  });

  it('applico_mostra_barra_e_va_al_prima_dopo', async () => {
    const ctx = nuovoCtx({ piano: fx('piano'), scelte: new Set(['rete-flush-dns']), profilo: { etichette: [], sintomi: [] }, punteggioPrima: fx('punteggio') });
    ctx.flusso.vai('piano');
    vaiA(ctx, 'applico');
    expect(schermo().querySelector('.fase-applica').textContent).toBe('Preparo le modifiche...');
    expect(schermo().querySelector('[role="progressbar"]')).toBeTruthy();
    await vi.waitFor(() => expect(ctx.flusso.stato.passo).toBe('prima-dopo'));
    expect(chiamate('punteggio')).toHaveLength(1);
  });

  it('applico_mostra_la_fase_e_Ferma', async () => {
    vi.useFakeTimers();
    let concludi;
    risposte.applica = () => new Promise((r) => { concludi = r; });
    risposte.avanzamento_applica = null;
    risposte.ferma_applica = true;
    const ctx = nuovoCtx({ piano: fx('piano'), scelte: new Set(['rete-flush-dns']), profilo: { etichette: [], sintomi: [] }, punteggioPrima: fx('punteggio') });
    ctx.flusso.vai('piano');
    vaiA(ctx, 'applico');
    await vi.advanceTimersByTimeAsync(1000);
    expect(bottone('Ferma')).toBeUndefined();
    risposte.avanzamento_applica = { fase: 'modifica', indice: 1, totale: 1, titolo: 'Svuota la memoria dei nomi di siti (DNS)', tipo: 'rete' };
    await vi.advanceTimersByTimeAsync(1000);
    expect(schermo().querySelector('.fase-applica').textContent).toBe('Modifica 1 di 1: Svuota la memoria dei nomi di siti (DNS)');
    // Il motore lavora: ogni bottone e' spento, Ferma no.
    expect(document.body.hasAttribute('data-occupato')).toBe(true);
    expect(bottone('Ferma').disabled).toBe(false);
    bottone('Ferma').click();
    await vi.advanceTimersByTimeAsync(0);
    expect(invoke.mock.calls.filter(([c]) => c === 'ferma_applica')).toHaveLength(1);
    expect(schermo().querySelector('.stato-ferma').textContent).toBe('Mi fermo appena finisce la modifica in corso...');
    concludi(busta(fx('applica')));
    await vi.advanceTimersByTimeAsync(0);
    await vi.waitFor(() => expect(ctx.flusso.stato.passo).toBe('prima-dopo'));
    // Finita l'applicazione non si legge piu' l'avanzamento.
    const letture = invoke.mock.calls.filter(([c]) => c === 'avanzamento_applica').length;
    await vi.advanceTimersByTimeAsync(3000);
    expect(invoke.mock.calls.filter(([c]) => c === 'avanzamento_applica')).toHaveLength(letture);
  });
});

describe('prima-dopo', () => {
  function ctxPrimaDopo(sessione = fx('applica')) {
    const prima = fx('punteggio');
    const dopo = structuredClone(prima);
    dopo.punteggio = 67;
    Object.assign(dopo.misura, { ram_usata_pct: 58.2, processi: 190, avvio_attivi: 14, servizi_automatici_attivi: 95, spazio_libero_gb: 19.3 });
    return nuovoCtx({ punteggioPrima: prima, misuraPrima: prima.misura, punteggioDopo: dopo, sessione });
  }

  it('prima_dopo_mostra_numeri_accanto_al_punteggio', () => {
    const ctx = ctxPrimaDopo();
    vaiA(ctx, 'prima-dopo');
    const punteggi = [...schermo().querySelectorAll('.punteggio-numero')].map((n) => n.textContent);
    expect(punteggi).toEqual(['48', '67']);
    const grafico = schermo().querySelector('svg');
    expect(grafico).toBeTruthy();
    const testo = grafico.textContent;
    for (const t of ['RAM usata', 'Processi', "Programmi all'avvio", 'Servizi automatici', 'Spazio libero',
      '71,4 %', '58,2 %', '212', '190', '96', '95', '18,6 GB', '19,3 GB']) {
      expect(testo).toContain(t);
    }
  });

  it('prima_dopo_azioni_fallite_e_riavvio', () => {
    vaiA(ctxPrimaDopo(), 'prima-dopo');
    const fallite = schermo().querySelector('.fallite');
    expect(fallite).toBeTruthy();
    expect(fallite.textContent).toContain('Svuota la memoria dei nomi di siti (DNS)');
    expect(fallite.textContent).toContain('<b>x</b>');
    expect(fallite.querySelector('b')).toBeNull();
    expect(schermo().textContent).toContain('Il tempo di avvio si confronta dopo il prossimo riavvio.');

    const senza = fx('applica');
    senza.voci = senza.voci.filter((v) => v.esito === 'fatto');
    senza.misura_dopo_attesa = false;
    senza.misura_dopo_programmata = false;
    vaiA(ctxPrimaDopo(senza), 'prima-dopo');
    expect(schermo().querySelector('.fallite')).toBeNull();
    expect(schermo().textContent).not.toContain('Il tempo di avvio si confronta dopo il prossimo riavvio.');
  });

  it('applico_dopo_il_motore_misura_senza_Ferma', async () => {
    vi.useFakeTimers();
    let concludiPunteggio;
    risposte.punteggio = () => new Promise((r) => { concludiPunteggio = r; });
    let concludi;
    risposte.applica = () => new Promise((r) => { concludi = r; });
    risposte.avanzamento_applica = { fase: 'modifica', indice: 1, totale: 1, titolo: 'Svuota la memoria dei nomi di siti (DNS)', tipo: 'rete' };
    const ctx = nuovoCtx({ piano: fx('piano'), scelte: new Set(['rete-flush-dns']), profilo: { etichette: [], sintomi: [] }, punteggioPrima: fx('punteggio') });
    ctx.flusso.vai('piano');
    vaiA(ctx, 'applico');
    await vi.advanceTimersByTimeAsync(1000);
    expect(bottone('Ferma')).toBeTruthy();
    concludi(busta(fx('applica')));
    await vi.advanceTimersByTimeAsync(0);
    expect(chiamate('punteggio')).toHaveLength(1);
    expect(ctx.flusso.stato.passo).toBe('applico');
    expect(schermo().querySelector('.fase-applica').textContent).toBe('Misuro di nuovo il PC per il confronto...');
    expect(bottone('Ferma')).toBeUndefined();
    const letture = invoke.mock.calls.filter(([c]) => c === 'avanzamento_applica').length;
    await vi.advanceTimersByTimeAsync(3000);
    expect(invoke.mock.calls.filter(([c]) => c === 'avanzamento_applica')).toHaveLength(letture);
    expect(bottone('Ferma')).toBeUndefined();
    concludiPunteggio(busta(fx('punteggio')));
    await vi.waitFor(() => expect(ctx.flusso.stato.passo).toBe('prima-dopo'));
  });

  it('applico_rientrando_durante_la_misura_dice_la_misura', async () => {
    vi.useFakeTimers();
    let concludiPunteggio;
    risposte.punteggio = () => new Promise((r) => { concludiPunteggio = r; });
    let concludi;
    risposte.applica = () => new Promise((r) => { concludi = r; });
    const ctx = nuovoCtx({ piano: fx('piano'), scelte: new Set(['rete-flush-dns']), profilo: { etichette: [], sintomi: [] }, punteggioPrima: fx('punteggio') });
    ctx.flusso.vai('piano');
    vaiA(ctx, 'applico');
    // Si va altrove e si torna: il pannello nuovo deve sapere che il motore ha finito.
    vaiA(ctx, 'storico');
    concludi(busta(fx('applica')));
    await vi.advanceTimersByTimeAsync(0);
    vaiA(ctx, 'applico');
    expect(schermo().querySelector('.fase-applica').textContent).toBe('Misuro di nuovo il PC per il confronto...');
    expect(chiamate('applica')).toHaveLength(1);
    concludiPunteggio(busta(fx('punteggio')));
    await vi.waitFor(() => expect(ctx.flusso.stato.passo).toBe('prima-dopo'));
  });

  it('prima_dopo_separa_le_modifiche_fermate', () => {
    const s = fx('applica');
    s.voci = [
      { id_azione: 'a', titolo: 'Fatta bene', esito: 'fatto', errore: null },
      { id_azione: 'b', titolo: 'Andata male', esito: 'errore', errore: 'Accesso negato' },
      // Sessione di una versione vecchia: niente codice, si riconosce dal testo (legacy).
      { id_azione: 'c', titolo: 'Mai partita', esito: 'saltato', errore: 'Fermato da te' },
      // Sessione nuova: decide il codice, qualunque sia il testo dell'errore.
      { id_azione: 'd', titolo: 'Fermata dal codice', esito: 'saltato', errore: 'Interrotto da te', codice: 'fermato_da_te' },
      // Con un altro codice il testo legacy non basta: e' una modifica fallita.
      { id_azione: 'e', titolo: 'Saltata per altro', esito: 'saltato', errore: 'Fermato da te', codice: 'non_applicabile' },
    ];
    vaiA(ctxPrimaDopo(s), 'prima-dopo');
    const fallite = schermo().querySelector('.fallite');
    expect(fallite.textContent).toContain('Queste modifiche non sono riuscite:');
    expect(fallite.textContent).toContain('Andata male: Accesso negato');
    expect(fallite.textContent).toContain('Saltata per altro: Fermato da te');
    expect(fallite.textContent).not.toContain('Mai partita');
    expect(fallite.textContent).not.toContain('Fermata dal codice');
    const fermate = schermo().querySelector('.fermate');
    expect(fermate.querySelector('p').textContent).toBe("Non sono partite perche' hai premuto Ferma:");
    expect([...fermate.querySelectorAll('ul > li')].map((l) => l.textContent)).toEqual(['Mai partita', 'Fermata dal codice']);

    // Solo modifiche fermate: niente elenco delle fallite.
    s.voci = [s.voci[0], s.voci[2]];
    vaiA(ctxPrimaDopo(s), 'prima-dopo');
    expect(schermo().querySelector('.fallite')).toBeNull();
    expect(schermo().querySelector('.fermate')).toBeTruthy();
    expect(testiVuoti()).toEqual([]);
  });

  it('prima_dopo_legacy_riconosciuto_anche_in_inglese', () => {
    // Sessione vecchia con il testo italiano 'Fermato da te' e app in inglese:
    // il ripiego legacy deve riconoscere la modifica fermata, non fallita.
    const s = fx('applica');
    s.voci = [
      { id_azione: 'a', titolo: 'Done fine', esito: 'fatto', errore: null },
      { id_azione: 'c', titolo: 'Never started', esito: 'saltato', errore: 'Fermato da te' },
    ];
    impostaLingua('en');
    vaiA(ctxPrimaDopo(s), 'prima-dopo');
    expect(schermo().querySelector('.fallite')).toBeNull();
    const fermate = schermo().querySelector('.fermate');
    expect(fermate).toBeTruthy();
    expect([...fermate.querySelectorAll('ul > li')].map((l) => l.textContent)).toEqual(['Never started']);
    impostaLingua('it');
  });

  it('prima_dopo_senza_misura_dopo_mostra_i_numeri_di_prima_e_le_penalita', () => {
    // Il punteggio "dopo" non e' riuscito e la sessione aspetta il riavvio: niente confronto.
    const prima = fx('punteggio');
    const sessione = { ...fx('applica'), misura_dopo: null, misura_dopo_attesa: true };
    vaiA(nuovoCtx({ punteggioPrima: prima, misuraPrima: prima.misura, sessione }), 'prima-dopo');
    const punteggi = [...schermo().querySelectorAll('.punteggio-numero')].map((n) => n.textContent);
    expect(punteggi).toEqual(['48', '-']);
    const numeri = schermo().querySelector('.numeri-misura');
    expect(numeri).toBeTruthy();
    for (const t of ['RAM usata', '71,4 %', 'Processi', '212', "Programmi all'avvio", '14', 'Servizi automatici', '96', 'Spazio libero', '18,6 GB']) {
      expect(numeri.textContent).toContain(t);
    }
    const penalita = schermo().querySelector('.penalita');
    expect(penalita).toBeTruthy();
    expect(penalita.textContent).toContain('La memoria (RAM) e\' usata al 71.4% (oltre il 50%).');
    expect(penalita.textContent).toContain('<b>x</b>');
    expect(penalita.querySelector('b')).toBeNull();
    expect(schermo().querySelector('svg.grafico-confronto')).toBeNull();
    expect(testiVuoti()).toEqual([]);
  });

  it('prima_dopo_con_solo_il_dopo_mostra_i_numeri_del_dopo', () => {
    // "Continua senza misura": c'e' solo il punteggio dopo.
    const dopo = fx('punteggio');
    vaiA(nuovoCtx({ punteggioDopo: dopo, sessione: { ...fx('applica'), misura_prima: null } }), 'prima-dopo');
    expect([...schermo().querySelectorAll('.punteggio-numero')].map((n) => n.textContent)).toEqual(['-', '48']);
    expect(schermo().querySelector('.numeri-misura').textContent).toContain('212');
    expect(schermo().querySelector('.penalita').textContent).toContain('Resta libero solo il 7.8% del disco');
  });

  it('senza_confronto_prima_vuota_usa_i_numeri_dopo', () => {
    // "Prima" c'e' ma senza campi numerici ne' penalita': si passa ai numeri del "dopo".
    const dopo = fx('punteggio');
    vaiA(nuovoCtx({ punteggioDopo: dopo, misuraPrima: {}, sessione: { ...fx('applica'), misura_prima: {}, misura_dopo: null } }), 'prima-dopo');
    expect(schermo().textContent).not.toContain('I numeri del confronto non sono disponibili.');
    expect(schermo().querySelector('.numeri-misura').textContent).toContain('212');
    expect(schermo().textContent).toContain('I numeri di dopo le modifiche:');
  });

  it('prima_dopo_senza_nessuna_misura_lo_dice', () => {
    vaiA(nuovoCtx({ sessione: { ...fx('applica'), misura_prima: null, misura_dopo: null } }), 'prima-dopo');
    expect(schermo().textContent).toContain('I numeri del confronto non sono disponibili.');
    expect(schermo().querySelector('.numeri-misura')).toBeNull();
  });

  it('righeConfronto_salta_valori_mancanti', () => {
    const prima = fx('misura');
    const dopo = { ...prima, processi: null, ram_usata_pct: 60 };
    const righe = righeConfronto(prima, dopo);
    expect(righe.map((r) => r.etichetta)).toEqual(['RAM usata', "Programmi all'avvio", 'Servizi automatici', 'Spazio libero']);
    expect(righe[0]).toEqual({ etichetta: 'RAM usata', prima: 71.4, dopo: 60, unita: '%', meglio: 'meno' });
    expect(righe[3]).toMatchObject({ unita: 'GB', meglio: 'piu' });
    expect(righeConfronto(null, dopo)).toEqual([]);
  });
});

describe('report', () => {
  async function apriReport() {
    const ctx = nuovoCtx({ sessione: fx('applica') });
    vaiA(ctx, 'report');
    await vi.waitFor(() => expect(bottone('Apri il report')).toBeTruthy());
    return ctx;
  }

  it('report_apre_e_salva_copia', async () => {
    const r = fx('report');
    await apriReport();
    expect(chiamate('report')[0]).toEqual({ tipo: 'report', lingua: 'it', sessione: '20261205-102030-a1b2', cliente: '' });
    expect(schermo().querySelector('b')).toBeNull();
    bottone('Apri il report').click();
    await vi.waitFor(() => expect(invoke).toHaveBeenCalledWith('apri_percorso', { percorso: r.html }));
    dialog.save.mockResolvedValue('C:\\Users\\m\\Desktop\\copia.html');
    bottone('Salva una copia...').click();
    await vi.waitFor(() => expect(invoke).toHaveBeenCalledWith('salva_copia', { origine: r.html, destinazione: 'C:\\Users\\m\\Desktop\\copia.html' }));
    expect(dialog.save.mock.calls[0][0].filters[0].extensions).toEqual(['html']);
  });

  it('report_mostra_avvisi_della_busta', async () => {
    const avviso = 'Copia del report salvata sulla chiavetta: E:\\dati\\report\\PC-S1.';
    risposte.report = busta(fx('report'), { avvisi: [avviso] });
    await apriReport();
    expect(schermo().querySelector('.riquadro-avvisi')?.textContent).toContain(avviso);
  });

  it('report_salva_annullato_o_rifiutato', async () => {
    await apriReport();
    dialog.save.mockResolvedValue(null);
    bottone('Salva una copia...').click();
    await vi.waitFor(() => expect(dialog.save).toHaveBeenCalled());
    await Promise.resolve();
    expect(invoke.mock.calls.some(([c]) => c === 'salva_copia')).toBe(false);
    dialog.save.mockResolvedValue('C:\\x.html');
    risposte.salva_copia = undefined;
    invoke.mockImplementation((cmd, args) => (cmd === 'salva_copia' ? Promise.reject('Copia non riuscita.') : rispondi(cmd, args)));
    bottone('Salva una copia...').click();
    await vi.waitFor(() => expect(allarme()?.textContent).toContain('Copia non riuscita.'));
  });

  it('report_in_corso_spegne_ogni_bottone_e_riprova_parte_una_volta', async () => {
    let concludi;
    risposte.report = () => new Promise((r) => { concludi = r; });
    document.body.append(el('nav', { id: 'menu' }, el('button', { type: 'button' }, 'Storico')));
    vaiA(nuovoCtx({ sessione: fx('applica') }), 'report');
    expect(document.body.hasAttribute('data-occupato')).toBe(true);
    expect(document.querySelector('#menu button').disabled).toBe(true);
    concludi(busta(null, { ok: false, errori: ['Sessione non trovata'] }));
    await vi.waitFor(() => expect(bottone('Riprova')?.disabled).toBe(false));
    expect(document.querySelector('#menu button').disabled).toBe(false);
    bottone('Riprova').click();
    // Subito spento tutto: un secondo clic non trova niente da premere.
    expect(document.body.hasAttribute('data-occupato')).toBe(true);
    expect(bottone('Riprova')).toBeUndefined();
    expect(document.querySelector('#menu button').disabled).toBe(true);
    expect(chiamate('report')).toHaveLength(2);
    concludi(busta(fx('report')));
    await vi.waitFor(() => expect(bottone('Apri il report')).toBeTruthy());
    expect(document.body.hasAttribute('data-occupato')).toBe(false);
  });

  it('report_busta_con_errori', async () => {
    risposte.report = busta(null, { ok: false, errori: ['Sessione non trovata'] });
    vaiA(nuovoCtx({ sessione: fx('applica') }), 'report');
    await vi.waitFor(() => expect(allarme()?.textContent).toContain('Sessione non trovata'));
  });
});

describe('sicurezza', () => {
  it('stringhe_ostili_restano_testo', async () => {
    const ctx = nuovoCtx({ profilo: { etichette: [], sintomi: [] } });
    vaiA(ctx, 'piano');
    await vi.waitFor(() => expect(schermo().textContent).toContain('<b>x</b>'));
    expect(schermo().querySelector('b')).toBeNull();
    // Anche il colloquio (aiuto ostile nella domanda touch).
    const c = nuovoCtx();
    vaiA(c, 'colloquio');
    await vi.waitFor(() => expect(schermo().textContent).toContain('Domanda 1 di 8'));
    bottone("Sì").click();
    for (let i = 0; i < 5; i++) bottone('No').click();
    expect(schermo().textContent).toContain('<b>x</b>');
    expect(schermo().querySelector('b')).toBeNull();
  });
});

describe('avvio', () => {
  it('main_avvia_chiede_stato_e_mostra_benvenuto', async () => {
    risposte.stato_app = { modalita: 'cliente', tecnico: null, motivo_licenza: { codice: 'nessuna', data: null, dettaglio: null }, versione: '0.2.0' };
    const { avvia } = await import('../ui/js/main.js');
    const ctx = await avvia();
    expect(invoke).toHaveBeenCalledWith('stato_app', {});
    expect(ctx.stato.modalita).toBe('cliente');
    expect(ctx.flusso.stato.passo).toBe('benvenuto');
    expect(schermo().querySelector('img[alt="Mike"]')).toBeTruthy();
  });
});
