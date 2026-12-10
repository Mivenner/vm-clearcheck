import { t } from './lingua.js';

// Passi del percorso Cliente e navigazione. 'storico', 'confronto' (dopo il riavvio), 'sblocca' e le schermate Tecnico
// ('tecnico', 'tecnico-<modulo>') sono fuori sequenza.

export const PASSI = ['benvenuto', 'misura', 'colloquio', 'piano', 'applico', 'prima-dopo', 'report'];
const PRIMO_BLOCCATO = PASSI.indexOf('applico');
const TECNICO = /^tecnico(-[a-z]+)?$/;
const FUORI_SEQUENZA = ['storico', 'confronto', 'sblocca'];
// Dallo storico non si torna mai su un passo che applica (ridisegnarlo rifarebbe partire l'applicazione):
// si torna al risultato.
const RITORNO = { applico: 'prima-dopo', 'tecnico-applico': 'tecnico' };

export function creaFlusso() {
  const stato = { passo: PASSI[0], ritorno: null };

  function vai(passo) {
    if (!FUORI_SEQUENZA.includes(passo) && !PASSI.includes(passo) && !TECNICO.test(passo)) {
      throw new Error(t('errori.passoSconosciuto', { passo }));
    }
    if (passo === 'storico' && stato.passo !== 'storico') stato.ritorno = RITORNO[stato.passo] ?? stato.passo;
    stato.passo = passo;
  }

  function avanti() {
    const i = PASSI.indexOf(stato.passo);
    if (i >= 0 && i < PASSI.length - 1) stato.passo = PASSI[i + 1];
  }

  function indietro() {
    if (stato.passo === 'storico') {
      stato.passo = stato.ritorno ?? PASSI[0];
      stato.ritorno = null;
      return;
    }
    // Da un modulo Tecnico si torna alla sua home.
    if (TECNICO.test(stato.passo)) {
      stato.passo = 'tecnico';
      return;
    }
    const i = PASSI.indexOf(stato.passo);
    if (i > 0 && i < PRIMO_BLOCCATO) stato.passo = PASSI[i - 1];
  }

  return { stato, vai, avanti, indietro };
}
