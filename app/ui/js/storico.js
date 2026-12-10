// Storico delle modifiche (modalita' Cliente e Tecnico): sessioni dalla piu' recente, annulla per sessione o
// per voce dopo una conferma, confronto prima/dopo per le sessioni misurate dopo il riavvio.
// Campi da Get-CCStorico (engine/report/Report.ps1) via { tipo: 'sessioni' } -> { sessioni, avvisi }.
import { attesa } from './attesa.js';
import { el } from './dom.js';
import { data } from './formato.js';
import { barreConfronto } from './grafici.js';
import {
  registraSchermata, chiedi, riquadroErrore, riquadroAvvisi, righeConfronto, sostituisci, bottone, ancoraSu, torna,
} from './schermate-cliente.js';
import { mentreOccupato } from './occupato.js';
import { t } from './lingua.js';

// Gli esiti di Invoke-CCRestore (engine/core/Apply.ps1) in parole semplici.
const ESITI = () => ({
  ripristinata: t('storico.esiti.ripristinata'),
  'gia-ripristinata': t('storico.esiti.giaRipristinata'),
  'non-annullabile': t('storico.esiti.nonAnnullabile'),
  'non-applicata': t('storico.esiti.nonApplicata'),
  errore: t('storico.esiti.errore'),
});

// Dalla piu' recente: creata e' ISO 8601, quindi l'ordine del testo e' quello del tempo.
export function sessioniDallaPiuRecente(sessioni) {
  return [...(Array.isArray(sessioni) ? sessioni : [])]
    .sort((a, b) => String(b?.creata ?? '').localeCompare(String(a?.creata ?? '')));
}

// Conteggio leggibile di una sessione: mai gli id tecnici che il motore mette
// nella descrizione ("applica: rete-flush-dns, ...").
export function conteggioSessione(s) {
  const voci = Array.isArray(s?.voci) ? s.voci : [];
  const fatte = typeof s?.fatte === 'number' ? s.fatte : voci.filter((v) => v?.esito === 'fatto').length;
  const errori = typeof s?.errori === 'number' ? s.errori : voci.filter((v) => v?.esito === 'errore').length;
  const totale = typeof s?.azioni === 'number' ? s.azioni : voci.length;
  if (totale === 0) return t('storico.conteggio.nessuna');
  if (errori > 0) {
    return `${t('storico.conteggio.modificaFatta', { n: fatte })}, ${t('storico.conteggio.errore', { n: errori })}`;
  }
  return t('storico.conteggio.modifica', { n: fatte });
}

// Etichetta di sessione per elenchi e selettori: data e conteggio. La
// descrizione si aggiunge solo se e' leggibile (es. "diagnosi senza
// modifiche"), mai l'elenco degli id delle azioni applicate.
export function dettaglioSessione(s) {
  const desc = typeof s?.descrizione === 'string' ? s.descrizione.trim() : '';
  const leggibile = desc && !desc.startsWith('applica:') ? ` · ${desc}` : '';
  return `${conteggioSessione(s)}${leggibile}`;
}

export function etichettaSessione(s) {
  return `${data(s?.creata)} · ${dettaglioSessione(s)}`;
}

// I nomi leggibili delle modifiche di una sessione, uno per riga: per il
// dettaglio espandibile e per il titolo (tooltip) del selettore.
export function titoliSessione(s) {
  const voci = Array.isArray(s?.voci) ? s.voci : [];
  return voci.map((v) => String(v?.titolo ?? v?.id_azione ?? '')).filter(Boolean);
}

const annullabile = (v) => v.annullabile !== false && v.ripristinata !== true;
// Applicata come per il motore: 'fatto' o 'in-corso' (interrotta a meta'); Get-CCVoceEtichetta chiama "non applicata"
// tutto il resto e Invoke-CCRestore prova a ripristinare anche le 'in-corso'. Per voce si annulla solo quello che e'
// applicato; "Annulla tutta la sessione" prova anche le altre (il motore ripristina una voce in errore solo se ne ha
// lo stato di prima).
const applicata = (v) => v.esito === 'fatto' || v.esito === 'in-corso';

