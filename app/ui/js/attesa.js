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

// Attesa "Ispezione a fasi" v2 (prototipo approvato 2026-12-16): monitor grande
// con componenti figurativi (banco RAM, disco, ingranaggi, router, fumetti) che
// si illuminano mentre la loro fase e' attiva e restano accesi con spunta e
// valore appena misurato quando il motore risponde. Gli stati cambiano solo ai
// confini reali tra comandi (attiva()/completa() di chi chiama), mai a tempo:
// la misura e' un unico comando, quindi le aree si chiudono insieme con i
// valori veri, le domande quando la loro richiesta risponde. Orologio reale,
// conteggio aree, avviso "piu' lento del solito". Animazioni spente con
// prefers-reduced-motion (stile.css); niente style inline (CSP).
const S = (tag, attrs, ...figli) => svg(tag, attrs, ...figli);

function arteRam() {
  const chip = [16, 36, 56, 76].map((x, i) =>
    S('rect', { class: `chip ritardo-${i}`, x, y: 23, width: 15, height: 26, rx: 2 }));
  chip.push(S('rect', { class: 'chip ritardo-4', x: 96, y: 23, width: 10, height: 26, rx: 2 }));
  return S('svg', { class: 'componente-arte', viewBox: '0 0 120 84', 'aria-hidden': 'true' },
    S('rect', { class: 'arte-fondo', x: 8, y: 14, width: 104, height: 44, rx: 5 }),
    S('g', { class: 'arte-chip' }, chip),
    S('path', { class: 'arte-contatti', d: 'M16 64v9M28 64v9M40 64v9M52 64v9M64 64v9M76 64v9M88 64v9M100 64v9' }));
}
function arteDisco() {
  return S('svg', { class: 'componente-arte', viewBox: '0 0 120 84', 'aria-hidden': 'true' },
    S('rect', { class: 'arte-fondo', x: 14, y: 8, width: 92, height: 68, rx: 9 }),
    S('g', { class: 'gira' },
      S('circle', { class: 'arte-piatto', cx: 52, cy: 42, r: 27 }),
      S('circle', { class: 'arte-anello', cx: 52, cy: 42, r: 19 }),
      S('circle', { class: 'arte-anello', cx: 52, cy: 42, r: 11 }),
      S('circle', { class: 'arte-centro', cx: 52, cy: 42, r: 4.5 }),
      S('circle', { class: 'arte-punto', cx: 52, cy: 20, r: 2.6 })),
    S('g', { class: 'braccio' },
      S('path', { class: 'arte-braccio', d: 'M96 16L64 44' }),
      S('circle', { class: 'arte-perno', cx: 96, cy: 16, r: 5 })));
}
function arteAvvio() {
  return S('svg', { class: 'componente-arte', viewBox: '0 0 120 84', 'aria-hidden': 'true' },
    S('g', { class: 'gira arte-ingranaggio' },
      S('path', { d: 'M42 12l4.5 8.2 9.3-1.4-1.4 9.3L62.6 32l-8.2 4.5 1.4 9.3-9.3-1.4L42 52.6l-4.5-8.2-9.3 1.4 1.4-9.3L21.4 32l8.2-4.5-1.4-9.3 9.3 1.4z' })),
    S('circle', { class: 'arte-fondo', cx: 42, cy: 32, r: 8 }),
    S('g', { class: 'gira-inversa arte-ingranaggio2' },
      S('path', { d: 'M84 40l3.4 6.2 7-1-1 7 6.2 3.4-6.2 3.4 1 7-7-1L84 71.2l-3.4-6.2-7 1 1-7L68.4 55.6l6.2-3.4-1-7 7 1z' })),
    S('circle', { class: 'arte-fondo', cx: 84, cy: 55.6, r: 6 }));
}
function arteRete() {
  return S('svg', { class: 'componente-arte', viewBox: '0 0 120 84', 'aria-hidden': 'true' },
    S('g', { class: 'arte-onde' },
      S('path', { class: 'onda', d: 'M34 30a36 36 0 0 1 52 0' }),
      S('path', { class: 'onda ritardo-1', d: 'M44 41a22 22 0 0 1 32 0' }),
      S('path', { class: 'onda ritardo-2', d: 'M53 51a11 11 0 0 1 14 0' })),
    S('circle', { class: 'arte-centro', cx: 60, cy: 59, r: 4 }),
    S('rect', { class: 'arte-fondo', x: 30, y: 68, width: 60, height: 9, rx: 4.5 }),
    S('circle', { class: 'arte-led-ok', cx: 40, cy: 72.5, r: 2.2 }),
    S('circle', { class: 'arte-led-ambra', cx: 49, cy: 72.5, r: 2.2 }));
}
function arteDomande() {
  return S('svg', { class: 'componente-arte', viewBox: '0 0 120 72', 'aria-hidden': 'true' },
    S('path', { class: 'arte-fondo', d: 'M10 12h58a8 8 0 0 1 8 8v24a8 8 0 0 1-8 8H34L20 65V20a8 8 0 0 1 8-8z' }),
    S('g', { class: 'arte-punti' },
      S('circle', { class: 'punto-fumetto', cx: 28, cy: 32, r: 4 }),
      S('circle', { class: 'punto-fumetto ritardo-1', cx: 44, cy: 32, r: 4 }),
      S('circle', { class: 'punto-fumetto ritardo-2', cx: 60, cy: 32, r: 4 })),
    S('circle', { class: 'arte-badge', cx: 94, cy: 24, r: 15 }),
    S('text', { class: 'arte-interrogativo', x: 94, y: 31, 'text-anchor': 'middle' }, '?'));
}
const ARTI_FASI = [arteRam, arteDisco, arteAvvio, arteRete, arteDomande];

