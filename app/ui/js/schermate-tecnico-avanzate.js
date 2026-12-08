// Modalita' Tecnico, schermate della 0.4.0: Prestazioni, Salute dischi, Ripara Windows e Passaggio a SSD.
// Riusano i pezzi di schermate-tecnico.js, che importa questo file: qui, al caricamento, si chiamano solo
// funzioni dichiarate (il ciclo di import le ha gia' pronte), mai costanti dell'altro modulo.
import { attesa, FRASI_RIPARA } from './attesa.js';
import { el } from './dom.js';
import { tabella } from './tabella.js';
import { apriLink } from './api.js';
import { mentreOccupato } from './occupato.js';
import {
  registraSchermata, chiedi, riquadroErrore, riquadroAvvisi, sostituisci, bottone, ancoraSu, etichettaLunga,
} from './schermate-cliente.js';
import {
  sezioneTecnico, schermataModulo, schermataModuloApplicabile, applicatore, applicaIn, pannelloConferma, caselle,
  pianoPerId, colonneRisultati, stato, siNo, num, testo, elenco,
} from './schermate-tecnico.js';

// ---------------------------------------------------------------- prestazioni -----------------------------------

// Pulizia profonda: lunga o che toglie qualcosa, mai segnata da sola.
const PROFONDA = new Set(['pulizia-componenti', 'prestazioni-ibernazione']);
const PIANO_ENERGIA = 'prestazioni-piano-energia';
const COMPONENTI = 'pulizia-componenti';

const vociPrestazioni = (piano) => [...piano.values()].filter((v) => v.modulo === 'prestazioni');

// Le voci segnate all'apertura: tutte le sicure e il piano energia (sui portatili il piano non lo propone).
export function prestazioniScelte(piano) {
  return vociPrestazioni(piano)
    .filter((v) => !PROFONDA.has(v.id) && (v.livello === 'sicura' || v.id === PIANO_ENERGIA))
    .map((v) => v.id);
}

function disegnaPrestazioni(_, piano) {
  const voci = vociPrestazioni(piano);
  if (!voci.length) {
    return { scelte: () => [], nodo: el('p', {}, 'Nessuna azione di prestazioni da proporre su questo PC.') };
  }
  const segnate = new Set(prestazioniScelte(piano));
  const gruppo = (titolo, righe) => {
    const c = caselle(righe, (v) => v.id, (v) => segnate.has(v.id));
    return {
      scelte: c.scelte,
      nodo: righe.length ? [el('h2', {}, titolo), tabella([
        c.colonna,
        { titolo: 'Azione', campo: 'titolo' },
        { titolo: 'Livello', campo: 'livello' },
        { titolo: 'Annullabile', campo: (v) => siNo(v.annullabile) },
        { titolo: 'Riavvio', campo: (v) => siNo(v.riavvio === true) },
        { titolo: 'Durata', campo: (v) => (v.lunga === true ? 'lunga' : null), testo: (_, v) => etichettaLunga(v) ?? '-' },
        { titolo: 'Spiegazione', campo: 'spiegazione' },
      ], righe)] : [],
    };
  };
  const profilo = gruppo('Profilo prestazioni', voci.filter((v) => !PROFONDA.has(v.id)));
  const profonda = gruppo('Pulizia profonda', voci.filter((v) => PROFONDA.has(v.id)));
  return {
    scelte: () => [...profilo.scelte(), ...profonda.scelte()],
    nodo: el('div', {}, profilo.nodo, profonda.nodo),
  };
}

// ---------------------------------------------------------------- salute dischi ---------------------------------

const GRAVITA = { CRIT: 4, WARN: 3, INFO: 2, OK: 1, NA: 0 };

// Lo stato del disco e' il peggiore dei suoi risultati.
function statoPeggiore(risultati) {
  let peggiore = null;
  for (const r of elenco(risultati)) {
    const s = String(r?.stato ?? '').toUpperCase();
    if (s in GRAVITA && (peggiore == null || GRAVITA[s] > GRAVITA[peggiore])) peggiore = s;
  }
  return peggiore;
}

export function righeDischi(dati) {
  return elenco(dati?.dischi).map((d) => ({
    disco: d.modello,
    tipo: d.tipo,
    dimensione: d.dimensione_gb ?? null,
    stato: statoPeggiore(d.risultati),
    usura: d.usura_pct ?? null,
    temperatura: d.temperatura_c ?? null,
    sistema: d.sistema === true,
  }));
}

