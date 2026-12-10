// Costruzione sicura del DOM: il testo resta sempre testo, mai markup.
import { t } from './lingua.js';

const TAG_VIETATI = new Set(['script', 'iframe', 'object', 'embed']);
const ATTR_VIETATI = new Set(['style', 'srcdoc', 'formaction']);
const NOME_ATTR = /^[a-z][a-z0-9-]*$/i;

function urlSicuro(valore) {
  // Toglie spazi e caratteri di controllo che i browser ignorano prima dello schema.
  // E le barre rovesce valgono come barre: `\\host` e `/\host` sono indirizzi di rete come `//host`.
  const v = String(valore).replace(/[\u0000-\u0020]/g, '').replace(/\\/g, '/');
  if (/^data:image\//i.test(v)) return true;
  return !/^[a-z][a-z0-9+.-]*:/i.test(v) && !v.startsWith('//');
}

// Elementi SVG che possono riscrivere attributi (animazioni) o ospitare HTML: mai.
const TAG_VIETATI_SVG = new Set([...TAG_VIETATI, 'foreignobject', 'animate', 'set', 'animatemotion', 'animatetransform']);
const SVG_NS = 'http://www.w3.org/2000/svg';

function imposta(nodo, attrs) {
  for (const [chiave, valore] of Object.entries(attrs ?? {})) {
    const k = chiave.toLowerCase();
    if (!NOME_ATTR.test(chiave) || ATTR_VIETATI.has(k)) {
      throw new Error(t('errori.dom.attributoNonConsentito', { chiave }));
    }
    if (k.startsWith('on')) {
      if (typeof valore !== 'function') {
        throw new TypeError(t('errori.dom.attributoFunzione', { chiave }));
      }
      nodo.addEventListener(k.slice(2), valore);
    } else if (valore !== false && valore != null) {
      if ((k === 'href' || k === 'src') && !urlSicuro(valore)) {
        throw new Error(t('errori.dom.indirizzoNonConsentito', { chiave }));
      }
      nodo.setAttribute(chiave, valore === true ? '' : String(valore));
    }
  }
}

function aggiungi(nodo, figli) {
  for (const figlio of figli.flat()) {
    if (figlio == null || figlio === false) continue;
    nodo.append(typeof figlio === 'string' || typeof figlio === 'number'
      ? document.createTextNode(String(figlio))
      : figlio);
  }
}

export function el(tag, attrs = {}, ...figli) {
  if (TAG_VIETATI.has(String(tag).toLowerCase())) {
    throw new Error(t('errori.dom.elementoNonConsentito', { tag }));
  }
  const nodo = document.createElement(tag);
  imposta(nodo, attrs);
  aggiungi(nodo, figli);
  // Mentre il motore modifica il PC (occupato.js) i bottoni nuovi nascono spenti e si riaccendono alla fine;
  // tranne quelli con data-sempre-attivo (Ferma), che servono proprio mentre il motore lavora.
  if (nodo.localName === 'button' && !nodo.disabled && !nodo.hasAttribute('data-sempre-attivo')
    && document.body?.hasAttribute('data-occupato')) {
    nodo.disabled = true;
    nodo.setAttribute('data-spento-occupato', '');
  }
  return nodo;
}

// Come el(), ma nel namespace SVG (grafici e barre): stesse regole, il testo resta testo.
export function svg(tag, attrs = {}, ...figli) {
  if (TAG_VIETATI_SVG.has(String(tag).toLowerCase())) {
    throw new Error(t('errori.dom.elementoNonConsentito', { tag }));
  }
  const nodo = document.createElementNS(SVG_NS, tag);
  imposta(nodo, attrs);
  aggiungi(nodo, figli);
  return nodo;
}

export function mostra(nodo) {
  const schermo = document.getElementById('schermo');
  schermo.replaceChildren(nodo);
  return schermo;
}
