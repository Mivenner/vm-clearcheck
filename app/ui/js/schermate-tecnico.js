// Modalita' Tecnico: la home con le tessere e una schermata per ogni modulo del motore, con tabelle ordinabili.
// Applica, conferme e report riusano le funzioni del percorso Cliente (schermate-cliente.js).
import { el } from './dom.js';
import { byte, data, giorno } from './formato.js';
import { numero } from './grafici.js';
import { tabella } from './tabella.js';
import {
  registraSchermata, vaiA, chiedi, riquadroErrore, riquadroAvvisi, sostituisci, bottone, ancoraSu,
  barraAvanzamento, schermataPiano, applicaScelte, pannelloReport,
} from './schermate-cliente.js';
import { sessioniDallaPiuRecente } from './storico.js';
import { mentreOccupato } from './occupato.js';
import { aggiornamentiDisponibili } from './aggiornamenti.js';

const MAX_CLIENTE = 80;
// Limiti del motore: Invoke-CCNetMonitor accetta da 1 a 720 minuti e almeno 10 secondi di intervallo.
const MINUTI = { min: 1, max: 720, predefinito: 5 };
const INTERVALLO = { min: 10, max: 3600, predefinito: 30 };

// ---------------------------------------------------------------- formati delle celle ---------------------------

const numerico = (v) => typeof v === 'number' && Number.isFinite(v);
const num = (v) => (numerico(v) ? numero(v) : '-');
const siNo = (v) => (v === true ? "Si'" : v === false ? 'No' : '-');
const testo = (v) => (v == null || v === '' ? '-' : String(v));
const stato = (v) => el('span', { class: `stato stato-${String(v ?? '').toLowerCase()}` }, testo(v));

const ETICHETTE_MISURA = {
  avvio_s: 'Tempo di avvio (s)',
  avvio_principale_s: 'Avvio principale (s)',
  ram_usata_pct: 'RAM usata (%)',
  ram_totale_gb: 'RAM totale (GB)',
  processi: 'Processi',
  avvio_attivi: "Programmi all'avvio",
  servizi_automatici_attivi: 'Servizi automatici attivi',
  spazio_libero_gb: 'Spazio libero (GB)',
  spazio_libero_pct: 'Spazio libero (%)',
  rete: 'Rete',
};

const ESITI_APPLICA = { fatto: 'fatta', errore: 'errore', 'in-corso': 'interrotta' };

// ---------------------------------------------------------------- schermate dei moduli --------------------------

function sezioneTecnico(ctx, passo, titolo, ...figli) {
  return el('section', { class: `schermata tecnico ${passo}` },
    el('h1', {}, titolo),
    ...figli,
    el('div', { class: 'azioni' }, bottone('Home tecnico', () => vaiA(ctx, 'tecnico'), { class: 'secondario' })));
}

// Un modulo che legge i dati dal motore e li mostra: errori in un allarme con Riprova, avvisi sotto.
function schermataModulo(passo, titolo, richiesta, disegna) {
  return (ctx) => {
    const corpo = el('div', {});
    async function carica() {
      sostituisci(corpo, el('p', {}, 'Leggo i dati...'));
      const r = await chiedi(richiesta);
      if (!ancoraSu(ctx, passo)) return;
      if (!r.ok) {
        sostituisci(corpo, riquadroErrore(r.errori), bottone('Riprova', carica));
        return;
      }
      sostituisci(corpo, riquadroAvvisi(r.avvisi), disegna(r.dati),
        el('div', { class: 'azioni' }, bottone('Aggiorna', carica, { class: 'secondario' })));
    }
    carica();
    return sezioneTecnico(ctx, passo, titolo, corpo);
  };
}

const elenco = (dati) => (Array.isArray(dati) ? dati : []);

function disegnaMisura(dati) {
  const misura = dati?.misura ?? {};
  const righe = Object.entries(ETICHETTE_MISURA)
    .filter(([campo]) => campo in misura)
    .map(([campo, voce]) => ({
      voce,
      valore: campo === 'rete' && misura.rete
        ? `${misura.rete.critici ?? 0} gravi, ${misura.rete.avvisi ?? 0} avvisi`
        : misura[campo],
    }));
  return el('div', {},
    el('p', { class: 'punteggio-riga' }, 'Punteggio: ', el('strong', {}, num(dati?.punteggio)), ' su 100'),
    el('h2', {}, 'I numeri della misura'),
    tabella([{ titolo: 'Voce', campo: 'voce' }, { titolo: 'Valore', campo: 'valore', testo: (v) => (numerico(v) ? num(v) : testo(v)) }], righe),
    el('h2', {}, "Penalita'"),
    tabella([
      { titolo: 'Voce', campo: (p) => ETICHETTE_MISURA[p.voce] ?? p.voce },
      { titolo: 'Punti', campo: 'punti' },
      { titolo: 'Motivo', campo: 'motivo' },
    ], elenco(dati?.penalita)));
}