const conUnita = (unita) => (v) => (v == null ? '-' : `${num(v)} ${unita}`);

function disegnaDischi(dati) {
  return el('div', {},
    tabella([
      { titolo: 'Disco', campo: 'disco' },
      { titolo: 'Tipo', campo: 'tipo' },
      { titolo: 'Sistema', campo: (r) => siNo(r.sistema) },
      { titolo: 'Dimensione', campo: 'dimensione', testo: conUnita('GB') },
      { titolo: 'Stato', campo: 'stato', testo: stato },
      { titolo: 'Usura', campo: 'usura', testo: conUnita('%') },
      { titolo: 'Temperatura', campo: 'temperatura', testo: conUnita('gradi') },
    ], righeDischi(dati)),
    el('h2', {}, 'Risultati'),
    tabella(colonneRisultati.filter((c) => c.campo !== 'categoria'), elenco(dati?.dischi).flatMap((d) => elenco(d.risultati))),
    dati?.windows?.messaggio ? el('p', { class: 'nota' }, `Windows: ${dati.windows.messaggio}.`) : null);
}

// ---------------------------------------------------------------- ripara windows --------------------------------

// SFC parte solo se DISM ha finito bene: con l'immagine rotta SFC ripara con file rotti.
export function deveContinuareRiparazione(r) {
  if (!r?.ok) return false;
  const dism = elenco(r.dati?.voci).find((v) => v.id_azione === 'riparazione-dism');
  return dism?.esito === 'fatto';
}

function schermataRipara(ctx) {
  const passo = 'tecnico-ripara';
  const controllo = el('div', {});
  const esito = el('div', { class: 'esito', 'aria-live': 'polite' });
  const dism = el('div', {});
  const sfc = el('div', {});

  async function ripara() {
    sostituisci(esito, dism, sfc);
    const r = await applicaIn(ctx, passo, dism, ['riparazione-dism'], {
      attesaTitolo: 'Riparo Windows con DISM (di solito 10-30 minuti)...', frasi: FRASI_RIPARA, intestazione: 'DISM',
    });
    if (!ancoraSu(ctx, passo)) return;
    if (r?.fermatoDaTe) {
      sostituisci(sfc, el('p', { class: 'nota' }, "Fermato da te: SFC non e' partito."));
      return;
    }
    if (!deveContinuareRiparazione(r)) {
      if (r.ok) sostituisci(sfc, el('p', { class: 'nota' }, "Mi fermo qui: SFC parte solo dopo un DISM riuscito. Il motivo e' nella colonna Errore."));
      return;
    }
    await applicaIn(ctx, passo, sfc, ['riparazione-sfc'], {
      attesaTitolo: 'Controllo i file di Windows con SFC (di solito 10-20 minuti)...', frasi: FRASI_RIPARA, intestazione: 'SFC',
    });
  }

  const avvia = bottone('Ripara Windows (di solito 20-50 minuti)', () => pannelloConferma(esito,
    "Riparo Windows con DISM e poi con SFC: di solito 20-50 minuti, serve Internet. Non si puo' annullare. Non spegnere il PC.",
    ripara));

  async function carica() {
    sostituisci(controllo, attesa('Controllo lo stato di Windows...'));
    const r = await chiedi({ tipo: 'salute' });
    if (!ancoraSu(ctx, passo)) return;
    if (!r.ok) {
      // Si puo' riparare anche senza il controllo.
      sostituisci(controllo, riquadroErrore(r.errori), bottone('Riprova', carica, { class: 'secondario' }));
      return;
    }
    const w = r.dati?.windows ?? {};
    sostituisci(controllo, riquadroAvvisi(r.avvisi),
      el('p', {}, el('strong', {}, `Stato di Windows: ${testo(w.messaggio)}`)),
      w.danneggiato === false ? el('p', { class: 'nota' }, 'Se il PC da\' comunque errori di sistema, puoi riparare lo stesso.') : null);
  }

  carica();
  return sezioneTecnico(ctx, passo, 'Ripara Windows',
    el('p', {}, 'DISM ripara l\'immagine di Windows (scarica i file buoni da Windows Update), poi SFC controlla i file di sistema.'),
    controllo,
    el('div', { class: 'azioni' }, avvia, etichettaLunga({ lunga: true })),
    esito);
}

