// Modalita' Tecnico: la home con le tessere e una schermata per ogni modulo del motore, con tabelle ordinabili.
// Applica, conferme e report riusano le funzioni del percorso Cliente (schermate-cliente.js).
import { attesa, FRASI_RETE } from './attesa.js';
import { el } from './dom.js';
import { byte, data, giorno, almeno, livello, passoHome, titoloHome } from './formato.js';
import { numero } from './grafici.js';
import { tabella } from './tabella.js';
import {
  registraSchermata, registraGuardia, vaiA, chiedi, riquadroErrore, riquadroAvvisi, sostituisci, bottone, ancoraSu,
  schermataPiano, applicaScelte, pannelloReport,
} from './schermate-cliente.js';
import { sessioniDallaPiuRecente, etichettaSessione, titoliSessione } from './storico.js';
import { mentreOccupato } from './occupato.js';
import { pannelloApplica } from './avanzamento.js';
import { aggiornamentiDisponibili } from './aggiornamenti.js';
// Prestazioni, Salute dischi, Ripara Windows e Passaggio a SSD: registrano le loro schermate.
import './schermate-tecnico-avanzate.js';

export { prestazioniScelte, deveContinuareRiparazione, righeDischi, vociCorrezioniSsd } from './schermate-tecnico-avanzate.js';

const MAX_CLIENTE = 80;
// Limiti del motore: Invoke-CCNetMonitor accetta da 1 a 720 minuti e almeno 10 secondi di intervallo.
const MINUTI = { min: 1, max: 720, predefinito: 5 };
const INTERVALLO = { min: 10, max: 3600, predefinito: 30 };

// ---------------------------------------------------------------- formati delle celle ---------------------------

// Funzioni (non costanti) perche' schermate-tecnico-avanzate.js le importa con un ciclo di import.
export function numerico(v) { return typeof v === 'number' && Number.isFinite(v); }
export function num(v) { return numerico(v) ? numero(v) : '-'; }
export function siNo(v) { return v === true ? "Sì" : v === false ? 'No' : '-'; }
export function testo(v) { return v == null || v === '' ? '-' : String(v); }
export function stato(v) { return el('span', { class: `stato stato-${String(v ?? '').toLowerCase()}` }, testo(v)); }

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

const ESITI_APPLICA = { fatto: 'fatta', errore: 'errore', 'in-corso': 'interrotta', saltato: 'saltata' };

// ---------------------------------------------------------------- schermate dei moduli --------------------------

export function sezioneTecnico(ctx, passo, titolo, ...figli) {
  return el('section', { class: `schermata tecnico ${passo}` },
    el('h1', {}, titolo),
    ...figli,
    el('div', { class: 'azioni' }, bottone(titoloHome(ctx.stato), () => vaiA(ctx, 'tecnico'), { class: 'secondario' })));
}

// Un modulo che legge i dati dal motore e li mostra: errori in un allarme con Riprova, avvisi sotto.
export function schermataModulo(passo, titolo, richiesta, disegna, testoAttesa = 'Leggo i dati...') {
  return (ctx) => {
    const corpo = el('div', {});
    async function carica() {
      sostituisci(corpo, attesa(testoAttesa));
      const r = await chiedi(richiesta);
      if (!ancoraSu(ctx, passo)) return;
      if (!r.ok) {
        sostituisci(corpo, riquadroErrore(r.errori), bottone('Riprova', carica));
        return;
      }
      sostituisci(corpo, riquadroAvvisi(r.avvisi), disegna(r.dati, ctx),
        el('div', { class: 'azioni' }, bottone('Aggiorna', carica, { class: 'secondario' })));
    }
    carica();
    return sezioneTecnico(ctx, passo, titolo, corpo);
  };
}

export function elenco(dati) { return Array.isArray(dati) ? dati : []; }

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

const disegnaProgrammi = (dati) => tabella([
  { titolo: 'Nome', campo: 'nome' },
  { titolo: 'Versione', campo: 'versione' },
  { titolo: 'Editore', campo: 'editore' },
  { titolo: 'Installato il', campo: 'installato_il', testo: giorno },
  { titolo: 'Dimensione (MB)', campo: 'dimensione_mb', testo: num },
  { titolo: 'Tipo', campo: 'tipo' },
  { titolo: 'Segnali', campo: (r) => (Array.isArray(r.segnali) ? r.segnali.join(', ') : '') },
], elenco(dati));

