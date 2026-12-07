// Confronto dopo il riavvio: l'app si riapre da sola (RunOnce, `--confronto <id>`) e aspetta che l'attivita' del
// motore all'accesso abbia fatto la misura "dopo". Chiede lo storico ({ tipo: 'sessioni' }) subito e poi ogni 15
// secondi per al massimo 15 minuti, poi mostra prima/dopo con i numeri. Il giro si ferma appena si lascia la
// schermata. Campi da Get-CCStorico (engine/report/Report.ps1): misura_dopo_riavvio, misura_prima_valori,
// misura_dopo_valori.
import { el } from './dom.js';
import { data } from './formato.js';
import { barreConfronto } from './grafici.js';
import {
  registraSchermata, vaiA, chiedi, ancoraSu, barraAvanzamento, righeConfronto, sostituisci, bottone,
} from './schermate-cliente.js';

const PASSO = 'confronto';
const INTERVALLO_MS = 15000;
const GIRI = (15 * 60 * 1000) / INTERVALLO_MS;
const TITOLO = 'Prima e dopo il riavvio';
const NON_PRONTO = "Il confronto non e' ancora pronto: lo trovi nello Storico appena la misura dopo il riavvio sara' completata.";

const OROLOGIO = {
  ogni: (f, ms) => setInterval(f, ms),
  ferma: (id) => clearInterval(id),
};

const pronta = (s) => s?.misura_dopo_riavvio === true;
const dataDopo = (s) => s?.misura_dopo_valori?.data ?? null;

// La home della modalita', come in main.js.
const casa = (ctx) => (ctx.stato?.modalita === 'tecnico' && ctx.stato.tecnico ? 'tecnico' : 'benvenuto');

// `orologio` ({ ogni, ferma }, come setInterval/clearInterval) si sostituisce nei test, anche con ctx.orologio.
export function schermataConfronto(ctx, sessione, orologio = ctx.orologio ?? OROLOGIO) {
  const corpo = el('div', { class: 'corpo-confronto', 'aria-live': 'polite' });
  const sezione = el('section', { class: 'schermata confronto' }, corpo);
  // Le altre sessioni viste in attesa: quando diventano pronte sono "nuove" anche loro.
  const inAttesa = new Set();
  let giri = 0;
  let scaduto = false;
  let inCorso = false;
  let timer = null;

  // Ancora su questa schermata e su questo disegno: tornandoci se ne crea uno nuovo, con il suo giro.
  const attiva = () => timer !== null && ancoraSu(ctx, PASSO) && sezione.isConnected;

  function ferma() {
    if (timer !== null) orologio.ferma(timer);
    timer = null;
  }

  function apriStorico() {
    // Dallo storico "Indietro" porta alla home, non di nuovo all'attesa.
    ctx.flusso.vai(casa(ctx));
    vaiA(ctx, 'storico');
  }

  function attesa() {
    sostituisci(corpo,
      el('h1', {}, TITOLO),
      el('p', {}, 'Sto completando il confronto dopo il riavvio...'),
      barraAvanzamento({ indeterminata: true, etichetta: 'Confronto dopo il riavvio' }).nodo);
  }

  function nonPronto() {
    ferma();
    sostituisci(corpo,
      el('h1', {}, TITOLO),
      el('p', {}, NON_PRONTO),
      el('div', { class: 'azioni' }, bottone('Apri lo Storico', apriStorico)));
  }

  // Lo stesso confronto dello storico (righeConfronto + barreConfronto), con le altre sessioni appena pronte.
  function mostraConfronto(s, altre) {
    const righe = righeConfronto(s.misura_prima_valori, s.misura_dopo_valori);
    sostituisci(corpo,
      el('h1', {}, TITOLO),
      el('p', {}, `Sessione del ${data(s.creata)}`, s.descrizione ? `: ${s.descrizione}` : ''),
      righe.length ? barreConfronto(righe) : el('p', {}, 'I numeri del confronto non sono disponibili.'),
      altre.length
        ? el('div', { class: 'altre-sessioni' },
          el('p', {}, 'Anche queste modifiche hanno il confronto dopo il riavvio:'),
          el('ul', {}, altre.map((a) => el('li', {},
            bottone(`Confronto della sessione del ${data(a.creata)}`,
              () => mostraConfronto(a, [s, ...altre.filter((x) => x !== a)]), { class: 'secondario piccolo' }),
            a.descrizione ? el('span', { class: 'nota' }, ` ${a.descrizione}`) : null))))
        : null,
      el('div', { class: 'azioni' }, bottone('Apri lo Storico', apriStorico, { class: 'secondario' })));
  }

  function esamina(sessioni) {
    const elenco = Array.isArray(sessioni) ? sessioni.filter((x) => x && typeof x === 'object') : [];
    const s = elenco.find((x) => x.id === sessione);
    if (!s) {
      nonPronto();
      return;
    }
    const altre = elenco.filter((x) => x !== s);
    if (!pronta(s)) {
      for (const a of altre) if (!pronta(a)) inAttesa.add(a.id);
      return;
    }
    ferma();
    // Nuove: misurate dalla stessa attivita' all'accesso (stessa misura "dopo") o viste in attesa prima.
    mostraConfronto(s, altre.filter((a) => pronta(a)
      && ((dataDopo(s) !== null && dataDopo(a) === dataDopo(s)) || inAttesa.has(a.id))));
  }

  async function giro() {
    if (inCorso) return;
    inCorso = true;
    const r = await chiedi({ tipo: 'sessioni' });
    inCorso = false;
    if (!attiva()) return;
    // Una lettura non riuscita si riprova al giro dopo.
    if (r.ok) esamina(r.dati?.sessioni);
    if (scaduto && attiva()) nonPronto();
  }

  function battito() {
    if (!attiva()) {
      ferma();
      return;
    }
    giri += 1;
    scaduto = giri >= GIRI;
    giro();
  }

  attesa();
  timer = orologio.ogni(battito, INTERVALLO_MS);
  giro();
  return sezione;
}

registraSchermata(PASSO, (ctx) => schermataConfronto(ctx, ctx.stato?.confronto));