const disegnaAvvio = (dati) => tabella([
  { titolo: 'Nome', campo: 'nome' },
  { titolo: 'Origine', campo: 'origine' },
  { titolo: 'Attiva', campo: (r) => siNo(r.attiva) },
  { titolo: 'Sospetta', campo: (r) => siNo(r.sospetta) },
  { titolo: 'Editore', campo: 'editore' },
  { titolo: 'Firma', campo: 'firma' },
  { titolo: 'Nota', campo: 'nota' },
  { titolo: 'Comando', campo: 'comando' },
], elenco(dati));

const disegnaProgrammi = (dati) => tabella([
  { titolo: 'Nome', campo: 'nome' },
  { titolo: 'Versione', campo: 'versione' },
  { titolo: 'Editore', campo: 'editore' },
  { titolo: 'Installato il', campo: 'installato_il', testo: giorno },
  { titolo: 'Dimensione (MB)', campo: 'dimensione_mb', testo: num },
  { titolo: 'Tipo', campo: 'tipo' },
  { titolo: 'Segnali', campo: (r) => (Array.isArray(r.segnali) ? r.segnali.join(', ') : '') },
], elenco(dati));

function disegnaPulizia(dati) {
  const voci = elenco(dati);
  const totByte = voci.reduce((t, v) => t + (numerico(v.byte) ? v.byte : 0), 0);
  const totFile = voci.reduce((t, v) => t + (numerico(v.file) ? v.file : 0), 0);
  return el('div', {},
    tabella([
      { titolo: 'Cosa', campo: 'titolo' },
      { titolo: 'Percorso', campo: 'percorso' },
      { titolo: 'File', campo: 'file', testo: num },
      { titolo: 'Dimensione', campo: 'byte', testo: byte },
    ], voci),
    el('p', {}, `Totale: ${byte(totByte)} in ${totFile} file.`));
}

const colonneRisultati = [
  { titolo: 'Stato', campo: 'stato', testo: stato },
  { titolo: 'Categoria', campo: 'categoria' },
  { titolo: 'Controllo', campo: 'titolo' },
  { titolo: 'Messaggio', campo: 'messaggio' },
  { titolo: 'Dettagli', campo: 'dettagli' },
  { titolo: 'Cosa fare', campo: 'azione' },
];

const disegnaConsigli = (dati) => tabella(colonneRisultati.filter((c) => c.campo !== 'categoria'), elenco(dati));

// ---------------------------------------------------------------- rete ------------------------------------------

function interoIn(valore, { min, max }) {
  const t = String(valore).trim();
  if (!/^\d+$/.test(t)) return null;
  const n = Number(t);
  return n >= min && n <= max ? n : null;
}

