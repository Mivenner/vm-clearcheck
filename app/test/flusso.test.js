import { describe, it, expect } from 'vitest';
import { creaFlusso } from '../ui/js/flusso.js';

const PASSI = ['benvenuto', 'misura', 'colloquio', 'piano', 'applico', 'prima-dopo', 'report'];

describe('flusso', () => {
  it('flusso_avanti_in_ordine', () => {
    const f = creaFlusso();
    expect(f.stato.passo).toBe('benvenuto');
    for (const p of PASSI.slice(1)) {
      f.avanti();
      expect(f.stato.passo).toBe(p);
    }
    f.avanti();
    expect(f.stato.passo).toBe('report');
  });

  it('indietro_funziona_prima_di_applico', () => {
    const f = creaFlusso();
    f.vai('piano');
    f.indietro();
    expect(f.stato.passo).toBe('colloquio');
    f.indietro();
    f.indietro();
    expect(f.stato.passo).toBe('benvenuto');
    f.indietro();
    expect(f.stato.passo).toBe('benvenuto');
  });

  it('indietro_bloccato_da_applico', () => {
    for (const p of ['applico', 'prima-dopo', 'report']) {
      const f = creaFlusso();
      f.vai(p);
      f.indietro();
      expect(f.stato.passo).toBe(p);
    }
  });

  it('storico_e_ritorno', () => {
    const f = creaFlusso();
    f.vai('colloquio');
    f.vai('storico');
    expect(f.stato.passo).toBe('storico');
    f.indietro();
    expect(f.stato.passo).toBe('colloquio');
  });

  it('storico_da_applico_non_torna_ad_applico', () => {
    // Tornare su applico rifarebbe partire l'applicazione: si torna al risultato.
    const f = creaFlusso();
    f.vai('applico');
    f.vai('storico');
    f.indietro();
    expect(f.stato.passo).toBe('prima-dopo');
    f.vai('tecnico-applico');
    f.vai('storico');
    f.indietro();
    expect(f.stato.passo).toBe('tecnico');
  });

  it('passo_sconosciuto_lancia', () => {
    expect(() => creaFlusso().vai('boh')).toThrow();
    expect(() => creaFlusso().vai('tecnico-')).toThrow();
  });

  it('passi_tecnico_tornano_alla_home_tecnico', () => {
    const f = creaFlusso();
    f.vai('tecnico');
    f.vai('tecnico-programmi');
    f.indietro();
    expect(f.stato.passo).toBe('tecnico');
    f.vai('storico');
    f.indietro();
    expect(f.stato.passo).toBe('tecnico');
  });

  it('flusso_accetta_sblocca', () => {
    const f = creaFlusso();
    f.vai('sblocca');
    expect(f.stato.passo).toBe('sblocca');
  });
});
