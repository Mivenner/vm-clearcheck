import { describe, it, expect } from 'vitest';
import { byte, durata, data, giorno, dataItaliana } from '../ui/js/formato.js';
import { impostaLingua } from '../ui/js/lingua.js';

describe('formato', () => {
  it('byte', () => {
    expect(byte(1610612736)).toBe('1,5 GB');
    expect(byte(0)).toBe('0 B');
    expect(byte(512)).toBe('512 B');
    expect(byte(1073741824)).toBe('1 GB');
    expect(byte(1536)).toBe('1,5 KB');
    expect(byte(5 * 1024 * 1024)).toBe('5 MB');
    expect(byte(-1)).toBe('-');
    expect(byte('x')).toBe('-');
    expect(byte(NaN)).toBe('-');
    expect(byte(null)).toBe('-');
  });

  it('durata', () => {
    expect(durata(65000)).toBe('1 min 05 s');
    expect(durata(42000)).toBe('42 s');
    expect(durata(0)).toBe('0 s');
    expect(durata(600000)).toBe('10 min 00 s');
    for (const v of [null, undefined, 'x', NaN, -5]) expect(durata(v)).toBe('-');
  });

  it('data_usa_ora_locale', () => {
    const iso = new Date(2026, 11, 5, 14, 30).toISOString();
    expect(data(iso)).toBe('05/12/2026 14:30');
    expect(data(new Date(2026, 0, 2, 3, 4).toISOString())).toBe('02/01/2026 03:04');
  });

  it('data_non_valida', () => {
    expect(data('boh')).toBe('-');
    expect(data(null)).toBe('-');
  });

  it('dataItaliana_come_in_rust', () => {
    // Stesso output di data_italiana in Rust: solo AAAA-MM-GG esatto si converte.
    expect(dataItaliana('2026-12-04')).toBe('04/12/2026');
    expect(dataItaliana('domani')).toBe('domani');
    expect(dataItaliana('2026-1-4')).toBe('2026-1-4');
    expect(dataItaliana('2026-12-04T10:00:00')).toBe('2026-12-04T10:00:00');
    expect(dataItaliana(null)).toBe('');
    expect(dataItaliana(undefined)).toBe('');
  });
});

describe('giorno', () => {
  it('giorno_da_iso_a_italiano', () => {
    expect(giorno('2027-12-31')).toBe('31/12/2027');
    expect(giorno('2024-03-10T00:00:00')).toBe('10/03/2024');
    expect(giorno(null)).toBe('-');
    expect(giorno('boh')).toBe('boh');
  });
});

describe('formati in inglese', () => {
  it('date_e_decimali_seguono_la_lingua', () => {
    impostaLingua('en');
    expect(byte(1610612736)).toBe('1.5 GB');
    expect(byte(1536)).toBe('1.5 KB');
    expect(data(new Date(2026, 11, 5, 14, 30).toISOString())).toBe('12/05/2026 14:30');
    expect(dataItaliana('2026-12-04')).toBe('12/04/2026');
    expect(giorno('2027-12-31')).toBe('12/31/2027');
    impostaLingua('it');
    expect(byte(1610612736)).toBe('1,5 GB');
    expect(giorno('2027-12-31')).toBe('31/12/2027');
  });
});
