// Modalita' Tecnico: la home con le tessere e una schermata per ogni modulo del motore, con tabelle ordinabili.
// Applica, conferme e report riusano le funzioni del percorso Cliente (schermate-cliente.js).
import { attesa, frasiRete } from './attesa.js';
import { t } from './lingua.js';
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
export function siNo(v) { return v === true ? t('comune.si') : v === false ? t('comune.no') : '-'; }
export function testo(v) { return v == null || v === '' ? '-' : String(v); }
export function stato(v) { return el('span', { class: `stato stato-${String(v ?? '').toLowerCase()}` }, testo(v)); }

const CAMPI_MISURA = ['avvio_s', 'avvio_principale_s', 'ram_usata_pct', 'ram_totale_gb', 'processi',
  'avvio_attivi', 'servizi_automatici_attivi', 'spazio_libero_gb', 'spazio_libero_pct', 'rete'];
const etichetteMisura = () => Object.fromEntries(CAMPI_MISURA.map((c) => [c, t(`tecnico.misuraVoce.${c}`)]));

const ESITI_APPLICA = () => ({ fatto: t('tecnico.esitiApplica.fatto'), errore: t('tecnico.esitiApplica.errore'), 'in-corso': t('tecnico.esitiApplica.inCorso'), saltato: t('tecnico.esitiApplica.saltato') });

// ---------------------------------------------------------------- schermate dei moduli --------------------------

export function sezioneTecnico(ctx, passo, titolo, ...figli) {
  return el('section', { class: `schermata tecnico ${passo}` },
    el('h1', {}, titolo),
    ...figli,
    el('div', { class: 'azioni' }, bottone(titoloHome(ctx.stato), () => vaiA(ctx, 'tecnico'), { class: 'secondario' })));
}

// Un modulo che legge i dati dal motore e li mostra: errori in un allarme con Riprova, avvisi sotto.
export function schermataModulo(passo, titolo, richiesta, disegna, testoAttesa = null) {
  testoAttesa ??= t('tecnico.leggoDati');
  return (ctx) => {
    const corpo = el('div', {});
    async function carica() {
      sostituisci(corpo, attesa(testoAttesa));
      const r = await chiedi(richiesta);
      if (!ancoraSu(ctx, passo)) return;
      if (!r.ok) {
        sostituisci(corpo, riquadroErrore(r.errori), bottone(t('comune.riprova'), carica));
        return;
      }
      sostituisci(corpo, riquadroAvvisi(r.avvisi), disegna(r.dati, ctx),
        el('div', { class: 'azioni' }, bottone(t('comune.aggiorna'), carica, { class: 'secondario' })));
    }
    carica();
    return sezioneTecnico(ctx, passo, titolo, corpo);
  };
}

export function elenco(dati) { return Array.isArray(dati) ? dati : []; }

function disegnaMisura(dati) {
  const misura = dati?.misura ?? {};
  const etichette = etichetteMisura();
  const righe = Object.entries(etichette)
    .filter(([campo]) => campo in misura)
    .map(([campo, voce]) => ({
      voce,
      valore: campo === 'rete' && misura.rete
        ? t('tecnico.misura.rete', { critici: misura.rete.critici ?? 0, avvisi: misura.rete.avvisi ?? 0 })
        : misura[campo],
    }));
  return el('div', {},
    el('p', { class: 'punteggio-riga' }, t('tecnico.misura.punteggioPrima'), el('strong', {}, num(dati?.punteggio)), t('tecnico.misura.punteggioDopo')),
    el('h2', {}, t('tecnico.misura.numeri')),
    tabella([{ titolo: t('colonna.voce'), campo: 'voce' }, { titolo: t('colonna.valore'), campo: 'valore', testo: (v) => (numerico(v) ? num(v) : testo(v)) }], righe),
    el('h2', {}, t('tecnico.misura.penalita')),
    tabella([
      { titolo: t('colonna.voce'), campo: (p) => etichette[p.voce] ?? p.voce },
      { titolo: t('colonna.punti'), campo: 'punti' },
      { titolo: t('colonna.motivo'), campo: 'motivo' },
    ], elenco(dati?.penalita)));
}

