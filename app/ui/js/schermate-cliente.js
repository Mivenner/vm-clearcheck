// Percorso Cliente: benvenuto, misura, colloquio, piano, applico, prima/dopo, report.
// ctx = { flusso, stato, dati } dove dati e' lo stato della sessione: misuraPrima, punteggioPrima, domande,
// risposte, profilo, piano, scelte (Set di id), sessione, punteggioDopo, report.
// La logica condivisa con la modalita' Tecnico e lo storico (Task 8) e' esportata.
import { attesa, attesaFasi, frasiRete } from './attesa.js';
import { t } from './lingua.js';
import { conAssistente } from './assistente.js';
import { el, svg, mostra } from './dom.js';
import { byte, livello } from './formato.js';
import { barreConfronto, numero } from './grafici.js';
import { motore, apriPercorso, salvaCopia, scegliDestinazione, ascoltaProgressoMisura } from './api.js';
import { mentreOccupato } from './occupato.js';
import { pannelloApplica } from './avanzamento.js';

// Il rifiuto dell'UAC arriva da Rust con il codice `uac_rifiutato` (vedi api.js): si
// riconosce dal codice, mai dal testo, che cambia con la lingua.
// L'opzione "Internet e' lento o si interrompe" di engine/catalog/domande.json.
export const SINTOMO_INTERNET = 'internet';

export function areeMisura() {
  return ['sistema', 'dischi', 'avvio', 'rete'].map((area) => ({
    titolo: t(`misura.aree.${area}.titolo`),
    dettaglio: t(`misura.aree.${area}.dettaglio`),
  }));
}
export const AREE_MISURA = areeMisura();

const ATTESA_DOPO_MISURA_MS = 1400;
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
      el('p', {}, t('cliente.sezioneNonDisponibile')),
      el('button', { type: 'button', class: 'secondario', onclick: () => torna(ctx) }, t('comune.indietro')));
  }
  return costruttore(ctx);
}