function schermataStorico(ctx) {
  const elenco = el('div', { class: 'elenco-storico' });
  const esiti = el('div', { class: 'esiti', 'aria-live': 'polite' });
  const sezione = el('section', { class: 'schermata storico' },
    el('h1', {}, t('storico.titolo')),
    esiti,
    elenco,
    el('div', { class: 'azioni' }, bottone(t('comune.indietro'), () => torna(ctx), { class: 'secondario' })));
  let sessioni = [];

  function conferma(contenitore, domanda, procedi) {
    sostituisci(contenitore, el('div', { class: 'pannello-conferma', role: 'group', 'aria-label': t('comune.conferma') },
      el('p', {}, t('storico.confermaTesto', { domanda })),
      el('div', { class: 'azioni' },
        bottone(t('comune.si'), () => { sostituisci(contenitore); procedi(); }),
        bottone(t('comune.no'), () => sostituisci(contenitore), { class: 'secondario' }))));
  }

  async function ripristina(richiesta) {
    sostituisci(esiti, attesa(t('storico.annullo')));
    // Un ripristino alla volta: i bottoni dello storico restano spenti finche' il motore lavora.
    for (const b of elenco.querySelectorAll('button')) b.disabled = true;
    const r = await mentreOccupato(chiedi(richiesta));
    if (!ancoraSu(ctx, 'storico')) return;
    if (!r.ok) sostituisci(esiti, riquadroErrore(r.errori));
    else {
      const voci = Array.isArray(r.dati) ? r.dati : [];
      sostituisci(esiti,
        el('ul', { class: 'esiti-ripristino' }, voci.map((v) => el('li', {},
          el('strong', {}, v.titolo ?? v.id_azione ?? ''), `: ${ESITI()[v.esito] ?? v.esito ?? ''}`,
          v.errore ? ` (${v.errore})` : ''))),
        riquadroAvvisi(r.avvisi));
    }
    carica();
  }

  function rigaVoce(s, v) {
    const domanda = el('div', {});
    const stato = v.annullabile === false ? t('storico.statoNonAnnullabile') : (v.ripristinata ? t('storico.statoAnnullata') : null);
    return el('li', { class: 'voce-storico' },
      el('span', { class: 'voce-titolo' }, v.titolo ?? v.id_azione ?? ''),
      stato ? el('span', { class: 'livello' }, stato) : null,
      v.avviso ? el('span', { class: 'nota' }, t('storico.fattoConAvviso', { avviso: v.avviso })) : null,
      v.messaggio ? el('span', { class: 'nota' }, ` ${v.messaggio}`) : null,
      !applicata(v)
        ? el('span', { class: 'nota' }, `${v.esito === 'saltato' ? t('storico.saltata') : t('storico.nonApplicataNota')}${v.errore ? `: ${v.errore}` : ''}`)
        : null,
      annullabile(v) && applicata(v)
        ? bottone(t('comune.annulla'), () => conferma(domanda, t('storico.vuoiAnnullare', { titolo: v.titolo ?? v.id_azione }),
          () => ripristina({ tipo: 'ripristina', sessione: s.id, voce: v.id_azione })), { class: 'secondario piccolo' })
        : null,
      domanda);
  }

  function confronto(s) {
    const righe = righeConfronto(s.misura_prima_valori, s.misura_dopo_valori);
    sostituisci(elenco,
      el('h2', {}, t('storico.confrontoTitolo', { data: data(s.creata) })),
      righe.length ? barreConfronto(righe) : el('p', {}, t('primadopo.nonDisponibili')),
      el('div', { class: 'azioni' }, bottone(t('storico.torna'), disegna, { class: 'secondario' })));
  }

  function schedaSessione(s) {
    const voci = Array.isArray(s.voci) ? s.voci : [];
    const domanda = el('div', {});
    return el('article', { class: 'sessione scheda' },
      el('h2', {}, data(s.creata)),
      el('p', { class: 'nota' }, dettaglioSessione(s)),
      s.verifica_ip?.messaggio
        ? el('p', { class: 'nota verifica-ip' }, s.verifica_ip.messaggio)
        : null,
      s.verifica_ip_attesa === true
        ? el('p', { class: 'nota' }, t('storico.verificaIpAttesa'))
        : null,
      s.misura_dopo_riavvio === true
        ? bottone(t('storico.confrontoDisponibile'), () => confronto(s), { class: 'secondario piccolo' })
        : null,
      el('ul', { class: 'voci-storico' }, voci.map((v) => rigaVoce(s, v))),
      voci.some(annullabile)
        ? el('div', { class: 'azioni' }, bottone(t('storico.annullaSessione'), () => conferma(domanda,
          t('storico.vuoiAnnullareSessione', { data: data(s.creata) }),
          () => ripristina({ tipo: 'ripristina', sessione: s.id }))))
        : null,
      domanda);
  }

  function disegna() {
    sostituisci(elenco, sessioni.length
      ? sessioni.map(schedaSessione)
      : el('p', {}, t('storico.nessuna')));
  }

  async function carica() {
    const r = await chiedi({ tipo: 'sessioni' });
    if (!ancoraSu(ctx, 'storico')) return;
    if (!r.ok) {
      sostituisci(elenco, riquadroErrore(r.errori), bottone(t('comune.riprova'), carica));
      return;
    }
    sessioni = sessioniDallaPiuRecente(r.dati?.sessioni);
    disegna();
    if (r.avvisi.length) elenco.prepend(riquadroAvvisi(r.avvisi));
  }

  sostituisci(elenco, attesa(t('storico.leggo')));
  carica();
  return sezione;
}

registraSchermata('storico', schermataStorico);
