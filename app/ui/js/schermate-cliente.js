// Percorso Cliente: benvenuto, misura, colloquio, piano, applico, prima/dopo, report.
// ctx = { flusso, stato, dati } dove dati e' lo stato della sessione: misuraPrima, punteggioPrima, domande,
// risposte, profilo, piano, scelte (Set di id), sessione, punteggioDopo, report.
// La logica condivisa con la modalita' Tecnico e lo storico (Task 8) e' esportata.
import { attesa, FRASI_RETE } from './attesa.js';
import { conAssistente } from './assistente.js';
import { el, svg, mostra } from './dom.js';
import { byte, livello } from './formato.js';
import { barreConfronto, numero } from './grafici.js';
import { motore, apriPercorso, salvaCopia, scegliDestinazione } from './api.js';
import { mentreOccupato } from './occupato.js';
import { pannelloApplica } from './avanzamento.js';

// Il rifiuto dell'UAC arriva da Rust con questo testo esatto.
export const MESSAGGIO_UAC = 'Serve il permesso di amministratore: nessuna modifica fatta.';
// L'opzione "Internet e' lento o si interrompe" di engine/catalog/domande.json.
export const SINTOMO_INTERNET = 'internet';

export const AREE_MISURA = [
  { titolo: 'Sistema e memoria', dettaglio: 'Windows, processore, RAM' },
  { titolo: 'Dischi', dettaglio: 'Spazio libero e salute' },
  { titolo: 'Avvio', dettaglio: 'Programmi che partono con Windows' },
  { titolo: 'Rete', dettaglio: "Velocita' e stabilita' della connessione" },
];

const DURATA_MISURA_MS = 70000;
const ATTESA_DOPO_MISURA_MS = 400;
const PROFILO_VUOTO = Object.freeze({ etichette: [], sintomi: [] });

// ---------------------------------------------------------------- navigazione -----------------------------------

const SCHERMATE = {
  benvenuto: schermataBenvenuto,
  misura: schermataMisura,
  colloquio: schermataColloquio,
  piano: (ctx) => schermataPiano(ctx),
  applico: schermataApplico,
  'prima-dopo': schermataPrimaDopo,
  report: schermataReport,
};

// Per Task 8 (storico, varianti Tecnico): sostituisce o aggiunge la schermata di un passo.
export function registraSchermata(passo, costruttore) {
  SCHERMATE[passo] = costruttore;
}

export function schermata(passo, ctx) {
  const costruttore = SCHERMATE[passo];
  if (!costruttore) {
    return el('section', { class: 'schermata' },
      el('p', {}, 'Questa sezione non e\' ancora disponibile.'),
      el('button', { type: 'button', class: 'secondario', onclick: () => torna(ctx) }, 'Indietro'));
  }
  return costruttore(ctx);
}

// Ogni schermata nuova parte dall'alto e il fuoco va sul titolo, cosi' tastiera
// e lettori di schermo ripartono dall'inizio della schermata aperta.
function apri(passo, ctx) {
  const nodo = mostra(schermata(passo, ctx));
  nodo.scrollTop = 0;
  const titolo = nodo.querySelector('h1');
  if (titolo) {
    titolo.tabIndex = -1;
    titolo.focus({ preventScroll: true });
  }
  dopoApertura(ctx, passo);
}

// Funzione chiamata a fine apri() (la usa main.js per segnare la voce di menu aperta).
let dopoApertura = () => {};
export function registraDopoApertura(f) {
  dopoApertura = f;
}

// Guardia dei passi riservati a un livello (la registra la modalita' Tecnico): restituisce il passo da aprire.
let guardia = (ctx, passo) => passo;
export function registraGuardia(f) {
  guardia = f;
}

export function vaiA(ctx, passo) {
  passo = guardia(ctx, passo);
  ctx.flusso.vai(passo);
  apri(passo, ctx);
}

export function torna(ctx) {
  ctx.flusso.indietro();
  apri(ctx.flusso.stato.passo, ctx);
}

// Dopo un'attesa si cambia schermata solo se l'utente e' ancora sul passo che l'ha avviata.
export const ancoraSu = (ctx, passo) => ctx.flusso.stato.passo === passo;

// ---------------------------------------------------------------- pezzi comuni ----------------------------------

export function erroriDi(busta) {
  const errori = Array.isArray(busta?.errori) ? busta.errori.filter(Boolean).map(String) : [];
  return errori.length ? errori : ['Il motore ha risposto in modo inatteso.'];
}

