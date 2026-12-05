// Ponte verso i comandi Rust. Ogni rifiuto di invoke (stringa italiana) diventa un Error.

function tauri() {
  const t = window.__TAURI__;
  if (!t) throw new Error("Interfaccia Tauri non disponibile: avvia l'applicazione VM ClearCheck.");
  return t;
}

async function chiama(comando, args = {}) {
  try {
    return await tauri().core.invoke(comando, args);
  } catch (e) {
    throw e instanceof Error ? e : new Error(typeof e === 'string' ? e : String(e?.message ?? e));
  }
}

export const statoApp = () => chiama('stato_app');
export const ricaricaLicenza = () => chiama('ricarica_licenza');
// Restituisce sempre la busta: se ok e' false, decide la schermata cosa mostrare.
export const motore = (richiesta) => chiama('motore', { richiesta });
export const importaLicenza = (percorso) => chiama('importa_licenza', { percorso });
export const apriPercorso = (percorso) => chiama('apri_percorso', { percorso });
export const salvaCopia = (origine, destinazione) => chiama('salva_copia', { origine, destinazione });

export const scegliFile = (opzioni = {}) => tauri().dialog.open(opzioni);
export const scegliDestinazione = (opzioni = {}) => tauri().dialog.save(opzioni);
