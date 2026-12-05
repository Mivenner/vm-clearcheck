import { describe, it, expect } from 'vitest';
import { readdirSync, readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { el, mostra } from '../ui/js/dom.js';

describe('dom', () => {
  it('el_non_interpreta_markup', () => {
    const input = '<img src=x onerror=alert(1)>';
    const td = el('td', {}, input);
    expect(td.textContent).toBe(input);
    expect(td.querySelector('img')).toBeNull();
  });

  it('el_on_richiede_funzione', () => {
    expect(() => el('button', { onclick: 'x' })).toThrow();
  });

  it('el_lega_eventi_attributi_e_figli', () => {
    let n = 0;
    const b = el('button', { class: 'a', onclick: () => n++ }, 'Ok', el('span', {}, '!'));
    b.click();
    expect(n).toBe(1);
    expect(b.getAttribute('class')).toBe('a');
    expect(b.textContent).toBe('Ok!');
  });

  it('mostra_sostituisce_i_figli_di_schermo', () => {
    document.body.replaceChildren(el('main', { id: 'schermo' }, el('p', {}, 'vecchio')));
    mostra(el('h1', {}, 'nuovo'));
    const s = document.getElementById('schermo');
    expect(s.children).toHaveLength(1);
    expect(s.textContent).toBe('nuovo');
  });

  it('nessun_innerHTML_nel_codice', () => {
    const dir = join(dirname(fileURLToPath(import.meta.url)), '..', 'ui', 'js');
    const files = readdirSync(dir).filter((f) => f.endsWith('.js'));
    expect(files.length).toBeGreaterThan(0);
    for (const f of files) {
      const src = readFileSync(join(dir, f), 'utf8');
      expect(src, f).not.toMatch(/innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function/);
    }
  });
});
