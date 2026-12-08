import { describe, it, expect, vi, afterEach } from 'vitest';
import { attesa, FRASI_RIPARA } from '../ui/js/attesa.js';

afterEach(() => { vi.useRealTimers(); document.body.replaceChildren(); });

describe('attesa', () => {
  it('mostra il titolo, conta il tempo e cambia la frase', () => {
    vi.useFakeTimers();
    const n = attesa('Leggo i dati...', { frasi: ['uno', 'due'] });
    document.body.append(n);
    expect(n.getAttribute('role')).toBe('status');
    expect(n.querySelector('svg.radar')).toBeTruthy();
    expect(n.textContent).toContain('Leggo i dati...');
    const prima = n.querySelector('.attesa-frase').textContent;
    vi.advanceTimersByTime(5000);
    expect(n.textContent).toContain('(da 5 s)');
    expect(n.querySelector('.attesa-frase').textContent).not.toBe(prima);
    vi.advanceTimersByTime(60000);
    expect(n.textContent).toContain('(da 1 min 05 s)');
  });

  it('si ferma quando esce dallo schermo', () => {
    vi.useFakeTimers();
    const n = attesa('x', { frasi: [] });
    document.body.append(n);
    vi.advanceTimersByTime(4000);
    n.remove();
    vi.advanceTimersByTime(1000);
    expect(vi.getTimerCount()).toBe(0);
  });

  it('il testo resta testo', () => {
    const n = attesa('<b>x</b>', { frasi: ['<i>y</i>'] });
    expect(n.querySelector('b')).toBeNull();
    expect(n.querySelector('i')).toBeNull();
  });

  it('frasi_ripara_per_le_attese_lunghe', () => {
    expect(FRASI_RIPARA.length).toBeGreaterThanOrEqual(6);
    expect(FRASI_RIPARA.some((f) => /spegnere|spegni/i.test(f))).toBe(true);
  });
});
