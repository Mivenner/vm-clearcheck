import { describe, it, expect, beforeAll, afterAll } from 'vitest';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

const SCRIPT = resolve(__dirname, '../../scripts/nuova-licenza.mjs');
let cartella;

function esegui(...args) {
  return spawnSync(process.execPath, [SCRIPT, ...args], { encoding: 'utf8' });
}

function emetti(nome, ...extra) {
  return esegui('emetti', '--chiave', join(cartella, 'vmcc-privata.key'), '--nome', 'Prova', '--uscita', join(cartella, nome), ...extra);
}

function dati(nome) {
  const file = JSON.parse(readFileSync(join(cartella, nome), 'utf8'));
  return JSON.parse(Buffer.from(file.licenza, 'base64').toString('utf8'));
}

describe('scripts/nuova-licenza.mjs --livello', () => {
  beforeAll(() => {
    // fuori da qualsiasi repository git: genera-chiavi lo rifiuta
    cartella = mkdtempSync(join(tmpdir(), 'vmcc-lic-'));
    expect(esegui('genera-chiavi', '--cartella', join(cartella, 'k')).status).toBe(0);
    cartella = join(cartella, 'k');
  });
  afterAll(() => rmSync(resolve(cartella, '..'), { recursive: true, force: true }));

  it('casa: permessi casa e scadenza 2099-12-31', () => {
    expect(emetti('casa.lic', '--livello', 'casa').status).toBe(0);
    const d = dati('casa.lic');
    expect(d.permessi).toEqual(['casa']);
    expect(d.scadenza).toBe('2099-12-31');
  });

  it('tecnico: permessi tecnico e durata in mesi', () => {
    expect(emetti('t.lic', '--livello', 'tecnico', '--mesi', '24').status).toBe(0);
    const d = dati('t.lic');
    expect(d.permessi).toEqual(['tecnico']);
    expect(d.scadenza).not.toBe('2099-12-31');
    expect(Number(d.scadenza.slice(0, 4)) - Number(d.emessa.slice(0, 4))).toBeGreaterThanOrEqual(1);
  });

  it('errori con gli stessi messaggi dello strumento Rust', () => {
    const a = emetti('x1.lic', '--livello', 'casa', '--permessi', 'a');
    expect(a.status).toBe(2);
    expect(a.stderr).toContain('--livello non si usa insieme a --permessi.');
    const b = emetti('x2.lic', '--livello', 'casa', '--mesi', '12');
    expect(b.status).toBe(2);
    expect(b.stderr).toContain('--livello casa non si usa insieme a --mesi: la licenza Casa non scade.');
    const c = emetti('x3.lic', '--livello', 'oro');
    expect(c.status).toBe(2);
    expect(c.stderr).toContain('--livello vuole casa o tecnico.');
    const d = emetti('x4.lic', '--permessi', 'casaa');
    expect(d.status).toBe(2);
    expect(d.stderr).toContain('--permessi vuole solo casa o tecnico');
    // Dimenticare --livello casa non emette una Tecnico in silenzio.
    const e = emetti('x5.lic');
    expect(e.status).toBe(2);
    expect(e.stderr).toContain('--livello o --permessi obbligatorio: scegli casa o tecnico.');
  });
});
