// Mentre il motore applica le modifiche: la fase in corso letta ogni secondo (Rust legge il file di avanzamento
// del motore), il pulsante Ferma e l'avviso quando si apre la finestra di rimozione di un programma.
// Un avanzamento che manca, rotto o rifiutato non cambia niente sullo schermo: resta l'ultimo testo buono.
import { el } from './dom.js';
import { attesa } from './attesa.js';
import { avanzamentoApplica, fermaApplica } from './api.js';
import { t } from './lingua.js';

const intero = (n) => Number.isInteger(n) && n >= 0;

// La fase in parole; null se l'avanzamento non e' valido.
export function testoFase(a) {
  if (!a || typeof a !== 'object') return null;
  if (a.fase === 'ripristino') return t('avanzamento.ripristino');
  if (a.fase !== 'modifica' || !intero(a.indice) || !intero(a.totale) || typeof a.titolo !== 'string') return null;
  if (a.indice < 1 || a.indice > a.totale) return null;
  return t('avanzamento.modifica', { indice: a.indice, totale: a.totale, titolo: a.titolo });
}

const PREFISSO = 'Disinstalla ';

// L'avviso per la finestra di rimozione; null se la modifica in corso non e' una disinstallazione.
// Il programma e' `a.nome` (il titolo e' tradotto, il nome no); gli avanzamenti dei
// motori vecchi non hanno `nome` e si ricava dal titolo col prefisso italiano (legacy).
export function testoDisinstalla(a) {
  if (!a || typeof a !== 'object' || a.tipo !== 'disinstalla') return null;
  if (typeof a.nome === 'string' && a.nome) return t('avanzamento.disinstalla', { programma: a.nome });
  if (typeof a.titolo !== 'string') return null;
  const programma = a.titolo.startsWith(PREFISSO) && a.titolo.length > PREFISSO.length
    ? a.titolo.slice(PREFISSO.length)
    : a.titolo;
  return t('avanzamento.disinstalla', { programma });
}

const ATTESA_FERMA = () => t('avanzamento.attesaFerma');
const GIA_FINITE = () => t('avanzamento.giaFinite');
// false a lavoro ancora in corso: il motore non ha il segnale da togliere (niente da cancellare).
const NON_POSSO = () => t('avanzamento.nonPosso');
// Ferma rifiutato da Rust (per esempio accesso negato): niente errore grezzo sullo schermo.
const NON_RIESCO = () => t('avanzamento.nonRiesco');
const MISURA_DOPO = () => t('avanzamento.misuraDopo');
// Se il pannello non arriva mai sullo schermo, dopo questi giri smette comunque di leggere (come attesa.js).
const GIRI_SENZA_SCHERMO = 5;

// L'attesa dell'applicazione con la fase, Ferma e l'avviso di rimozione. chiudi() smette di leggere; la lettura
// si ferma da sola anche quando il pannello sparisce dallo schermo (come in attesa.js). finito(testo) dice che il
// motore ha finito: smette di leggere, toglie Ferma e l'avviso e mette il testo al posto della fase. fermato() dice
// se Ferma e' stato premuto (anche se poi il segnale non e' arrivato): chi chiama non fa partire altro.
export function pannelloApplica({ titolo = null, frasi, ogniMs = 1000 } = {}) {
  titolo ??= t('avanzamento.titolo');
  const fase = el('p', { class: 'fase-applica', 'aria-live': 'polite' }, t('avanzamento.preparo'));
  const postoNota = el('div', { class: 'posto-nota' });
  const postoFerma = el('div', { class: 'posto-ferma' });
  const statoFerma = el('p', { class: 'stato-ferma', 'aria-live': 'polite' });
  const nodo = el('div', { class: 'pannello-applica' },
    attesa(titolo, { frasi }), fase, postoNota, postoFerma, statoFerma);

  // Ferma compare solo dopo il primo avanzamento valido: prima il motore non ha ancora il segnale da togliere
  // (UAC aperto, misura in corso) e premerlo non fermerebbe niente. Resta acceso anche mentre l'app e' occupata.
  let bottoneFerma = null;
  let premuto = false;
  async function ferma() {
    premuto = true;
    bottoneFerma.disabled = true;
    statoFerma.textContent = ATTESA_FERMA();
    try {
      const fermato = await fermaApplica();
      // false: se il pannello ha gia' finito il motore ha chiuso da solo, altrimenti non c'era niente da togliere.
      if (fermato === false) statoFerma.textContent = chiuso ? GIA_FINITE() : NON_POSSO();
    } catch {
      if (chiuso) return;
      statoFerma.textContent = NON_RIESCO();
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
      bottoneFerma = el('button', { type: 'button', class: 'secondario', 'data-sempre-attivo': true, onclick: ferma }, t('avanzamento.ferma'));
      postoFerma.append(bottoneFerma);
    }
  }

  let visto = false;
  let giri = 0;
  const timer = setInterval(() => {
    if (nodo.isConnected) visto = true;
    else if (visto || giri > GIRI_SENZA_SCHERMO) {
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

  function finito(testo = null) {
    testo ??= MISURA_DOPO();
    chiudi();
    postoFerma.replaceChildren();
    postoNota.replaceChildren();
    statoFerma.textContent = '';
    fase.textContent = testo;
  }

  return { nodo, chiudi, finito, fermato: () => premuto };
}
