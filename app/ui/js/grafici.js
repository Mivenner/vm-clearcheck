// Grafici in SVG costruiti con svg(): ogni barra ha accanto il suo numero.
import { svg } from './dom.js';
import { t, locale } from './lingua.js';

const LARGHEZZA = 640;
const INIZIO_BARRE = 70; // spazio per "prima" / "dopo"
const LUNGHEZZA_MAX = 440; // il resto resta per il numero
const ALTEZZA_RIGA = 78;
const ALTEZZA_BARRA = 18;

export function numero(n) {
  return n.toLocaleString(locale(), { maximumFractionDigits: 1, useGrouping: false });
}

const conUnita = (n, unita) => (unita ? `${numero(n)} ${unita}` : numero(n));

function migliorato(riga) {
  return riga.meglio === 'piu' ? riga.dopo > riga.prima : riga.dopo < riga.prima;
}

function barra(y, valore, massimo, classe, testoValore, nome) {
  const lunghezza = massimo > 0 ? (Math.max(0, valore) / massimo) * LUNGHEZZA_MAX : 0;
  return [
    svg('text', { x: 0, y: y + ALTEZZA_BARRA - 4, class: 'serie' }, nome),
    svg('rect', { x: INIZIO_BARRE, y, width: lunghezza, height: ALTEZZA_BARRA, rx: 3, class: classe }),
    svg('text', { x: INIZIO_BARRE + lunghezza + 8, y: y + ALTEZZA_BARRA - 4, class: 'valore' }, testoValore),
  ];
}

// righe: [{ etichetta, prima, dopo, unita, meglio: 'meno' | 'piu' }]. Ogni riga e' scalata sul suo massimo.
// La barra "dopo" e' accento se e' migliorata, altrimenti grigia.
export function barreConfronto(righe) {
  const altezza = Math.max(1, righe.length * ALTEZZA_RIGA);
  const gruppi = righe.map((riga, i) => {
    const y = i * ALTEZZA_RIGA;
    const massimo = Math.max(riga.prima, riga.dopo, 0);
    const classeDopo = migliorato(riga) ? 'barra-dopo migliorato' : 'barra-dopo grigio';
    return svg('g', { class: 'riga-confronto' },
      svg('text', { x: 0, y: y + 16, class: 'etichetta' }, riga.etichetta),
      barra(y + 24, riga.prima, massimo, 'barra-prima', conUnita(riga.prima, riga.unita), t('grafici.prima')),
      barra(y + 24 + ALTEZZA_BARRA + 6, riga.dopo, massimo, classeDopo, conUnita(riga.dopo, riga.unita), t('grafici.dopo')));
  });
  return svg('svg', {
    class: 'grafico-confronto',
    viewBox: `0 0 ${LARGHEZZA} ${altezza}`,
    role: 'img',
    // Per i lettori di schermo: gli stessi numeri del grafico.
    'aria-label': righe.length
      ? righe.map((r) => t('grafici.ariaRiga', { etichetta: r.etichetta, prima: conUnita(r.prima, r.unita), dopo: conUnita(r.dopo, r.unita) })).join('; ')
      : t('grafici.nessunDato'),
  }, gruppi);
}