function schermataRete(ctx) {
  const passo = 'tecnico-rete';
  const completa = el('input', { type: 'checkbox', name: 'completa' });
  const minuti = el('input', { type: 'number', name: 'minuti', min: MINUTI.min, max: MINUTI.max, value: MINUTI.predefinito });
  const intervallo = el('input', { type: 'number', name: 'intervallo', min: INTERVALLO.min, max: INTERVALLO.max, value: INTERVALLO.predefinito });
  const esito = el('div', { class: 'esito', 'aria-live': 'polite' });
  const bottoni = [];

  // Un controllo alla volta: mentre il motore lavora (anche minuti, con monitora) ogni bottone e' spento.
  async function esegui(richiesta, attesa) {
    sostituisci(esito, el('p', {}, attesa));
    const r = await mentreOccupato(chiedi(richiesta));
    if (!ancoraSu(ctx, passo)) return;
    if (!r.ok) {
      sostituisci(esito, riquadroErrore(r.errori));
      return;
    }
    sostituisci(esito, riquadroAvvisi(r.avvisi), tabella(colonneRisultati, elenco(r.dati?.risultati)));
  }

  function monitora() {
    const m = interoIn(minuti.value, MINUTI);
    const i = interoIn(intervallo.value, INTERVALLO);
    if (m == null) {
      sostituisci(esito, riquadroErrore(`I minuti devono essere un numero intero da ${MINUTI.min} a ${MINUTI.max}.`));
      return;
    }
    if (i == null) {
      sostituisci(esito, riquadroErrore(`L'intervallo deve essere un numero intero di secondi da ${INTERVALLO.min} a ${INTERVALLO.max}.`));
      return;
    }
    esegui({ tipo: 'monitora', minuti: m, intervallo: i }, `Controllo la connessione per ${m} minuti...`);
  }

  bottoni.push(
    bottone('Controlla la rete', () => esegui({ tipo: 'rete', completa: completa.checked }, 'Controllo la connessione...')),
    bottone('Monitora', monitora, { class: 'secondario' }));

  return sezioneTecnico(ctx, passo, 'Rete',
    el('div', { class: 'scheda' },
      el('label', {}, completa, ' Diagnosi completa'),
      el('div', { class: 'azioni' }, bottoni[0])),
    el('div', { class: 'scheda' },
      el('label', {}, 'Minuti ', minuti),
      el('label', {}, ' Intervallo (secondi) ', intervallo),
      el('div', { class: 'azioni' }, bottoni[1])),
    esito);
}

// ---------------------------------------------------------------- piano completo e applica ----------------------

function casella(nome, valore, etichetta, acceso) {
  return el('label', { class: 'casella' },
    el('input', { type: 'checkbox', name: nome, value: valore, checked: acceso }), ' ', etichetta);
}

function schermataPianoTecnico(ctx) {
  const d = ctx.dati;
  const modulo = el('div', {});
  const piano = el('div', {});
  const mostraPiano = () => sostituisci(piano,
    schermataPiano(ctx, { modalita: 'tecnico', dopo: () => vaiA(ctx, 'tecnico-applico') }));

  // Il profilo dalle stesse domande del colloquio: un'etichetta per ogni domanda si-no, un sintomo per opzione.
  function disegnaModulo(domande) {
    const etichette = new Set(d.profilo?.etichette ?? []);
    const sintomi = new Set(d.profilo?.sintomi ?? []);
    const caselleEtichette = domande.filter((q) => q.etichetta_se_si)
      .map((q) => casella('etichetta', q.etichetta_se_si, q.testo, etichette.has(q.etichetta_se_si)));
    const caselleSintomi = domande.flatMap((q) => (q.opzioni ?? []).filter((o) => o.sintomo)
      .map((o) => casella('sintomo', o.sintomo, o.testo, sintomi.has(o.sintomo))));
    const scelti = (nome) => [...modulo.querySelectorAll(`input[name="${nome}"]`)].filter((c) => c.checked).map((c) => c.value);
    sostituisci(modulo,
      el('fieldset', { class: 'profilo' }, el('legend', {}, 'Il PC'), caselleEtichette),
      el('fieldset', { class: 'profilo' }, el('legend', {}, 'I problemi'), caselleSintomi),
      el('div', { class: 'azioni' }, bottone('Prepara il piano', () => {
        d.profilo = { etichette: scelti('etichetta'), sintomi: scelti('sintomo') };
        delete d.piano;
        delete d.scelte;
        mostraPiano();
      })));
  }

  async function caricaDomande() {
    sostituisci(modulo, el('p', {}, 'Preparo le caselle del profilo...'));
    const r = await chiedi({ tipo: 'domande' });
    if (!ancoraSu(ctx, 'tecnico-piano')) return;
    if (!r.ok) {
      sostituisci(modulo, riquadroErrore(r.errori), bottone('Riprova', caricaDomande));
      return;
    }
    disegnaModulo(elenco(r.dati));
  }

  caricaDomande();
  // Dopo un UAC rifiutato il piano torna con le scelte di prima.
  if (Array.isArray(d.piano)) mostraPiano();
  return sezioneTecnico(ctx, 'tecnico-piano', 'Servizi e piano completo',
    el('p', {}, 'Segna come si usa il PC e i problemi, poi prepara il piano: ci sono tutti i livelli.'),
    modulo, piano);
}

