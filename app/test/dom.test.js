import { describe, it, expect } from 'vitest';
import { readdirSync, readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { el, mostra, svg } from '../ui/js/dom.js';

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

  it('el_on_maiuscolo_richiede_funzione', () => {
    expect(() => el('a', { ONCLICK: 'alert(1)' })).toThrow();
    expect(() => el('a', { OnClick: 'alert(1)' })).toThrow();
    let n = 0;
    el('a', { ONCLICK: () => n++ }).click();
    expect(n).toBe(1);
  });

  it('el_rifiuta_attributi_e_tag_pericolosi', () => {
    expect(() => el('div', { style: 'x' })).toThrow();
    expect(() => el('div', { SRCDOC: 'x' })).toThrow();
    expect(() => el('button', { formaction: 'x' })).toThrow();
    expect(() => el('div', { 'a b': 'x' })).toThrow();
    expect(() => el('div', { '1a': 'x' })).toThrow();
    for (const t of ['script', 'iframe', 'object', 'embed', 'SCRIPT']) {
      expect(() => el(t)).toThrow();
    }
  });

  it('el_filtra_url_di_href_e_src', () => {
    for (const v of ['javascript:alert(1)', ' JaVaScript:x', 'java\tscript:x', 'http://x', '//x', 'data:text/html,x']) {
      expect(() => el('a', { href: v }), v).toThrow();
      expect(() => el('img', { src: v }), v).toThrow();
    }
    expect(el('img', { src: 'img/avatar.png' }).getAttribute('src')).toBe('img/avatar.png');
    expect(el('img', { src: 'data:image/png;base64,AAAA' }).getAttribute('src')).toBe('data:image/png;base64,AAAA');
    expect(el('a', { href: '#x' }).getAttribute('href')).toBe('#x');
  });

  it('url_con_barra_rovescia_rifiutato', () => {
    for (const v of ['\\\\host/x', '/\\host/x']) {
      expect(() => el('img', { src: v }), v).toThrow();
      expect(() => el('a', { href: v }), v).toThrow();
    }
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

  it('svg_crea_elementi_nel_namespace_svg', () => {
    const r = svg('rect', { width: 10, viewBox: '0 0 1 1', class: 'a' });
    expect(r.namespaceURI).toBe('http://www.w3.org/2000/svg');
    expect(r.getAttribute('viewBox')).toBe('0 0 1 1');
    expect(r.getAttribute('class')).toBe('a');
  });

  it('svg_non_interpreta_markup', () => {
    const input = '<img src=x onerror=alert(1)>';
    const t = svg('text', {}, input);
    expect(t.textContent).toBe(input);
    expect(t.querySelector('img')).toBeNull();
    expect(t.childNodes[0].nodeType).toBe(Node.TEXT_NODE);
  });

  it('svg_stesse_regole_di_el', () => {
    expect(() => svg('rect', { style: 'x' })).toThrow();
    expect(() => svg('rect', { onclick: 'x' })).toThrow();
    expect(() => svg('rect', { 'xlink:href': '#a' })).toThrow();
    expect(() => svg('a', { href: 'javascript:alert(1)' })).toThrow();
    for (const t of ['script', 'foreignObject', 'animate', 'set', 'animateMotion', 'animateTransform', 'iframe']) {
      expect(() => svg(t), t).toThrow();
    }
    let n = 0;
    svg('rect', { onclick: () => n++ }).dispatchEvent(new Event('click'));
    expect(n).toBe(1);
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