export const colonneRisultati = [
  { titolo: 'Stato', campo: 'stato', testo: stato },
  { titolo: 'Categoria', campo: 'categoria' },
  { titolo: 'Controllo', campo: 'titolo' },
  { titolo: 'Messaggio', campo: 'messaggio' },
  { titolo: 'Dettagli', campo: 'dettagli' },
  { titolo: 'Cosa fare', campo: 'azione' },
];

// I consigli sul disco e sull'avvio portano alla schermata che li sistema; il resto (SSD, RAM) e' hardware.
function disegnaConsigli(dati, ctx) {
  const voci = elenco(dati);
  const disco = voci.some((v) => /disco quasi pieno|spazio/i.test(`${v.titolo} ${v.messaggio}`));
  return el('div', {},
    tabella(colonneRisultati.filter((c) => c.campo !== 'categoria'), voci),
    el('div', { class: 'azioni' },
      disco ? bottone('Libera spazio', () => vaiA(ctx, 'tecnico-pulizia')) : null,
      bottone("Programmi all'avvio", () => vaiA(ctx, 'tecnico-avvio'), { class: disco ? 'secondario' : '' })));
}

// ---------------------------------------------------------------- applica dai moduli ----------------------------

// Il piano Tecnico del motore (tutti i livelli) dice quali righe si possono sistemare: le voci del piano
// si collegano alle righe del modulo per id. Il profilo e' quello del piano completo, se c'e'.
const PROFILO_VUOTO = Object.freeze({ etichette: [], sintomi: [] });
const profiloDi = (ctx) => ctx.dati.profilo ?? PROFILO_VUOTO;

function tabellaEsiti(sessione) {
  return tabella([
    { titolo: 'Azione', campo: (v) => v.titolo ?? v.id_azione },
    { titolo: 'Esito', campo: (v) => ESITI_APPLICA[v.esito] ?? v.esito },
    { titolo: 'Errore', campo: 'errore' },
    { titolo: 'Liberati', campo: (v) => v.dettaglio?.liberati_byte, testo: (v) => (numerico(v) ? byte(v) : '-') },
  ], elenco(sessione?.voci));
}

// La fase (punto di ripristino, modifica N di M) la dice il pannello sotto il titolo.
const ATTESA_APPLICA = 'Applico le modifiche scelte';

// Applica le voci (punto di ripristino compreso) e disegna l'esito in nodo: la tabella delle voci con il loro
// esito, o l'allarme. Restituisce sempre la risposta, cosi' chi chiama puo' decidere il passo dopo.
export async function applicaIn(ctx, passo, nodo, ids, { attesaTitolo = ATTESA_APPLICA, frasi, intestazione = 'Fatto' } = {}) {
  const pannello = pannelloApplica({ titolo: attesaTitolo, frasi });
  sostituisci(nodo, pannello.nodo);
  let r;
  try {
    r = await mentreOccupato(chiedi({ tipo: 'applica', azioni: ids, profilo: profiloDi(ctx) }));
  } finally {
    pannello.chiudi();
  }
  // Chi applica in piu' passi (Ripara Windows: DISM poi SFC) non fa partire il passo dopo.
  if (r && typeof r === 'object') r.fermatoDaTe = pannello.fermato();
  if (!ancoraSu(ctx, passo)) return r;
  if (!r.ok) {
    sostituisci(nodo, riquadroErrore(r.errori));
    return r;
  }
  ctx.dati.sessione = r.dati;
  const s = r.dati ?? {};
  sostituisci(nodo,
    el('h2', {}, intestazione),
    tabellaEsiti(s),
    s.punto_ripristino === false && s.punto_ripristino_motivo
      ? el('p', { class: 'nota' }, `Il punto di ripristino non e' stato creato: ${s.punto_ripristino_motivo}`)
      : null,
    riquadroAvvisi(r.avvisi),
    el('div', { class: 'azioni' },
      // Il report e' solo del livello Tecnico.
      almeno(ctx.stato, 'tecnico') ? bottone('Crea il report', () => vaiA(ctx, 'tecnico-report')) : null,
      bottone('Storico', () => vaiA(ctx, 'storico'), { class: 'secondario' })));
  return r;
}