const disegnaProgrammi = (dati) => tabella([
  { titolo: t('colonna.nome'), campo: 'nome' },
  { titolo: t('colonna.versione'), campo: 'versione' },
  { titolo: t('colonna.editore'), campo: 'editore' },
  { titolo: t('colonna.installatoIl'), campo: 'installato_il', testo: giorno },
  { titolo: t('colonna.dimensioneMb'), campo: 'dimensione_mb', testo: num },
  { titolo: t('colonna.tipo'), campo: 'tipo' },
  { titolo: t('colonna.segnali'), campo: (r) => (Array.isArray(r.segnali) ? r.segnali.join(', ') : '') },
], elenco(dati));

export function colonneRisultati() {
  return [
    { titolo: t('colonna.stato'), campo: 'stato', testo: stato },
    { titolo: t('colonna.categoria'), campo: 'categoria' },
    { titolo: t('colonna.controllo'), campo: 'titolo' },
    { titolo: t('colonna.messaggio'), campo: 'messaggio' },
    { titolo: t('colonna.dettagli'), campo: 'dettagli' },
    { titolo: t('colonna.cosaFare'), campo: 'azione' },
  ];
}

// I consigli sul disco e sull'avvio portano alla schermata che li sistema; il resto (SSD, RAM) e' hardware.
// Il disco quasi pieno si riconosce dal codice della voce: le voci dei consigli arrivano
// fresche dal motore a ogni apertura, non si ricaricano da versioni vecchie.
function disegnaConsigli(dati, ctx) {
  const voci = elenco(dati);
  const disco = voci.some((v) => v.codice === 'disco_quasi_pieno');
  return el('div', {},
    tabella(colonneRisultati().filter((c) => c.campo !== 'categoria'), voci),
    el('div', { class: 'azioni' },
      disco ? bottone(t('consigli.liberaSpazio'), () => vaiA(ctx, 'tecnico-pulizia')) : null,
      bottone(t('consigli.programmiAvvio'), () => vaiA(ctx, 'tecnico-avvio'), { class: disco ? 'secondario' : '' })));
}

// ---------------------------------------------------------------- applica dai moduli ----------------------------

// Il piano Tecnico del motore (tutti i livelli) dice quali righe si possono sistemare: le voci del piano
// si collegano alle righe del modulo per id. Il profilo e' quello del piano completo, se c'e'.
const PROFILO_VUOTO = Object.freeze({ etichette: [], sintomi: [] });
const profiloDi = (ctx) => ctx.dati.profilo ?? PROFILO_VUOTO;

function tabellaEsiti(sessione) {
  return tabella([
    { titolo: t('colonna.azione'), campo: (v) => v.titolo ?? v.id_azione },
    { titolo: t('colonna.esito'), campo: (v) => ESITI_APPLICA()[v.esito] ?? v.esito },
    { titolo: t('colonna.errore'), campo: 'errore' },
    { titolo: t('colonna.liberati'), campo: (v) => v.dettaglio?.liberati_byte, testo: (v) => (numerico(v) ? byte(v) : '-') },
  ], elenco(sessione?.voci));
}

// La fase (punto di ripristino, modifica N di M) la dice il pannello sotto il titolo.
const ATTESA_APPLICA = () => t('avanzamento.titolo');

