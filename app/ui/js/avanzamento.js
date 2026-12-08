// Mentre il motore applica le modifiche: la fase in corso letta ogni secondo (Rust legge il file di avanzamento
// del motore), il pulsante Ferma e l'avviso quando si apre la finestra di rimozione di un programma.
// Un avanzamento che manca, rotto o rifiutato non cambia niente sullo schermo: resta l'ultimo testo buono.
import { el } from './dom.js';
import { attesa } from './attesa.js';
import { avanzamentoApplica, fermaApplica } from './api.js';

const intero = (n) => Number.isInteger(n) && n >= 0;

// La fase in parole; null se l'avanzamento non e' valido.
export function testoFase(a) {
  if (!a || typeof a !== 'object') return null;
  if (a.fase === 'ripristino') return 'Creo il punto di ripristino...';
  if (a.fase !== 'modifica' || !intero(a.indice) || !intero(a.totale) || typeof a.titolo !== 'string') return null;
  if (a.indice < 1 || a.indice > a.totale) return null;
  return `Modifica ${a.indice} di ${a.totale}: ${a.titolo}`;
}

const PREFISSO = 'Disinstalla ';

// L'avviso per la finestra di rimozione; null se la modifica in corso non e' una disinstallazione.
export function testoDisinstalla(a) {
  if (!a || typeof a !== 'object' || a.tipo !== 'disinstalla' || typeof a.titolo !== 'string') return null;
  const programma = a.titolo.startsWith(PREFISSO) && a.titolo.length > PREFISSO.length
    ? a.titolo.slice(PREFISSO.length)
    : a.titolo;
  return `Si e' aperta la finestra di rimozione di ${programma}: se ti chiede qualcosa, rispondi li'.`;
}

const ATTESA_FERMA = 'Mi fermo appena finisce la modifica in corso...';

// L'attesa dell'applicazione con la fase, Ferma e l'avviso di rimozione. chiudi() smette di leggere; la lettura
// si ferma da sola anche quando il pannello sparisce dallo schermo (come in attesa.js).
export function pannelloApplica({ titolo = 'Applico le modifiche scelte', frasi, ogniMs = 1000 } = {}) {
  const fase = el('p', { class: 'fase-applica', 'aria-live': 'polite' }, 'Preparo le modifiche...');
  const postoNota = el('div', { class: 'posto-nota' });
  const postoFerma = el('div', { class: 'posto-ferma' });
  const statoFerma = el('p', { class: 'stato-ferma', 'aria-live': 'polite' });
  const nodo = el('div', { class: 'pannello-applica' },
    attesa(titolo, { frasi }), fase, postoNota, postoFerma, statoFerma);

  // Ferma compare solo dopo il primo avanzamento valido: prima il motore non ha ancora il segnale da togliere
  // (UAC aperto, misura in corso) e premerlo non fermerebbe niente. Resta acceso anche mentre l'app e' occupata.
  let bottoneFerma = null;
  async function ferma() {
    bottoneFerma.disabled = true;
    statoFerma.textContent = ATTESA_FERMA;
    try {
      await fermaApplica();
    } catch (e) {
      statoFerma.textContent = e?.message ?? String(e);
      bottoneFerma.disabled = false;
    }
  }

  let ultima = 0;
  let mostrata = 0;
  let chiuso = false;
  function applica(a, numero) {
    // Una risposta arrivata dopo una piu' recente non torna indietro.
    if (chiuso || numero < mostrata) return;
    const testo = testoFase(a);
    if (testo == null) return;
    mostrata = numero;
    fase.textContent = testo;
    const nota = testoDisinstalla(a);
    postoNota.replaceChildren(...(nota ? [el('p', { class: 'nota-disinstalla' }, nota)] : []));
    if (!bottoneFerma) {
      bottoneFerma = el('button', { type: 'button', class: 'secondario', 'data-sempre-attivo': true, onclick: ferma }, 'Ferma');
      postoFerma.append(bottoneFerma);
    }
  }

  let visto = false;
  let giri = 0;
  const timer = setInterval(() => {
    if (nodo.isConnected) visto = true;
    else if (visto || giri > 5) {
      chiudi();
      return;
    }
    giri += 1;
    ultima += 1;
    const numero = ultima;
    avanzamentoApplica().then((a) => applica(a, numero), () => {});
  }, ogniMs);

  function chiudi() {
    chiuso = true;
    clearInterval(timer);
  }

  return { nodo, chiudi };
}