// Il riquadro "Procedi / Annulla" prima di una modifica; Annulla lo toglie.
export function pannelloConferma(nodo, testoConferma, procedi) {
  sostituisci(nodo, el('div', { class: 'pannello-conferma', role: 'group', 'aria-label': 'Conferma' },
    el('p', { class: 'titolo-conferma' }, testoConferma),
    el('div', { class: 'azioni' },
      bottone('Procedi', procedi),
      bottone('Annulla', () => sostituisci(nodo), { class: 'secondario' }))));
}

// Conferma e applicazione delle voci scelte: l'esito resta nel nodo restituito. conferma(n, ids) da' il testo.
// dopo() parte quando l'applicazione e' riuscita (per esempio per rileggere l'elenco). attesaTitolo (testo, o
// funzione delle voci scelte) e frasi
// vanno all'attesa (le operazioni lunghe dicono la durata).
export function applicatore(ctx, passo, { conferma, dopo = () => {}, attesaTitolo = ATTESA_APPLICA, frasi }) {
  const esito = el('div', { class: 'esito', 'aria-live': 'polite' });

  async function applica(ids) {
    const titolo = typeof attesaTitolo === 'function' ? attesaTitolo(ids) : attesaTitolo;
    const r = await applicaIn(ctx, passo, esito, ids, { attesaTitolo: titolo, frasi });
    if (r.ok && ancoraSu(ctx, passo)) dopo();
    return r;
  }

  function chiediConferma(ids) {
    if (!ids.length) {
      sostituisci(esito, riquadroErrore('Segna almeno una voce.'));
      return;
    }
    pannelloConferma(esito, conferma(ids.length, ids), () => applica(ids));
  }

  return { esito, applica, chiediConferma, pulisci: () => sostituisci(esito) };
}

// Il piano Tecnico come mappa id -> voce; senza piano la mappa e' vuota e l'errore torna negli avvisi.
export async function pianoPerId(ctx) {
  const p = await chiedi({ tipo: 'piano', profilo: profiloDi(ctx) });
  return { piano: new Map((p.ok ? elenco(p.dati) : []).map((v) => [v.id, v])), errori: p.ok ? [] : elenco(p.errori) };
}

// Un modulo con le caselle: legge i dati e il piano, disegna la tabella con una casella per ogni riga che si
// puo' sistemare e un bottone che, dopo una conferma, applica le righe scelte. Con richiesta null non c'e' un
// modulo da leggere: disegna(null, piano) lavora solo sulle voci del piano.
export function schermataModuloApplicabile(passo, titolo, { richiesta, disegna, bottoneTesto, conferma, nota, attesaTitolo, frasi }) {
  return (ctx) => {
    const corpo = el('div', {});
    let scelte = () => [];
    const ap = applicatore(ctx, passo, { conferma, dopo: () => carica(), attesaTitolo, frasi });

    async function carica() {
      sostituisci(corpo, attesa(richiesta ? 'Leggo i dati...' : 'Preparo le voci...'));
      const r = richiesta ? await chiedi(richiesta) : { ok: true, dati: null, avvisi: [] };
      if (!ancoraSu(ctx, passo)) return;
      if (!r.ok) {
        sostituisci(corpo, riquadroErrore(r.errori), bottone('Riprova', carica));
        return;
      }
      // Senza piano la tabella si vede lo stesso, solo senza caselle.
      const { piano, errori } = await pianoPerId(ctx);
      if (!ancoraSu(ctx, passo)) return;
      const vista = disegna(r.dati, piano);
      scelte = vista.scelte;
      sostituisci(corpo, riquadroAvvisi([...elenco(r.avvisi), ...errori]), vista.nodo,
        nota ? el('p', { class: 'nota' }, nota) : null,
        el('div', { class: 'azioni' },
          bottone(bottoneTesto, () => ap.chiediConferma(scelte())),
          bottone('Aggiorna', () => { ap.pulisci(); carica(); }, { class: 'secondario' })));
    }
    carica();
    return sezioneTecnico(ctx, passo, titolo, corpo, ap.esito);
  };
}

// Una casella per riga; le righe senza azione nel piano hanno un trattino.
export function caselle(righe, idAzione, acceso) {
  const mappa = new Map();
  for (const r of righe) {
    const id = idAzione(r);
    if (id) mappa.set(r, el('input', { type: 'checkbox', name: 'scelta', value: id, checked: acceso(r), 'aria-label': `Scegli ${r.nome ?? r.titolo ?? id}` }));
  }
  return {
    colonna: { titolo: 'Scegli', campo: (r) => (mappa.has(r) ? 0 : 1), testo: (_, r) => mappa.get(r) ?? '-' },
    scelte: () => [...mappa.values()].filter((c) => c.checked).map((c) => c.value),
  };
}