function schermataApplicoTecnico(ctx) {
  const d = ctx.dati;
  const corpo = el('div', {},
    el('p', {}, 'Creo un punto di ripristino e applico le modifiche...'),
    barraAvanzamento({ indeterminata: true, etichetta: 'Applico le modifiche' }).nodo);
  applicaScelte(ctx, { punteggioDopo: false }).then((esito) => {
    // Applicato: riaprendo il riquadro si prepara un piano nuovo (quello di prima e' gia' stato usato),
    // anche se nel frattempo si e' andati altrove.
    if (esito.ok) {
      delete d.piano;
      delete d.scelte;
    }
    if (!ancoraSu(ctx, 'tecnico-applico')) return;
    if (!esito.ok) {
      d.erroreApplica = esito.errori;
      vaiA(ctx, 'tecnico-piano');
      return;
    }
    const s = esito.sessione ?? {};
    sostituisci(corpo,
      tabella([
        { titolo: 'Azione', campo: (v) => v.titolo ?? v.id_azione },
        { titolo: 'Esito', campo: (v) => ESITI_APPLICA[v.esito] ?? v.esito },
        { titolo: 'Errore', campo: 'errore' },
        { titolo: 'Liberati', campo: (v) => v.dettaglio?.liberati_byte, testo: (v) => (numerico(v) ? byte(v) : '-') },
      ], elenco(s.voci)),
      s.punto_ripristino === false && s.punto_ripristino_motivo
        ? el('p', { class: 'nota' }, `Il punto di ripristino non e' stato creato: ${s.punto_ripristino_motivo}`)
        : null,
      riquadroAvvisi(esito.avvisi),
      el('div', { class: 'azioni' },
        bottone('Crea il report', () => vaiA(ctx, 'tecnico-report')),
        bottone('Storico', () => vaiA(ctx, 'storico'), { class: 'secondario' })));
  });
  return sezioneTecnico(ctx, 'tecnico-applico', 'Applico le modifiche', corpo);
}

// ---------------------------------------------------------------- report ----------------------------------------

// Lo stesso controllo di Rust sul nome del cliente, fatto prima di chiamare il motore.
export function erroreCliente(cliente) {
  if ([...cliente].length > MAX_CLIENTE) return `Il nome del cliente puo' avere al massimo ${MAX_CLIENTE} caratteri.`;
  if (/[\u0000-\u001f\u007f]/.test(cliente)) return 'Il nome del cliente non puo\' contenere caratteri di controllo.';
  if (cliente.startsWith('-')) return 'Il nome del cliente non puo\' iniziare con un trattino.';
  return null;
}

function schermataReportTecnico(ctx) {
  const corpo = el('div', {});
  const risultato = el('div', { class: 'esito', 'aria-live': 'polite' });

  function disegnaModulo(sessioni) {
    if (!sessioni.length) {
      sostituisci(corpo, el('p', {}, 'Nessuna sessione: applica prima qualche modifica.'));
      return;
    }
    const scelta = ctx.dati.sessione?.id;
    const sessione = el('select', { name: 'sessione', id: 'report-sessione' },
      sessioni.map((s) => el('option', { value: s.id, selected: s.id === scelta },
        `${data(s.creata)} - ${s.descrizione ?? ''}`)));
    const cliente = el('input', { type: 'text', name: 'cliente', id: 'report-cliente', maxlength: MAX_CLIENTE });
    const tecnico = el('input', {
      type: 'text', name: 'tecnico', id: 'report-tecnico', readonly: true, value: ctx.stato?.tecnico?.nome ?? '',
    });
    const crea = bottone('Crea il report', async () => {
      const nome = cliente.value.trim();
      const errore = erroreCliente(nome);
      if (errore) {
        sostituisci(risultato, riquadroErrore(errore));
        return;
      }
      sostituisci(risultato, el('p', {}, 'Preparo il report...'));
      // Il report chiede l'UAC: una richiesta alla volta, con ogni bottone spento.
      const r = await mentreOccupato(chiedi({ tipo: 'report', sessione: sessione.value, cliente: nome }));
      if (!ancoraSu(ctx, 'tecnico-report')) return;
      if (!r.ok || !r.dati?.html) {
        sostituisci(risultato, riquadroErrore(r.ok ? 'Il report non e\' stato creato.' : r.errori));
        return;
      }
      sostituisci(risultato, pannelloReport(r.dati.html, r.avvisi));
    });
    sostituisci(corpo,
      el('div', { class: 'modulo' },
        el('label', { for: 'report-sessione' }, 'Sessione'), sessione,
        el('label', { for: 'report-cliente' }, 'Cliente'), cliente,
        el('label', { for: 'report-tecnico' }, 'Tecnico'), tecnico),
      el('div', { class: 'azioni' }, crea));
  }

  async function carica() {
    sostituisci(corpo, el('p', {}, 'Leggo le sessioni...'));
    const r = await chiedi({ tipo: 'sessioni' });
    if (!ancoraSu(ctx, 'tecnico-report')) return;
    if (!r.ok) {
      sostituisci(corpo, riquadroErrore(r.errori), bottone('Riprova', carica));
      return;
    }
    disegnaModulo(sessioniDallaPiuRecente(r.dati?.sessioni));
  }

  carica();
  return sezioneTecnico(ctx, 'tecnico-report', 'Report', corpo, risultato);
}

