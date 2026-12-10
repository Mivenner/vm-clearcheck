// Livelli Casa e Tecnico: aggiornamenti dell'app installata da GitHub Releases. Nessun controllo da solo: la rete
// si usa solo quando l'utente preme "Cerca aggiornamenti". La tessera c'e' solo con
// stato.aggiornamenti_disponibili (deciso in Rust, che ricontrolla anche nei comandi).
import { attesa } from './attesa.js';
import { el } from './dom.js';
import { cercaAggiornamento, installaAggiornamento } from './api.js';
import { mentreOccupato } from './occupato.js';
import { titoloHome } from './formato.js';
import { t } from './lingua.js';
import {
  registraSchermata, vaiA, riquadroErrore, sostituisci, bottone, ancoraSu,
} from './schermate-cliente.js';

const PASSO = 'tecnico-aggiornamenti';

export const aggiornamentiDisponibili = (stato) => stato?.aggiornamenti_disponibili === true;

function schermataAggiornamenti(ctx) {
  const versione = ctx.stato?.versione ?? '';
  const esito = el('div', { class: 'esito', 'aria-live': 'polite' });
  const conferma = el('div', { class: 'conferma' });

  // Lo stesso pannello di conferma dello storico: Sì procede, No chiude.
  function chiediConferma(domanda, procedi) {
    sostituisci(conferma, el('div', { class: 'pannello-conferma', role: 'group', 'aria-label': t('comune.conferma') },
      el('p', {}, domanda),
      el('div', { class: 'azioni' },
        bottone(t('comune.si'), () => { sostituisci(conferma); procedi(); }),
        bottone(t('comune.no'), () => sostituisci(conferma), { class: 'secondario' }))));
  }

  async function installa() {
    sostituisci(esito, el('p', {}, t('aggiornamenti.scarico')));
    try {
      await mentreOccupato(installaAggiornamento());
    } catch (e) {
      if (ancoraSu(ctx, PASSO)) sostituisci(esito, riquadroErrore(e.message));
    }
  }

  async function cerca() {
    sostituisci(conferma);
    sostituisci(esito, attesa(t('aggiornamenti.cerco'), { frasi: [] }));
    let r;
    try {
      r = await mentreOccupato(cercaAggiornamento());
    } catch (e) {
      if (ancoraSu(ctx, PASSO)) sostituisci(esito, riquadroErrore(e.message));
      return;
    }
    if (!ancoraSu(ctx, PASSO)) return;
    if (!r?.disponibile) {
      sostituisci(esito, el('p', {}, t('aggiornamenti.ultima', { versione })));
      return;
    }
    sostituisci(esito,
      el('p', {}, el('strong', {}, t('aggiornamenti.disponibile', { versione: r.versione }))),
      r.note ? el('p', { class: 'note-versione' }, r.note) : null,
      el('div', { class: 'azioni' }, bottone(t('aggiornamenti.installaRiavvia'), () => chiediConferma(
        t('aggiornamenti.confermaInstalla', { versione: r.versione }),
        installa))));
  }

  const corpo = aggiornamentiDisponibili(ctx.stato)
    ? [
      el('p', {}, t('aggiornamenti.versioneInstallata', { versione })),
      el('div', { class: 'azioni' }, bottone(t('aggiornamenti.cerca'), cerca)),
      esito,
      conferma,
    ]
    : [el('p', {}, t('aggiornamenti.nonDisponibili'))];
  return el('section', { class: `schermata tecnico ${PASSO}` },
    el('h1', {}, t('aggiornamenti.titolo')),
    ...corpo,
    el('div', { class: 'azioni' }, bottone(titoloHome(ctx.stato), () => vaiA(ctx, 'tecnico'), { class: 'secondario' })));
}

registraSchermata(PASSO, schermataAggiornamenti);
