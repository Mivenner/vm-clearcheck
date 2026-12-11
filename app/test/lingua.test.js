import { describe, it, expect } from 'vitest';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { t, applicaTesti, impostaLingua, linguaCorrente, chiaviLingua } from '../ui/js/lingua.js';

const UI = join(dirname(fileURLToPath(import.meta.url)), '..', 'ui');
const leggi = (percorso) => readFileSync(join(UI, percorso), 'utf8');
const itJson = JSON.parse(leggi('lingue/it.json'));

describe('lingua', () => {
  it('t_sostituisce_i_segnaposto', () => {
    expect(t('badge.casa', { nome: 'Mario' })).toBe('Casa: Mario');
    expect(t('piano.applica', { n: 3 })).toBe('Applica le modifiche scelte (3)');
  });

  it('t_sceglie_il_plurale', () => {
    expect(t('avvio.conferma', { n: 1 })).toContain('1 voce');
    expect(t('avvio.conferma', { n: 4 })).toContain('4 voci');
  });

  it('testi_dei_codici_identici_a_prima', () => {
    // I testi composti dai codici (UAC, motivi di licenza, Ferma) in italiano sono
    // gli stessi che Rust e il motore producevano prima dei codici.
    expect(t('errori.uacRifiutato')).toBe('Serve il permesso di amministratore: nessuna modifica fatta.');
    expect(t('apply.fermatoDaTe')).toBe('Fermato da te');
    expect(t('licenza.motivo.scaduta', { data: '04/12/2026' })).toBe('Licenza scaduta il 04/12/2026.');
    expect(t('licenza.motivo.nonAncoraValida', { data: '07/12/2026' })).toBe('Licenza non ancora valida: valida dal 07/12/2026.');
    expect(t('licenza.motivo.tecnicoScadutaCasa', { data: '01/01/2025' }))
      .toBe("La licenza Tecnico e' scaduta il 01/01/2025: ora e' attiva la licenza Casa.");
    expect(t('licenza.motivo.tecnicoNonValidaCasa'))
      .toBe("La licenza Tecnico non e' valida: ora e' attiva la licenza Casa.");
    expect(t('licenza.motivo.firma')).toBe('Firma della licenza non valida.');
    expect(t('licenza.motivo.formato', { dettaglio: 'contenuto illeggibile' }))
      .toBe('File di licenza non valido: contenuto illeggibile.');
    expect(t('licenza.motivo.chiaveMancante'))
      .toBe('Questa versione non contiene la chiave pubblica per verificare le licenze.');
    expect(t('licenza.motivo.troppoGrande')).toBe('File di licenza troppo grande.');
    expect(t('licenza.motivo.nessuna')).toBe('Nessuna licenza tecnico trovata.');
  });

  it('chiave_mancante_restituisce_la_chiave', () => {
    expect(t('chiave.che.non.esiste')).toBe('chiave.che.non.esiste');
  });

  it('lingua_senza_file_non_si_sceglie', () => {
    expect(impostaLingua('fr')).toBe(false);
    expect(linguaCorrente()).toBe('it');
    expect(impostaLingua('it')).toBe(true);
  });

  it('inglese_si_sceglie_e_traduce', () => {
    expect(impostaLingua('en')).toBe(true);
    expect(linguaCorrente()).toBe('en');
    expect(t('benvenuto.titolo')).toBe('Welcome');
    expect(t('badge.casa', { nome: 'Mario' })).toBe('Home: Mario');
    expect(t('apply.fermatoDaTe')).toBe('Stopped by you');
    expect(t('chiave.che.non.esiste')).toBe('chiave.che.non.esiste');
    expect(impostaLingua('it')).toBe(true);
    expect(t('benvenuto.titolo')).toBe('Benvenuto');
  });

  it('inglese_plurali_e_segnaposto', () => {
    impostaLingua('en');
    expect(t('avvio.conferma', { n: 1 })).toContain('1 startup entry');
    expect(t('avvio.conferma', { n: 4 })).toContain('4 startup entries');
    expect(t('piano.applica', { n: 3 })).toContain('(3)');
    impostaLingua('it');
  });

  it('annulla_sdoppiato_undo_e_cancel', () => {
    // Decisione 2026-12-09 (opzione A): «Undo» per annullare modifiche (Storico),
    // «Cancel» per chiudere i dialoghi Procedi/Annulla. In italiano entrambi «Annulla».
    expect(t('comune.annulla')).toBe('Annulla');
    expect(t('comune.annullaDialogo')).toBe('Annulla');
    impostaLingua('en');
    expect(t('comune.annulla')).toBe('Undo');
    expect(t('comune.annullaDialogo')).toBe('Cancel');
    impostaLingua('it');
  });

  it('dialogo_procedi_annulla_in_inglese_mostra_cancel', async () => {
    const { pannelloConferma } = await import('../ui/js/schermate-tecnico.js');
    impostaLingua('en');
    const nodo = document.createElement('div');
    document.body.replaceChildren(nodo);
    let proceduto = false;
    pannelloConferma(nodo, 'Apply the changes?', () => { proceduto = true; });
    const bottoni = [...nodo.querySelectorAll('button')].map((b) => b.textContent.trim());
    expect(bottoni).toEqual(['Continue', 'Cancel']);
    [...nodo.querySelectorAll('button')].find((b) => b.textContent.trim() === 'Cancel').click();
    expect(nodo.querySelector('.pannello-conferma')).toBeNull();
    expect(proceduto).toBe(false);
    impostaLingua('it');
  });

  it('applicaTesti_riempie_testo_e_attributi', () => {
    document.body.innerHTML = '<p data-t="benvenuto.titolo"></p><nav data-t-attr="aria-label:menu.aria"></nav>';
    applicaTesti();
    expect(document.querySelector('p').textContent).toBe('Benvenuto');
    expect(document.querySelector('nav').getAttribute('aria-label')).toBe('Menu');
  });
});

