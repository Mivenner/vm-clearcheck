import { describe, it, expect } from 'vitest';
import { barreConfronto } from '../ui/js/grafici.js';

const SVG = 'http://www.w3.org/2000/svg';
const righe = [
  { etichetta: 'RAM usata', prima: 71.4, dopo: 58.2, unita: '%', meglio: 'meno' },
  { etichetta: 'Processi', prima: 200, dopo: 212, unita: '', meglio: 'meno' },
  { etichetta: 'Spazio libero', prima: 18.6, dopo: 19.3, unita: 'GB', meglio: 'piu' },
  { etichetta: 'Servizi automatici', prima: 96, dopo: 96, unita: '', meglio: 'meno' },
];

describe('grafici', () => {
  it('grafici_etichette_numeriche', () => {
    const g = barreConfronto(righe);
    expect(g.namespaceURI).toBe(SVG);
    expect(g.tagName).toBe('svg');
    expect(g.getAttribute('role')).toBe('img');
    expect(g.getAttribute('aria-label')).toBeTruthy();
    const testi = [...g.querySelectorAll('text')].map((t) => t.textContent);
    for (const t of ['RAM usata', '71,4 %', '58,2 %', 'Processi', '200', '212', 'Spazio libero', '18,6 GB', '19,3 GB', '96']) {
      expect(testi).toContain(t);
    }
    // Ogni barra ha il suo numero: due barre e due valori per riga.
    expect(g.querySelectorAll('rect.barra-prima')).toHaveLength(righe.length);
    expect(g.querySelectorAll('rect.barra-dopo')).toHaveLength(righe.length);
    expect(g.querySelectorAll('text.valore')).toHaveLength(righe.length * 2);
  });

  it('grafici_scala_sul_massimo_della_riga', () => {
    const g = barreConfronto([{ etichetta: 'A', prima: 50, dopo: 100, unita: '', meglio: 'piu' }]);
    const p = Number(g.querySelector('rect.barra-prima').getAttribute('width'));
    const d = Number(g.querySelector('rect.barra-dopo').getAttribute('width'));
    expect(d).toBeGreaterThan(0);
    expect(p).toBeCloseTo(d / 2, 5);
  });

  it('grafici_miglioramento_ciano', () => {
    const g = barreConfronto(righe);
    const dopo = [...g.querySelectorAll('rect.barra-dopo')];
    expect(dopo[0].classList.contains('migliorato')).toBe(true); // RAM scesa
    expect(dopo[2].classList.contains('migliorato')).toBe(true); // spazio salito
  });

  it('grafici_peggioramento_grigio', () => {
    const g = barreConfronto(righe);
    const dopo = [...g.querySelectorAll('rect.barra-dopo')];
    expect(dopo[1].classList.contains('migliorato')).toBe(false); // processi saliti
    expect(dopo[1].classList.contains('grigio')).toBe(true);
    expect(dopo[3].classList.contains('grigio')).toBe(true); // invariato
  });

  it('grafici_testo_ostile_resta_testo', () => {
    const g = barreConfronto([{ etichetta: '<b>x</b>', prima: 1, dopo: 0, unita: '<i>', meglio: 'meno' }]);
    expect(g.textContent).toContain('<b>x</b>');
    expect(g.querySelector('b')).toBeNull();
    expect(g.querySelector('i')).toBeNull();
  });

  it('grafici_senza_righe', () => {
    const g = barreConfronto([]);
    expect(g.querySelectorAll('rect')).toHaveLength(0);
  });
});
