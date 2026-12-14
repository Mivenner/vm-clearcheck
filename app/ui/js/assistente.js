// Il pannello di Mike accanto al contenuto delle schermate guidate (benvenuto, misura, colloquio, piano).
import { el } from './dom.js';
import { t } from './lingua.js';

export function frasiAssistente() {
  return {
    benvenuto: t('assistente.benvenuto'),
    misura: t('assistente.misura'),
    colloquio: t('assistente.colloquio'),
    'colloquio-generica': t('assistente.colloquioGenerica'),
    piano: t('assistente.piano'),
  };
}
export const FRASI_ASSISTENTE = frasiAssistente();

const DA_MISURARE = () => t('assistente.daMisurare');
const numerico = (v) => typeof v === 'number' && Number.isFinite(v);

// Le voci del riepilogo del PC; "Punteggio" lo riempie conAssistente.
export function riepilogoPc(misura) {
  const m = misura && typeof misura === 'object' ? misura : {};
  return [
    {
      voce: t('assistente.memoria'),
      valore: numerico(m.ram_totale_gb) && numerico(m.ram_usata_pct)
        ? t('assistente.memoriaValore', { gb: m.ram_totale_gb, pct: Math.round(m.ram_usata_pct) }) : DA_MISURARE(),
    },
    { voce: t('assistente.discoLibero'), valore: numerico(m.spazio_libero_gb) ? t('assistente.discoValore', { gb: m.spazio_libero_gb }) : DA_MISURARE() },
    { voce: t('assistente.avvio'), valore: numerico(m.avvio_s) ? t('assistente.avvioValore', { s: Math.round(m.avvio_s) }) : DA_MISURARE() },
    { voce: t('assistente.punteggio'), valore: DA_MISURARE() },
  ];
}

export function conAssistente(ctx, passo, ...contenuto) {
  // Nel percorso generico niente "fastidio": il flusso salta gia' la domanda,
  // anche il fumetto deve dire la stessa cosa.
  if (passo === 'colloquio' && ctx.dati?.percorso === 'generica') passo = 'colloquio-generica';
  const punteggio = ctx.dati?.punteggioPrima?.punteggio;
  const righe = riepilogoPc(ctx.dati?.misuraPrima);
  if (numerico(punteggio)) righe[righe.length - 1].valore = `${punteggio}/100`;
  const pannello = el('aside', { class: 'assistente' },
    el('img', { class: 'avatar', src: 'img/avatar.png', alt: 'Mike' }),
    el('p', { class: 'assistente-etichetta' }, t('assistente.etichetta'), el('br'), el('strong', {}, 'Mike')),
    el('div', { class: 'fumetto' }, frasiAssistente()[passo]),
    el('dl', { class: 'riepilogo' }, righe.map((r) => el('div', {}, el('dt', {}, r.voce), el('dd', {}, r.valore)))));
  return el('div', { class: 'con-assistente' }, pannello, el('div', { class: 'scheda-principale' }, ...contenuto));
}