export function attesaFasi(titolo, fasi, { sogliaLentoMs = 90000, onCommento = null } = {}) {
  const celle = fasi.map((f, i) => {
    const stato = el('span', { class: 'componente-stato' }, t('attesa.fase.inAttesa'));
    const valore = el('span', { class: 'componente-valore' });
    const nodo = el('span', {
      class: `cella-area componente${i === fasi.length - 1 && fasi.length % 2 === 1 ? ' larga' : ''}`,
      'aria-hidden': 'true',
    },
    el('span', { class: 'componente-disegno' }, ARTI_FASI[i % ARTI_FASI.length]()),
    el('span', { class: 'componente-testi' },
      el('span', { class: 'componente-nome' }, f.titolo), stato, valore),
    el('span', { class: 'componente-spunta' },
      svg('svg', { viewBox: '0 0 24 24', 'aria-hidden': 'true' },
        svg('path', { d: 'M4 12.5l5 5L20 6.5' }))));
    return { nodo, stato, valore };
  });
  const monitor = el('div', { class: 'monitor-quadro', 'aria-hidden': 'true' },
    el('div', { class: 'monitor-cornice' },
      el('div', { class: 'monitor-scansione' },
        el('div', { class: 'monitor-barra' },
          el('i', { class: 'pallino rosso' }), el('i', { class: 'pallino ambra' }), el('i', { class: 'pallino verde' }),
          el('span', {}, t('attesa.fase.ispezione'))),
        el('div', { class: 'monitor-celle' }, celle.map((c) => c.nodo)),
        el('div', { class: 'linea-scansione' }))),
    el('div', { class: 'monitor-collo' }),
    el('div', { class: 'monitor-base' }));
  const voci = fasi.map((f) => {
    const stato = el('span', { class: 'fase-stato' }, t('attesa.fase.inAttesa'));
    const nodo = el('li', { class: 'fase in-attesa' },
      el('span', { class: 'fase-segno', 'aria-hidden': 'true' }, '○'),
      el('span', { class: 'fase-titolo' }, f.titolo),
      stato);
    return { id: f.id, nodo, stato, segno: nodo.firstChild };
  });
  const orologio = el('span', { class: 'attesa-tempo', 'aria-hidden': 'true' }, '');
  const conteggio = el('span', { class: 'attesa-conteggio' },
    t('attesa.fase.areeFatte', { n: 0, totale: fasi.length }));
  const riempimento = svg('rect', { class: 'progresso-riempimento', x: 0, y: 0, width: 0, height: 4 });
  const barra = el('div', {
    class: 'progresso-barra attesa-progresso', role: 'progressbar',
    'aria-label': t('attesa.fase.ispezione'),
    'aria-valuemin': 0, 'aria-valuemax': fasi.length, 'aria-valuenow': 0,
  }, svg('svg', { viewBox: '0 0 100 4', preserveAspectRatio: 'none', 'aria-hidden': 'true' },
    svg('rect', { class: 'progresso-fondo', x: 0, y: 0, width: 100, height: 4 }), riempimento));
  const lento = el('p', { class: 'attesa-lento', role: 'status', hidden: true }, t('attesa.piuLento'));
  let indice = 0;
  const frasi = frasiPc();
  const frase = el('p', { class: 'attesa-frase', 'aria-live': 'polite' }, frasi[0] ?? '');
  const commento = el('p', { class: 'attesa-commento', 'aria-live': 'polite' }, '');
  const nodo = el('div', { class: 'attesa attesa-fasi' },
    monitor,
    el('div', { class: 'attesa-testi' },
      el('p', { class: 'attesa-titolo', role: 'status' }, titolo, ' ', orologio),
      commento,
      el('div', { class: 'attesa-meta' }, conteggio),
      barra,
      el('ol', { class: 'fasi' }, voci.map((v) => v.nodo)),
      lento,
      frase));
  const stati = fasi.map(() => 'in-attesa');
  let giroCommento = 0;
  const aggiornaCommento = () => {
    const attive = fasi.filter((f, i) => stati[i] === 'attiva');
    const testo = attive.length
      ? t('attesa.fase.commento', { titolo: attive[giroCommento % attive.length].titolo })
      : (stati.every((s) => s === 'fatta') ? t('attesa.fase.tutteFatte') : '');
    if (testo && commento.textContent !== testo) {
      commento.textContent = testo;
      if (onCommento) onCommento(testo);
    }
  };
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
      giroCommento += 1;
      aggiornaCommento();
    }
  }, OGNI_MS);
  const imposta = (id, classe, segno, testo, valore = null) => {
    const i = voci.findIndex((v) => v.id === id);
    if (i < 0) return;
    stati[i] = classe;
    voci[i].nodo.className = `fase ${classe}`;
    voci[i].segno.textContent = segno;
    voci[i].stato.textContent = testo;
    celle[i].nodo.classList.remove('in-attesa', 'attiva', 'fatta');
    celle[i].nodo.classList.add(classe);
    celle[i].stato.textContent = testo;
    if (valore) celle[i].valore.textContent = valore;
    const fatte = stati.filter((s) => s === 'fatta').length;
    conteggio.textContent = t('attesa.fase.areeFatte', { n: fatte, totale: fasi.length });
    riempimento.setAttribute('width', String(fasi.length ? Math.round((fatte / fasi.length) * 100) : 0));
    barra.setAttribute('aria-valuenow', String(fatte));
    nodo.classList.toggle('finita', fatte === fasi.length);
    aggiornaCommento();
  };
  return {
    nodo,
    attiva: (id) => imposta(id, 'attiva', '◐', t('attesa.fase.stoGuardando')),
    completa: (id, valore = null) => imposta(id, 'fatta', '✓', t('attesa.fase.fatto'), valore),
  };
}
