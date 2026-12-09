// Ponte verso i comandi Rust. Ogni rifiuto di invoke (stringa italiana) diventa un Error.
import { t } from './lingua.js';

function tauri() {
  const globale = window.__TAURI__;
  if (!globale) throw new Error(t('errori.tauriNonDisponibile'));
  return globale;
}

async function esegui(operazione) {
  try {
    return await operazione(tauri());
  } catch (e) {
    throw e instanceof Error ? e : new Error(typeof e === 'string' ? e : String(e?.message ?? e));
  }
}

const chiama = (comando, args = {}) => esegui((t) => t.core.invoke(comando, args));

export const statoApp = () => chiama('stato_app');
export const ricaricaLicenza = () => chiama('ricarica_licenza');
// Restituisce sempre la busta: se ok e' false, decide la schermata cosa mostrare.
export const motore = (richiesta) => chiama('motore', { richiesta });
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