// Chiama il motore e restituisce { ok, dati, avvisi } oppure { ok:false, errori } senza mai lanciare.
export async function chiedi(richiesta) {
  try {
    const b = await motore(richiesta);
    if (b?.ok) return { ok: true, dati: b.dati, avvisi: Array.isArray(b.avvisi) ? b.avvisi.map(String) : [] };
    return { ok: false, errori: erroriDi(b) };
  } catch (e) {
    return { ok: false, errori: [e.message] };
  }
}

export function riquadroErrore(messaggi) {
  const elenco = [messaggi].flat().filter(Boolean);
  return el('div', { role: 'alert', class: 'riquadro-errore' },
    elenco.length === 1 ? el('p', {}, elenco[0]) : el('ul', {}, elenco.map((m) => el('li', {}, m))));
}

export function riquadroAvvisi(avvisi) {
  if (!avvisi?.length) return null;
  return el('div', { class: 'riquadro-avvisi' }, el('ul', {}, avvisi.map((a) => el('li', {}, a))));
}

// Barra di avanzamento in SVG (niente attributi style). Senza valore e' indeterminata.
export function barraAvanzamento({ indeterminata = false, etichetta = 'Avanzamento' } = {}) {
  const riempimento = svg('rect', { class: 'progresso-riempimento', x: 0, y: 0, width: indeterminata ? 30 : 0, height: 4 });
  const attributi = { class: indeterminata ? 'progresso-barra indeterminata' : 'progresso-barra', role: 'progressbar', 'aria-label': etichetta };
  if (!indeterminata) Object.assign(attributi, { 'aria-valuemin': 0, 'aria-valuemax': 100, 'aria-valuenow': 0 });
  const nodo = el('div', attributi,
    svg('svg', { viewBox: '0 0 100 4', preserveAspectRatio: 'none', 'aria-hidden': 'true' },
      svg('rect', { class: 'progresso-fondo', x: 0, y: 0, width: 100, height: 4 }), riempimento));
  function imposta(percento) {
    const p = Math.max(0, Math.min(100, Math.round(percento)));
    riempimento.setAttribute('width', String(p));
    nodo.setAttribute('aria-valuenow', String(p));
  }
  return { nodo, imposta };
}

// replaceChildren() trasformerebbe null in testo "null": qui i figli vuoti si saltano, come in el().
export function sostituisci(nodo, ...figli) {
  nodo.replaceChildren(...figli.flat().filter((f) => f != null && f !== false));
}

export const bottone = (testo, onclick, attrs = {}) => el('button', { type: 'button', onclick, ...attrs }, testo);

// ---------------------------------------------------------------- benvenuto -------------------------------------

function schermataBenvenuto(ctx) {
  // Si riparte da zero: il riepilogo dell'assistente non mostra i numeri di un giro precedente.
  ctx.dati = {};
  return el('section', { class: 'schermata benvenuto' },
    conAssistente(ctx, 'benvenuto',
      el('h1', {}, 'Benvenuto'),
      el('p', {}, "Controllo il PC in pochi minuti e ti propongo cosa sistemare. Non tocco i tuoi file e ogni modifica si puo' annullare."),
      // Lo Storico e' nel menu in alto a ogni livello.
      el('div', { class: 'azioni' },
        bottone('Iniziamo', () => {
          ctx.dati = {};
          vaiA(ctx, 'misura');
        }))));
}

// ---------------------------------------------------------------- misura ----------------------------------------

function schermataMisura(ctx) {
  const barra = barraAvanzamento({ etichetta: 'Misura del PC' });
  const esito = el('div', { class: 'esito' });
  const sezione = el('section', { class: 'schermata misura' },
    conAssistente(ctx, 'misura',
      el('p', { class: 'progresso' }, 'Passo 2 di 7'),
      el('h1', {}, 'Misuro il PC'),
      el('p', {}, 'Ci vuole circa un minuto. Non cambio nulla: guardo soltanto.'),
      attesa('Sto misurando il PC...', { grande: true, aree: AREE_MISURA }),
      barra.nodo, esito));

  const inizio = Date.now();
  // Fino al 95% in 70 secondi; il 100% arriva solo con la risposta del motore.
  const timer = setInterval(() => {
    if (!ancoraSu(ctx, 'misura')) clearInterval(timer);
    else barra.imposta(Math.min(95, ((Date.now() - inizio) / DURATA_MISURA_MS) * 95));
  }, 250);

  chiedi({ tipo: 'punteggio' }).then((r) => {
    clearInterval(timer);
    if (!ancoraSu(ctx, 'misura')) return;
    if (!r.ok) {
      sostituisci(esito, riquadroErrore(r.errori),
        el('div', { class: 'azioni' },
          bottone('Riprova', () => vaiA(ctx, 'misura')),
          bottone('Continua senza misura', () => vaiA(ctx, 'colloquio'), { class: 'secondario' })));
      return;
    }
    barra.imposta(100);
    ctx.dati.punteggioPrima = r.dati;
    ctx.dati.misuraPrima = r.dati?.misura ?? null;
    setTimeout(() => { if (ancoraSu(ctx, 'misura')) vaiA(ctx, 'colloquio'); }, ATTESA_DOPO_MISURA_MS);
  });
  return sezione;
}

