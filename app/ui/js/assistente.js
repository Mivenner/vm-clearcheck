// Il pannello di Mike accanto al contenuto delle schermate guidate (benvenuto, misura, colloquio, piano).
import { el } from './dom.js';

export const FRASI_ASSISTENTE = {
  benvenuto: 'Ciao, sono Mike di vm technology. Ti aiuto a capire cosa rallenta questo PC e a sistemarlo, senza toccare i tuoi file.',
  misura: 'Sto guardando com\'e\' messo il computer. Non cambio nulla: guardo soltanto.',
  colloquio: 'Dimmi cosa ti da\' piu\' fastidio: cosi\' scelgo le modifiche giuste per te.',
  piano: 'Ecco cosa ti propongo. Ogni voce si puo\' togliere, e tutto si puo\' annullare dallo Storico.',
};

const DA_MISURARE = 'da misurare';
const numerico = (v) => typeof v === 'number' && Number.isFinite(v);

// Le voci del riepilogo del PC; "Punteggio" lo riempie conAssistente.
export function riepilogoPc(misura) {
  const m = misura && typeof misura === 'object' ? misura : {};
  return [
    {
      voce: 'Memoria',
      valore: numerico(m.ram_totale_gb) && numerico(m.ram_usata_pct)
        ? `${m.ram_totale_gb} GB (usata ${Math.round(m.ram_usata_pct)}%)` : DA_MISURARE,
    },
    { voce: 'Disco libero', valore: numerico(m.spazio_libero_gb) ? `${m.spazio_libero_gb} GB` : DA_MISURARE },
    { voce: 'Avvio', valore: numerico(m.avvio_s) ? `${Math.round(m.avvio_s)} s` : DA_MISURARE },
    { voce: 'Punteggio', valore: DA_MISURARE },
  ];
}

export function conAssistente(ctx, passo, ...contenuto) {
  const punteggio = ctx.dati?.punteggioPrima?.punteggio;
  const righe = riepilogoPc(ctx.dati?.misuraPrima);
  if (numerico(punteggio)) righe[righe.length - 1].valore = `${punteggio}/100`;
  const pannello = el('aside', { class: 'assistente' },
    el('img', { class: 'avatar', src: 'img/avatar.png', alt: 'Mike' }),
    el('p', { class: 'assistente-etichetta' }, 'ASSISTENTE VIRTUALE', el('br'), el('strong', {}, 'Mike')),
    el('div', { class: 'fumetto' }, FRASI_ASSISTENTE[passo]),
    el('dl', { class: 'riepilogo' }, righe.map((r) => el('div', {}, el('dt', {}, r.voce), el('dd', {}, r.valore)))));
  return el('div', { class: 'con-assistente' }, pannello, el('div', { class: 'scheda-principale' }, ...contenuto));
}
