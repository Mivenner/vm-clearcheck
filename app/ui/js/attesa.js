// Un'attesa che non sembra ferma: un radar animato, il tempo che passa e una frase che cambia ogni qualche
// secondo (consigli brevi sul PC o sulla rete). Solo classi CSS (la CSP non ammette style) e niente animazioni
// con prefers-reduced-motion. Il timer si ferma da solo quando l'attesa sparisce dallo schermo.
import { el, svg } from './dom.js';

export const FRASI_PC = [
  "Lo sapevi? Ogni programma che parte all'accensione allunga l'avvio di qualche secondo.",
  "Lo sapevi? Un disco quasi pieno rallenta tutto il PC, anche gli aggiornamenti.",
  'Consiglio: riavviare il PC una volta alla settimana libera la memoria.',
  "Lo sapevi? Passare da un disco meccanico a un SSD e' il miglioramento piu' grande per un PC vecchio.",
  'Consiglio: un solo antivirus basta. Due insieme si rallentano a vicenda.',
  "Prima di ogni modifica creo un punto di ripristino: si puo' sempre tornare indietro.",
];

export const FRASI_RETE = [
  "Lo sapevi? Il Wi-Fi perde forza attraverso muri e pavimenti: vicino al router va meglio.",
  'Consiglio: per il lavoro e le videochiamate il cavo di rete e\' piu\' stabile del Wi-Fi.',
  "Lo sapevi? Se i problemi spariscono con \"Riavvia\" ma non con \"Arresta\", c'entra l'avvio rapido.",
  'Consiglio: spegnere e riaccendere il router una volta al mese aiuta.',
  'Sto provando il router, i server dei nomi (DNS) e Internet uno alla volta.',
];

// Per le riparazioni lunghe (DISM, SFC): durano molto e non vanno interrotte.
export const FRASI_RIPARA = [
  "La riparazione di Windows e' lenta: di solito servono tra 10 e 30 minuti, a volte di piu'.",
  'Non spegnere il PC e non chiudere il coperchio: la riparazione va lasciata finire.',
  "Se la percentuale sembra ferma non e' bloccato: certe fasi sono lunghe.",
  "Lo sapevi? DISM scarica da Windows Update i file buoni: serve Internet.",
  'Se e\' un portatile, tienilo collegato alla corrente fino alla fine.',
  'Lo sapevi? SFC controlla uno per uno i file di sistema e rimette a posto quelli danneggiati.',
  'Alla fine conviene riavviare il PC: alcune riparazioni valgono dal prossimo avvio.',
];

const OGNI_MS = 1000;
const FRASE_OGNI_S = 5;

function tempo(secondi) {
  if (secondi < 60) return `${secondi} s`;
  const m = Math.floor(secondi / 60);
  const s = secondi % 60;
  return `${m} min ${String(s).padStart(2, '0')} s`;
}

export function attesa(titolo, { frasi = FRASI_PC } = {}) {
  const radar = svg('svg', { class: 'radar', viewBox: '0 0 48 48', 'aria-hidden': 'true' },
    svg('circle', { class: 'radar-fondo', cx: 24, cy: 24, r: 20 }),
    svg('circle', { class: 'radar-onda', cx: 24, cy: 24, r: 8 }),
    svg('path', { class: 'radar-arco', d: 'M24 4 A20 20 0 0 1 44 24' }),
    svg('circle', { class: 'radar-centro', cx: 24, cy: 24, r: 3 }));
  const orologio = el('span', { class: 'attesa-tempo' }, '');
  let indice = frasi.length ? Math.floor(Math.random() * frasi.length) : 0;
  const frase = el('p', { class: 'attesa-frase' }, frasi[indice] ?? '');
  const nodo = el('div', { class: 'attesa', role: 'status', 'aria-live': 'polite' },
    radar,
    el('div', { class: 'attesa-testi' },
      el('p', { class: 'attesa-titolo' }, titolo, ' ', orologio),
      frase));

  let secondi = 0;
  let visto = false;
  const timer = setInterval(() => {
    if (nodo.isConnected) visto = true;
    else if (visto || secondi > 5) {
      clearInterval(timer);
      return;
    }
    secondi += 1;
    if (secondi >= 3) orologio.textContent = `(da ${tempo(secondi)})`;
    if (frasi.length > 1 && secondi % FRASE_OGNI_S === 0) {
      indice = (indice + 1) % frasi.length;
      frase.textContent = frasi[indice];
      // La classe rifa' partire la dissolvenza.
      frase.classList.remove('entra');
      void frase.offsetWidth;
      frase.classList.add('entra');
    }
  }, OGNI_MS);
  return nodo;
}
