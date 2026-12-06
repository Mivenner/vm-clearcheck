// Avvio dell'interfaccia: stato dell'app (modalita' e licenza), badge della modalita', menu e prima schermata.
import { statoApp, importaLicenza, scegliFile } from './api.js';
import { el } from './dom.js';
import { creaFlusso } from './flusso.js';
import { mentreOccupato } from './occupato.js';
import { giorno } from './formato.js';
import { vaiA } from './schermate-cliente.js';
import './storico.js';
import './schermate-tecnico.js';
import './confronto.js';

const STATO_PREDEFINITO = { modalita: 'cliente', tecnico: null, motivo_licenza: null };
// Il motivo che Rust da' quando non c'e' nessuna licenza: non e' un problema, quindi niente avviso.
const NESSUNA_LICENZA = 'Nessuna licenza tecnico trovata.';

const tecnico = (stato) => (stato?.modalita === 'tecnico' && stato.tecnico) || null;
const casa = (stato) => (tecnico(stato) ? 'tecnico' : 'benvenuto');
const pulsante = (testo, onclick) => el('button', { type: 'button', class: 'secondario piccolo', onclick }, testo);

function avviso(testo) {
  const nodo = document.getElementById('avviso-licenza');
  if (!nodo) return;
  nodo.replaceChildren(...(testo ? [testo] : []));
  nodo.hidden = !testo;
}

// Scelta del file e importazione (con l'UAC) sono un'operazione sola: mentre e' in corso ogni bottone e' spento,
// cosi' un doppio clic non apre due scelte ne' due richieste di permesso.
async function sblocca(ctx) {
  try {
    const stato = await mentreOccupato((async () => {
      const percorso = await scegliFile({ filters: [{ name: 'Licenza', extensions: ['lic'] }] });
      return percorso ? importaLicenza(percorso) : null;
    })());
    if (!stato) return;
    ctx.stato = stato;
  } catch (e) {
    avviso(e.message);
    return;
  }
  disegnaBarra(ctx);
  if (tecnico(ctx.stato)) vaiA(ctx, 'tecnico');
  else avviso(ctx.stato?.motivo_licenza || 'Licenza non valida.');
}

// Badge in alto (Cliente o Tecnico con nome e scadenza), sblocco della licenza e menu.
export function disegnaBarra(ctx) {
  const stato = ctx.stato;
  const t = tecnico(stato);
  const badge = document.getElementById('modalita');
  if (badge) badge.textContent = t ? `Tecnico: ${t.nome} (fino al ${giorno(t.scadenza)})` : 'Cliente';
  document.getElementById('licenza')?.replaceChildren(
    ...(t ? [] : [pulsante("Sblocca modalita' Tecnico...", () => sblocca(ctx))]));
  document.getElementById('menu')?.replaceChildren(...(t
    ? [
      pulsante('Home tecnico', () => vaiA(ctx, 'tecnico')),
      pulsante('Percorso guidato', () => { ctx.dati = {}; vaiA(ctx, 'benvenuto'); }),
      pulsante('Storico', () => vaiA(ctx, 'storico')),
    ]
    : [pulsante('Storico', () => vaiA(ctx, 'storico'))]));
  // Una licenza scaduta o non valida (es. accanto all'exe) si segnala; la sua assenza no.
  const motivo = stato?.motivo_licenza;
  avviso(!t && motivo && motivo !== NESSUNA_LICENZA ? motivo : null);
}

export async function avvia() {
  let stato;
  try {
    stato = await statoApp();
  } catch (e) {
    // Senza stato si resta in modalita' Cliente: e' quella predefinita.
    stato = { ...STATO_PREDEFINITO, motivo_licenza: e.message };
  }
  const ctx = { flusso: creaFlusso(), stato, dati: {} };
  disegnaBarra(ctx);
  // Riaperta dopo il riavvio (--confronto <id>, deciso in Rust): prima il confronto prima/dopo.
  vaiA(ctx, stato?.confronto ? 'confronto' : casa(stato));
  return ctx;
}

// Parte da sola solo nella pagina dell'app (index.html), non quando un test importa il modulo.
if (document.getElementById('schermo')?.dataset.avvio === 'auto') avvia();
