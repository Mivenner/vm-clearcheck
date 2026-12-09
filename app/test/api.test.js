import { describe, it, expect, vi, beforeEach } from 'vitest';
import * as api from '../ui/js/api.js';

let invoke, dialog;
beforeEach(() => {
  invoke = vi.fn();
  dialog = { open: vi.fn(), save: vi.fn() };
  window.__TAURI__ = { core: { invoke }, dialog };
});

describe('api', () => {
  it('api_motore_errore_diventa_eccezione', async () => {
    invoke.mockRejectedValue('x');
    const p = api.motore({ tipo: 'misura' });
    await expect(p).rejects.toBeInstanceOf(Error);
    await expect(p).rejects.toThrow('x');
  });

  it('rifiuto_con_codice_diventa_Error_con_codice', async () => {
    invoke.mockRejectedValue('uac_rifiutato::Serve il permesso di amministratore: nessuna modifica fatta.');
    const p = api.motore({ tipo: 'applica' });
    await expect(p).rejects.toBeInstanceOf(Error);
    await expect(p).rejects.toMatchObject({
      codice: 'uac_rifiutato',
      message: 'Serve il permesso di amministratore: nessuna modifica fatta.',
    });
    // Anche un Error gia' pronto col prefisso nel messaggio viene staccato.
    invoke.mockRejectedValue(new Error('uac_rifiutato::Serve il permesso di amministratore: nessuna modifica fatta.'));
    await expect(api.motore({ tipo: 'applica' })).rejects.toMatchObject({
      codice: 'uac_rifiutato',
      message: 'Serve il permesso di amministratore: nessuna modifica fatta.',
    });
  });

  it('motore_aggiunge_la_lingua_attiva', async () => {
    invoke.mockResolvedValue({ ok: true });
    await api.motore({ tipo: 'misura' });
    expect(invoke).toHaveBeenCalledWith('motore', { richiesta: { tipo: 'misura', lingua: 'it' } });
  });

  it('rifiuto_gia_Error_mantiene_il_messaggio', async () => {
    invoke.mockRejectedValue(new Error('y'));
    await expect(api.statoApp()).rejects.toThrow('y');
  });

  it('busta_con_errori_viene_restituita', async () => {
    const busta = { ok: false, errori: ['guasto'], dati: null, avvisi: [] };
    invoke.mockResolvedValue(busta);
    await expect(api.motore({ tipo: 'misura' })).resolves.toBe(busta);
    expect(invoke).toHaveBeenCalledWith('motore', { richiesta: { tipo: 'misura', lingua: 'it' } });
  });

  it('comandi_passano_gli_argomenti_giusti', async () => {
    invoke.mockResolvedValue({});
    await api.statoApp();
    expect(invoke).toHaveBeenLastCalledWith('stato_app', {});
    await api.ricaricaLicenza();
    expect(invoke).toHaveBeenLastCalledWith('ricarica_licenza', {});
    await api.importaLicenza('C:\\a.lic');
    expect(invoke).toHaveBeenLastCalledWith('importa_licenza', { percorso: 'C:\\a.lic' });
    await api.apriPercorso('C:\\x');
    expect(invoke).toHaveBeenLastCalledWith('apri_percorso', { percorso: 'C:\\x' });
    await api.salvaCopia('o', 'd');
    expect(invoke).toHaveBeenLastCalledWith('salva_copia', { origine: 'o', destinazione: 'd' });
    await api.apriLink('rescuezilla');
    expect(invoke).toHaveBeenLastCalledWith('apri_link', { id: 'rescuezilla' });
  });

  it('dialoghi', async () => {
    dialog.open.mockResolvedValue('a');
    dialog.save.mockResolvedValue('b');
    expect(await api.scegliFile({ multiple: false })).toBe('a');
    expect(dialog.open).toHaveBeenCalledWith({ multiple: false });
    expect(await api.scegliDestinazione({})).toBe('b');
  });

  it('dialoghi_errori_diventano_Error', async () => {
    dialog.open.mockRejectedValue('no');
    await expect(api.scegliFile({})).rejects.toThrow('no');
    delete window.__TAURI__;
    await expect(api.scegliDestinazione({})).rejects.toBeInstanceOf(Error);
  });

  it('senza_tauri_errore_italiano', async () => {
    delete window.__TAURI__;
    await expect(api.statoApp()).rejects.toThrow(/Tauri|applicazione/i);
  });
});