// Applica le voci (punto di ripristino compreso) e disegna l'esito in nodo: la tabella delle voci con il loro
// esito, o l'allarme. Restituisce sempre la risposta, cosi' chi chiama puo' decidere il passo dopo.
export async function applicaIn(ctx, passo, nodo, ids, { attesaTitolo = null, frasi, intestazione = null } = {}) {
  attesaTitolo ??= ATTESA_APPLICA();
  intestazione ??= t('tecnico.fatto');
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
      ? el('p', { class: 'nota' }, t('primadopo.puntoRipristino', { motivo: s.punto_ripristino_motivo }))
      : null,
    riquadroAvvisi(r.avvisi),
    el('div', { class: 'azioni' },
      // Il report e' solo del livello Tecnico.
      almeno(ctx.stato, 'tecnico') ? bottone(t('tecnico.creaReport'), () => vaiA(ctx, 'tecnico-report')) : null,
      bottone(t('comune.storico'), () => vaiA(ctx, 'storico'), { class: 'secondario' })));
  return r;
}

// Il riquadro "Procedi / Annulla" prima di una modifica; Annulla lo toglie.
export function pannelloConferma(nodo, testoConferma, procedi) {
  sostituisci(nodo, el('div', { class: 'pannello-conferma', role: 'group', 'aria-label': t('comune.conferma') },
    el('p', { class: 'titolo-conferma' }, testoConferma),
    el('div', { class: 'azioni' },
      bottone(t('comune.procedi'), procedi),
      bottone(t('comune.annullaDialogo'), () => sostituisci(nodo), { class: 'secondario' }))));
}

// Conferma e applicazione delle voci scelte: l'esito resta nel nodo restituito. conferma(n, ids) da' il testo.
// dopo() parte quando l'applicazione e' riuscita (per esempio per rileggere l'elenco). attesaTitolo (testo, o
// funzione delle voci scelte) e frasi
// vanno all'attesa (le operazioni lunghe dicono la durata).
export function applicatore(ctx, passo, { conferma, dopo = () => {}, attesaTitolo = null, frasi }) {
  attesaTitolo ??= ATTESA_APPLICA();
  const esito = el('div', { class: 'esito', 'aria-live': 'polite' });

  async function applica(ids) {
    const titolo = typeof attesaTitolo === 'function' ? attesaTitolo(ids) : attesaTitolo;
    const r = await applicaIn(ctx, passo, esito, ids, { attesaTitolo: titolo, frasi });
    if (r.ok && ancoraSu(ctx, passo)) dopo();
    return r;
  }

  function chiediConferma(ids) {
    if (!ids.length) {
      sostituisci(esito, riquadroErrore(t('tecnico.segnaVoce')));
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
      sostituisci(corpo, attesa(richiesta ? t('tecnico.leggoDati') : t('tecnico.preparoVoci')));
      const r = richiesta ? await chiedi(richiesta) : { ok: true, dati: null, avvisi: [] };
      if (!ancoraSu(ctx, passo)) return;
      if (!r.ok) {
        sostituisci(corpo, riquadroErrore(r.errori), bottone(t('comune.riprova'), carica));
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
          bottone(t('comune.aggiorna'), () => { ap.pulisci(); carica(); }, { class: 'secondario' })));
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
    if (id) mappa.set(r, el('input', { type: 'checkbox', name: 'scelta', value: id, checked: acceso(r), 'aria-label': t('tecnico.scegliAria', { nome: r.nome ?? r.titolo ?? id }) }));
  }
  return {
    colonna: { titolo: t('colonna.scegli'), campo: (r) => (mappa.has(r) ? 0 : 1), testo: (_, r) => mappa.get(r) ?? '-' },
    scelte: () => [...mappa.values()].filter((c) => c.checked).map((c) => c.value),
  };
}

// Il parere sulla voce di avvio: Microsoft e Windows restano attivi (il motore non li propone mai),
// le voci note come superflue sono consigliate, i comandi sospetti vanno controllati.
export function parereAvvio(voce, azione) {
  if (voce?.attiva === false) return { testo: t('avvio.giaDisattivato'), consigliata: false };
  if (!azione) return { testo: t('avvio.lasciaAttivo'), consigliata: false };
  // Una voce sospetta va controllata prima: non parte mai gia' segnata.
  if (voce.sospetta) return { testo: t('avvio.sospetto'), consigliata: false };
  if (azione.livello === 'sicura') return { testo: t('avvio.consigliato'), consigliata: true };
  return { testo: t('avvio.siPuo'), consigliata: false };
}

