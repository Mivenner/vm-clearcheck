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
      el('p', {}, s.descrizione ?? ''),
      el('p', { class: 'nota' }, t('storico.voci', { n: voci.length })),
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
