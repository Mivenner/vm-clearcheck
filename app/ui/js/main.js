// Avvio dell'interfaccia: stato dell'app (modalita' e licenza), flusso, benvenuto.
// Task 8 aggiunge qui il badge della modalita' e il menu (Tecnico, Storico).
import { statoApp } from './api.js';
import { creaFlusso } from './flusso.js';
import { vaiA } from './schermate-cliente.js';

const STATO_PREDEFINITO = { modalita: 'cliente', tecnico: null, motivo_licenza: null };

export async function avvia() {
  let stato;
  try {
    stato = await statoApp();
  } catch (e) {
    // Senza stato si resta in modalita' Cliente: e' quella predefinita.
    stato = { ...STATO_PREDEFINITO, motivo_licenza: e.message };
  }
  const ctx = { flusso: creaFlusso(), stato, dati: {} };
  vaiA(ctx, 'benvenuto');
  return ctx;
}

avvia();
