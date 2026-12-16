import { describe, it, expect, vi, afterEach } from 'vitest';
import { attesa, attesaFasi, FRASI_RIPARA } from '../ui/js/attesa.js';

afterEach(() => { vi.useRealTimers(); document.body.replaceChildren(); });

describe('attesa', () => {
  it('mostra il titolo, conta il tempo e cambia la frase', () => {
    vi.useFakeTimers();
    const n = attesa('Leggo i dati...', { frasi: ['uno', 'due'] });
    document.body.append(n);
    // Il titolo si annuncia una volta; il tempo trascorso non si annuncia.
    expect(n.querySelector('.attesa-titolo').getAttribute('role')).toBe('status');
    expect(n.querySelector('.attesa-tempo').getAttribute('aria-hidden')).toBe('true');
    expect(n.querySelector('.attesa-frase').getAttribute('aria-live')).toBe('polite');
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

  it('attesa_grande_con_aree', () => {
    const aree = [1, 2, 3, 4].map((i) => ({ titolo: `T${i}`, dettaglio: `D${i}` }));
    const n = attesa('Misuro', { frasi: ['uno'], aree, grande: true });
    expect(n.classList.contains('attesa-grande')).toBe(true);
    expect(n.querySelectorAll('ul.aree > li.area').length).toBe(4);
    expect(n.querySelector('li.area').textContent).toContain('T1');
    expect(n.querySelector('li.area').textContent).toContain('D1');
    expect(n.querySelector('svg.radar')).toBeTruthy();
    expect(n.querySelector('.attesa-frase')).toBeTruthy();
    expect(n.querySelector('.attesa-titolo').getAttribute('role')).toBe('status');
  });

  it('attesa_grande_mostra_il_tempo_sul_radar', () => {
    vi.useFakeTimers();
    const n = attesa('Misuro', { frasi: [], grande: true });
    document.body.append(n);
    vi.advanceTimersByTime(4000);
    expect(n.querySelector('.radar-quadro .attesa-tempo').textContent).toContain('4 s');
  });

  it('attesa_grande_tempo_senza_parentesi_con_etichetta', () => {
    vi.useFakeTimers();
    const n = attesa('Misuro', { frasi: [], grande: true });
    document.body.append(n);
    vi.advanceTimersByTime(2000);
    expect(n.querySelector('.attesa-tempo').textContent).toBe('');
    vi.advanceTimersByTime(4000);
    const tempo = n.querySelector('.radar-quadro .attesa-tempo');
    expect(tempo.querySelector('.tempo-valore').textContent).toBe('6 s');
    expect(tempo.querySelector('.tempo-etichetta').textContent).toBe('trascorsi');
    expect(tempo.textContent).not.toContain('(');
    vi.advanceTimersByTime(60000);
    expect(tempo.querySelector('.tempo-valore').textContent).toBe('1 min 06 s');
  });

  it('attesa_normale_tempo_tra_parentesi', () => {
    vi.useFakeTimers();
    const n = attesa('x', { frasi: [] });
    document.body.append(n);
    vi.advanceTimersByTime(4000);
    expect(n.querySelector('.attesa-tempo').textContent).toBe('(da 4 s)');
    expect(n.querySelector('.tempo-valore')).toBeNull();
  });

  it('attesa_normale_senza_aree', () => {
    const n = attesa('x', { frasi: ['uno'] });
    expect(n.querySelector('.aree')).toBeNull();
    expect(n.classList.contains('attesa-grande')).toBe(false);
  });

  it('ispezione a fasi: stati veri e avviso lento', () => {
    vi.useFakeTimers();
    const f = attesaFasi('Sto misurando il PC...', [
      { id: 'sistema', titolo: 'Sistema e memoria' },
      { id: 'domande', titolo: 'Domande' },
    ], { sogliaLentoMs: 10000 });
    document.body.append(f.nodo);
    expect(f.nodo.textContent).toContain('in attesa');
    expect(f.nodo.querySelector('.monitor-quadro')).not.toBeNull();
    expect(f.nodo.querySelectorAll('.componente-arte').length).toBe(2);
    f.attiva('sistema');
    expect(f.nodo.querySelector('.fase.attiva').textContent).toContain('sto guardando');
    expect(f.nodo.querySelector('.attesa-commento').textContent).toContain('Sistema e memoria');
    expect(f.nodo.querySelector('.cella-area.attiva')).not.toBeNull();
    f.completa('sistema', 'RAM 62%');
    expect(f.nodo.querySelector('.fase.fatta').textContent).toContain('fatto');
    expect(f.nodo.querySelector('.componente.fatta .componente-valore').textContent).toBe('RAM 62%');
    expect(f.nodo.querySelector('.attesa-conteggio').textContent).toContain('1 di 2');
    expect(f.nodo.querySelector('.attesa-progresso').getAttribute('aria-valuenow')).toBe('1');
    expect(f.nodo.querySelector('.attesa-lento').hidden).toBe(true);
    vi.advanceTimersByTime(11000);
    expect(f.nodo.querySelector('.attesa-lento').hidden).toBe(false);
    expect(f.nodo.textContent).toContain('piu\' del solito');
  });
});

describe('attesa figurativa 0.6.5', () => {
  it('componenti, commento assistente e fine', () => {
    const commenti = [];
    const f = attesaFasi('Misuro', [
      { id: 'a', titolo: 'Sistema e memoria' }, { id: 'b', titolo: 'Dischi' },
      { id: 'c', titolo: 'Avvio' }, { id: 'd', titolo: 'Rete' },
      { id: 'e', titolo: 'Domande' },
    ], { onCommento: (x) => commenti.push(x) });
    document.body.append(f.nodo);
    expect(f.nodo.querySelectorAll('.componente').length).toBe(5);
    expect(f.nodo.querySelector('.componente.larga')).not.toBeNull();
    expect(f.nodo.querySelector('.monitor-cornice')).not.toBeNull();
    f.attiva('a'); f.attiva('e');
    expect(commenti.length).toBeGreaterThan(0);
    f.completa('a', 'RAM 62%'); f.completa('b', '84 GB liberi');
    f.completa('c'); f.completa('d'); f.completa('e', 'Profilo pronto');
    expect(f.nodo.classList.contains('finita')).toBe(true);
    expect(f.nodo.querySelector('.attesa-conteggio').textContent).toContain('5 di 5');
    expect(commenti[commenti.length - 1]).toContain('Controllo finito');
  });
});