// ---------------------------------------------------------------- home ------------------------------------------

const TESSERE = [
  { titolo: 'Misura e punteggio', passo: 'tecnico-misura', nota: 'Punteggio con i numeri e le penalita\'.' },
  { titolo: 'Servizi e piano completo', passo: 'tecnico-piano', nota: 'Tutte le azioni, di ogni livello.' },
  { titolo: 'Avvio', passo: 'tecnico-avvio', nota: "Programmi, attivita' e servizi che partono con Windows." },
  { titolo: 'Programmi', passo: 'tecnico-programmi', nota: 'Programmi installati e segnali.' },
  { titolo: 'Pulizia', passo: 'tecnico-pulizia', nota: 'Spazio che si puo\' liberare.' },
  { titolo: 'Rete', passo: 'tecnico-rete', nota: 'Diagnosi e monitoraggio della connessione.' },
  { titolo: 'Consigli', passo: 'tecnico-consigli', nota: 'Disco, memoria, processore e batteria.' },
  { titolo: 'Report', passo: 'tecnico-report', nota: 'Report di una sessione per il cliente.' },
  { titolo: 'Storico', passo: 'storico', nota: 'Modifiche fatte e ripristino.' },
];
// Solo con stato.aggiornamenti_disponibili (Tecnico, app installata, chiave dell'updater presente).
const TESSERA_AGGIORNAMENTI = { titolo: 'Aggiornamenti', passo: 'tecnico-aggiornamenti', nota: 'Nuove versioni di VM ClearCheck.' };

function schermataHome(ctx) {
  const t = ctx.stato?.tecnico;
  const tessere = aggiornamentiDisponibili(ctx.stato) ? [...TESSERE, TESSERA_AGGIORNAMENTI] : TESSERE;
  return el('section', { class: 'schermata tecnico home-tecnico' },
    el('h1', {}, 'Home tecnico'),
    t ? el('p', { class: 'nota' }, `Licenza di ${t.nome} (${t.id}), valida fino al ${giorno(t.scadenza)}.`) : null,
    el('ul', { class: 'tessere' }, tessere.map((x) => el('li', { class: 'tessera' },
      bottone(x.titolo, () => vaiA(ctx, x.passo)),
      el('p', { class: 'nota' }, x.nota)))));
}

registraSchermata('tecnico', schermataHome);
registraSchermata('tecnico-misura', schermataModulo('tecnico-misura', 'Misura e punteggio', { tipo: 'punteggio' }, disegnaMisura));
registraSchermata('tecnico-piano', schermataPianoTecnico);
registraSchermata('tecnico-applico', schermataApplicoTecnico);
registraSchermata('tecnico-avvio', schermataModulo('tecnico-avvio', 'Avvio', { tipo: 'avvio' }, disegnaAvvio));
registraSchermata('tecnico-programmi', schermataModulo('tecnico-programmi', 'Programmi', { tipo: 'programmi' }, disegnaProgrammi));
registraSchermata('tecnico-pulizia', schermataModulo('tecnico-pulizia', 'Pulizia', { tipo: 'pulizia' }, disegnaPulizia));
registraSchermata('tecnico-rete', schermataRete);
registraSchermata('tecnico-consigli', schermataModulo('tecnico-consigli', 'Consigli', { tipo: 'consigli' }, disegnaConsigli));
registraSchermata('tecnico-report', schermataReportTecnico);
// Nel percorso guidato da Tecnico il piano mostra anche il livello di ogni voce.
registraSchermata('piano', (ctx) => schermataPiano(ctx, { modalita: ctx.stato?.modalita === 'tecnico' ? 'tecnico' : 'cliente' }));
