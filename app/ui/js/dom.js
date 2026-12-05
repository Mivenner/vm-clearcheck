// Costruzione sicura del DOM: il testo resta sempre testo, mai markup.

export function el(tag, attrs = {}, ...figli) {
  const nodo = document.createElement(tag);
  for (const [chiave, valore] of Object.entries(attrs ?? {})) {
    if (chiave.startsWith('on')) {
      if (typeof valore !== 'function') {
        throw new TypeError(`L'attributo ${chiave} richiede una funzione`);
      }
      nodo.addEventListener(chiave.slice(2).toLowerCase(), valore);
    } else if (valore !== false && valore != null) {
      nodo.setAttribute(chiave, valore === true ? '' : String(valore));
    }
  }
  for (const figlio of figli.flat()) {
    if (figlio == null || figlio === false) continue;
    nodo.append(typeof figlio === 'string' || typeof figlio === 'number'
      ? document.createTextNode(String(figlio))
      : figlio);
  }
  return nodo;
}

export function mostra(nodo) {
  const schermo = document.getElementById('schermo');
  schermo.replaceChildren(nodo);
  return schermo;
}
