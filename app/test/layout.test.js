import { describe, it, expect } from 'vitest';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const UI = join(dirname(fileURLToPath(import.meta.url)), '..', 'ui');
const css = readFileSync(join(UI, 'stile.css'), 'utf8');

describe('layout maschere guidate 0.6.5', () => {
  it('guidata-fit senza scrollbar di pagina, risultati scorrevoli', () => {
    expect(css).toMatch(/#schermo\.guidata-fit \{[^}]*overflow: hidden/);
    expect(css).toMatch(/#schermo \{ flex: 1; overflow: auto/);
    expect(css).toContain('.piano-elenco');
    expect(css).toContain('clamp(');
  });
  it('niente unita sopra la baseline WebView2 105', () => {
    expect(css).not.toMatch(/100dvh|cqw|cqh|svh|lvh/);
  });
  it('attesa figurativa con reduced-motion', () => {
    expect(css).toContain('.monitor-cornice');
    expect(css).toContain('.componente.attiva .gira');
    expect(css).toMatch(/prefers-reduced-motion: reduce[\s\S]*\.linea-scansione/);
  });
});
