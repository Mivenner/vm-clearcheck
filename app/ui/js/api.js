// Ponte verso i comandi Rust. Ogni rifiuto di invoke (stringa italiana) diventa un Error.
// Un errore con codice arriva come `codice::testo`: l'Error porta il codice in `codice`
// e il solo testo come messaggio, cosi' le schermate riconoscono l'errore in ogni lingua.
import { t, linguaCorrente } from './lingua.js';

function tauri() {
  const globale = window.__TAURI__;
  if (!globale) throw new Error(t('errori.tauriNonDisponibile'));
  return globale;
}

const CON_CODICE = /^([a-z_]+)::([\s\S]*)$/;

// L'errore da un rifiuto di invoke: Error con `codice` se il testo lo porta davanti.
function erroreDa(e) {
  const testo = e instanceof Error ? e.message : (typeof e === 'string' ? e : String(e?.message ?? e));
  const m = CON_CODICE.exec(testo);
  if (!m) return e instanceof Error ? e : new Error(testo);
  const errore = new Error(m[2]);
  errore.codice = m[1];
  return errore;
}

async function esegui(operazione) {
  try {
    return await operazione(tauri());
  } catch (e) {
    throw erroreDa(e);
  }
}

const chiama = (comando, args = {}) => esegui((t) => t.core.invoke(comando, args));

export const statoApp = () => chiama('stato_app');
export const ricaricaLicenza = () => chiama('ricarica_licenza');
// Restituisce sempre la busta: se ok e' false, decide la schermata cosa mostrare.
// La lingua attiva viaggia con ogni richiesta: i testi del motore la seguono.
export const motore = (richiesta) => chiama('motore', { richiesta: { ...richiesta, lingua: linguaCorrente() } });
export const importaLicenza = (percorso) => chiama('importa_licenza', { percorso });
export const apriPercorso = (percorso) => chiama('apri_percorso', { percorso });
// Solo un id da una lista fissa (rescuezilla, rufus, etcher): l'indirizzo lo sceglie Rust.
export const apriLink = (id) => chiama('apri_link', { id });
// Mentre il motore applica: a che punto e' (null se non c'e' ancora niente da dire) e Ferma tra una modifica e
// l'altra (false se non c'e' niente da fermare).
export const avanzamentoApplica = () => chiama('avanzamento_applica');
export const fermaApplica = () => chiama('ferma_applica');
export const salvaCopia = (origine, destinazione) => chiama('salva_copia', { origine, destinazione });

export const scegliFile = (opzioni = {}) => esegui((t) => t.dialog.open(opzioni));
export const scegliDestinazione = (opzioni = {}) => esegui((t) => t.dialog.save(opzioni));
// Aggiornamenti: solo su clic del tecnico. Rust li rifiuta se non sono disponibili in questa versione.
export const cercaAggiornamento = () => chiama('cerca_aggiornamento');
export const installaAggiornamento = () => chiama('installa_aggiornamento');

// Progresso reale della misura: il motore emette un evento per area appena
// la chiude (sistema/dischi/avvio/rete), Rust lo gira qui. Restituisce una
// funzione per smettere di ascoltare; senza Tauri/eventi non fa niente e
// la schermata chiude le aree alla risposta finale come prima.
export async function ascoltaProgressoMisura(suProgresso) {
  try {
    const globale = window.__TAURI__;
    if (!globale?.event?.listen) return () => {};
    const smetti = await globale.event.listen('progresso-misura', (evento) => {
      try { suProgresso(evento?.payload ?? {}); } catch { /* un evento storto non ferma la misura */ }
    });
    return typeof smetti === 'function' ? smetti : () => {};
  } catch {
    return () => {};
  }
}