// Ogni schermata nuova parte dall'alto e il fuoco va sul titolo, cosi' tastiera
// e lettori di schermo ripartono dall'inizio della schermata aperta.
const PASSI_GUIDATI_FIT = new Set(['benvenuto', 'misura', 'colloquio', 'piano']);
function apri(passo, ctx) {
  const nodo = mostra(schermata(passo, ctx));
  // Maschere guidate auto-adattive senza barra di scorrimento della pagina;
  // risultati, report, storico e Tecnico possono scorrere.
  nodo.classList.toggle('guidata-fit', PASSI_GUIDATI_FIT.has(passo));
  nodo.dataset.passo = passo;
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

// Un errore del motore puo' portare il codice davanti (`codice::testo`): si stacca dal
// testo da mostrare e viaggia a parte, per decidere dal codice e non dal testo.
const CON_CODICE = /^([a-z_]+)::([\s\S]*)$/;

function separaCodice(testo) {
  const m = CON_CODICE.exec(testo);
  return m ? { codice: m[1], testo: m[2] } : { codice: undefined, testo };
}

// Il testo da mostrare per un errore: per l'UAC rifiutato e' quello dell'interfaccia
// nella lingua attiva, non il testo italiano di Rust.
function testoErrore(codice, testo) {
  if (codice === 'uac_rifiutato') return t('errori.uacRifiutato');
  if (codice === 'motore_alterato') return t('errori.motoreAlterato');
  return testo;
}

export function erroriDi(busta) {
  const errori = Array.isArray(busta?.errori) ? busta.errori.filter(Boolean).map(String) : [];
  return errori.length
    ? errori.map((e) => { const s = separaCodice(e); return testoErrore(s.codice, s.testo); })
    : [t('cliente.motoreInatteso')];
}

// Il primo codice tra gli errori di una busta, se ce n'e' uno.
function codiceDi(busta) {
  const errori = Array.isArray(busta?.errori) ? busta.errori.filter(Boolean).map(String) : [];
  for (const e of errori) {
    const { codice } = separaCodice(e);
    if (codice) return codice;
  }
  return undefined;
}

// Chiama il motore e restituisce { ok, dati, avvisi } oppure { ok:false, errori, codice } senza mai lanciare.
export async function chiedi(richiesta) {
  try {
    const b = await motore(richiesta);
    if (b?.ok) return { ok: true, dati: b.dati, avvisi: Array.isArray(b.avvisi) ? b.avvisi.map(String) : [] };
    return { ok: false, errori: erroriDi(b), codice: codiceDi(b) };
  } catch (e) {
    return { ok: false, errori: [testoErrore(e?.codice, e.message)], codice: e?.codice };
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
export function barraAvanzamento({ indeterminata = false, etichetta = null } = {}) {
  etichetta ??= t('cliente.avanzamento');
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
  // Due percorsi espliciti: con un problema preciso, oppure manutenzione
  // generica senza un motivo preciso (salta i fastidi, tiene le domande d'uso).
  const carta = (percorso, titolo, testo) => el('div', { class: 'scheda carta-percorso' },
    el('h2', {}, titolo),
    el('p', {}, testo),
    el('div', { class: 'azioni' },
      bottone(t('benvenuto.iniziamo'), () => {
        ctx.dati = { percorso };
        vaiA(ctx, 'misura');
      })));
  return el('section', { class: 'schermata benvenuto' },
    conAssistente(ctx, 'benvenuto',
      el('h1', {}, t('benvenuto.titolo')),
      el('p', {}, t('benvenuto.testo')),
      carta('problema', t('benvenuto.problemaTitolo'), t('benvenuto.problemaTesto')),
      carta('generica', t('benvenuto.genericaTitolo'), t('benvenuto.genericaTesto'))));
}

// ---------------------------------------------------------------- misura ----------------------------------------

function schermataMisura(ctx) {
  const esito = el('div', { class: 'esito' });
  // Ispezione a fasi ai confini reali tra comandi: misura e domande partono
  // insieme (indipendenti), ogni fase si chiude quando il motore risponde.
  let fumetto = null;
  const fasi = attesaFasi(t('misura.attesa'), [
    ...areeMisura().map((a, i) => ({ id: `area-${i}`, titolo: a.titolo })),
    { id: 'domande', titolo: t('attesa.fase.domande') },
  ], { onCommento: (testo) => { if (fumetto) fumetto.textContent = testo; } });
  const sezione = el('section', { class: 'schermata misura' },
    conAssistente(ctx, 'misura',
      el('p', { class: 'progresso' }, t('misura.passo')),
      el('h1', {}, t('misura.titolo')),
      el('p', {}, t('misura.testo')),
      fasi.nodo, esito));
  fumetto = sezione.querySelector('.fumetto');
  fasi.attiva('domande');
  // Progresso reale dal motore: ogni area si attiva quando il motore la
  // inizia e diventa verde con il suo valore appena la chiude. Niente
  // sequenza a tempo: senza eventi (motore vecchio) le aree si chiudono
  // alla risposta finale, come prima.
  const indiceArea = { sistema: 0, dischi: 1, avvio: 2, rete: 3 };
  const valoreArea = (area, v = {}) => {
    if (area === 'sistema' && typeof v.ram_usata_pct === 'number') return `RAM ${Math.round(v.ram_usata_pct)}%`;
    if (area === 'dischi' && typeof v.spazio_libero_gb === 'number') return t('assistente.discoValore', { gb: v.spazio_libero_gb });
    if (area === 'avvio' && typeof v.avvio_attivi === 'number') return t('misura.valoreAvvio', { n: v.avvio_attivi });
    if (area === 'rete' && (typeof v.critici === 'number' || typeof v.avvisi === 'number')) {
      return t('misura.valoreRete', { critici: v.critici ?? 0, avvisi: v.avvisi ?? 0 });
    }
    return null;
  };
  let smettiProgresso = () => {};
  ascoltaProgressoMisura((evento) => {
    const i = indiceArea[evento?.area];
    if (i === undefined || !ancoraSu(ctx, 'misura')) return;
    if (evento.stato === 'attiva') fasi.attiva(`area-${i}`);
    else if (evento.stato === 'fatta') fasi.completa(`area-${i}`, valoreArea(evento.area, evento.valori ?? {}));
  }).then((smetti) => { smettiProgresso = smetti; });
  // Domande in parallelo alla misura: il colloquio riusa questa promessa.
  ctx.dati.domandePromessa = chiedi({ tipo: 'domande' })
    .then((r) => { fasi.completa('domande', r.ok ? t('misura.valoreDomande') : null); return r; });
  ctx.dati.profiloSalvatoPromessa = chiedi({ tipo: 'profilo_salvato' }).catch(() => null);

  chiedi({ tipo: 'punteggio' }).then((r) => {
    smettiProgresso();
    if (!ancoraSu(ctx, 'misura')) return;
    if (!r.ok) {
      sostituisci(esito, riquadroErrore(r.errori),
        el('div', { class: 'azioni' },
          bottone(t('comune.riprova'), () => vaiA(ctx, 'misura')),
          bottone(t('misura.continuaSenza'), () => vaiA(ctx, 'colloquio'), { class: 'secondario' })));
      return;
    }
    ctx.dati.punteggioPrima = r.dati;
    ctx.dati.misuraPrima = r.dati?.misura ?? null;
    // Valori veri appena misurati, sui componenti del monitor.
    const m = ctx.dati.misuraPrima ?? {};
    const valori = [
      typeof m.ram_usata_pct === 'number' ? `RAM ${Math.round(m.ram_usata_pct)}%` : null,
      typeof m.spazio_libero_gb === 'number' ? t('assistente.discoValore', { gb: m.spazio_libero_gb }) : null,
      typeof m.avvio_attivi === 'number' ? t('misura.valoreAvvio', { n: m.avvio_attivi }) : null,
      m.rete ? t('misura.valoreRete', { critici: m.rete.critici ?? 0, avvisi: m.rete.avvisi ?? 0 }) : null,
    ];
    for (let i = 0; i < 4; i += 1) fasi.completa(`area-${i}`, valori[i]);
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
  return el('ol', { class: 'passi', 'aria-label': t('colloquio.passiAria') },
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

  async function finisci() {
    d.profilo = costruisciProfilo(d.domande, d.risposte);
    if (d.percorso === 'generica') d.profilo.percorso = 'generica';
    // Archivia le risposte d'uso per i prossimi lanci (solo si-no).
    const risposteUso = {};
    for (const domanda of d.domande ?? []) {
      if (siNo(domanda) && typeof d.risposte[domanda.id] === 'boolean') risposteUso[domanda.id] = d.risposte[domanda.id];
    }
    if (Object.keys(risposteUso).length) {
      // Salvataggio atteso, con un secondo tentativo: prima era lanciato e
      // dimenticato, e se falliva al prossimo lancio (o dopo un
      // aggiornamento) le domande tornavano tutte. Se fallisce anche il
      // secondo tentativo si prosegue comunque: il piano non si blocca.
      const salva = () => chiedi({ tipo: 'profilo_salva', profilo: { risposte: risposteUso, etichette: d.profilo.etichette } });
      const esitoSalva = await salva().catch(() => ({ ok: false }));
      if (!esitoSalva?.ok) await salva().catch(() => {});
    }
    // Il percorso generico viaggia nel profilo (sopra): il motore esclude
    // reset di rete, riparazioni lunghe e cache senza sintomo dichiarato.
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
    const nota = el('span', { class: 'nota' }, t('colloquio.rilevato'));
    const risposta = (testo, valore) => {
      const suggerita = domanda.suggerimento === valore;
      return el('button', {
        type: 'button',
        class: suggerita ? 'risposta suggerita' : 'risposta',
        'aria-pressed': d.risposte[domanda.id] === valore ? 'true' : 'false',
        onclick: () => rispondi(valore),
      }, testo, suggerita ? nota : null);
    };
    return [risposta(t('comune.si'), true), risposta(t('comune.no'), false)];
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
    const avanti = domandaSiNo ? null : bottone(t('colloquio.avanti'), () => {
      const scelte = new Set(
        [...sezione.querySelectorAll('button.opzione[aria-pressed="true"]')].map((b) => b.dataset.id));
      rispondi(domanda.opzioni.filter((o) => scelte.has(o.id)).map((o) => o.id));
    });
    const indietro = d.indice > 0
      ? bottone(t('comune.indietro'), () => { d.indice -= 1; disegna(); }, { class: 'secondario' })
      : el('span', { class: 'segnaposto' });
    mostraQui(
      passiNumerati(d.domande.length, d.indice),
      el('p', { class: 'progresso' }, t('colloquio.domandaDi', { n: d.indice + 1, totale: d.domande.length })),
      el('h1', {}, domanda.testo),
      domanda.aiuto ? el('p', { class: 'aiuto' }, domanda.aiuto) : null,
      el('div', { class: 'risposte' }, domandaSiNo ? bottoniSiNo(domanda) : bottoniOpzioni(domanda)),
      el('div', { class: 'azioni azioni-ai-lati' }, indietro, avanti));
  }

  async function carica() {
    mostraQui(attesa(t(d.percorso === 'generica' ? 'colloquio.preparoGenerica' : 'colloquio.preparo')));
    // Le domande sono partite in parallelo alla misura, se c'e' la promessa.
    const r = await (d.domandePromessa ?? chiedi({ tipo: 'domande' }));
    delete d.domandePromessa;
    if (!ancoraSu(ctx, 'colloquio')) return;
    if (!r.ok) {
      mostraQui(riquadroErrore(r.errori), bottone(t('comune.riprova'), carica));
      return;
    }
    const tutte = Array.isArray(r.dati) ? r.dati : [];
    let salvato = d.profiloSalvatoPromessa ? await d.profiloSalvatoPromessa : null;
    delete d.profiloSalvatoPromessa;
    // Lettura fallita (non "nessun profilo"): si richiede una volta prima
    // di riproporre le domande, es. primo lancio dopo un aggiornamento.
    if (!salvato?.ok) salvato = await chiedi({ tipo: 'profilo_salvato' }).catch(() => salvato);
    if (!ancoraSu(ctx, 'colloquio')) return;
    const profiloSalvato = salvato?.ok ? salvato.dati : null;
    const uso = tutte.filter((domanda) => siNo(domanda));
    if (profiloSalvato?.presente && !profiloSalvato.scaduto && profiloSalvato.risposte && !d.modificaProfilo) {
      // Rilancio: niente domande ripetute, solo riepilogo modificabile.
      // Nel percorso problema resta la sola domanda sui fastidi (il motivo).
      const continua = () => {
        d.risposte = { ...profiloSalvato.risposte };
        if (d.percorso === 'generica') {
          d.domande = uso;
          finisci();
        } else {
          d.domande = [...uso, ...tutte.filter((domanda) => !siNo(domanda))];
          d.indice = uso.length;
          if (d.indice >= d.domande.length) finisci();
          else disegna();
        }
      };
      mostraQui(
        el('h1', {}, t('colloquio.profiloSalvatoTitolo')),
        el('p', {}, t('colloquio.profiloSalvatoTesto')),
        el('ul', { class: 'profilo-salvato' }, uso.map((domanda) => el('li', {},
          el('span', {}, domanda.testo), ' ',
          el('strong', {}, profiloSalvato.risposte[domanda.id] ? t('colloquio.profiloSi') : t('colloquio.profiloNo'))))),
        el('div', { class: 'azioni' },
          bottone(t('colloquio.profiloContinua'), continua),
          bottone(t('colloquio.profiloModifica'), () => { d.modificaProfilo = true; carica(); }, { class: 'secondario' })));
      return;
    }
    // Generico: solo domande d'uso (si-no, etichette); niente fastidi/sintomi.
    d.domande = d.percorso === 'generica' ? uso : tutte;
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
  return el('div', { class: 'pannello-conferma', role: 'group', 'aria-label': t('comune.conferma') },
    el('p', { class: 'titolo-conferma' }, t('piano.nonAnnullabiliTitolo')),
    el('ul', {}, voci.map((v) => el('li', {}, v.titolo))),
    el('div', { class: 'azioni' },
      bottone(t('piano.hoCapito'), procedi),
      bottone(t('piano.tornaScelte'), annulla, { class: 'secondario' })));
}

// Il segno delle azioni che possono durare fino a un'ora: solo nel Tecnico, mai nel percorso guidato.
export function etichettaLunga(voce) {
  return voce?.lunga === true ? el('span', { class: 'etichetta-lunga' }, t('piano.lunga')) : null;
}

function rigaPiano(voce, scelte, modalita, cambia) {
  const id = `voce-${voce.id}`;
  const dettagli = [];
  if (voce.tipo === 'pulizia' && typeof voce.byte === 'number') {
    dettagli.push(t('piano.daLiberare', { dimensione: byte(voce.byte) }), t('piano.file', { n: voce.file ?? 0 }));
  }
  if (voce.annullabile === false) dettagli.push(t('piano.nonAnnullabile'));
  if (voce.riavvio) dettagli.push(t('piano.riavvio'));
  return el('li', { class: voce.in_evidenza ? 'voce-piano in-evidenza' : 'voce-piano' },
    el('input', {
      type: 'checkbox', id, class: 'interruttore', checked: scelte.has(voce.id),
      onchange: (ev) => cambia(voce.id, ev.currentTarget.checked),
    }),
    el('label', { for: id },
      el('span', { class: 'voce-titolo' }, voce.titolo),
      etichettaLunga(voce),
      el('span', { class: 'voce-spiegazione' }, voce.spiegazione),
      voce.avviso ? el('span', { class: 'voce-avviso', role: 'note' }, voce.avviso) : null,
      dettagli.length ? el('span', { class: 'voce-dettagli' }, dettagli.join(' - ')) : null),
    modalita === 'tecnico' ? el('span', { class: 'livello' }, voce.livello) : null);
}

// Il controllo della rete puo' durare minuti (monitora): mentre lavora ogni bottone e' spento (occupato.js), anche
// Applica, e il risultato si mostra solo se si e' ancora sulla schermata che l'ha chiesto.
function schedaRete(ctx) {
  const passo = ctx.flusso.stato.passo;
  const stato = el('div', { class: 'stato-rete', 'aria-live': 'polite' });
  async function esegui(richiesta, testo) {
    sostituisci(stato, attesa(testo, { frasi: frasiRete() }));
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
    bottone(t('rete.diagnosiCompleta'), () => esegui({ tipo: 'rete', completa: true }, t('rete.controlloConnessione'))),
    bottone(t('rete.controlla5'), () => esegui({ tipo: 'monitora', minuti: 5, intervallo: 30 }, t('rete.controllo5')), { class: 'secondario' }),
  ];
  return el('div', { class: 'scheda scheda-rete' },
    el('h2', {}, t('rete.titoloApprofondito')),
    el('p', {}, t('rete.haiDetto')),
    el('div', { class: 'azioni' }, bottoni),
    stato);
}

// Il piano raggruppato: prima le voci legate ai problemi dichiarati
// (in_evidenza), poi la manutenzione generica. Nel percorso generico c'e'
// solo il secondo gruppo, perche' nessun sintomo e' dichiarato.
export function gruppiPiano(piano, scelte, modalita, cambia, percorso) {
  const generico = percorso === 'generica';
  const gruppi = [
    { titolo: t('piano.gruppoProblemi'), voci: generico ? [] : (piano ?? []).filter((v) => v.in_evidenza) },
    { titolo: t('piano.gruppoGenerica'), voci: generico ? (piano ?? []) : (piano ?? []).filter((v) => !v.in_evidenza) },
  ].filter((g) => g.voci.length);
  return gruppi.flatMap((g) => [
    el('h2', { class: 'gruppo-piano-titolo' }, g.titolo),
    el('ul', { class: 'elenco-piano' }, g.voci.map((v) => rigaPiano(v, scelte, modalita, cambia))),
  ]);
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
      inCorso ? el('p', { role: 'status' }, t('piano.inCorso')) : null);
    const applica = el('button', { type: 'button', disabled: inCorso });
    const aggiorna = () => {
      const n = idScelti(piano, d.scelte).length;
      applica.textContent = t('piano.applica', { n });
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
        sostituisci(conferma, el('p', { role: 'status' }, t('piano.inCorso')));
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
      // Il pannello sta sotto Applica: portalo a vista, mai tagliato.
      conferma.scrollIntoView?.({ block: 'nearest' });
    });
    aggiorna();
    const internet = (d.profilo?.sintomi ?? []).includes(SINTOMO_INTERNET);
    mostraQui(
      el('h1', {}, t('piano.titolo')),
      errore ? riquadroErrore(errore) : null,
      piano.length
        ? el('p', {}, t('piano.tutteAttive'))
        : el('p', {}, t('piano.niente')),
      riquadroAvvisi(d.avvisiPiano),
      piano.some((v) => v.hkcu && d.scelte.has(v.id))
        ? el('div', { class: 'riquadro-avvisi' }, el('ul', {}, el('li', {}, t('piano.avvisoUtentePrima'))))
        : null,
      el('div', { class: 'piano-elenco' },
        ...gruppiPiano(piano, d.scelte, modalita, cambia, d.percorso),
        internet ? schedaRete(ctx) : null),
      el('div', { class: 'azioni piano-azioni' }, applica),
      conferma);
  }

  async function carica() {
    mostraQui(attesa(t('piano.preparo')));
    const passo = ctx.flusso.stato.passo;
    const r = await chiedi({ tipo: 'piano', profilo: d.profilo ?? PROFILO_VUOTO });
    if (!ancoraSu(ctx, passo)) return;
    if (!r.ok) {
      mostraQui(riquadroErrore(r.errori), bottone(t('comune.riprova'), carica));
      return;
    }
    const voci = Array.isArray(r.dati) ? r.dati : [];
    // Sotto Tecnico il percorso guidato mostra solo le azioni sicure: le avanzate si raggiungono dalle tessere.
    const perLivello = livello(ctx.stato) === 'tecnico' ? voci : voci.filter((v) => v.livello === 'sicura');
    d.piano = guidato ? perLivello.filter((v) => v.lunga !== true) : perLivello;
    d.avvisiPiano = r.avvisi;
    d.scelte = new Set(d.piano.filter((v) => v.preselezionata !== false).map((v) => v.id));
    disegna();
  }

  if (Array.isArray(d.piano)) {
    d.scelte ??= new Set(d.piano.filter((v) => v.preselezionata !== false).map((v) => v.id));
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
  if (!r.ok) return { ok: false, uac: r.codice === 'uac_rifiutato', errori: r.errori };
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
  const barra = barraAvanzamento({ indeterminata: true, etichetta: t('applico.etichettaBarra') });
  const pannello = pannelloApplica();
  const sezione = el('section', { class: 'schermata applico' },
    el('h1', {}, t('applico.titolo')),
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
  { campo: 'ram_usata_pct', chiave: 'primadopo.ramUsata', unita: '%', meglio: 'meno' },
  { campo: 'processi', chiave: 'primadopo.processi', unita: '', meglio: 'meno' },
  { campo: 'avvio_attivi', chiave: 'primadopo.programmiAvvio', unita: '', meglio: 'meno' },
  { campo: 'servizi_automatici_attivi', chiave: 'primadopo.servizi', unita: '', meglio: 'meno' },
  { campo: 'spazio_libero_gb', chiave: 'primadopo.spazioLibero', unita: 'GB', meglio: 'piu' },
];

const numerico = (v) => typeof v === 'number' && Number.isFinite(v);

// Le righe per grafici.barreConfronto da due misure (Get-CCMeasure); salta i valori che mancano.
export function righeConfronto(prima, dopo) {
  if (!prima || !dopo) return [];
  return VOCI_CONFRONTO
    .filter((v) => numerico(prima[v.campo]) && numerico(dopo[v.campo]))
    .map((v) => ({ etichetta: t(v.chiave), prima: prima[v.campo], dopo: dopo[v.campo], unita: v.unita, meglio: v.meglio }));
}

// Senza confronto (manca la misura "prima" o la "dopo") accanto al punteggio restano i numeri della misura che
// c'e' e le sue penalita': il punteggio non e' mai l'unico dato mostrato.
function numeriMisura(misura, penalita, titolo) {
  const righe = VOCI_CONFRONTO.filter((v) => numerico(misura?.[v.campo]))
    .map((v) => el('li', {}, `${t(v.chiave)}: `, el('strong', {}, v.unita ? `${numero(misura[v.campo])} ${v.unita}` : numero(misura[v.campo]))));
  const motivi = (Array.isArray(penalita) ? penalita : []).filter((p) => p?.motivo).map((p) => el('li', {}, String(p.motivo)));
  if (!righe.length && !motivi.length) return null;
  return el('div', { class: 'numeri-senza-confronto' },
    el('p', {}, titolo),
    righe.length ? el('ul', { class: 'numeri-misura' }, righe) : null,
    motivi.length ? el('div', {}, el('p', {}, t('primadopo.abbassa')), el('ul', { class: 'penalita' }, motivi)) : null);
}

function blocchiPunteggio(prima, dopo) {
  const blocco = (valore, nome) => el('div', { class: 'punteggio' },
    el('span', { class: 'punteggio-numero' }, numerico(valore) ? String(valore) : '-'),
    el('span', { class: 'punteggio-nome' }, nome));
  return el('div', { class: 'punteggi', 'aria-label': t('primadopo.punteggioAria') },
    blocco(prima, t('primadopo.prima')), el('span', { class: 'freccia', 'aria-hidden': 'true' }, '→'), blocco(dopo, t('primadopo.dopo')));
}

function schermataPrimaDopo(ctx) {
  const d = ctx.dati;
  const sessione = d.sessione ?? {};
  const prima = d.misuraPrima ?? d.punteggioPrima?.misura ?? sessione.misura_prima;
  const dopo = d.punteggioDopo?.misura ?? sessione.misura_dopo;
  const righe = righeConfronto(prima, dopo);
  // Le modifiche non partite per Ferma non sono fallite: hanno il loro elenco.
  // Si riconoscono dal codice `fermato_da_te`; le sessioni salvate da versioni vecchie
  // non hanno il codice e si riconoscono dal testo di allora, in italiano ('Fermato da te',
  // il testo storico salvato nelle sessioni) o nella lingua attiva (ripiego legacy: vale
  // in entrambe le lingue, cosi' una sessione vecchia si riconosce anche con l'app in inglese).
  const fermata = (v) => v.esito === 'saltato'
    && (v.codice === 'fermato_da_te'
      || (!v.codice && (v.errore === 'Fermato da te' || v.errore === t('apply.fermatoDaTe'))));
  const fermate = (sessione.voci ?? []).filter(fermata);
  const fallite = (sessione.voci ?? []).filter((v) => v.esito !== 'fatto' && !fermata(v));
  const senzaConfronto = () => (prima && numeriMisura(prima, d.punteggioPrima?.penalita, t('primadopo.numeriPrima')))
    || (dopo && numeriMisura(dopo, d.punteggioDopo?.penalita, t('primadopo.numeriDopo')))
    || el('p', {}, t('primadopo.nonDisponibili'));
  const liberati = (sessione.voci ?? [])
    .filter((v) => v.esito === 'fatto' && numerico(v.dettaglio?.liberati_byte))
    .reduce((t, v) => t + v.dettaglio.liberati_byte, 0);
  // Tolleranza punteggio: entro 3 punti e' rumore di misura, non un peggioramento.
  const puntiPrima = d.punteggioPrima?.punteggio;
  const puntiDopo = d.punteggioDopo?.punteggio;
  const invariato = numerico(puntiPrima) && numerico(puntiDopo) && Math.abs(puntiDopo - puntiPrima) <= 3;
  const vociVariazione = righe
    .filter((r) => r.prima !== r.dopo)
    .map((r) => r.etichetta);
  const saltate = Array.isArray(sessione.saltate) ? sessione.saltate : [];

  return el('section', { class: 'schermata prima-dopo' },
    el('h1', {}, t('primadopo.titolo')),
    blocchiPunteggio(d.punteggioPrima?.punteggio, d.punteggioDopo?.punteggio),
    el('p', { class: 'sotto-punteggio' }, t('primadopo.sottoPunteggio')),
    righe.length ? barreConfronto(righe) : senzaConfronto(),
    invariato ? el('p', { class: 'nota' }, t('primadopo.punteggioInvariato', { punti: 3 })) : null,
    !invariato && vociVariazione.length
      ? el('p', { class: 'nota' }, t('primadopo.punteggioOrigine', { voci: vociVariazione.join(', ') })) : null,
    liberati > 0 ? el('p', {}, t('primadopo.liberatoNota', { dimensione: byte(liberati) })) : null,
    sessione.misura_dopo_attesa === true ? el('p', { class: 'nota' }, t('primadopo.dopoImmediato')) : null,
    saltate.length
      ? el('div', { class: 'fermate' },
        el('p', {}, t('primadopo.saltate', { titoli: saltate.map((v) => v.titolo).join('; ') })))
      : null,
    sessione.misura_dopo_attesa === true ? el('p', { class: 'nota-riavvio' }, t('primadopo.notaRiavvio')) : null,
    fallite.length
      ? el('div', { class: 'fallite' },
        el('p', {}, t('primadopo.fallite')),
        el('ul', {}, fallite.map((v) => el('li', {}, v.titolo ?? v.id_azione, v.errore ? `: ${v.errore}` : ''))))
      : null,
    fermate.length
      ? el('div', { class: 'fermate' },
        el('p', {}, t('primadopo.fermate')),
        el('ul', {}, fermate.map((v) => el('li', {}, v.titolo ?? v.id_azione))))
      : null,
    sessione.punto_ripristino === false && sessione.punto_ripristino_motivo
      ? el('p', { class: 'nota' }, t('primadopo.puntoRipristino', { motivo: sessione.punto_ripristino_motivo }))
      : null,
    riquadroAvvisi(d.avvisiApplica),
    el('div', { class: 'azioni' }, bottone(t('primadopo.vediReport'), () => vaiA(ctx, 'report'))));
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
    el('p', {}, t('report.pronto')),
    el('p', { class: 'percorso' }, html),
    el('div', { class: 'azioni' },
      bottone(t('report.apri'), () => prova(async () => { await apriPercorso(html); return false; })),
      bottone(t('report.salvaCopia'), () => prova(async () => {
        const destinazione = await scegliDestinazione({
          defaultPath: nomeFile(html),
          filters: [{ name: t('report.filtro'), extensions: ['html'] }],
        });
        if (!destinazione) return false;
        await salvaCopia(html, destinazione);
        return true;
      }, t('report.copiaSalvata')), { class: 'secondario' })),
    riquadroAvvisi(avvisi),
    esito);
}

function schermataReport(ctx) {
  const d = ctx.dati;
  const corpo = el('div', {});
  const sezione = el('section', { class: 'schermata report' }, el('h1', {}, t('report.titolo')), corpo);

  function disegna() {
    sostituisci(corpo, pannelloReport(d.report.html, d.avvisiReport));
  }

  async function carica() {
    if (!d.sessione?.id) {
      sostituisci(corpo, riquadroErrore(t('report.nessunaSessione')));
      return;
    }
    sostituisci(corpo, attesa(t('report.preparo')));
    // Il report chiede l'UAC: una richiesta alla volta, con ogni bottone spento.
    const r = await mentreOccupato(chiedi({ tipo: 'report', sessione: d.sessione.id, cliente: '' }));
    if (!ancoraSu(ctx, 'report')) return;
    if (!r.ok || !r.dati?.html) {
      sostituisci(corpo, riquadroErrore(r.ok ? t('report.nonCreato') : r.errori), bottone(t('comune.riprova'), carica));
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

