import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { el } from '../ui/js/dom.js';
import { testoFase, testoDisinstalla, pannelloApplica } from '../ui/js/avanzamento.js';
import { mentreOccupato } from '../ui/js/occupato.js';

let invoke;
let risposte;

// Il finto Rust: per ogni comando un valore, una funzione o un Error da rifiutare.
function rispondi(cmd) {
  const r = risposte[cmd];
  if (r instanceof Error) return Promise.reject(r);
  if (typeof r === 'function') return r();
  return Promise.resolve(r ?? null);
}

const chiamate = (cmd) => invoke.mock.calls.filter(([c]) => c === cmd);
const ferma = (radice) => [...radice.querySelectorAll('button')].find((b) => b.textContent.trim() === 'Ferma');
const fase = (radice) => radice.querySelector('.fase-applica').textContent;
const modifica = (indice, totale, titolo, tipo = 'servizio') => ({ fase: 'modifica', indice, totale, titolo, tipo });

function monta(opzioni) {
  const p = pannelloApplica(opzioni);
  document.getElementById('schermo').append(p.nodo);
  return p;
}

beforeEach(() => {
  vi.useFakeTimers();
  document.body.replaceChildren(el('main', { id: 'schermo' }));
  risposte = { avanzamento_applica: null, ferma_applica: true };
  invoke = vi.fn(rispondi);
  window.__TAURI__ = { core: { invoke } };
});

afterEach(() => {
  document.body.replaceChildren();
  vi.clearAllTimers();
  vi.useRealTimers();
});

describe('testoFase', () => {
  it('ripristino e modifica', () => {
    expect(testoFase({ fase: 'ripristino', indice: 0, totale: 8, titolo: '', tipo: '' })).toBe('Creo il punto di ripristino...');
    expect(testoFase({ fase: 'modifica', indice: 3, totale: 8, titolo: 'Pulisci' })).toBe('Modifica 3 di 8: Pulisci');
  });

  it('niente testo per avanzamenti non validi', () => {
    expect(testoFase(null)).toBeNull();
    expect(testoFase({})).toBeNull();
    expect(testoFase({ fase: 'modifica', indice: 0, totale: 8 })).toBeNull();
    expect(testoFase({ fase: 'modifica', indice: 9, totale: 8, titolo: 'x' })).toBeNull();
    expect(testoFase({ fase: 'modifica', indice: 1.5, totale: 8, titolo: 'x' })).toBeNull();
    expect(testoFase({ fase: 'modifica', indice: 1, totale: 8, titolo: 3 })).toBeNull();
    expect(testoFase({ fase: 'altro', indice: 1, totale: 8, titolo: 'x' })).toBeNull();
    expect(testoFase('ripristino')).toBeNull();
  });
});

describe('testoDisinstalla', () => {
  it('solo per le disinstallazioni', () => {
    expect(testoDisinstalla({ tipo: 'disinstalla', titolo: 'Disinstalla Foo Bar' }))
      .toBe("Si e' aperta la finestra di rimozione di Foo Bar: se ti chiede qualcosa, rispondi li'.");
    expect(testoDisinstalla({ tipo: 'disinstalla', titolo: 'Foo Bar' }))
      .toBe("Si e' aperta la finestra di rimozione di Foo Bar: se ti chiede qualcosa, rispondi li'.");
    expect(testoDisinstalla({ tipo: 'servizio', titolo: 'Disinstalla Foo' })).toBeNull();
    expect(testoDisinstalla({ tipo: 'pulizia', titolo: 'x' })).toBeNull();
    expect(testoDisinstalla(null)).toBeNull();
  });

  it('usa il nome del programma quando c e', () => {
    // Il titolo e' tradotto, il nome no: col nome si usa quello, anche se il titolo
    // non comincia col prefisso italiano.
    expect(testoDisinstalla({ tipo: 'disinstalla', titolo: 'Uninstall Foo Bar', nome: 'Foo Bar' }))
      .toBe("Si e' aperta la finestra di rimozione di Foo Bar: se ti chiede qualcosa, rispondi li'.");
    expect(testoDisinstalla({ tipo: 'disinstalla', titolo: 'Disinstalla Altro', nome: 'Foo Bar' }))
      .toBe("Si e' aperta la finestra di rimozione di Foo Bar: se ti chiede qualcosa, rispondi li'.");
    // Nome vuoto o non testo: ripiego legacy sul titolo.
    expect(testoDisinstalla({ tipo: 'disinstalla', titolo: 'Disinstalla Foo Bar', nome: '' }))
      .toBe("Si e' aperta la finestra di rimozione di Foo Bar: se ti chiede qualcosa, rispondi li'.");
    expect(testoDisinstalla({ tipo: 'disinstalla', titolo: 'Disinstalla Foo Bar', nome: 3 }))
      .toBe("Si e' aperta la finestra di rimozione di Foo Bar: se ti chiede qualcosa, rispondi li'.");
    expect(testoDisinstalla({ tipo: 'disinstalla', nome: 'Foo Bar' }))
      .toBe("Si e' aperta la finestra di rimozione di Foo Bar: se ti chiede qualcosa, rispondi li'.");
    expect(testoDisinstalla({ tipo: 'disinstalla', nome: '' })).toBeNull();
  });
});

