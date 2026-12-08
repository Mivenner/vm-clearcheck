// Mentre il motore modifica il PC (applica o ripristina), chiede l'UAC (report, importazione della licenza) o fa un
// controllo lungo della rete (rete, monitora) l'interfaccia aspetta: ogni bottone e' spento, anche quelli delle
// schermate disegnate nel frattempo (el() li crea gia' spenti finche' <body> ha data-occupato). Cosi' nessuna
// navigazione porta a una seconda azione con la prima ancora in corso.
const SEGNO = 'data-spento-occupato';
let inCorso = 0;

export const occupato = () => inCorso > 0;

function aggiorna() {
  const body = document.body;
  if (!body) return;
  if (occupato()) {
    body.setAttribute('data-occupato', '');
    // Ferma (data-sempre-attivo) resta acceso: serve proprio mentre il motore lavora.
    for (const b of document.querySelectorAll('button:not(:disabled):not([data-sempre-attivo])')) {
      b.disabled = true;
      b.setAttribute(SEGNO, '');
    }
  } else {
    body.removeAttribute('data-occupato');
    // Si riaccendono solo i bottoni spenti da qui: quelli spenti per altri motivi restano spenti.
    for (const b of document.querySelectorAll(`[${SEGNO}]`)) {
      b.disabled = false;
      b.removeAttribute(SEGNO);
    }
  }
}

export async function mentreOccupato(promessa) {
  inCorso += 1;
  aggiorna();
  try {
    return await promessa;
  } finally {
    inCorso -= 1;
    aggiorna();
  }
}
