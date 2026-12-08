// Avvio dell'interfaccia: stato dell'app (modalita' e licenza), badge della modalita', menu e prima schermata.
import { statoApp } from './api.js';
import { el } from './dom.js';
import { creaFlusso } from './flusso.js';
import { giorno, livello, passoHome, titoloHome } from './formato.js';
import { vaiA, registraDopoApertura } from './schermate-cliente.js';
import './storico.js';
import './schermate-tecnico.js';
import './sblocca.js';
import './confronto.js';

const STATO_PREDEFINITO = { livello: 'gratis', modalita: 'cliente', tecnico: null, intestatario: null, negozio: false, motivo_licenza: null };
// Il motivo che Rust da' quando non c'e' nessuna licenza: non e' un problema, quindi niente avviso.
const NESSUNA_LICENZA = 'Nessuna licenza tecnico trovata.';

function testoBadge(stato) {
  const i = stato?.intestatario ?? stato?.tecnico;
  const nome = i?.nome ?? '';
  if (livello(stato) === 'tecnico') return `Tecnico: ${nome} (fino al ${giorno(i?.scadenza)})`;
  return livello(stato) === 'casa' ? `Casa: ${nome}` : 'Gratis';
}
const pulsante = (testo, onclick, attrs = {}) => el('button', { type: 'button', class: 'secondario piccolo', onclick, ...attrs }, testo);

// A quale voce di menu appartiene un passo.
const PASSI_PERCORSO = ['benvenuto', 'misura', 'colloquio', 'piano', 'applico', 'prima-dopo', 'report'];
function sezioneDi(passo) {
  if (passo === 'tecnico' || passo?.startsWith('tecnico-')) return 'home';
  if (PASSI_PERCORSO.includes(passo)) return 'percorso';
  return passo === 'storico' ? 'storico' : null;
}
// Segna con aria-current="page" la sola voce di menu della sezione aperta.
registraDopoApertura((ctx, passo) => {
  const sezione = sezioneDi(passo);
  for (const b of document.querySelectorAll('#menu button[data-sezione]')) {
    if (b.dataset.sezione === sezione) b.setAttribute('aria-current', 'page');
    else b.removeAttribute('aria-current');
  }
});

export function avviso(testo) {
  const nodo = document.getElementById('avviso-licenza');
  if (!nodo) return;
  nodo.replaceChildren(...(testo ? [testo] : []));
  nodo.hidden = !testo;
}

// Badge in alto (Gratis, Casa o Tecnico con nome e scadenza), "Sblocca di piu'..." e menu.
export function disegnaBarra(ctx) {
  const stato = ctx.stato;
  const lv = livello(stato);
  const badge = document.getElementById('modalita');
  if (badge) {
    badge.textContent = testoBadge(stato);
    badge.dataset.livello = lv;
  }
  document.getElementById('licenza')?.replaceChildren(
    ...(lv === 'tecnico' ? [] : [pulsante("Sblocca di piu'...", () => vaiA(ctx, 'sblocca'))]));
  document.getElementById('menu')?.replaceChildren(...(lv !== 'gratis'
    ? [
      pulsante(titoloHome(stato), () => vaiA(ctx, 'tecnico'), { 'data-sezione': 'home' }),
      pulsante('Percorso guidato', () => { ctx.dati = {}; vaiA(ctx, 'benvenuto'); }, { 'data-sezione': 'percorso' }),
      pulsante('Storico', () => vaiA(ctx, 'storico'), { 'data-sezione': 'storico' }),
    ]
    : [pulsante('Storico', () => vaiA(ctx, 'storico'), { 'data-sezione': 'storico' })]));
  // Una licenza scaduta o non valida (es. accanto all'exe) si segnala; la sua assenza no.
  // Vale anche con il ripiego su Casa: il motivo dice perche' Tecnico e' bloccata.
  const motivo = stato?.motivo_licenza;
  avviso(motivo && motivo !== NESSUNA_LICENZA ? motivo : null);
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
  vaiA(ctx, stato?.confronto ? 'confronto' : passoHome(stato));
  return ctx;
}

// Parte da sola solo nella pagina dell'app (index.html), non quando un test importa il modulo.
if (document.getElementById('schermo')?.dataset.avvio === 'auto') avvia();
