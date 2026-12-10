// Modalita' Tecnico, schermate della 0.4.0: Prestazioni, Salute dischi, Ripara Windows e Passaggio a SSD.
// Riusano i pezzi di schermate-tecnico.js, che importa questo file: qui, al caricamento, si chiamano solo
// funzioni dichiarate (il ciclo di import le ha gia' pronte), mai costanti dell'altro modulo.
import { attesa, frasiRipara } from './attesa.js';
import { t } from './lingua.js';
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
    return { scelte: () => [], nodo: el('p', {}, t('prestazioni.nessuna')) };
  }
  const segnate = new Set(prestazioniScelte(piano));
  const gruppo = (titolo, righe) => {
    const c = caselle(righe, (v) => v.id, (v) => segnate.has(v.id));
    return {
      scelte: c.scelte,
      nodo: righe.length ? [el('h2', {}, titolo), tabella([
        c.colonna,
        { titolo: t('colonna.azione'), campo: 'titolo' },
        { titolo: t('colonna.livello'), campo: 'livello' },
        { titolo: t('colonna.annullabile'), campo: (v) => siNo(v.annullabile) },
        { titolo: t('colonna.riavvio'), campo: (v) => siNo(v.riavvio === true) },
        { titolo: t('colonna.durata'), campo: (v) => (v.lunga === true ? 'lunga' : null), testo: (_, v) => etichettaLunga(v) ?? '-' },
        { titolo: t('colonna.spiegazione'), campo: 'spiegazione' },
      ], righe)] : [],
    };
  };
  const profilo = gruppo(t('prestazioni.profilo'), voci.filter((v) => !PROFONDA.has(v.id)));
  const profonda = gruppo(t('prestazioni.puliziaProfonda'), voci.filter((v) => PROFONDA.has(v.id)));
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
      { titolo: t('colonna.disco'), campo: 'disco' },
      { titolo: t('colonna.tipo'), campo: 'tipo' },
      { titolo: t('colonna.sistema'), campo: (r) => siNo(r.sistema) },
      { titolo: t('colonna.dimensione'), campo: 'dimensione', testo: conUnita('GB') },
      { titolo: t('colonna.stato'), campo: 'stato', testo: stato },
      { titolo: t('colonna.usura'), campo: 'usura', testo: conUnita('%') },
      { titolo: t('colonna.temperatura'), campo: 'temperatura', testo: conUnita(t('dischi.gradi')) },
    ], righeDischi(dati)),
    el('h2', {}, t('dischi.risultati')),
    tabella(colonneRisultati().filter((c) => c.campo !== 'categoria'), elenco(dati?.dischi).flatMap((d) => elenco(d.risultati))),
    dati?.windows?.messaggio ? el('p', { class: 'nota' }, t('dischi.windows', { messaggio: dati.windows.messaggio })) : null);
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
      attesaTitolo: t('ripara.titoloDism'), frasi: frasiRipara(), intestazione: t('ripara.dism'),
    });
    if (!ancoraSu(ctx, passo)) return;
    if (r?.fermatoDaTe) {
      sostituisci(sfc, el('p', { class: 'nota' }, t('ripara.fermato')));
      return;
    }
    if (!deveContinuareRiparazione(r)) {
      if (r.ok) sostituisci(sfc, el('p', { class: 'nota' }, t('ripara.miFermo')));
      return;
    }
    await applicaIn(ctx, passo, sfc, ['riparazione-sfc'], {
      attesaTitolo: t('ripara.titoloSfc'), frasi: frasiRipara(), intestazione: t('ripara.sfc'),
    });
  }

  const avvia = bottone(t('ripara.bottone'), () => pannelloConferma(esito,
    t('ripara.conferma'),
    ripara));

  async function carica() {
    sostituisci(controllo, attesa(t('ripara.controllo')));
    const r = await chiedi({ tipo: 'salute' });
    if (!ancoraSu(ctx, passo)) return;
    if (!r.ok) {
      // Si puo' riparare anche senza il controllo.
      sostituisci(controllo, riquadroErrore(r.errori), bottone(t('comune.riprova'), carica, { class: 'secondario' }));
      return;
    }
    const w = r.dati?.windows ?? {};
    sostituisci(controllo, riquadroAvvisi(r.avvisi),
      el('p', {}, el('strong', {}, t('ripara.statoWindows', { messaggio: testo(w.messaggio) }))),
      w.danneggiato === false ? el('p', { class: 'nota' }, t('ripara.danneggiatoNota')) : null);
  }

  carica();
  return sezioneTecnico(ctx, passo, t('ripara.titolo'),
    el('p', {}, t('ripara.intro')),
    controllo,
    el('div', { class: 'azioni' }, avvia, etichettaLunga({ lunga: true })),
    esito);
}

// ---------------------------------------------------------------- passaggio a ssd -------------------------------

const GIUDIZI = () => ({ ok: t('ssd.giudizi.ok'), riduci: t('ssd.giudizi.riduci'), piccolo: t('ssd.giudizi.piccolo') });
const FASI = () => ({ prima: t('ssd.fasi.prima'), dopo: t('ssd.fasi.dopo') });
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
    el('h2', {}, t('ssd.passoPerPasso')),
    el('ol', { class: 'passi' }, elenco(passi).map((p) => el('li', {},
      el('label', {}, el('input', { type: 'checkbox', name: 'passo-fatto', 'aria-label': t('ssd.fattoPasso', { n: p.n ?? '' }) }), ' ', testo(p.testo)),
      p.link ? [' ', bottone(t('ssd.apriPagina'), () => apri(p.link), { class: 'secondario' })] : null))),
    el('p', { class: 'nota' }, t('ssd.notaCaselle')),
    errore);
}

