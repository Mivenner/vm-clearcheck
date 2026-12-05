// Passi del percorso Cliente e navigazione. 'storico' e' fuori sequenza.

export const PASSI = ['benvenuto', 'misura', 'colloquio', 'piano', 'applico', 'prima-dopo', 'report'];
const PRIMO_BLOCCATO = PASSI.indexOf('applico');

export function creaFlusso() {
  const stato = { passo: PASSI[0], ritorno: null };

  function vai(passo) {
    if (passo !== 'storico' && !PASSI.includes(passo)) {
      throw new Error(`Passo sconosciuto: ${passo}`);
    }
    if (passo === 'storico' && stato.passo !== 'storico') stato.ritorno = stato.passo;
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
    const i = PASSI.indexOf(stato.passo);
    if (i > 0 && i < PRIMO_BLOCCATO) stato.passo = PASSI[i - 1];
  }

  return { stato, vai, avanti, indietro };
}