function disegnaAvvio(dati, piano) {
  const voci = elenco(dati);
  const azioneDi = (r) => (r.attiva !== false && piano.has(r.id) ? piano.get(r.id) : null);
  const c = caselle(voci, (r) => azioneDi(r)?.id, (r) => parereAvvio(r, azioneDi(r)).consigliata);
  return {
    scelte: c.scelte,
    nodo: tabella([
      c.colonna,
      { titolo: t('colonna.nome'), campo: 'nome' },
      { titolo: t('colonna.parere'), campo: (r) => parereAvvio(r, azioneDi(r)).testo },
      { titolo: t('colonna.attiva'), campo: (r) => siNo(r.attiva) },
      { titolo: t('colonna.origine'), campo: 'origine' },
      { titolo: t('colonna.sospetta'), campo: (r) => siNo(r.sospetta) },
      { titolo: t('colonna.editore'), campo: 'editore' },
      { titolo: t('colonna.firma'), campo: 'firma' },
      { titolo: t('colonna.nota'), campo: 'nota' },
      { titolo: t('colonna.comando'), campo: 'comando' },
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
        { titolo: t('colonna.cosa'), campo: 'titolo' },
        { titolo: t('colonna.percorso'), campo: 'percorso' },
        { titolo: t('colonna.file'), campo: 'file', testo: num },
        { titolo: t('colonna.dimensione'), campo: 'byte', testo: byte },
      ], voci),
      el('p', {}, t('pulizia.totale', { dimensione: byte(totByte), n: totFile }))),
  };
}

const CATEGORIE_REGISTRO = () => ({ avvio: t('registro.categorie.avvio'), disinstalla: t('registro.categorie.disinstalla'), 'percorsi-app': t('registro.categorie.percorsiApp') });

// Le voci di registro orfane partono segnate (il file non c'e' piu'); quelle sospette le decide il tecnico.
function disegnaRegistro(dati, piano) {
  const voci = elenco(dati);
  const c = caselle(voci, (r) => (piano.has(r.id) ? r.id : null), (r) => r.sospetta !== true);
  return {
    scelte: c.scelte,
    nodo: voci.length
      ? tabella([
        c.colonna,
        { titolo: t('colonna.tipo'), campo: (r) => CATEGORIE_REGISTRO()[r.categoria] ?? r.categoria },
        { titolo: t('colonna.nome'), campo: 'nome' },
        { titolo: t('colonna.parere'), campo: (r) => (r.sospetta ? t('registro.sospetta') : t('registro.orfana')) },
        { titolo: t('colonna.motivo'), campo: 'motivo' },
        { titolo: t('colonna.dove'), campo: (r) => (r.valore ? `${r.dove} [${r.valore}]` : r.dove) },
      ], voci)
      : el('p', {}, t('registro.aPosto')),
  };
}

// ---------------------------------------------------------------- rete ------------------------------------------

