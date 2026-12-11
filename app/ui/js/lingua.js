// Lingua dell'interfaccia: i testi stanno in lingue/<codice>.json, qui si sceglie la lingua e si traducono le chiavi.
// La lingua si rileva da quella di Windows (navigator.language): italiano -> it, inglese -> en, ogni altra
// lingua -> en (l'inglese e' il ripiego internazionale). Si puo' forzare dal selettore in fondo alla pagina e
// la scelta manuale vince sempre, salvata in localStorage. Una chiave mancante ripiega sull'italiano, poi
// sulla chiave stessa: mai una schermata vuota.
// I dizionari sono moduli JS generati dai JSON (lingue/<codice>.js): gli import di file
// JSON con assertion di tipo non sono supportati da WebView2 piu' datati e farebbero
// fallire l'intero grafo di moduli, lasciando l'interfaccia vuota. Un test verifica che i
// moduli JS coincidano con i JSON sorgente.
import it from '../lingue/it.js';
import en from '../lingue/en.js';

const DIZIONARI = { it, en };
export const LINGUA_PREDEFINITA = 'it';
// Le lingue mostrate dal selettore: disponibile false = voce disabilitata ("in arrivo").
export const LINGUE = [
  { codice: 'it', nome: 'Italiano', disponibile: true },
  { codice: 'en', nome: 'English', disponibile: true },
];
const CHIAVE_SALVATAGGIO = 'vm-clearcheck-lingua';

function rileva() {
  try {
    const salvata = localStorage.getItem(CHIAVE_SALVATAGGIO);
    if (salvata && DIZIONARI[salvata]) return salvata;
  } catch { /* localStorage puo' mancare: si va con la lingua del sistema */ }
  const sistema = String(navigator.language ?? '').slice(0, 2).toLowerCase();
  if (sistema === 'it') return 'it';
  return 'en';
}

let attiva = rileva();

export const linguaCorrente = () => attiva;
// Per numeri e ordinamenti: la locale BCP 47 della lingua attiva.
export const locale = () => (attiva === 'it' ? 'it-IT' : 'en-US');

// Cambia lingua e la ricorda. False se la lingua non ha un file: resta quella di prima.
export function impostaLingua(codice) {
  if (!DIZIONARI[codice]) return false;
  attiva = codice;
  try {
    localStorage.setItem(CHIAVE_SALVATAGGIO, codice);
  } catch { /* senza salvataggio la scelta vale per questa apertura */ }
  if (typeof document !== 'undefined') document.documentElement.lang = codice;
  return true;
}

// Il testo di una chiave: sostituisce {nome} con i valori e sceglie uno/altro quando la voce e' un plurale
// ({ uno: '...', altro: '...' } con valori.n). Chiave assente: prima l'italiano, poi la chiave stessa.
export function t(chiave, valori = {}) {
  const voce = DIZIONARI[attiva]?.[chiave] ?? DIZIONARI[LINGUA_PREDEFINITA][chiave];
  if (voce == null) return chiave;
  const testo = typeof voce === 'string'
    ? voce
    : (valori.n === 1 ? voce.uno : voce.altro) ?? voce.altro ?? chiave;
  return testo.replace(/\{(\w+)\}/g, (_, nome) => (valori[nome] == null ? '' : String(valori[nome])));
}

// Applica i testi statici dell'HTML: data-t="chiave" per il testo, data-t-attr="aria-label:chiave;title:chiave2"
// per gli attributi.
export function applicaTesti(radice = document) {
  for (const nodo of radice.querySelectorAll('[data-t]')) nodo.textContent = t(nodo.dataset.t);
  for (const nodo of radice.querySelectorAll('[data-t-attr]')) {
    for (const parte of nodo.dataset.tAttr.split(';')) {
      const [attr, chiave] = parte.split(':').map((s) => s?.trim());
      if (attr && chiave) nodo.setAttribute(attr, t(chiave));
    }
  }
}

// Le chiavi di una lingua (per il test di parita').
export const chiaviLingua = (codice) => Object.keys(DIZIONARI[codice] ?? {});