// ---------------------------------------------------------------- passaggio a ssd -------------------------------

const GIUDIZI = { ok: 'va bene', riduci: 'va bene solo riducendo prima C:', piccolo: 'troppo piccolo' };
const FASI = { prima: 'Prima del passaggio', dopo: 'Dopo il passaggio' };
// Livello e annullabilita' per le correzioni che arrivano solo dai controlli (il piano, letto senza diritti di
// amministratore, puo' non averle): applica ricostruisce il piano da amministratore e le convalida.
const CORREZIONI_SSD = {
  'ssd-trim': { livello: 'sicura', annullabile: true },
  'ssd-estendi-c': { livello: 'avanzata', annullabile: false },
};

// Le correzioni del pannello: quelle del piano piu' quelle consigliate dai controlli della fase (dati.correzioni).
export function vociCorrezioniSsd(piano, correzioni) {
  const consigliate = new Map(elenco(correzioni).filter((c) => c?.id).map((c) => [c.id, c]));
  return Object.keys(CORREZIONI_SSD)
    .filter((id) => piano.has(id) || consigliate.has(id))
    .map((id) => piano.get(id) ?? { id, titolo: consigliate.get(id).titolo, ...CORREZIONI_SSD[id] });
}

function elencoPassi(passi) {
  const errore = el('div', {});
  async function apri(id) {
    sostituisci(errore);
    try {
      await apriLink(id);
    } catch (e) {
      sostituisci(errore, riquadroErrore(e.message));
    }
  }
  return el('div', {},
    el('h2', {}, 'Passo per passo'),
    el('ol', { class: 'passi' }, elenco(passi).map((p) => el('li', {},
      el('label', {}, el('input', { type: 'checkbox', name: 'passo-fatto', 'aria-label': `Fatto il passo ${p.n ?? ''}` }), ' ', testo(p.testo)),
      p.link ? [' ', bottone('Apri la pagina', () => apri(p.link), { class: 'secondario' })] : null))),
    el('p', { class: 'nota' }, 'Le caselle servono solo a tenere il segno: non fanno niente sul PC.'),
    errore);
}

// Dopo una correzione riuscita ricarica() rilegge i controlli della fase, cosi' TRIM e C: si aggiornano.
function pannelloCorrezioniSsd(ctx, passo, ricarica, correzioni) {
  const nodo = el('div', {});
  const ap = applicatore(ctx, passo, {
    conferma: (n, ids) => `Applico ${n === 1 ? '1 correzione' : `${n} correzioni`}.${ids.includes('ssd-estendi-c') ? " Allargare C: non si puo' annullare. Dura pochi secondi." : ''} TRIM si annulla dallo Storico.`,
    dopo: () => ricarica(ap.esito),
  });
  async function carica() {
    sostituisci(nodo, attesa('Cerco le correzioni...'));
    const { piano, errori } = await pianoPerId(ctx);
    if (!ancoraSu(ctx, passo)) return;
    const voci = vociCorrezioniSsd(piano, correzioni);
    const c = caselle(voci, (v) => v.id, (v) => v.livello === 'sicura');
    sostituisci(nodo,
      el('h2', {}, 'Correzioni'),
      riquadroAvvisi(errori),
      voci.length
        ? tabella([
          c.colonna,
          { titolo: 'Correzione', campo: 'titolo' },
          { titolo: 'Annullabile', campo: (v) => siNo(v.annullabile) },
          { titolo: 'Spiegazione', campo: 'spiegazione' },
        ], voci)
        : el('p', {}, 'Nessuna correzione da applicare su questo PC.'),
      voci.length ? el('div', { class: 'azioni' }, bottone('Applica le correzioni segnate', () => ap.chiediConferma(c.scelte()))) : null,
      ap.esito);
  }
  return { nodo, carica };
}