function interoIn(valore, { min, max }) {
  const testoValore = String(valore).trim();
  if (!/^\d+$/.test(testoValore)) return null;
  const n = Number(testoValore);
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
    conferma: (n) => t('rete.confermaSoluzioni', { n }),
  });
  async function carica(risultati) {
    sostituisci(nodo, attesa(t('rete.cercoSoluzioni'), { frasi: frasiRete() }));
    const { piano, errori } = await pianoPerId(ctx);
    if (!ancoraSu(ctx, passo)) return;
    const voci = soluzioniRete(piano, risultati);
    const c = caselle(voci, (x) => x.voce.id, (x) => x.segnata);
    sostituisci(nodo,
      el('h2', {}, t('rete.soluzioniTitolo')),
      riquadroAvvisi(errori),
      voci.length
        ? tabella([
          c.colonna,
          { titolo: t('colonna.soluzione'), campo: (x) => x.voce.titolo },
          { titolo: t('colonna.livello'), campo: (x) => x.voce.livello },
          { titolo: t('colonna.riavvio'), campo: (x) => siNo(x.voce.riavvio === true) },
          { titolo: t('colonna.spiegazione'), campo: (x) => x.voce.spiegazione },
        ], voci)
        : el('p', {}, t('rete.nessunaSoluzione')),
      el('p', { class: 'nota' }, t('rete.notaCavo')),
      voci.length ? el('div', { class: 'azioni' }, bottone(t('rete.applicaSoluzioni'), () => ap.chiediConferma(c.scelte()))) : null,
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
    sostituisci(esito, attesa(testo, { frasi: frasiRete() }));
    const r = await mentreOccupato(chiedi(richiesta));
    if (!ancoraSu(ctx, passo)) return;
    if (!r.ok) {
      sostituisci(esito, riquadroErrore(r.errori));
      return;
    }
    const risultati = elenco(r.dati?.risultati);
    sostituisci(esito, riquadroAvvisi(r.avvisi), tabella(colonneRisultati(), risultati), soluzioni.nodo);
    soluzioni.carica(risultati);
  }

  function monitora() {
    const m = interoIn(minuti.value, MINUTI);
    const i = interoIn(intervallo.value, INTERVALLO);
    if (m == null) {
      sostituisci(esito, riquadroErrore(t('rete.minutiErrore', { min: MINUTI.min, max: MINUTI.max })));
      return;
    }
    if (i == null) {
      sostituisci(esito, riquadroErrore(t('rete.intervalloErrore', { min: INTERVALLO.min, max: INTERVALLO.max })));
      return;
    }
    esegui({ tipo: 'monitora', minuti: m, intervallo: i }, t('rete.controlloMinuti', { n: m }));
  }

  bottoni.push(
    bottone(t('rete.controlla'), () => esegui({ tipo: 'rete', completa: completa.checked }, t('rete.controlloConnessione'))),
    bottone(t('rete.monitora'), monitora, { class: 'secondario' }));

  return sezioneTecnico(ctx, passo, t('rete.titolo'),
    el('div', { class: 'scheda' },
      el('label', {}, completa, t('rete.diagnosiCompletaLabel')),
      el('div', { class: 'azioni' }, bottoni[0])),
    el('div', { class: 'scheda' },
      el('label', {}, t('rete.minutiLabel'), minuti),
      el('label', {}, t('rete.intervalloLabel'), intervallo),
      el('div', { class: 'azioni' }, bottoni[1])),
    esito);
}

// ---------------------------------------------------------------- piano completo e applica ----------------------

// Una domanda dell'elenco: riga intera cliccabile, casella in colonna fissa, testo allineato.
function opzione(nome, valore, etichetta, acceso) {
  return el('li', {}, el('label', { class: 'opzione' },
    el('input', { type: 'checkbox', name: nome, value: valore, checked: acceso }),
    el('span', { class: 'testo-opzione' }, etichetta)));
}

