// Avvio dell'interfaccia: stato dell'app (modalita' e licenza), badge della modalita', menu e prima schermata.
import { statoApp } from './api.js';
import { el } from './dom.js';
import { creaFlusso } from './flusso.js';
import { dataItaliana, giorno, livello, passoHome, titoloHome } from './formato.js';
import { vaiA, registraDopoApertura } from './schermate-cliente.js';
import './storico.js';
import './schermate-tecnico.js';
import './sblocca.js';
import './confronto.js';
import { t, applicaTesti, impostaLingua, linguaCorrente, LINGUE } from './lingua.js';

const STATO_PREDEFINITO = { livello: 'gratis', modalita: 'cliente', tecnico: null, intestatario: null, negozio: false, motivo_licenza: null };

// Il testo di un motivo di licenza a codici ({codice, data, dettaglio} da Rust), nella
// lingua attiva; null se non c'e' un motivo. Il codice `nessuna` non e' un problema:
// chi chiama decide se mostrarlo (la barra no, la schermata Sblocca si').
export function testoMotivoLicenza(motivo) {
  if (!motivo || typeof motivo !== 'object') return null;
  const data = dataItaliana(motivo.data);
  switch (motivo.codice) {
    case 'nessuna': return t('licenza.motivo.nessuna');
    case 'scaduta': return t('licenza.motivo.scaduta', { data });
    case 'non_ancora_valida': return t('licenza.motivo.nonAncoraValida', { data });
    case 'tecnico_scaduta_casa_attiva': return t('licenza.motivo.tecnicoScadutaCasa', { data });
    case 'tecnico_non_valida_casa_attiva': return t('licenza.motivo.tecnicoNonValidaCasa');
    case 'firma': return t('licenza.motivo.firma');
    case 'formato':
      return motivo.dettaglio
        ? t('licenza.motivo.formato', { dettaglio: motivo.dettaglio })
        : t('sblocca.licenzaNonValida');
    case 'chiave_mancante': return t('licenza.motivo.chiaveMancante');
    case 'troppo_grande': return t('licenza.motivo.troppoGrande');
    // Lo stato dell'app non si e' potuto leggere (vedi avvia): il dettaglio e' l'errore.
    case 'errore_stato': return motivo.dettaglio || t('sblocca.licenzaNonValida');
    default: return t('sblocca.licenzaNonValida');
  }
}

function testoBadge(stato) {
  const i = stato?.intestatario ?? stato?.tecnico;
  const nome = i?.nome ?? '';
  if (livello(stato) === 'tecnico') return t('badge.tecnico', { nome, data: giorno(i?.scadenza) });
  return livello(stato) === 'casa' ? t('badge.casa', { nome }) : t('badge.gratis');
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
    ...(lv === 'tecnico' ? [] : [pulsante(t('barra.sblocca'), () => vaiA(ctx, 'sblocca'))]));
  document.getElementById('menu')?.replaceChildren(...(lv !== 'gratis'
    ? [
      pulsante(titoloHome(stato), () => vaiA(ctx, 'tecnico'), { 'data-sezione': 'home' }),
      pulsante(t('menu.percorso'), () => { ctx.dati = {}; vaiA(ctx, 'benvenuto'); }, { 'data-sezione': 'percorso' }),
      pulsante(t('menu.storico'), () => vaiA(ctx, 'storico'), { 'data-sezione': 'storico' }),
    ]
    : [pulsante(t('menu.storico'), () => vaiA(ctx, 'storico'), { 'data-sezione': 'storico' })]));
  // Una licenza scaduta o non valida (es. accanto all'exe) si segnala; la sua assenza no.
  // Vale anche con il ripiego su Casa: il motivo dice perche' Tecnico e' bloccata.
  const motivo = stato?.motivo_licenza;
  avviso(motivo && motivo.codice !== 'nessuna' ? testoMotivoLicenza(motivo) : null);
}

// Il selettore della lingua nel piede: le lingue senza file (l'inglese, per ora) sono disabilitate.
// Cambiando lingua si ridisegnano barra e schermata aperta, senza riavviare l'app.
function disegnaSelettoreLingua(ctx) {
  const selettore = document.getElementById('lingua');
  if (!selettore) return;
  selettore.replaceChildren(...LINGUE.map((l) => {
    const opzione = el('option', { value: l.codice, disabled: !l.disponibile, selected: l.codice === linguaCorrente() },
      l.disponibile ? l.nome : t('lingua.ingleseInArrivo'));
    return opzione;
  }));
  selettore.onchange = () => {
    if (!impostaLingua(selettore.value)) return;
    applicaTesti();
    disegnaBarra(ctx);
    vaiA(ctx, ctx.flusso.stato.passo);
  };
}

export async function avvia() {
  applicaTesti();
  document.documentElement.lang = linguaCorrente();
  let stato;
  try {
    stato = await statoApp();
  } catch (e) {
    // Senza stato si resta in modalita' Cliente: e' quella predefinita.
    stato = { ...STATO_PREDEFINITO, motivo_licenza: { codice: 'errore_stato', data: null, dettaglio: e.message } };
  }
  const ctx = { flusso: creaFlusso(), stato, dati: {} };
  disegnaSelettoreLingua(ctx);
  disegnaBarra(ctx);
  // Riaperta dopo il riavvio (--confronto <id>, deciso in Rust): prima il confronto prima/dopo.
  vaiA(ctx, stato?.confronto ? 'confronto' : passoHome(stato));
  // Segnala alla rete di sicurezza (avvio-sicurezza.js) che la prima schermata e' disegnata.
  if (typeof window !== 'undefined') window.__vmccAvviato = true;
  return ctx;
}

// Parte da sola solo nella pagina dell'app (index.html), non quando un test importa il modulo.
// Un errore imprevisto non deve lasciare la schermata vuota: si lascia fare alla rete di
// sicurezza (avvio-sicurezza.js), che mostra il messaggio di recupero con il dettaglio.
if (document.getElementById('schermo')?.dataset.avvio === 'auto') {
  avvia().catch((e) => {
    window.dispatchEvent(new ErrorEvent('error', { message: e?.message ?? String(e) }));
    window.dispatchEvent(new Event('vmcc-avvio-fallito'));
  });
}
