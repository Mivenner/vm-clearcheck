import { describe, it, expect } from 'vitest';
import { byte, durata, data } from '../ui/js/formato.js';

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
});