// ---------------------------------------------------------------- colloquio -------------------------------------

// Il profilo come lo legge Read-CCProfiloCli: { etichette: [...], sintomi: [...] }.
// risposte: { [id domanda]: true | false } per si-no, { [id]: [id opzioni] } per le scelte.
export function costruisciProfilo(domande, risposte) {
  const etichette = [];
  const sintomi = [];
  const aggiungi = (lista, v) => { if (v && !lista.includes(v)) lista.push(v); };
  for (const d of domande ?? []) {
    const r = risposte?.[d.id];
    if (r === true && d.etichetta_se_si) aggiungi(etichette, d.etichetta_se_si);
    if (Array.isArray(r)) {
      for (const o of d.opzioni ?? []) if (r.includes(o.id)) aggiungi(sintomi, o.sintomo);
    }
  }
  return { etichette, sintomi };
}

// I passi del colloquio: i fatti con la spunta, quello attuale evidenziato (attuale parte da 0).
export function passiNumerati(totale, attuale) {
  return el('ol', { class: 'passi', 'aria-label': 'Avanzamento delle domande' },
    Array.from({ length: totale }, (_, i) => {
      const attr = { class: i < attuale ? 'passo fatto' : i === attuale ? 'passo ora' : 'passo' };
      if (i === attuale) attr['aria-current'] = 'step';
      return el('li', attr, i < attuale ? '✓' : String(i + 1));
    }));
}

const siNo = (d) => d.tipo === 'si-no' || !(d.opzioni?.length);

function schermataColloquio(ctx) {
  const sezione = el('section', { class: 'schermata colloquio' });
  const mostraQui = (...figli) => sostituisci(sezione, conAssistente(ctx, 'colloquio', ...figli));
  const d = ctx.dati;
  d.risposte ??= {};
  d.indice ??= 0;

  function finisci() {
    d.profilo = costruisciProfilo(d.domande, d.risposte);
    // Risposte nuove, piano nuovo.
    delete d.piano;
    delete d.scelte;
    vaiA(ctx, 'piano');
  }

  function rispondi(valore) {
    d.risposte[d.domande[d.indice].id] = valore;
    if (d.indice + 1 >= d.domande.length) finisci();
    else {
      d.indice += 1;
      disegna();
    }
  }

  function bottoniSiNo(domanda) {
    const nota = el('span', { class: 'nota' }, ' (rilevato automaticamente)');
    const risposta = (testo, valore) => {
      const suggerita = domanda.suggerimento === valore;
      return el('button', {
        type: 'button',
        class: suggerita ? 'risposta suggerita' : 'risposta',
        'aria-pressed': d.risposte[domanda.id] === valore ? 'true' : 'false',
        onclick: () => rispondi(valore),
      }, testo, suggerita ? nota : null);
    };
    return [risposta("Sì", true), risposta('No', false)];
  }

  function bottoniOpzioni(domanda) {
    const scelte = new Set(d.risposte[domanda.id] ?? []);
    const bottoni = domanda.opzioni.map((o) => el('button', {
      type: 'button',
      class: 'risposta opzione',
      'data-id': o.id,
      'aria-pressed': scelte.has(o.id) ? 'true' : 'false',
      onclick: (ev) => {
        if (scelte.has(o.id)) scelte.delete(o.id);
        else scelte.add(o.id);
        ev.currentTarget.setAttribute('aria-pressed', scelte.has(o.id) ? 'true' : 'false');
      },
    }, o.testo));
    return el('div', { class: 'opzioni' }, bottoni);
  }

  function disegna() {
    const domanda = d.domande[d.indice];
    const domandaSiNo = siNo(domanda);
    // Le risposte nell'ordine delle opzioni.
    const avanti = domandaSiNo ? null : bottone('Avanti', () => {
      const scelte = new Set(
        [...sezione.querySelectorAll('button.opzione[aria-pressed="true"]')].map((b) => b.dataset.id));
      rispondi(domanda.opzioni.filter((o) => scelte.has(o.id)).map((o) => o.id));
    });
    const indietro = d.indice > 0
      ? bottone('Indietro', () => { d.indice -= 1; disegna(); }, { class: 'secondario' })
      : el('span', { class: 'segnaposto' });
    mostraQui(
      passiNumerati(d.domande.length, d.indice),
      el('p', { class: 'progresso' }, `Domanda ${d.indice + 1} di ${d.domande.length}`),
      el('h1', {}, domanda.testo),
      domanda.aiuto ? el('p', { class: 'aiuto' }, domanda.aiuto) : null,
      el('div', { class: 'risposte' }, domandaSiNo ? bottoniSiNo(domanda) : bottoniOpzioni(domanda)),
      el('div', { class: 'azioni azioni-ai-lati' }, indietro, avanti));
  }

  async function carica() {
    mostraQui(attesa('Preparo le domande...'));
    const r = await chiedi({ tipo: 'domande' });
    if (!ancoraSu(ctx, 'colloquio')) return;
    if (!r.ok) {
      mostraQui(riquadroErrore(r.errori), bottone('Riprova', carica));
      return;
    }
    d.domande = Array.isArray(r.dati) ? r.dati : [];
    d.indice = 0;
    if (d.domande.length === 0) finisci();
    else disegna();
  }

  if (Array.isArray(d.domande) && d.domande.length) disegna();
  else carica();
  return sezione;
}