// Il parere sulla voce di avvio: Microsoft e Windows restano attivi (il motore non li propone mai),
// le voci note come superflue sono consigliate, i comandi sospetti vanno controllati.
export function parereAvvio(voce, azione) {
  if (voce?.attiva === false) return { testo: "Gia' disattivato", consigliata: false };
  if (!azione) return { testo: 'Lascia attivo (serve a Windows o al PC)', consigliata: false };
  // Una voce sospetta va controllata prima: non parte mai gia' segnata.
  if (voce.sospetta) return { testo: 'Comando sospetto: controlla prima di disattivare', consigliata: false };
  if (azione.livello === 'sicura') return { testo: 'Consigliato: disattiva', consigliata: true };
  return { testo: "Si puo' disattivare se non serve", consigliata: false };
}

function disegnaAvvio(dati, piano) {
  const voci = elenco(dati);
  const azioneDi = (r) => (r.attiva !== false && piano.has(r.id) ? piano.get(r.id) : null);
  const c = caselle(voci, (r) => azioneDi(r)?.id, (r) => parereAvvio(r, azioneDi(r)).consigliata);
  return {
    scelte: c.scelte,
    nodo: tabella([
      c.colonna,
      { titolo: 'Nome', campo: 'nome' },
      { titolo: 'Parere', campo: (r) => parereAvvio(r, azioneDi(r)).testo },
      { titolo: 'Attiva', campo: (r) => siNo(r.attiva) },
      { titolo: 'Origine', campo: 'origine' },
      { titolo: 'Sospetta', campo: (r) => siNo(r.sospetta) },
      { titolo: 'Editore', campo: 'editore' },
      { titolo: 'Firma', campo: 'firma' },
      { titolo: 'Nota', campo: 'nota' },
      { titolo: 'Comando', campo: 'comando' },
    ], voci),
  };
}

function disegnaPulizia(dati, piano) {
  const voci = elenco(dati);
  const azioneDi = (r) => piano.get(`pulizia-${r.id}`) ?? null;
  // Il Cestino non si segna da solo: quello che c'e' dentro sparisce per sempre.
  const c = caselle(voci, (r) => azioneDi(r)?.id,
    (r) => r.id !== 'cestino' && numerico(r.byte) && r.byte > 0);
  const totByte = voci.reduce((t, v) => t + (numerico(v.byte) ? v.byte : 0), 0);
  const totFile = voci.reduce((t, v) => t + (numerico(v.file) ? v.file : 0), 0);
  return {
    scelte: c.scelte,
    nodo: el('div', {},
      tabella([
        c.colonna,
        { titolo: 'Cosa', campo: 'titolo' },
        { titolo: 'Percorso', campo: 'percorso' },
        { titolo: 'File', campo: 'file', testo: num },
        { titolo: 'Dimensione', campo: 'byte', testo: byte },
      ], voci),
      el('p', {}, `Totale: ${byte(totByte)} in ${totFile} file.`)),
  };
}

const CATEGORIE_REGISTRO = { avvio: "Avvio", disinstalla: 'Programmi installati', 'percorsi-app': 'Percorsi delle app' };

// Le voci di registro orfane partono segnate (il file non c'e' piu'); quelle sospette le decide il tecnico.
function disegnaRegistro(dati, piano) {
  const voci = elenco(dati);
  const c = caselle(voci, (r) => (piano.has(r.id) ? r.id : null), (r) => r.sospetta !== true);
  return {
    scelte: c.scelte,
    nodo: voci.length
      ? tabella([
        c.colonna,
        { titolo: 'Tipo', campo: (r) => CATEGORIE_REGISTRO[r.categoria] ?? r.categoria },
        { titolo: 'Nome', campo: 'nome' },
        { titolo: 'Parere', campo: (r) => (r.sospetta ? 'Sospetta: controlla prima' : 'Orfana: si puo\' eliminare') },
        { titolo: 'Motivo', campo: 'motivo' },
        { titolo: 'Dove', campo: (r) => (r.valore ? `${r.dove} [${r.valore}]` : r.dove) },
      ], voci)
      : el('p', {}, 'Nessuna voce orfana o sospetta: il registro e\' a posto.'),
  };
}

