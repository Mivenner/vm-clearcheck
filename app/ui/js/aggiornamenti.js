// Livelli Casa e Tecnico: aggiornamenti dell'app installata da GitHub Releases. Nessun controllo da solo: la rete
// si usa solo quando l'utente preme "Cerca aggiornamenti". La tessera c'e' solo con
// stato.aggiornamenti_disponibili (deciso in Rust, che ricontrolla anche nei comandi).
import { attesa } from './attesa.js';
import { el } from './dom.js';
import { cercaAggiornamento, installaAggiornamento } from './api.js';
import { mentreOccupato } from './occupato.js';
import { titoloHome } from './formato.js';
import {
  registraSchermata, vaiA, riquadroErrore, sostituisci, bottone, ancoraSu,
} from './schermate-cliente.js';

const PASSO = 'tecnico-aggiornamenti';

export const aggiornamentiDisponibili = (stato) => stato?.aggiornamenti_disponibili === true;

function schermataAggiornamenti(ctx) {
  const versione = ctx.stato?.versione ?? '';
  const esito = el('div', { class: 'esito', 'aria-live': 'polite' });
  const conferma = el('div', { class: 'conferma' });

  // Lo stesso pannello di conferma dello storico: Si' procede, No chiude.
  function chiediConferma(domanda, procedi) {
    sostituisci(conferma, el('div', { class: 'pannello-conferma', role: 'group', 'aria-label': 'Conferma' },
      el('p', {}, domanda),
      el('div', { class: 'azioni' },
        bottone("Si'", () => { sostituisci(conferma); procedi(); }),
        bottone('No', () => sostituisci(conferma), { class: 'secondario' }))));
  }

  async function installa() {
    sostituisci(esito, el('p', {}, "Scarico e installo l'aggiornamento: alla fine l'app si riapre da sola..."));
    try {
      await mentreOccupato(installaAggiornamento());
    } catch (e) {
      if (ancoraSu(ctx, PASSO)) sostituisci(esito, riquadroErrore(e.message));
    }
  }

  async function cerca() {
    sostituisci(conferma);
    sostituisci(esito, attesa('Cerco aggiornamenti...', { frasi: [] }));
    let r;
    try {
      r = await mentreOccupato(cercaAggiornamento());
    } catch (e) {
      if (ancoraSu(ctx, PASSO)) sostituisci(esito, riquadroErrore(e.message));
      return;
    }
    if (!ancoraSu(ctx, PASSO)) return;
    if (!r?.disponibile) {
      sostituisci(esito, el('p', {}, `Hai gia' l'ultima versione (${versione}).`));
      return;
    }
    sostituisci(esito,
      el('p', {}, el('strong', {}, `Disponibile la versione ${r.versione}.`)),
      r.note ? el('p', { class: 'note-versione' }, r.note) : null,
      el('div', { class: 'azioni' }, bottone('Installa e riavvia', () => chiediConferma(
        `Installo la versione ${r.versione} e riavvio VM ClearCheck. Il lavoro non salvato si perde. Vuoi continuare?`,
        installa))));
  }

  const corpo = aggiornamentiDisponibili(ctx.stato)
    ? [
      el('p', {}, `Versione installata: ${versione}. Il controllo si collega a GitHub solo quando premi il bottone.`),
      el('div', { class: 'azioni' }, bottone('Cerca aggiornamenti', cerca)),
      esito,
      conferma,
    ]
    : [el('p', {}, 'Aggiornamenti non disponibili in questa versione.')];
  return el('section', { class: `schermata tecnico ${PASSO}` },
    el('h1', {}, 'Aggiornamenti'),
    ...corpo,
    el('div', { class: 'azioni' }, bottone(titoloHome(ctx.stato), () => vaiA(ctx, 'tecnico'), { class: 'secondario' })));
}

registraSchermata(PASSO, schermataAggiornamenti);