// ---------------------------------------------------------------- piano -----------------------------------------

// Le voci scelte che non si possono annullare (servono la seconda conferma).
export function scelteNonAnnullabili(piano, scelte) {
  return (piano ?? []).filter((v) => scelte.has(v.id) && v.annullabile === false);
}

// Gli id scelti nell'ordine del piano.
export function idScelti(piano, scelte) {
  return (piano ?? []).filter((v) => scelte.has(v.id)).map((v) => v.id);
}

// Il pannello "non annullabile": Task 8 lo riusa con le sue azioni.
export function pannelloNonAnnullabili(voci, { procedi, annulla }) {
  return el('div', { class: 'pannello-conferma', role: 'group', 'aria-label': 'Conferma' },
    el('p', { class: 'titolo-conferma' }, 'Queste azioni non si possono annullare:'),
    el('ul', {}, voci.map((v) => el('li', {}, v.titolo))),
    el('div', { class: 'azioni' },
      bottone('Ho capito, procedi', procedi),
      bottone('Torna alle scelte', annulla, { class: 'secondario' })));
}

// Il segno delle azioni che possono durare fino a un'ora: solo nel Tecnico, mai nel percorso guidato.
export function etichettaLunga(voce) {
  return voce?.lunga === true ? el('span', { class: 'etichetta-lunga' }, 'Lunga: fino a un\'ora') : null;
}

function rigaPiano(voce, scelte, modalita, cambia) {
  const id = `voce-${voce.id}`;
  const dettagli = [];
  if (voce.tipo === 'pulizia' && typeof voce.byte === 'number') {
    dettagli.push(`${byte(voce.byte)} da liberare`, `${voce.file ?? 0} file`);
  }
  if (voce.annullabile === false) dettagli.push('non si puo\' annullare');
  if (voce.riavvio) dettagli.push('richiede il riavvio');
  return el('li', { class: voce.in_evidenza ? 'voce-piano in-evidenza' : 'voce-piano' },
    el('input', {
      type: 'checkbox', id, class: 'interruttore', checked: scelte.has(voce.id),
      onchange: (ev) => cambia(voce.id, ev.currentTarget.checked),
    }),
    el('label', { for: id },
      el('span', { class: 'voce-titolo' }, voce.titolo),
      etichettaLunga(voce),
      el('span', { class: 'voce-spiegazione' }, voce.spiegazione),
      dettagli.length ? el('span', { class: 'voce-dettagli' }, dettagli.join(' - ')) : null),
    modalita === 'tecnico' ? el('span', { class: 'livello' }, voce.livello) : null);
}