// Una scheda di domande: titolo dentro la scheda, aiuto, conteggio delle scelte e elenco allineato.
function gruppoDomande(idTitolo, titolo, aiuto, chiaveConteggio, opzioni, conteggi) {
  const conteggio = el('span', { class: 'gruppo-conteggio' });
  conteggi.push({ nome: opzioni[0]?.querySelector('input')?.name, nodo: conteggio, chiave: chiaveConteggio });
  return el('section', { class: 'gruppo-domande', 'aria-labelledby': idTitolo },
    el('div', { class: 'gruppo-intestazione' },
      el('div', {}, el('h2', { id: idTitolo }, titolo), el('p', { class: 'gruppo-aiuto' }, aiuto)),
      conteggio),
    el('ul', { class: 'elenco-opzioni' }, opzioni));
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
    const opzioniEtichette = domande.filter((q) => q.etichetta_se_si)
      .map((q) => opzione('etichetta', q.etichetta_se_si, q.testo, etichette.has(q.etichetta_se_si)));
    const opzioniSintomi = domande.flatMap((q) => (q.opzioni ?? []).filter((o) => o.sintomo)
      .map((o) => opzione('sintomo', o.sintomo, o.testo, sintomi.has(o.sintomo))));
    const scelti = (nome) => [...modulo.querySelectorAll(`input[name="${nome}"]`)].filter((c) => c.checked).map((c) => c.value);
    const conteggi = [];
    sostituisci(modulo,
      gruppoDomande('titolo-pc', t('pianoTecnico.legendaPc'), t('pianoTecnico.aiutoPc'),
        'pianoTecnico.conteggioEtichette', opzioniEtichette, conteggi),
      gruppoDomande('titolo-problemi', t('pianoTecnico.legendaProblemi'), t('pianoTecnico.aiutoProblemi'),
        'pianoTecnico.conteggioSintomi', opzioniSintomi, conteggi),
      el('div', { class: 'azioni' }, bottone(t('pianoTecnico.preparaPiano'), () => {
        d.profilo = { etichette: scelti('etichetta'), sintomi: scelti('sintomo') };
        delete d.piano;
        delete d.scelte;
        mostraPiano();
      })));
    // Il conteggio segue le scelte, scheda per scheda.
    const aggiornaConteggi = () => conteggi.forEach(({ nome, nodo, chiave }) => {
      nodo.textContent = t(chiave, { n: scelti(nome).length });
    });
    modulo.addEventListener('change', aggiornaConteggi);
    aggiornaConteggi();
  }

  async function caricaDomande() {
    sostituisci(modulo, attesa(t('pianoTecnico.preparoCaselle')));
    const r = await chiedi({ tipo: 'domande' });
    if (!ancoraSu(ctx, 'tecnico-piano')) return;
    if (!r.ok) {
      sostituisci(modulo, riquadroErrore(r.errori), bottone(t('comune.riprova'), caricaDomande));
      return;
    }
    disegnaModulo(elenco(r.dati));
  }

  caricaDomande();
  // Dopo un UAC rifiutato il piano torna con le scelte di prima.
  if (Array.isArray(d.piano)) mostraPiano();
  return sezioneTecnico(ctx, 'tecnico-piano', t('pianoTecnico.titolo'),
    el('p', {}, t('pianoTecnico.intro')),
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
        ? el('p', { class: 'nota' }, t('primadopo.puntoRipristino', { motivo: s.punto_ripristino_motivo }))
        : null,
      riquadroAvvisi(esito.avvisi),
      el('div', { class: 'azioni' },
        bottone(t('tecnico.creaReport'), () => vaiA(ctx, 'tecnico-report')),
        bottone(t('comune.storico'), () => vaiA(ctx, 'storico'), { class: 'secondario' })));
  });
  return sezioneTecnico(ctx, 'tecnico-applico', t('applicoTecnico.titolo'), corpo);
}

// ---------------------------------------------------------------- report ----------------------------------------

// Lo stesso controllo di Rust sul nome del cliente, fatto prima di chiamare il motore.
export function erroreCliente(cliente) {
  if ([...cliente].length > MAX_CLIENTE) return t('reportTecnico.clienteLungo', { max: MAX_CLIENTE });
  if (/[\u0000-\u001f\u007f]/.test(cliente)) return t('reportTecnico.clienteControllo');
  if (cliente.startsWith('-')) return t('reportTecnico.clienteTrattino');
  return null;
}