// Le chiavi usate nel codice: letterali t('...'), modelli t(`prefisso.${x}.suffisso`),
// concatenazioni 'prefisso.' + x e gli attributi data-t / data-t-attr dell'HTML.
function chiaviUsate() {
  const letterali = new Set();
  const modelli = [];
  const sorgenti = [
    ...readdirSync(join(UI, 'js')).filter((n) => n.endsWith('.js') && n !== 'lingua.js').map((n) => leggi(`js/${n}`)),
    leggi('index.html'),
  ];
  for (const sorgente of sorgenti) {
    for (const m of sorgente.matchAll(/\bt\(\s*'([^']+)'/g)) letterali.add(m[1]);
    for (const m of sorgente.matchAll(/\bt\(\s*"([^"]+)"/g)) letterali.add(m[1]);
    // Chiavi passate come dati (ternari, campi `chiave:`): ogni stringa a forma di chiave conta come usata.
    for (const m of sorgente.matchAll(/'([a-z][a-zA-Z0-9]*(?:\.[a-zA-Z0-9]+)+)'/g)) letterali.add(m[1]);
    for (const m of sorgente.matchAll(/\bt\(\s*`([^`]+)`/g)) {
      if (m[1].includes('${')) modelli.push(m[1]);
      else letterali.add(m[1]);
    }
    for (const m of sorgente.matchAll(/\bt\(\s*'([^']+)'\s*\+/g)) {
      letterali.delete(m[1]); // e' un prefisso da concatenare, non una chiave intera
      modelli.push(`${m[1]}\${}`);
    }
    for (const m of sorgente.matchAll(/data-t="([^"]+)"/g)) letterali.add(m[1]);
    for (const m of sorgente.matchAll(/data-t-attr="([^"]+)"/g)) {
      for (const parte of m[1].split(';')) letterali.add(parte.split(':')[1]?.trim());
    }
  }
  return { letterali, modelli };
}

const aRegex = (modello) => new RegExp(`^${modello.replace(/[.*+?^${}()|[\]\\]/g, '\\$&').replace(/\\\$\\\{[^}]*\\\}/g, '.+')}$`);

describe('parita delle chiavi', () => {
  it('ogni_chiave_usata_esiste_in_it', () => {
    const { letterali, modelli } = chiaviUsate();
    const chiavi = new Set(Object.keys(itJson));
    const mancanti = [...letterali].filter((c) => c && !chiavi.has(c));
    expect(mancanti).toEqual([]);
    for (const modello of modelli) {
      expect([...chiavi].some((c) => aRegex(modello).test(c)), modello).toBe(true);
    }
  });

  it('nessuna_chiave_inutilizzata_in_it', () => {
    const { letterali, modelli } = chiaviUsate();
    const regex = modelli.map(aRegex);
    const inutilizzate = Object.keys(itJson)
      .filter((c) => !letterali.has(c) && !regex.some((r) => r.test(c)));
    expect(inutilizzate).toEqual([]);
  });

  it('it_ed_en_hanno_le_stesse_chiavi', () => {
    const percorsoEn = join(UI, 'lingue/en.json');
    if (!existsSync(percorsoEn)) return; // l'inglese arriva nella fase 4
    const enJson = JSON.parse(readFileSync(percorsoEn, 'utf8'));
    expect(Object.keys(enJson).sort()).toEqual(Object.keys(itJson).sort());
  });

  it('chiaviLingua_elenca_le_chiavi_di_it', () => {
    expect(chiaviLingua('it').sort()).toEqual(Object.keys(itJson).sort());
  });

  it('moduli_js_identici_ai_json_sorgente', async () => {
    // I dizionari caricati dall'app sono moduli JS generati dai JSON (niente import JSON
    // con assertion, rifiutati dai WebView2 piu' datati): devono coincidere coi sorgenti.
    const itJs = (await import('../ui/lingue/it.js')).default;
    const enJs = (await import('../ui/lingue/en.js')).default;
    const enJson = JSON.parse(leggi('lingue/en.json'));
    expect(itJs).toEqual(itJson);
    expect(enJs).toEqual(enJson);
  });

  it('nessun_import_json_con_assertion_nell_interfaccia', () => {
    // Regressione 0.6.0: `import ... with { type: 'json' }` fa fallire l'intero grafo di
    // moduli sui WebView2 che non lo supportano e la finestra resta vuota.
    const sorgenti = readdirSync(join(UI, 'js')).filter((n) => n.endsWith('.js')).map((n) => leggi(`js/${n}`));
    for (const sorgente of sorgenti) {
      expect(sorgente).not.toMatch(/\bwith\s*\{\s*type\s*:\s*'json'\s*\}/);
      expect(sorgente).not.toMatch(/\bassert\s*\{\s*type\s*:\s*'json'\s*\}/);
      expect(sorgente).not.toMatch(/from\s+'[^']+\.json'/);
    }
  });
});