// Il controllo della rete puo' durare minuti (monitora): mentre lavora ogni bottone e' spento (occupato.js), anche
// Applica, e il risultato si mostra solo se si e' ancora sulla schermata che l'ha chiesto.
function schedaRete(ctx) {
  const passo = ctx.flusso.stato.passo;
  const stato = el('div', { class: 'stato-rete', 'aria-live': 'polite' });
  async function esegui(richiesta, testo) {
    sostituisci(stato, attesa(testo, { frasi: FRASI_RETE }));
    const r = await mentreOccupato(chiedi(richiesta));
    if (!ancoraSu(ctx, passo)) return;
    if (!r.ok) {
      sostituisci(stato, riquadroErrore(r.errori));
      return;
    }
    const risultati = Array.isArray(r.dati?.risultati) ? r.dati.risultati : [];
    sostituisci(stato,
      el('ul', { class: 'risultati-rete' }, risultati.map((x) => {
        const s = String(x.stato ?? '');
        return el('li', {},
          el('span', { class: `stato stato-${s.toLowerCase()}` }, s),
          el('strong', {}, x.titolo ?? ''), ' ', x.messaggio ?? '');
      })),
      riquadroAvvisi(r.avvisi));
  }
  const bottoni = [
    bottone('Diagnosi completa', () => esegui({ tipo: 'rete', completa: true }, 'Controllo la connessione...')),
    bottone('Controlla per 5 minuti', () => esegui({ tipo: 'monitora', minuti: 5, intervallo: 30 }, 'Controllo la connessione per 5 minuti...'), { class: 'secondario' }),
  ];
  return el('div', { class: 'scheda scheda-rete' },
    el('h2', {}, 'Controllo approfondito di internet'),
    el('p', {}, 'Hai detto che internet si blocca: posso controllarlo meglio.'),
    el('div', { class: 'azioni' }, bottoni),
    stato);
}

// La schermata del piano, anche per la modalita' Tecnico (colonna livello): Task 8 passa { modalita }.
// guidato: e' il passo `piano` del percorso, a ogni livello: lascia fuori le azioni lunghe (si fanno dal Tecnico).
// Riusa ctx.dati.piano e ctx.dati.scelte se ci sono (es. dopo un UAC rifiutato).
export function schermataPiano(ctx, { modalita = 'cliente', guidato = true, dopo = () => vaiA(ctx, 'applico') } = {}) {
  const d = ctx.dati;
  const sezione = el('section', { class: `schermata piano piano-${modalita}` });
  // Solo il passo guidato ha l'assistente: il Tecnico resta con la sua scheda unica.
  const mostraQui = (...figli) => sostituisci(sezione, modalita === 'cliente' ? conAssistente(ctx, 'piano', ...figli) : figli);

  function disegna() {
    const piano = d.piano;
    const errore = d.erroreApplica;
    delete d.erroreApplica;
    // Con un'applicazione ancora in corso questo piano non si applica: lo dice e lascia Applica spento
    // (nato spento, quindi la fine dell'attesa in occupato.js non lo riaccende).
    const inCorso = d.applicazione?.inCorso === true;
    const conferma = el('div', { class: 'conferma' },
      inCorso ? el('p', { role: 'status' }, 'Sto ancora applicando le modifiche precedenti...') : null);
    const applica = el('button', { type: 'button', disabled: inCorso });
    const aggiorna = () => {
      const n = idScelti(piano, d.scelte).length;
      applica.textContent = `Applica le modifiche scelte (${n})`;
      applica.disabled = inCorso || n === 0;
    };
    const cambia = (id, acceso) => {
      if (acceso) d.scelte.add(id);
      else d.scelte.delete(id);
      if (!inCorso) sostituisci(conferma);
      aggiorna();
    };
    // Ogni conferma vale per una sola applicazione: qui si rimette in gioco (vedi applicaScelte).
    const confermato = () => {
      if (d.applicazione?.inCorso) {
        sostituisci(conferma, el('p', { role: 'status' }, 'Sto ancora applicando le modifiche precedenti...'));
        return;
      }
      delete d.applicazione;
      dopo();
    };
    applica.addEventListener('click', () => {
      const nonAnnullabili = scelteNonAnnullabili(piano, d.scelte);
      if (nonAnnullabili.length === 0) {
        confermato();
        return;
      }
      sostituisci(conferma, pannelloNonAnnullabili(nonAnnullabili, {
        procedi: confermato,
        annulla: () => sostituisci(conferma),
      }));
    });
    aggiorna();
    const internet = (d.profilo?.sintomi ?? []).includes(SINTOMO_INTERNET);
    mostraQui(
      el('h1', {}, 'Ecco cosa posso sistemare'),
      errore ? riquadroErrore(errore) : null,
      piano.length
        ? el('p', {}, 'Le modifiche sono tutte attive: togli quelle che non vuoi.')
        : el('p', {}, 'Non ho trovato niente da sistemare: questo PC e\' gia\' in ordine.'),
      riquadroAvvisi(d.avvisiPiano),
      el('ul', { class: 'elenco-piano' }, piano.map((v) => rigaPiano(v, d.scelte, modalita, cambia))),
      internet ? schedaRete(ctx) : null,
      el('div', { class: 'azioni' }, applica),
      conferma);
  }

  async function carica() {
    mostraQui(attesa('Preparo il piano...'));
    const passo = ctx.flusso.stato.passo;
    const r = await chiedi({ tipo: 'piano', profilo: d.profilo ?? PROFILO_VUOTO });
    if (!ancoraSu(ctx, passo)) return;
    if (!r.ok) {
      mostraQui(riquadroErrore(r.errori), bottone('Riprova', carica));
      return;
    }
    const voci = Array.isArray(r.dati) ? r.dati : [];
    // Sotto Tecnico il percorso guidato mostra solo le azioni sicure: le avanzate si raggiungono dalle tessere.
    const perLivello = livello(ctx.stato) === 'tecnico' ? voci : voci.filter((v) => v.livello === 'sicura');
    d.piano = guidato ? perLivello.filter((v) => v.lunga !== true) : perLivello;
    d.avvisiPiano = r.avvisi;
    d.scelte = new Set(d.piano.map((v) => v.id));
    disegna();
  }

  if (Array.isArray(d.piano)) {
    d.scelte ??= new Set(d.piano.map((v) => v.id));
    disegna();
  } else {
    carica();
  }
  return sezione;
}