// ---------------------------------------------------------------- rete ------------------------------------------

function interoIn(valore, { min, max }) {
  const t = String(valore).trim();
  if (!/^\d+$/.test(t)) return null;
  const n = Number(t);
  return n >= min && n <= max ? n : null;
}

// Le soluzioni di rete del piano Tecnico, dopo una diagnosi: con problemi gravi o avvisi le voci sicure
// partono segnate. Cavo, Wi-Fi e router non si sistemano dal PC: lo dice la colonna "Cosa fare".
export function soluzioniRete(piano, risultati) {
  const problemi = elenco(risultati).some((x) => ['CRIT', 'WARN'].includes(String(x.stato).toUpperCase()));
  return [...piano.values()].filter((v) => v.modulo === 'rete')
    .map((v) => ({ voce: v, segnata: problemi && v.livello === 'sicura' }));
}

function pannelloSoluzioniRete(ctx, passo) {
  const nodo = el('div', { class: 'soluzioni' });
  const ap = applicatore(ctx, passo, {
    conferma: (n) => `Applico ${n === 1 ? '1 soluzione' : `${n} soluzioni`}. I ripristini di rete non si annullano e alcuni chiedono il riavvio.`,
  });
  async function carica(risultati) {
    sostituisci(nodo, attesa('Cerco le soluzioni...', { frasi: FRASI_RETE }));
    const { piano, errori } = await pianoPerId(ctx);
    if (!ancoraSu(ctx, passo)) return;
    const voci = soluzioniRete(piano, risultati);
    const c = caselle(voci, (x) => x.voce.id, (x) => x.segnata);
    sostituisci(nodo,
      el('h2', {}, 'Soluzioni che posso applicare'),
      riquadroAvvisi(errori),
      voci.length
        ? tabella([
          c.colonna,
          { titolo: 'Soluzione', campo: (x) => x.voce.titolo },
          { titolo: 'Livello', campo: (x) => x.voce.livello },
          { titolo: 'Riavvio', campo: (x) => siNo(x.voce.riavvio === true) },
          { titolo: 'Spiegazione', campo: (x) => x.voce.spiegazione },
        ], voci)
        : el('p', {}, 'Nessuna soluzione da applicare su questo PC.'),
      el('p', { class: 'nota' }, 'Cavo, Wi-Fi debole e router non si sistemano dal PC: per quelli segui la colonna "Cosa fare".'),
      voci.length ? el('div', { class: 'azioni' }, bottone('Applica le soluzioni segnate', () => ap.chiediConferma(c.scelte()))) : null,
      ap.esito);
  }
  return { nodo, carica };
}

