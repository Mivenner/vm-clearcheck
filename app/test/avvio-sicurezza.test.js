import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

// La rete di sicurezza dell'avvio e' uno script classico: lo si valuta nella finestra
// jsdom come farebbe il WebView, con i timer finti.
const SORGENTE = readFileSync(
  join(dirname(fileURLToPath(import.meta.url)), '..', 'ui', 'js', 'avvio-sicurezza.js'), 'utf8');

function carica() {
  document.body.innerHTML = '<main id="schermo" data-avvio="auto"></main>';
  Object.defineProperty(window.navigator, 'language', { value: 'it-IT', configurable: true });
  delete window.__vmccAvviato;
  window.eval(SORGENTE);
}

describe('avvio-sicurezza', () => {
  beforeEach(() => { vi.useFakeTimers(); });
  afterEach(() => { vi.useRealTimers(); });

  it('senza_avvio_mostra_il_recupero_dopo_il_timeout', () => {
    carica();
    vi.advanceTimersByTime(6000);
    const schermo = document.getElementById('schermo');
    expect(schermo.textContent).toContain('non si è avviato');
    expect(schermo.textContent).toContain('Nessuna modifica è stata fatta');
  });

  it('con_avvio_segnalato_non_mostra_nulla', () => {
    carica();
    window.__vmccAvviato = true;
    vi.advanceTimersByTime(10000);
    expect(document.getElementById('schermo').childNodes.length).toBe(0);
  });

  it('avvio_fallito_segnalato_mostra_subito_il_dettaglio', () => {
    carica();
    window.dispatchEvent(new ErrorEvent('error', { message: 'Failed to load module script' }));
    window.dispatchEvent(new Event('vmcc-avvio-fallito'));
    const schermo = document.getElementById('schermo');
    expect(schermo.textContent).toContain('Dettaglio tecnico: Failed to load module script');
  });

  it('schermo_gia_disegnato_non_viene_toccato', () => {
    carica();
    document.getElementById('schermo').textContent = 'Benvenuto';
    vi.advanceTimersByTime(10000);
    expect(document.getElementById('schermo').textContent).toBe('Benvenuto');
  });
});