// ---------------------------------------------------------------- applico ---------------------------------------

// Applica le scelte del piano (o le azioni indicate) e poi rifa' il punteggio per il "dopo".
// Restituisce { ok:true, sessione, avvisi } oppure { ok:false, uac, errori }; non lancia mai.
// Una sola applicazione per conferma: d.applicazione tiene la promessa (in corso o gia' riuscita) e una
// seconda chiamata la restituisce senza richiamare il motore. Se fallisce si toglie, cosi' dal piano si riprova;
// la conferma nel piano la toglie prima di un'applicazione nuova.
// onApplicata() parte appena il motore ha risposto all'applica riuscita, prima della misura "dopo": anche per chi
// si riaggancia a un'applicazione gia' in corso (se il motore ha gia' finito, subito).
export function applicaScelte(ctx, { onApplicata, ...opzioni } = {}) {
  const d = ctx.dati;
  if (d.applicazione) {
    if (onApplicata) {
      if (d.applicazione.applicata) onApplicata();
      else d.applicazione.ascolta.push(onApplicata);
    }
    return d.applicazione.promessa;
  }
  const stato = { inCorso: true, applicata: false, ascolta: onApplicata ? [onApplicata] : [] };
  const applicata = () => {
    stato.applicata = true;
    for (const f of stato.ascolta.splice(0)) f();
  };
  stato.promessa = mentreOccupato(eseguiApplica(ctx, { ...opzioni, applicata })).then((esito) => {
    stato.inCorso = false;
    if (!esito.ok && d.applicazione === stato) delete d.applicazione;
    return esito;
  });
  d.applicazione = stato;
  return stato.promessa;
}

async function eseguiApplica(ctx, { azioni, profilo, punteggioDopo = true, applicata = () => {} }) {
  const d = ctx.dati;
  const richiesta = {
    tipo: 'applica',
    azioni: azioni ?? idScelti(d.piano, d.scelte ?? new Set()),
    profilo: profilo ?? d.profilo ?? PROFILO_VUOTO,
  };
  // La misura "prima" che il cliente ha visto: il motore la usa per il confronto invece di rifarla (senza diritti
  // di amministratore non viene salvata, quindi il motore elevato non la troverebbe).
  const misura = d.misuraPrima ?? d.punteggioPrima?.misura;
  if (misura && typeof misura === 'object' && !Array.isArray(misura)) richiesta.misura_prima = misura;
  const r = await chiedi(richiesta);
  if (!r.ok) return { ok: false, uac: r.errori.includes(MESSAGGIO_UAC), errori: r.errori };
  d.sessione = r.dati;
  d.avvisiApplica = r.avvisi;
  applicata();
  if (punteggioDopo) {
    const p = await chiedi({ tipo: 'punteggio' });
    if (p.ok) d.punteggioDopo = p.dati;
    else d.avvisiApplica = [...d.avvisiApplica, ...p.errori];
  }
  return { ok: true, sessione: d.sessione, avvisi: d.avvisiApplica };
}

