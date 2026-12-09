// Formattazione per numeri, durate e date (le etichette di livello vengono da lingua.js).
import { t } from './lingua.js';

const UNITA = ['B', 'KB', 'MB', 'GB'];

export function byte(n) {
  if (typeof n !== 'number' || !Number.isFinite(n) || n < 0) return '-';
  let valore = n;
  let i = 0;
  while (valore >= 1024 && i < UNITA.length - 1) {
    valore /= 1024;
    i++;
  }
  if (i === 0) return `${Math.round(valore)} B`;
  const testo = valore.toFixed(1).replace(/\.0$/, '').replace('.', ',');
  return `${testo} ${UNITA[i]}`;
}

const due = (n) => String(n).padStart(2, '0');

export function durata(ms) {
  if (typeof ms !== 'number' || !Number.isFinite(ms) || ms < 0) return '-';
  const secondi = Math.round(ms / 1000);
  if (secondi < 60) return `${secondi} s`;
  return `${Math.floor(secondi / 60)} min ${due(secondi % 60)} s`;
}

export function data(iso) {
  const d = new Date(iso);
  if (iso == null || Number.isNaN(d.getTime())) return '-';
  return `${due(d.getDate())}/${due(d.getMonth() + 1)}/${d.getFullYear()} ${due(d.getHours())}:${due(d.getMinutes())}`;
}

// `AAAA-MM-GG` diventa `GG/MM/AAAA`; un testo diverso resta com'e' (come `data_italiana`
// in Rust, per i motivi di licenza a codici).
export function dataItaliana(iso) {
  const testo = iso == null ? '' : String(iso);
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(testo);
  return m ? `${m[3]}/${m[2]}/${m[1]}` : testo;
}

// Solo la data di un testo ISO (es. la scadenza della licenza), senza passare dal fuso orario.
export function giorno(iso) {
  if (iso == null || iso === '') return '-';
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(iso));
  return m ? `${m[3]}/${m[2]}/${m[1]}` : String(iso);
}

// Livello della licenza: 'gratis', 'casa' o 'tecnico' (deciso in Rust). Senza stato si e' Gratis.
export const livello = (stato) => stato?.livello ?? 'gratis';
const ORDINE = ['gratis', 'casa', 'tecnico'];
export const almeno = (stato, minimo) => ORDINE.indexOf(livello(stato)) >= ORDINE.indexOf(minimo);
// La home: Gratis ha il percorso guidato, Casa e Tecnico le tessere (il passo si chiama sempre 'tecnico').
export const passoHome = (stato) => (almeno(stato, 'casa') ? 'tecnico' : 'benvenuto');
export const titoloHome = (stato) => t(livello(stato) === 'casa' ? 'home.strumenti' : 'home.tecnico');