function schermataReportTecnico(ctx) {
  const corpo = el('div', {});
  const risultato = el('div', { class: 'esito', 'aria-live': 'polite' });

  function disegnaModulo(sessioni) {
    if (!sessioni.length) {
      sostituisci(corpo, el('p', {}, t('reportTecnico.nessunaSessione')));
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
          el('summary', {}, t('reportTecnico.modificheSessione', { n: titoli.length })),
          el('ul', { class: 'titoli-sessione' }, titoli.map((t) => el('li', {}, t))))
        : null);
    }
    sessione.addEventListener('change', disegnaDettaglio);
    const cliente = el('input', { type: 'text', name: 'cliente', id: 'report-cliente', maxlength: MAX_CLIENTE });
    const tecnico = el('input', {
      type: 'text', name: 'tecnico', id: 'report-tecnico', readonly: true, value: ctx.stato?.tecnico?.nome ?? '',
    });
    const crea = bottone(t('reportTecnico.crea'), async () => {
      const nome = cliente.value.trim();
      const errore = erroreCliente(nome);
      if (errore) {
        sostituisci(risultato, riquadroErrore(errore));
        return;
      }
      sostituisci(risultato, attesa(t('report.preparo')));
      // Il report chiede l'UAC: una richiesta alla volta, con ogni bottone spento.
      const r = await mentreOccupato(chiedi({ tipo: 'report', sessione: sessione.value, cliente: nome }));
      if (!ancoraSu(ctx, 'tecnico-report')) return;
      if (!r.ok || !r.dati?.html) {
        sostituisci(risultato, riquadroErrore(r.ok ? t('report.nonCreato') : r.errori));
        return;
      }
      sostituisci(risultato, pannelloReport(r.dati.html, r.avvisi));
    });
    sostituisci(corpo,
      el('div', { class: 'modulo' },
        el('label', { for: 'report-sessione' }, t('reportTecnico.sessione')), sessione,
        el('label', { for: 'report-cliente' }, t('reportTecnico.cliente')), cliente,
        el('label', { for: 'report-tecnico' }, t('reportTecnico.tecnico')), tecnico),
      dettaglio,
      el('div', { class: 'azioni' }, crea));
    disegnaDettaglio();
  }

  async function carica() {
    sostituisci(corpo, attesa(t('reportTecnico.leggoSessioni')));
    const r = await chiedi({ tipo: 'sessioni' });
    if (!ancoraSu(ctx, 'tecnico-report')) return;
    if (!r.ok) {
      sostituisci(corpo, riquadroErrore(r.errori), bottone(t('comune.riprova'), carica));
      return;
    }
    disegnaModulo(sessioniDallaPiuRecente(r.dati?.sessioni));
  }

  carica();
  return sezioneTecnico(ctx, 'tecnico-report', t('reportTecnico.titolo'), corpo, risultato);
}

// ---------------------------------------------------------------- home ------------------------------------------

const TESSERE = [
  { livello: 'tecnico', slug: 'misura', passo: 'tecnico-misura' },
  { livello: 'tecnico', slug: 'piano', passo: 'tecnico-piano' },
  { livello: 'casa', slug: 'avvio', passo: 'tecnico-avvio' },
  { livello: 'casa', slug: 'programmi', passo: 'tecnico-programmi' },
  { livello: 'casa', slug: 'pulizia', passo: 'tecnico-pulizia' },
  { livello: 'casa', slug: 'prestazioni', passo: 'tecnico-prestazioni' },
  { livello: 'casa', slug: 'dischi', passo: 'tecnico-dischi' },
  { livello: 'casa', slug: 'ripara', passo: 'tecnico-ripara' },
  { livello: 'casa', slug: 'ssd', passo: 'tecnico-ssd' },
  { livello: 'tecnico', slug: 'registro', passo: 'tecnico-registro' },
  { livello: 'tecnico', slug: 'rete', passo: 'tecnico-rete' },
  { livello: 'tecnico', slug: 'consigli', passo: 'tecnico-consigli' },
  { livello: 'tecnico', slug: 'report', passo: 'tecnico-report' },
  { livello: 'casa', slug: 'storico', passo: 'storico' },
];
// Solo con stato.aggiornamenti_disponibili (Casa o Tecnico, app installata, chiave dell'updater presente).
const TESSERA_AGGIORNAMENTI = { livello: 'casa', slug: 'aggiornamenti', passo: 'tecnico-aggiornamenti' };
const titoloTessera = (x) => t(`tecnico.tessera.${x.slug}.titolo`);
const notaTessera = (x) => t(`tecnico.tessera.${x.slug}.nota`);