function schermataApplico(ctx) {
  const barra = barraAvanzamento({ indeterminata: true, etichetta: 'Applico le modifiche' });
  const pannello = pannelloApplica();
  const sezione = el('section', { class: 'schermata applico' },
    el('h1', {}, 'Ci siamo quasi'),
    pannello.nodo,
    barra.nodo);
  // Il motore ha finito: durante la misura "dopo" niente piu' Ferma ne' fase vecchia. chiudi() resta come rete.
  applicaScelte(ctx, { onApplicata: () => pannello.finito() }).finally(pannello.chiudi).then((esito) => {
    if (!ancoraSu(ctx, 'applico')) return;
    if (esito.ok) {
      vaiA(ctx, 'prima-dopo');
      return;
    }
    // Il piano torna con le scelte di prima e il messaggio.
    ctx.dati.erroreApplica = esito.errori;
    vaiA(ctx, 'piano');
  });
  return sezione;
}

// ---------------------------------------------------------------- prima / dopo ----------------------------------

const VOCI_CONFRONTO = [
  { campo: 'ram_usata_pct', etichetta: 'RAM usata', unita: '%', meglio: 'meno' },
  { campo: 'processi', etichetta: 'Processi', unita: '', meglio: 'meno' },
  { campo: 'avvio_attivi', etichetta: "Programmi all'avvio", unita: '', meglio: 'meno' },
  { campo: 'servizi_automatici_attivi', etichetta: 'Servizi automatici', unita: '', meglio: 'meno' },
  { campo: 'spazio_libero_gb', etichetta: 'Spazio libero', unita: 'GB', meglio: 'piu' },
];

const numerico = (v) => typeof v === 'number' && Number.isFinite(v);

// Le righe per grafici.barreConfronto da due misure (Get-CCMeasure); salta i valori che mancano.
export function righeConfronto(prima, dopo) {
  if (!prima || !dopo) return [];
  return VOCI_CONFRONTO
    .filter((v) => numerico(prima[v.campo]) && numerico(dopo[v.campo]))
    .map((v) => ({ etichetta: v.etichetta, prima: prima[v.campo], dopo: dopo[v.campo], unita: v.unita, meglio: v.meglio }));
}

// Senza confronto (manca la misura "prima" o la "dopo") accanto al punteggio restano i numeri della misura che
// c'e' e le sue penalita': il punteggio non e' mai l'unico dato mostrato.
function numeriMisura(misura, penalita, titolo) {
  const righe = VOCI_CONFRONTO.filter((v) => numerico(misura?.[v.campo]))
    .map((v) => el('li', {}, `${v.etichetta}: `, el('strong', {}, v.unita ? `${numero(misura[v.campo])} ${v.unita}` : numero(misura[v.campo]))));
  const motivi = (Array.isArray(penalita) ? penalita : []).filter((p) => p?.motivo).map((p) => el('li', {}, String(p.motivo)));
  if (!righe.length && !motivi.length) return null;
  return el('div', { class: 'numeri-senza-confronto' },
    el('p', {}, titolo),
    righe.length ? el('ul', { class: 'numeri-misura' }, righe) : null,
    motivi.length ? el('div', {}, el('p', {}, 'Cosa abbassa il punteggio:'), el('ul', { class: 'penalita' }, motivi)) : null);
}

function blocchiPunteggio(prima, dopo) {
  const blocco = (valore, nome) => el('div', { class: 'punteggio' },
    el('span', { class: 'punteggio-numero' }, numerico(valore) ? String(valore) : '-'),
    el('span', { class: 'punteggio-nome' }, nome));
  return el('div', { class: 'punteggi', 'aria-label': 'Punteggio su 100' },
    blocco(prima, 'prima'), el('span', { class: 'freccia', 'aria-hidden': 'true' }, '→'), blocco(dopo, 'dopo'));
}