describe('pannelloApplica', () => {
  it('mostra titolo, fase iniziale e niente Ferma', () => {
    const { nodo } = monta({ titolo: 'Applico le modifiche scelte', frasi: ['uno'] });
    expect(nodo.querySelector('.attesa-titolo').textContent).toContain('Applico le modifiche scelte');
    const p = nodo.querySelector('p.fase-applica');
    expect(p.getAttribute('aria-live')).toBe('polite');
    expect(p.textContent).toBe('Preparo le modifiche...');
    expect(nodo.querySelector('p.stato-ferma')).toBeTruthy();
    expect(ferma(nodo)).toBeUndefined();
  });

  it("legge l'avanzamento ogni secondo", async () => {
    let n = 0;
    risposte.avanzamento_applica = () => { n += 1; return Promise.resolve(modifica(n, 8, `Voce ${n}`)); };
    const { nodo } = monta();
    await vi.advanceTimersByTimeAsync(1000);
    expect(chiamate('avanzamento_applica')).toHaveLength(1);
    expect(fase(nodo)).toBe('Modifica 1 di 8: Voce 1');
    await vi.advanceTimersByTimeAsync(2000);
    expect(chiamate('avanzamento_applica')).toHaveLength(3);
    expect(fase(nodo)).toBe('Modifica 3 di 8: Voce 3');
  });

  it("Ferma nascosto finche' non arriva il primo avanzamento", async () => {
    const { nodo } = monta();
    await vi.advanceTimersByTimeAsync(3000);
    expect(chiamate('avanzamento_applica')).toHaveLength(3);
    expect(ferma(nodo)).toBeUndefined();
    expect(fase(nodo)).toBe('Preparo le modifiche...');
    risposte.avanzamento_applica = { fase: 'ripristino', indice: 0, totale: 4, titolo: '', tipo: '' };
    await vi.advanceTimersByTimeAsync(1000);
    expect(fase(nodo)).toBe('Creo il punto di ripristino...');
    expect(ferma(nodo)).toBeTruthy();
    expect(ferma(nodo).classList.contains('secondario')).toBe(true);
    await vi.advanceTimersByTimeAsync(2000);
    expect(nodo.querySelectorAll('button')).toHaveLength(1);
  });

  it('un avanzamento non valido non mostra Ferma', async () => {
    risposte.avanzamento_applica = { fase: 'modifica', indice: 0, totale: 8, titolo: 'x', tipo: '' };
    const { nodo } = monta();
    await vi.advanceTimersByTimeAsync(2000);
    expect(ferma(nodo)).toBeUndefined();
    expect(fase(nodo)).toBe('Preparo le modifiche...');
  });

  it('Ferma resta acceso mentre il motore lavora', async () => {
    let concludi;
    const lavoro = mentreOccupato(new Promise((r) => { concludi = r; }));
    const altro = el('button', {}, 'Altro');
    document.getElementById('schermo').append(altro);
    risposte.avanzamento_applica = modifica(1, 2, 'Prima');
    const { nodo } = monta();
    await vi.advanceTimersByTimeAsync(1000);
    expect(altro.disabled).toBe(true);
    expect(ferma(nodo).disabled).toBe(false);
    // Un altro giro di occupato (per esempio un bottone nuovo) non lo spegne.
    const altro2 = mentreOccupato(Promise.resolve());
    expect(ferma(nodo).disabled).toBe(false);
    await altro2;
    concludi();
    await lavoro;
    expect(altro.disabled).toBe(false);
    expect(ferma(nodo).disabled).toBe(false);
  });

  it('dopo Ferma il bottone si spegne e la schermata lo dice', async () => {
    risposte.avanzamento_applica = modifica(1, 2, 'Prima');
    const { nodo } = monta();
    await vi.advanceTimersByTimeAsync(1000);
    ferma(nodo).click();
    expect(ferma(nodo).disabled).toBe(true);
    expect(nodo.querySelector('.stato-ferma').textContent).toBe('Mi fermo appena finisce la modifica in corso...');
    await vi.advanceTimersByTimeAsync(0);
    expect(chiamate('ferma_applica')).toHaveLength(1);
    ferma(nodo).click();
    expect(chiamate('ferma_applica')).toHaveLength(1);
    expect(ferma(nodo).disabled).toBe(true);
    expect(nodo.querySelector('.stato-ferma').textContent).toBe('Mi fermo appena finisce la modifica in corso...');
  });

  it("Ferma rifiutato dice che non riesce a fermare e riaccende il bottone", async () => {
    risposte.avanzamento_applica = modifica(1, 2, 'Prima');
    risposte.ferma_applica = new Error('C:\\ProgramData\\x.continua: Accesso negato. (os error 5)');
    const p = monta();
    await vi.advanceTimersByTimeAsync(1000);
    ferma(p.nodo).click();
    await vi.advanceTimersByTimeAsync(0);
    expect(p.nodo.querySelector('.stato-ferma').textContent).toBe('Non riesco a fermare: le modifiche vanno avanti.');
    expect(p.nodo.textContent).not.toContain('os error');
    expect(ferma(p.nodo).disabled).toBe(false);
    // La richiesta di fermarsi resta: chi chiama non fa partire altro.
    expect(p.fermato()).toBe(true);
  });

  it("Ferma senza segnale da togliere, a lavoro in corso, dice che le modifiche vanno avanti", async () => {
    risposte.avanzamento_applica = modifica(2, 3, 'Seconda');
    risposte.ferma_applica = false;
    const p = monta();
    await vi.advanceTimersByTimeAsync(1000);
    expect(p.fermato()).toBe(false);
    ferma(p.nodo).click();
    expect(p.fermato()).toBe(true);
    await vi.advanceTimersByTimeAsync(0);
    expect(p.nodo.querySelector('.stato-ferma').textContent).toBe('Non posso fermare adesso: le modifiche vanno avanti.');
    expect(ferma(p.nodo).disabled).toBe(true);
  });

  it("Ferma senza segnale da togliere, a lavoro finito, dice che le modifiche sono finite", async () => {
    let rispondiFerma;
    risposte.avanzamento_applica = modifica(2, 2, 'Ultima');
    risposte.ferma_applica = () => new Promise((r) => { rispondiFerma = r; });
    const p = monta();
    await vi.advanceTimersByTimeAsync(1000);
    ferma(p.nodo).click();
    await vi.advanceTimersByTimeAsync(0);
    p.finito();
    rispondiFerma(false);
    await vi.advanceTimersByTimeAsync(0);
    expect(p.nodo.querySelector('.stato-ferma').textContent).toBe("Le modifiche sono gia' finite.");
  });

  it('fermato() e\' falso finche\' Ferma non e\' premuto', async () => {
    const p = monta();
    expect(p.fermato()).toBe(false);
    p.chiudi();
    expect(p.fermato()).toBe(false);
  });

  it('finito() toglie Ferma e l\'avviso, smette di leggere e dice la misura', async () => {
    risposte.avanzamento_applica = modifica(2, 2, 'Disinstalla Foo', 'disinstalla');
    const p = monta();
    await vi.advanceTimersByTimeAsync(1000);
    ferma(p.nodo).click();
    await vi.advanceTimersByTimeAsync(0);
    expect(ferma(p.nodo)).toBeTruthy();
    expect(p.nodo.querySelector('.nota-disinstalla')).toBeTruthy();
    p.finito();
    expect(fase(p.nodo)).toBe('Misuro di nuovo il PC per il confronto...');
    expect(ferma(p.nodo)).toBeUndefined();
    expect(p.nodo.querySelector('.nota-disinstalla')).toBeNull();
    expect(p.nodo.querySelector('.stato-ferma').textContent).toBe('');
    const letture = chiamate('avanzamento_applica').length;
    risposte.avanzamento_applica = modifica(1, 2, 'Altro');
    await vi.advanceTimersByTimeAsync(3000);
    expect(chiamate('avanzamento_applica')).toHaveLength(letture);
    expect(fase(p.nodo)).toBe('Misuro di nuovo il PC per il confronto...');
    expect(ferma(p.nodo)).toBeUndefined();
    p.finito('Altro testo');
    expect(fase(p.nodo)).toBe('Altro testo');
  });

  it('una lettura in volo prima di finito() non rimette Ferma', async () => {
    let rispondiLettura;
    risposte.avanzamento_applica = () => new Promise((r) => { rispondiLettura = r; });
    const p = monta();
    await vi.advanceTimersByTimeAsync(1000);
    p.finito();
    rispondiLettura(modifica(1, 2, 'Prima'));
    await vi.advanceTimersByTimeAsync(0);
    expect(ferma(p.nodo)).toBeUndefined();
    expect(fase(p.nodo)).toBe('Misuro di nuovo il PC per il confronto...');
  });

  it("null dopo un avanzamento valido tiene l'ultimo testo", async () => {
    risposte.avanzamento_applica = modifica(2, 5, 'Seconda');
    const { nodo } = monta();
    await vi.advanceTimersByTimeAsync(1000);
    expect(fase(nodo)).toBe('Modifica 2 di 5: Seconda');
    for (const rotto of [null, {}, { fase: 'modifica', indice: 7, totale: 5, titolo: 'x' }, 'testo', 42]) {
      risposte.avanzamento_applica = rotto;
      await vi.advanceTimersByTimeAsync(1000);
      expect(fase(nodo)).toBe('Modifica 2 di 5: Seconda');
      expect(ferma(nodo)).toBeTruthy();
    }
    expect(nodo.querySelector('[role="alert"]')).toBeNull();
    expect(nodo.querySelector('.stato-ferma').textContent).toBe('');
  });

  it('un avanzamento rifiutato non rompe niente', async () => {
    risposte.avanzamento_applica = new Error('file rotto');
    const { nodo } = monta();
    await vi.advanceTimersByTimeAsync(1000);
    expect(fase(nodo)).toBe('Preparo le modifiche...');
    expect(nodo.textContent).not.toContain('file rotto');
    risposte.avanzamento_applica = modifica(1, 3, 'Prima');
    await vi.advanceTimersByTimeAsync(1000);
    expect(chiamate('avanzamento_applica')).toHaveLength(2);
    expect(fase(nodo)).toBe('Modifica 1 di 3: Prima');
  });

  it('smette di leggere quando la schermata sparisce', async () => {
    const { nodo } = monta();
    await vi.advanceTimersByTimeAsync(2000);
    nodo.remove();
    await vi.advanceTimersByTimeAsync(2000);
    expect(vi.getTimerCount()).toBe(0);
    const prima = chiamate('avanzamento_applica').length;
    await vi.advanceTimersByTimeAsync(5000);
    expect(chiamate('avanzamento_applica')).toHaveLength(prima);
  });

  it('chiudi() ferma la lettura', async () => {
    const { nodo, chiudi } = monta();
    await vi.advanceTimersByTimeAsync(1000);
    chiudi();
    risposte.avanzamento_applica = modifica(1, 3, 'Prima');
    await vi.advanceTimersByTimeAsync(5000);
    expect(chiamate('avanzamento_applica')).toHaveLength(1);
    expect(fase(nodo)).toBe('Preparo le modifiche...');
  });

  it('disinstalla mostra il suggerimento e la modifica dopo lo toglie', async () => {
    risposte.avanzamento_applica = modifica(1, 2, 'Disinstalla Foo Bar', 'disinstalla');
    const { nodo } = monta();
    await vi.advanceTimersByTimeAsync(1000);
    expect(nodo.querySelector('p.nota-disinstalla').textContent)
      .toBe("Si e' aperta la finestra di rimozione di Foo Bar: se ti chiede qualcosa, rispondi li'.");
    // Un avanzamento rotto non lo toglie.
    risposte.avanzamento_applica = null;
    await vi.advanceTimersByTimeAsync(1000);
    expect(nodo.querySelector('p.nota-disinstalla')).toBeTruthy();
    risposte.avanzamento_applica = modifica(2, 2, 'Pulisci');
    await vi.advanceTimersByTimeAsync(1000);
    expect(nodo.querySelector('p.nota-disinstalla')).toBeNull();
    expect(fase(nodo)).toBe('Modifica 2 di 2: Pulisci');
  });

  it('il titolo dal motore resta testo', async () => {
    risposte.avanzamento_applica = modifica(1, 1, '<b>x</b>', 'disinstalla');
    const { nodo } = monta();
    await vi.advanceTimersByTimeAsync(1000);
    expect(fase(nodo)).toBe('Modifica 1 di 1: <b>x</b>');
    expect(nodo.querySelector('b')).toBeNull();
    expect(nodo.querySelector('.nota-disinstalla').textContent).toContain('<b>x</b>');
  });
});