function schermataRete(ctx) {
  const passo = 'tecnico-rete';
  const completa = el('input', { type: 'checkbox', name: 'completa' });
  const minuti = el('input', { type: 'number', name: 'minuti', min: MINUTI.min, max: MINUTI.max, value: MINUTI.predefinito });
  const intervallo = el('input', { type: 'number', name: 'intervallo', min: INTERVALLO.min, max: INTERVALLO.max, value: INTERVALLO.predefinito });
  const esito = el('div', { class: 'esito', 'aria-live': 'polite' });
  const bottoni = [];
  const soluzioni = pannelloSoluzioniRete(ctx, passo);

  // Un controllo alla volta: mentre il motore lavora (anche minuti, con monitora) ogni bottone e' spento.
  async function esegui(richiesta, testo) {
    sostituisci(esito, attesa(testo, { frasi: FRASI_RETE }));
    const r = await mentreOccupato(chiedi(richiesta));
    if (!ancoraSu(ctx, passo)) return;
    if (!r.ok) {
      sostituisci(esito, riquadroErrore(r.errori));
      return;
    }
    const risultati = elenco(r.dati?.risultati);
    sostituisci(esito, riquadroAvvisi(r.avvisi), tabella(colonneRisultati, risultati), soluzioni.nodo);
    soluzioni.carica(risultati);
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
    schermataPiano(ctx, { modalita: 'tecnico', guidato: false, dopo: () => vaiA(ctx, 'tecnico-applico') }));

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
    sostituisci(modulo, attesa('Preparo le caselle del profilo...'));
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
  const pannello = pannelloApplica();
  const corpo = el('div', {}, pannello.nodo);
  applicaScelte(ctx, { punteggioDopo: false }).finally(pannello.chiudi).then((esito) => {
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
      tabellaEsiti(s),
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
      sessioni.map((s) => el('option', {
        value: s.id, selected: s.id === scelta, title: titoliSessione(s).join('\n'),
      }, etichettaSessione(s))));
    // Il dettaglio leggibile della sessione scelta: i nomi delle modifiche,
    // mai gli id tecnici.
    const dettaglio = el('div', { class: 'dettaglio-sessione' });
    function disegnaDettaglio() {
      const s = sessioni.find((x) => x.id === sessione.value) ?? sessioni[0];
      const titoli = titoliSessione(s);
      sostituisci(dettaglio, titoli.length
        ? el('details', {},
          el('summary', {}, `Modifiche della sessione scelta (${titoli.length})`),
          el('ul', { class: 'titoli-sessione' }, titoli.map((t) => el('li', {}, t))))
        : null);
    }
    sessione.addEventListener('change', disegnaDettaglio);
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
      sostituisci(risultato, attesa('Preparo il report...'));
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
      dettaglio,
      el('div', { class: 'azioni' }, crea));
    disegnaDettaglio();
  }

  async function carica() {
    sostituisci(corpo, attesa('Leggo le sessioni...'));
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
  { livello: 'tecnico', titolo: 'Misura e punteggio', passo: 'tecnico-misura', nota: 'Punteggio con i numeri e le penalita\'.' },
  { livello: 'tecnico', titolo: 'Servizi e piano completo', passo: 'tecnico-piano', nota: 'Tutte le azioni, di ogni livello.' },
  { livello: 'casa', titolo: 'Avvio', passo: 'tecnico-avvio', nota: "Programmi, attivita' e servizi che partono con Windows." },
  { livello: 'casa', titolo: 'Programmi', passo: 'tecnico-programmi', nota: 'Programmi installati e segnali.' },
  { livello: 'casa', titolo: 'Pulizia', passo: 'tecnico-pulizia', nota: 'Spazio che si puo\' liberare.' },
  { livello: 'casa', titolo: 'Prestazioni', passo: 'tecnico-prestazioni', nota: 'Profilo prestazioni e pulizia profonda.' },
  { livello: 'casa', titolo: 'Salute dischi', passo: 'tecnico-dischi', nota: 'Usura, temperatura ed errori dei dischi.' },
  { livello: 'casa', titolo: 'Ripara Windows', passo: 'tecnico-ripara', nota: "DISM e SFC con l'esito spiegato." },
  { livello: 'casa', titolo: 'Passaggio a SSD', passo: 'tecnico-ssd', nota: 'Controlli prima e dopo, guida con Rescuezilla.' },
  { livello: 'tecnico', titolo: 'Registro', passo: 'tecnico-registro', nota: 'Voci orfane o sospette, eliminate con copia di riserva.' },
  { livello: 'tecnico', titolo: 'Rete', passo: 'tecnico-rete', nota: 'Diagnosi e monitoraggio della connessione.' },
  { livello: 'tecnico', titolo: 'Consigli', passo: 'tecnico-consigli', nota: 'Disco, memoria, processore e batteria.' },
  { livello: 'tecnico', titolo: 'Report', passo: 'tecnico-report', nota: 'Report di una sessione per il cliente.' },
  { livello: 'casa', titolo: 'Storico', passo: 'storico', nota: 'Modifiche fatte e ripristino.' },
];
// Solo con stato.aggiornamenti_disponibili (Casa o Tecnico, app installata, chiave dell'updater presente).
const TESSERA_AGGIORNAMENTI = { livello: 'casa', titolo: 'Aggiornamenti', passo: 'tecnico-aggiornamenti', nota: 'Nuove versioni di VM ClearCheck.' };

// Una tessera sopra il livello dell'utente porta alla schermata "Sblocca di piu'"
// (resta raggiungibile da tastiera e dai lettori di schermo, a differenza di un
// bottone disabilitato) con la nota "Disponibile con Tecnico".
function tessera(ctx, x) {
  if (almeno(ctx.stato, x.livello)) {
    return el('li', { class: 'tessera' }, bottone(x.titolo, () => vaiA(ctx, x.passo)), el('p', { class: 'nota' }, x.nota));
  }
  return el('li', { class: 'tessera tessera-bloccata' },
    bottone(x.titolo, () => vaiA(ctx, 'sblocca')),
    el('p', { class: 'nota' }, 'Disponibile con Tecnico'));
}

