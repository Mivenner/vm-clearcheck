// Tabella ordinabile: un clic su un'intestazione ordina in modo crescente, il secondo in modo decrescente.
// colonne: [{ titolo, campo, testo? }]. campo e' il nome della proprieta' o una funzione (riga) => valore;
// testo(valore, riga) da' il contenuto della cella (testo o nodo), altrimenti il valore come testo.
// I numeri si ordinano come numeri, il resto con localeCompare in italiano; i valori vuoti restano in fondo.
import { el } from './dom.js';
import { t, locale } from './lingua.js';

const vuoto = (v) => v == null || v === '';

function valoreDi(colonna, riga) {
  return typeof colonna.campo === 'function' ? colonna.campo(riga) : riga?.[colonna.campo];
}

function confronta(a, b) {
  if (typeof a === 'number' && typeof b === 'number') return a - b;
  return String(a).localeCompare(String(b), locale());
}

function cella(colonna, riga) {
  const v = valoreDi(colonna, riga);
  if (colonna.testo) return colonna.testo(v, riga);
  return vuoto(v) ? '-' : String(v);
}

export function tabella(colonne, righe) {
  const elenco = Array.isArray(righe) ? [...righe] : [];
  const corpo = el('tbody', {});
  const intestazioni = [];
  let attiva = -1;
  let crescente = true;

  function disegna() {
    let ordinate = elenco;
    if (attiva >= 0) {
      const c = colonne[attiva];
      const segno = crescente ? 1 : -1;
      ordinate = [...elenco].sort((x, y) => {
        const a = valoreDi(c, x);
        const b = valoreDi(c, y);
        if (vuoto(a) || vuoto(b)) return Number(vuoto(a)) - Number(vuoto(b));
        return segno * confronta(a, b);
      });
    }
    corpo.replaceChildren(...(ordinate.length
      // Il contenuto sta in un blocco con larghezza minima e massima: nessuna colonna si prende tutto lo spazio
      // e le parole brevi non si spezzano lettera per lettera.
      ? ordinate.map((r) => el('tr', {}, colonne.map((c) => el('td', {}, el('div', { class: 'cella' }, cella(c, r))))))
      : [el('tr', {}, el('td', { colspan: colonne.length }, t('tabella.nessunElemento')))]));
    intestazioni.forEach((th, i) => {
      th.setAttribute('aria-sort', i !== attiva ? 'none' : (crescente ? 'ascending' : 'descending'));
    });
  }

  function ordina(i) {
    crescente = i === attiva ? !crescente : true;
    attiva = i;
    disegna();
  }

  colonne.forEach((c, i) => {
    intestazioni.push(el('th', { scope: 'col' },
      el('button', { type: 'button', class: 'ordina', onclick: () => ordina(i) }, c.titolo)));
  });
  disegna();
  return el('div', { class: 'tabella-contenitore' },
    el('table', { class: 'tabella' }, el('thead', {}, el('tr', {}, intestazioni)), corpo));
}
