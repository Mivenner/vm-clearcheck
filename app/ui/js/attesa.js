// Un'attesa che non sembra ferma: un radar animato, il tempo che passa e una frase che cambia ogni qualche
// secondo (consigli brevi sul PC o sulla rete). Solo classi CSS (la CSP non ammette style) e niente animazioni
// con prefers-reduced-motion. Il timer si ferma da solo quando l'attesa sparisce dallo schermo.
import { el, svg } from './dom.js';
import { t } from './lingua.js';

export function frasiPc() {
  return Array.from({ length: 6 }, (_, i) => t('attesa.frasiPc.' + (i + 1)));
}
export const FRASI_PC = frasiPc();

export function frasiRete() {
  return Array.from({ length: 5 }, (_, i) => t('attesa.frasiRete.' + (i + 1)));
}
export const FRASI_RETE = frasiRete();

// Per le riparazioni lunghe (DISM, SFC): durano molto e non vanno interrotte.
export function frasiRipara() {
  return Array.from({ length: 7 }, (_, i) => t('attesa.frasiRipara.' + (i + 1)));
}
export const FRASI_RIPARA = frasiRipara();

const OGNI_MS = 1000;
const FRASE_OGNI_S = 5;

function tempo(secondi) {
  if (secondi < 60) return `${secondi} s`;
  const m = Math.floor(secondi / 60);
  const s = secondi % 60;
  return `${m} min ${String(s).padStart(2, '0')} s`;
}

// Con grande: radar da 180px con il tempo al centro; con aree: elenco statico di cosa viene guardato.
export function attesa(titolo, { frasi = null, aree = null, grande = false } = {}) {
  frasi ??= frasiPc();
  const radar = svg('svg', { class: 'radar', viewBox: '0 0 48 48', 'aria-hidden': 'true' },
    svg('circle', { class: 'radar-fondo', cx: 24, cy: 24, r: 20 }),
    svg('circle', { class: 'radar-onda', cx: 24, cy: 24, r: 8 }),
    svg('path', { class: 'radar-arco', d: 'M24 4 A20 20 0 0 1 44 24' }),
    svg('circle', { class: 'radar-centro', cx: 24, cy: 24, r: 3 }));
  // Il tempo trascorso e' decorativo per i lettori di schermo (aria-hidden):
  // si annunciano il titolo una volta e le frasi, non i secondi.
  const orologio = el('span', { class: 'attesa-tempo', 'aria-hidden': 'true' }, '');
  let indice = frasi.length ? Math.floor(Math.random() * frasi.length) : 0;
  const frase = el('p', { class: 'attesa-frase', 'aria-live': 'polite' }, frasi[indice] ?? '');
  const elencoAree = aree?.length
    ? el('ul', { class: 'aree' }, aree.map((a) => el('li', { class: 'area' },
      el('span', { class: 'area-punto', 'aria-hidden': 'true' }),
      el('span', { class: 'area-testo' }, el('strong', {}, a.titolo), el('small', {}, a.dettaglio)))))
    : null;
  const nodo = grande
    ? el('div', { class: 'attesa attesa-grande' },
      el('div', { class: 'radar-quadro' }, radar, orologio),
      el('div', { class: 'attesa-testi' },
        el('p', { class: 'attesa-titolo', role: 'status' }, titolo),
        frase,
        elencoAree))
    : el('div', { class: 'attesa' },
      radar,
      el('div', { class: 'attesa-testi' },
        el('p', { class: 'attesa-titolo', role: 'status' }, titolo, ' ', orologio),
        frase,
        elencoAree));

  let secondi = 0;
  let visto = false;
  const timer = setInterval(() => {
    if (nodo.isConnected) visto = true;
    else if (visto || secondi > 5) {
      clearInterval(timer);
      return;
    }
    secondi += 1;
    // Sul radar grande il tempo e' pulito con l'etichetta sotto; nella riga del titolo resta tra parentesi.
    if (secondi >= 3 && grande) {
      orologio.replaceChildren(el('strong', { class: 'tempo-valore' }, tempo(secondi)), el('small', { class: 'tempo-etichetta' }, t('attesa.trascorsi')));
    } else if (secondi >= 3) orologio.textContent = t('attesa.daTempo', { tempo: tempo(secondi) });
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

// Attesa "Ispezione a fasi": monitor stilizzato con linea di scansione, celle-area
// che si accendono e elenco fasi con stato vero (in attesa / sto guardando / fatto).
// Le fasi si accendono ai confini reali tra comandi del motore (chi chiama chiama
// attiva()/completa()), mai a tempo. Orologio reale e avviso "piu' lento del solito"
// oltre la soglia. Solo CSS/JS leggero; animazioni spente con prefers-reduced-motion
// (vedi stile.css).
export function attesaFasi(titolo, fasi, { sogliaLentoMs = 90000 } = {}) {
  const celle = fasi.map(() => el('span', { class: 'cella-area', 'aria-hidden': 'true' }));
  const monitor = el('div', { class: 'monitor-scansione', 'aria-hidden': 'true' },
    el('div', { class: 'monitor-celle' }, celle),
    el('div', { class: 'linea-scansione' }));
  const voci = fasi.map((f) => {
    const stato = el('span', { class: 'fase-stato' }, t('attesa.fase.inAttesa'));
    const nodo = el('li', { class: 'fase in-attesa' },
      el('span', { class: 'fase-segno', 'aria-hidden': 'true' }, '○'),
      el('span', { class: 'fase-titolo' }, f.titolo),
      stato);
    return { id: f.id, nodo, stato, segno: nodo.firstChild };
  });
  const orologio = el('span', { class: 'attesa-tempo', 'aria-hidden': 'true' }, '');
  const lento = el('p', { class: 'attesa-lento', role: 'status', hidden: true }, t('attesa.piuLento'));
  let indice = 0;
  const frasi = frasiPc();
  const frase = el('p', { class: 'attesa-frase', 'aria-live': 'polite' }, frasi[0] ?? '');
  const nodo = el('div', { class: 'attesa attesa-fasi' },
    monitor,
    el('div', { class: 'attesa-testi' },
      el('p', { class: 'attesa-titolo', role: 'status' }, titolo, ' ', orologio),
      el('ol', { class: 'fasi' }, voci.map((v) => v.nodo)),
      lento,
      frase));
  const inizio = Date.now();
  let secondi = 0;
  let visto = false;
  const timer = setInterval(() => {
    if (nodo.isConnected) visto = true;
    else if (visto || secondi > 5) { clearInterval(timer); return; }
    secondi += 1;
    if (secondi >= 3) orologio.textContent = t('attesa.daTempo', { tempo: tempo(secondi) });
    if (Date.now() - inizio > sogliaLentoMs) lento.hidden = false;
    if (frasi.length > 1 && secondi % FRASE_OGNI_S === 0) {
      indice = (indice + 1) % frasi.length;
      frase.textContent = frasi[indice];
    }
  }, OGNI_MS);
  const imposta = (id, classe, segno, testo) => {
    const i = voci.findIndex((v) => v.id === id);
    if (i < 0) return;
    voci[i].nodo.className = `fase ${classe}`;
    voci[i].segno.textContent = segno;
    voci[i].stato.textContent = testo;
    celle[i].className = `cella-area ${classe}`;
  };
  return {
    nodo,
    attiva: (id) => imposta(id, 'attiva', '◐', t('attesa.fase.stoGuardando')),
    completa: (id) => imposta(id, 'fatta', '✓', t('attesa.fase.fatto')),
  };
}
