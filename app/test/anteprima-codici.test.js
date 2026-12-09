// Anteprima con Tauri finto dei codici multilingua (Fase 2/3): la schermata compone i
// testi dai codici (motivo di licenza, Ferma, disinstalla col nome) e nessuna chiave
// grezza di it.json finisce sullo schermo.
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { el } from '../ui/js/dom.js';
import { avvia } from '../ui/js/main.js';
import { vaiA } from '../ui/js/schermate-cliente.js';
import { pannelloApplica } from '../ui/js/avanzamento.js';

const itJson = JSON.parse(readFileSync(join(dirname(fileURLToPath(import.meta.url)), '..', 'ui', 'lingue', 'it.json'), 'utf8'));

const schermo = () => document.getElementById('schermo');

// Nessuna chiave di it.json (es. "licenza.motivo.scaduta") deve comparire come testo.
function nessunaChiaveGrezza() {
  const testo = document.body.textContent;
  for (const chiave of Object.keys(itJson)) {
    expect(testo, `chiave grezza a schermo: ${chiave}`).not.toContain(chiave);
  }
}

beforeEach(() => {
  document.body.replaceChildren(
    el('header', { class: 'barra' }, el('span', { id: 'modalita', class: 'badge' }, ''), el('span', { id: 'licenza' })),
    el('p', { id: 'avviso-licenza', hidden: true }),
    el('nav', { id: 'menu' }),
    el('main', { id: 'schermo' }),
    el('select', { id: 'lingua' }));
  const risposte = {
    stato_app: {
      livello: 'gratis', modalita: 'cliente', negozio: false, tecnico: null, intestatario: null,
      motivo_licenza: { codice: 'scaduta', data: '2026-12-04', dettaglio: null },
      versione: '0.5.3', portatile: false, aggiornamenti_disponibili: false, confronto: null,
    },
    avanzamento_applica: { fase: 'modifica', indice: 1, totale: 2, titolo: 'Uninstall Foo Bar', tipo: 'disinstalla', nome: 'Foo Bar' },
    ferma_applica: true,
  };
  const invoke = vi.fn((cmd, args) => {
    if (cmd === 'motore') {
      // Ogni richiesta al motore porta la lingua attiva.
      expect(args.richiesta.lingua).toBe('it');
      return Promise.resolve({ strumento: 'VM ClearCheck', versione: '0.5.3', comando: args.richiesta.tipo, ok: true, dati: null, errori: [], avvisi: [] });
    }
    return Promise.resolve(risposte[cmd] ?? null);
  });
  window.__TAURI__ = { core: { invoke }, dialog: { open: vi.fn(), save: vi.fn() } };
});

afterEach(() => {
  vi.useRealTimers();
});

describe('anteprima codici', () => {
  it('avviso_licenza_scaduta_composto_dal_codice', async () => {
    await avvia();
    const avviso = document.getElementById('avviso-licenza');
    expect(avviso.hidden).toBe(false);
    // Testo italiano identico a quello che Rust produceva prima dei codici.
    expect(avviso.textContent).toBe('Licenza scaduta il 04/12/2026.');
    nessunaChiaveGrezza();
  });

  it('prima_dopo_voce_fermata_dal_codice', async () => {
    const ctx = await avvia();
    ctx.dati = {
      sessione: {
        voci: [
          { id_azione: 'pulizia-cestino', titolo: 'Svuota il Cestino', esito: 'fatto', errore: null },
          { id_azione: 'disinstalla-foo', titolo: 'Disinstalla Foo Bar', esito: 'saltato', errore: 'Fermato da te', codice: 'fermato_da_te' },
        ],
      },
      avvisiApplica: [],
    };
    vaiA(ctx, 'prima-dopo');
    expect(schermo().querySelector('.fallite')).toBeNull();
    const fermate = schermo().querySelector('.fermate');
    expect(fermate).toBeTruthy();
    expect([...fermate.querySelectorAll('ul > li')].map((l) => l.textContent)).toEqual(['Disinstalla Foo Bar']);
    nessunaChiaveGrezza();
  });

  it('avanzamento_disinstalla_col_nome', async () => {
    vi.useFakeTimers();
    const pannello = pannelloApplica();
    schermo().append(pannello.nodo);
    await vi.advanceTimersByTimeAsync(1000);
    expect(pannello.nodo.querySelector('.fase-applica').textContent).toBe('Modifica 1 di 2: Uninstall Foo Bar');
    expect(pannello.nodo.querySelector('.nota-disinstalla').textContent)
      .toBe("Si e' aperta la finestra di rimozione di Foo Bar: se ti chiede qualcosa, rispondi li'.");
    pannello.chiudi();
    nessunaChiaveGrezza();
  });
});