// Dopo una correzione riuscita ricarica() rilegge i controlli della fase, cosi' TRIM e C: si aggiornano.
function pannelloCorrezioniSsd(ctx, passo, ricarica, correzioni) {
  const nodo = el('div', {});
  const ap = applicatore(ctx, passo, {
    conferma: (n, ids) => `${t('ssd.confermaCorrezioni', { n })}${ids.includes('ssd-estendi-c') ? t('ssd.confermaEstendi') : ''}${t('ssd.confermaTrim')}`,
    dopo: () => ricarica(ap.esito),
  });
  async function carica() {
    sostituisci(nodo, attesa(t('ssd.cercoCorrezioni')));
    const { piano, errori } = await pianoPerId(ctx);
    if (!ancoraSu(ctx, passo)) return;
    const voci = vociCorrezioniSsd(piano, correzioni);
    const c = caselle(voci, (v) => v.id, (v) => v.livello === 'sicura');
    sostituisci(nodo,
      el('h2', {}, t('ssd.correzioni')),
      riquadroAvvisi(errori),
      voci.length
        ? tabella([
          c.colonna,
          { titolo: t('colonna.correzione'), campo: 'titolo' },
          { titolo: t('colonna.annullabile'), campo: (v) => siNo(v.annullabile) },
          { titolo: t('colonna.spiegazione'), campo: 'spiegazione' },
        ], voci)
        : el('p', {}, t('ssd.nessunaCorrezione')),
      voci.length ? el('div', { class: 'azioni' }, bottone(t('ssd.applicaCorrezioni'), () => ap.chiediConferma(c.scelte()))) : null,
      ap.esito);
  }
  return { nodo, carica };
}

function disegnaMigrazione(ctx, passo, dati, ricarica) {
  const ds = dati?.disco_sistema;
  const candidati = elenco(dati?.candidati);
  const parti = [
    ds ? el('p', {}, t('ssd.discoSistema', { modello: testo(ds.modello), tipo: testo(ds.tipo), dimensione: num(ds.dimensione_gb), usato: num(ds.usato_gb) })) : null,
    el('h2', {}, t('ssd.controlli')),
    tabella(colonneRisultati().filter((c) => c.campo !== 'categoria'), elenco(dati?.controlli)),
  ];
  if (dati?.fase === 'dopo') {
    const correzioni = pannelloCorrezioniSsd(ctx, passo, ricarica, dati?.correzioni);
    parti.push(correzioni.nodo);
    correzioni.carica();
  } else {
    if (candidati.length) {
      parti.push(el('h2', {}, t('ssd.dischiNuovi')), tabella([
        { titolo: t('colonna.disco'), campo: 'modello' },
        { titolo: t('colonna.dimensione'), campo: 'dimensione_gb', testo: (v) => (v == null ? '-' : t('ssd.dimensioneGb', { n: num(v) })) },
        { titolo: t('colonna.giudizio'), campo: (r) => GIUDIZI()[r.giudizio] ?? null },
      ], candidati));
    }
    parti.push(elencoPassi(dati?.passi));
  }
  return parti;
}

function schermataSsd(ctx) {
  const passo = 'tecnico-ssd';
  const corpo = el('div', {});
  const schede = Object.entries(FASI()).map(([fase, titolo]) => {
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
    sostituisci(corpo, esito, attesa(t('ssd.controlloDischi')));
    const r = await mentreOccupato(chiedi(fase ? { tipo: 'migrazione', fase } : { tipo: 'migrazione' }));
    if (!ancoraSu(ctx, passo)) return;
    if (!r.ok) {
      sostituisci(corpo, esito, riquadroErrore(r.errori), bottone(t('comune.riprova'), () => carica(fase)));
      return;
    }
    segna(r.dati?.fase);
    const fatta = r.dati?.fase;
    sostituisci(corpo, esito, riquadroAvvisi(r.avvisi), disegnaMigrazione(ctx, passo, r.dati, (e) => carica(fatta, e)));
  }

  carica();
  return sezioneTecnico(ctx, passo, t('ssd.titolo'),
    el('p', {}, t('ssd.intro')),
    el('div', { class: 'azioni', role: 'group', 'aria-label': t('ssd.faseAria') }, schede),
    corpo);
}

// ---------------------------------------------------------------- registrazione ---------------------------------

registraSchermata('tecnico-prestazioni', (ctx) => schermataModuloApplicabile('tecnico-prestazioni', t('prestazioni.titolo'), {
  richiesta: null,
  disegna: disegnaPrestazioni,
  bottoneTesto: t('prestazioni.bottone'),
  conferma: (n, ids) => `${t('prestazioni.conferma', { n })}${ids.includes(COMPONENTI) ? t('prestazioni.confermaComponenti') : ''}`,
  nota: t('prestazioni.nota'),
  attesaTitolo: (ids) => (ids.includes(COMPONENTI)
    ? t('prestazioni.attesaComponenti')
    : t('prestazioni.attesa')),
})(ctx));
registraSchermata('tecnico-dischi', (ctx) => schermataModulo('tecnico-dischi', t('dischi.titolo'), { tipo: 'salute' }, disegnaDischi, t('dischi.attesa'))(ctx));
registraSchermata('tecnico-ripara', schermataRipara);
registraSchermata('tecnico-ssd', schermataSsd);