function schermataPrimaDopo(ctx) {
  const d = ctx.dati;
  const sessione = d.sessione ?? {};
  const prima = d.misuraPrima ?? d.punteggioPrima?.misura ?? sessione.misura_prima;
  const dopo = d.punteggioDopo?.misura ?? sessione.misura_dopo;
  const righe = righeConfronto(prima, dopo);
  // Le modifiche non partite per Ferma non sono fallite: hanno il loro elenco.
  const fermata = (v) => v.esito === 'saltato' && v.errore === 'Fermato da te';
  const fermate = (sessione.voci ?? []).filter(fermata);
  const fallite = (sessione.voci ?? []).filter((v) => v.esito !== 'fatto' && !fermata(v));
  const senzaConfronto = () => (prima && numeriMisura(prima, d.punteggioPrima?.penalita, 'I numeri di prima delle modifiche:'))
    || (dopo && numeriMisura(dopo, d.punteggioDopo?.penalita, 'I numeri di dopo le modifiche:'))
    || el('p', {}, 'I numeri del confronto non sono disponibili.');
  const liberati = (sessione.voci ?? [])
    .filter((v) => v.esito === 'fatto' && numerico(v.dettaglio?.liberati_byte))
    .reduce((t, v) => t + v.dettaglio.liberati_byte, 0);

  return el('section', { class: 'schermata prima-dopo' },
    el('h1', {}, 'Prima e dopo'),
    blocchiPunteggio(d.punteggioPrima?.punteggio, d.punteggioDopo?.punteggio),
    el('p', { class: 'sotto-punteggio' }, 'Punteggio su 100. Ecco i numeri da cui nasce:'),
    righe.length ? barreConfronto(righe) : senzaConfronto(),
    liberati > 0 ? el('p', {}, `Spazio liberato: ${byte(liberati)}.`) : null,
    sessione.misura_dopo_attesa === true ? el('p', { class: 'nota-riavvio' }, 'Il tempo di avvio si confronta dopo il prossimo riavvio.') : null,
    fallite.length
      ? el('div', { class: 'fallite' },
        el('p', {}, 'Queste modifiche non sono riuscite:'),
        el('ul', {}, fallite.map((v) => el('li', {}, v.titolo ?? v.id_azione, v.errore ? `: ${v.errore}` : ''))))
      : null,
    fermate.length
      ? el('div', { class: 'fermate' },
        el('p', {}, "Non sono partite perche' hai premuto Ferma:"),
        el('ul', {}, fermate.map((v) => el('li', {}, v.titolo ?? v.id_azione))))
      : null,
    sessione.punto_ripristino === false && sessione.punto_ripristino_motivo
      ? el('p', { class: 'nota' }, `Il punto di ripristino non e' stato creato: ${sessione.punto_ripristino_motivo}`)
      : null,
    riquadroAvvisi(d.avvisiApplica),
    el('div', { class: 'azioni' }, bottone('Vedi il report', () => vaiA(ctx, 'report'))));
}

// ---------------------------------------------------------------- report ----------------------------------------

const nomeFile = (percorso) => String(percorso).split(/[\\/]/).pop();

// Il report pronto con i bottoni Apri e Salva una copia: anche la modalita' Tecnico lo usa.
export function pannelloReport(html, avvisi = []) {
  const esito = el('div', { class: 'esito', 'aria-live': 'polite' });

  async function prova(operazione, fatto) {
    sostituisci(esito);
    try {
      if (await operazione()) sostituisci(esito, el('p', { role: 'status' }, fatto));
    } catch (e) {
      sostituisci(esito, riquadroErrore(e.message));
    }
  }

  return el('div', { class: 'pannello-report' },
    el('p', {}, 'Il report e\' pronto: lo puoi aprire, stampare o conservare.'),
    el('p', { class: 'percorso' }, html),
    el('div', { class: 'azioni' },
      bottone('Apri il report', () => prova(async () => { await apriPercorso(html); return false; })),
      bottone('Salva una copia...', () => prova(async () => {
        const destinazione = await scegliDestinazione({
          defaultPath: nomeFile(html),
          filters: [{ name: 'Report', extensions: ['html'] }],
        });
        if (!destinazione) return false;
        await salvaCopia(html, destinazione);
        return true;
      }, 'Copia salvata.'), { class: 'secondario' })),
    riquadroAvvisi(avvisi),
    esito);
}

function schermataReport(ctx) {
  const d = ctx.dati;
  const corpo = el('div', {});
  const sezione = el('section', { class: 'schermata report' }, el('h1', {}, 'Il report'), corpo);

  function disegna() {
    sostituisci(corpo, pannelloReport(d.report.html, d.avvisiReport));
  }

  async function carica() {
    if (!d.sessione?.id) {
      sostituisci(corpo, riquadroErrore('Nessuna sessione da raccontare nel report.'));
      return;
    }
    sostituisci(corpo, attesa('Preparo il report...'));
    // Il report chiede l'UAC: una richiesta alla volta, con ogni bottone spento.
    const r = await mentreOccupato(chiedi({ tipo: 'report', sessione: d.sessione.id, cliente: '' }));
    if (!ancoraSu(ctx, 'report')) return;
    if (!r.ok || !r.dati?.html) {
      sostituisci(corpo, riquadroErrore(r.ok ? 'Il report non e\' stato creato.' : r.errori), bottone('Riprova', carica));
      return;
    }
    d.report = r.dati;
    d.avvisiReport = r.avvisi;
    disegna();
  }

  if (d.report?.html) disegna();
  else carica();
  return sezione;
}