function schermataHome(ctx) {
  const t = ctx.stato?.tecnico ?? ctx.stato?.intestatario;
  const tessere = aggiornamentiDisponibili(ctx.stato) ? [...TESSERE, TESSERA_AGGIORNAMENTI] : TESSERE;
  // Casa non scade: la sua scadenza tecnica (2099) non si mostra.
  const licenza = t
    ? (livello(ctx.stato) === 'casa'
      ? `Licenza di ${t.nome} (${t.id}), senza scadenza.`
      : `Licenza di ${t.nome} (${t.id}), valida fino al ${giorno(t.scadenza)}.`)
    : null;
  return el('section', { class: `schermata tecnico home-tecnico livello-${livello(ctx.stato)}` },
    el('h1', {}, titoloHome(ctx.stato)),
    licenza ? el('p', { class: 'nota' }, licenza) : null,
    el('ul', { class: 'tessere' }, tessere.map((x) => tessera(ctx, x))));
}

// Un passo tecnico-* si apre solo se il livello basta per la sua tessera; fuori dall'elenco (es. tecnico-applico)
// e' Tecnico. Altrimenti si va alla home del livello.
registraGuardia((ctx, passo) => {
  // Anche la home 'tecnico' e' solo per Casa e Tecnico: Gratis ha il percorso guidato.
  if (passo === 'tecnico') return almeno(ctx.stato, 'casa') ? passo : passoHome(ctx.stato);
  if (!/^tecnico-/.test(passo)) return passo;
  const tessera = [...TESSERE, TESSERA_AGGIORNAMENTI].find((x) => x.passo === passo);
  return almeno(ctx.stato, tessera?.livello ?? 'tecnico') ? passo : passoHome(ctx.stato);
});
registraSchermata('tecnico', schermataHome);
registraSchermata('tecnico-misura', schermataModulo('tecnico-misura', 'Misura e punteggio', { tipo: 'punteggio' }, disegnaMisura));
registraSchermata('tecnico-piano', schermataPianoTecnico);
registraSchermata('tecnico-applico', schermataApplicoTecnico);
registraSchermata('tecnico-avvio', schermataModuloApplicabile('tecnico-avvio', 'Avvio', {
  richiesta: { tipo: 'avvio' },
  disegna: disegnaAvvio,
  bottoneTesto: 'Disattiva i segnati',
  conferma: (n) => `Disattivo all'avvio ${n === 1 ? '1 voce' : `${n} voci`}. Non cancello nulla: si riattivano dallo Storico.`,
  nota: "Segnate ci sono le voci consigliate. Disattivare non disinstalla: il programma si apre comunque quando serve.",
}));
registraSchermata('tecnico-programmi', schermataModulo('tecnico-programmi', 'Programmi', { tipo: 'programmi' }, disegnaProgrammi));
registraSchermata('tecnico-pulizia', schermataModuloApplicabile('tecnico-pulizia', 'Pulizia', {
  richiesta: { tipo: 'pulizia' },
  disegna: disegnaPulizia,
  bottoneTesto: 'Libera spazio',
  conferma: (n) => `Cancello i file di ${n === 1 ? '1 voce' : `${n} voci`}. La pulizia non si puo' annullare.`,
}));
registraSchermata('tecnico-registro', schermataModuloApplicabile('tecnico-registro', 'Registro', {
  richiesta: { tipo: 'registro' },
  disegna: disegnaRegistro,
  bottoneTesto: 'Elimina le voci segnate',
  conferma: (n) => `Elimino ${n === 1 ? '1 voce' : `${n} voci`} dal registro. Prima ne salvo una copia: si rimettono dallo Storico.`,
  nota: "Guardo solo l'avvio, i programmi installati e i percorsi delle app: niente pulizia profonda, che non velocizza il PC.",
}));
registraSchermata('tecnico-rete', schermataRete);
registraSchermata('tecnico-consigli', schermataModulo('tecnico-consigli', 'Consigli', { tipo: 'consigli' }, disegnaConsigli));
registraSchermata('tecnico-report', schermataReportTecnico);
// Nel percorso guidato da Tecnico il piano mostra anche il livello di ogni voce.
registraSchermata('piano', (ctx) => schermataPiano(ctx, { modalita: ctx.stato?.modalita === 'tecnico' ? 'tecnico' : 'cliente' }));