// Una tessera sopra il livello dell'utente porta alla schermata "Sblocca di piu'"
// (resta raggiungibile da tastiera e dai lettori di schermo, a differenza di un
// bottone disabilitato) con la nota "Disponibile con Tecnico".
function tessera(ctx, x) {
  if (almeno(ctx.stato, x.livello)) {
    return el('li', { class: 'tessera' }, bottone(titoloTessera(x), () => vaiA(ctx, x.passo)), el('p', { class: 'nota' }, notaTessera(x)));
  }
  return el('li', { class: 'tessera tessera-bloccata' },
    bottone(titoloTessera(x), () => vaiA(ctx, 'sblocca')),
    el('p', { class: 'nota' }, t('tecnico.disponibileTecnico')));
}

function schermataHome(ctx) {
  const intestatario = ctx.stato?.tecnico ?? ctx.stato?.intestatario;
  const tessere = aggiornamentiDisponibili(ctx.stato) ? [...TESSERE, TESSERA_AGGIORNAMENTI] : TESSERE;
  // Casa non scade: la sua scadenza tecnica (2099) non si mostra.
  const licenza = intestatario
    ? (livello(ctx.stato) === 'casa'
      ? t('tecnico.licenzaCasa', { nome: intestatario.nome, id: intestatario.id })
      : t('tecnico.licenzaTecnico', { nome: intestatario.nome, id: intestatario.id, data: giorno(intestatario.scadenza) }))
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
registraSchermata('tecnico-misura', (ctx) => schermataModulo('tecnico-misura', t('tecnico.titolo.misura'), { tipo: 'punteggio' }, disegnaMisura)(ctx));
registraSchermata('tecnico-piano', schermataPianoTecnico);
registraSchermata('tecnico-applico', schermataApplicoTecnico);
registraSchermata('tecnico-avvio', (ctx) => schermataModuloApplicabile('tecnico-avvio', t('tecnico.titolo.avvio'), {
  richiesta: { tipo: 'avvio' },
  disegna: disegnaAvvio,
  bottoneTesto: t('avvio.bottone'),
  conferma: (n) => t('avvio.conferma', { n }),
  nota: t('avvio.nota'),
})(ctx));
registraSchermata('tecnico-programmi', (ctx) => schermataModulo('tecnico-programmi', t('tecnico.titolo.programmi'), { tipo: 'programmi' }, disegnaProgrammi)(ctx));
registraSchermata('tecnico-pulizia', (ctx) => schermataModuloApplicabile('tecnico-pulizia', t('tecnico.titolo.pulizia'), {
  richiesta: { tipo: 'pulizia' },
  disegna: disegnaPulizia,
  bottoneTesto: t('pulizia.bottone'),
  conferma: (n) => t('pulizia.conferma', { n }),
})(ctx));
registraSchermata('tecnico-registro', (ctx) => schermataModuloApplicabile('tecnico-registro', t('tecnico.titolo.registro'), {
  richiesta: { tipo: 'registro' },
  disegna: disegnaRegistro,
  bottoneTesto: t('registro.bottone'),
  conferma: (n) => t('registro.conferma', { n }),
  nota: t('registro.nota'),
})(ctx));
registraSchermata('tecnico-rete', schermataRete);
registraSchermata('tecnico-consigli', (ctx) => schermataModulo('tecnico-consigli', t('tecnico.titolo.consigli'), { tipo: 'consigli' }, disegnaConsigli)(ctx));
registraSchermata('tecnico-report', schermataReportTecnico);
// Nel percorso guidato da Tecnico il piano mostra anche il livello di ogni voce.
registraSchermata('piano', (ctx) => schermataPiano(ctx, { modalita: ctx.stato?.modalita === 'tecnico' ? 'tecnico' : 'cliente' }));