function disegnaMigrazione(ctx, passo, dati, ricarica) {
  const ds = dati?.disco_sistema;
  const candidati = elenco(dati?.candidati);
  const parti = [
    ds ? el('p', {}, `Disco di sistema: ${testo(ds.modello)} (${testo(ds.tipo)}), ${num(ds.dimensione_gb)} GB, ${num(ds.usato_gb)} GB usati.`) : null,
    el('h2', {}, 'Controlli'),
    tabella(colonneRisultati.filter((c) => c.campo !== 'categoria'), elenco(dati?.controlli)),
  ];
  if (dati?.fase === 'dopo') {
    const correzioni = pannelloCorrezioniSsd(ctx, passo, ricarica, dati?.correzioni);
    parti.push(correzioni.nodo);
    correzioni.carica();
  } else {
    if (candidati.length) {
      parti.push(el('h2', {}, 'Dischi nuovi collegati'), tabella([
        { titolo: 'Disco', campo: 'modello' },
        { titolo: 'Dimensione', campo: 'dimensione_gb', testo: (v) => (v == null ? '-' : `${num(v)} GB`) },
        { titolo: 'Giudizio', campo: (r) => GIUDIZI[r.giudizio] ?? null },
      ], candidati));
    }
    parti.push(elencoPassi(dati?.passi));
  }
  return parti;
}

function schermataSsd(ctx) {
  const passo = 'tecnico-ssd';
  const corpo = el('div', {});
  const schede = Object.entries(FASI).map(([fase, titolo]) => {
    const b = bottone(titolo, () => carica(fase), { class: 'secondario', 'aria-pressed': 'false' });
    b.dataset.fase = fase;
    return b;
  });

  function segna(fase) {
    for (const b of schede) {
      const attiva = b.dataset.fase === fase;
      b.setAttribute('aria-pressed', String(attiva));
      b.classList.toggle('secondario', !attiva);
    }
  }

  // Senza fase decide il motore (Dopo se il disco di sistema e' gia' un SSD); poi la sceglie il tecnico.
  // Dopo una correzione l'esito (la tabella delle voci applicate) resta in cima ai controlli riletti.
  async function carica(fase, esito = null) {
    sostituisci(corpo, esito, attesa('Controllo i dischi...'));
    const r = await mentreOccupato(chiedi(fase ? { tipo: 'migrazione', fase } : { tipo: 'migrazione' }));
    if (!ancoraSu(ctx, passo)) return;
    if (!r.ok) {
      sostituisci(corpo, esito, riquadroErrore(r.errori), bottone('Riprova', () => carica(fase)));
      return;
    }
    segna(r.dati?.fase);
    const fatta = r.dati?.fase;
    sostituisci(corpo, esito, riquadroAvvisi(r.avvisi), disegnaMigrazione(ctx, passo, r.dati, (e) => carica(fatta, e)));
  }

  carica();
  return sezioneTecnico(ctx, passo, 'Passaggio a SSD',
    el('p', {}, 'Prima del passaggio: controlli e guida per copiare il disco con Rescuezilla. Dopo: controlli e correzioni sul nuovo SSD.'),
    el('div', { class: 'azioni', role: 'group', 'aria-label': 'Fase' }, schede),
    corpo);
}

// ---------------------------------------------------------------- registrazione ---------------------------------

registraSchermata('tecnico-prestazioni', schermataModuloApplicabile('tecnico-prestazioni', 'Prestazioni', {
  richiesta: null,
  disegna: disegnaPrestazioni,
  bottoneTesto: 'Applica il profilo prestazioni',
  conferma: (n, ids) => `Applico ${n === 1 ? '1 modifica' : `${n} modifiche`}. Si annullano dallo Storico.${ids.includes(COMPONENTI) ? " La pulizia dei componenti di Windows non si puo' annullare (di solito 5-15 minuti)." : ''}`,
  nota: 'Segnate ci sono le voci consigliate. Gli effetti visivi valgono dal prossimo accesso.',
  attesaTitolo: (ids) => (ids.includes(COMPONENTI)
    ? 'Applico il profilo prestazioni (la pulizia dei componenti richiede 5-15 minuti)'
    : 'Applico il profilo prestazioni'),
}));
registraSchermata('tecnico-dischi', schermataModulo('tecnico-dischi', 'Salute dischi', { tipo: 'salute' }, disegnaDischi, 'Leggo lo stato dei dischi...'));
registraSchermata('tecnico-ripara', schermataRipara);
registraSchermata('tecnico-ssd', schermataSsd);
