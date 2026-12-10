// Schermata "Sblocca di piu'": cosa fa ogni livello (Gratis, Casa, Tecnico), i bottoni per comprare (solo se il
// negozio e' aperto: i prezzi stanno sulla pagina del negozio, non qui) e l'importazione di una licenza.
import { apriLink, importaLicenza, scegliFile } from './api.js';
import { el } from './dom.js';
import { almeno, passoHome } from './formato.js';
import { avviso, disegnaBarra, testoMotivoLicenza } from './main.js';
import { mentreOccupato } from './occupato.js';
import { registraSchermata, vaiA, bottone } from './schermate-cliente.js';
import { t } from './lingua.js';

const LIVELLI = () => [
  { nome: t('sblocca.gratis.nome'), voci: [1, 2, 3].map((i) => t(`sblocca.gratis.voci.${i}`)) },
  { nome: t('sblocca.casa.nome'), voci: [1, 2, 3, 4, 5].map((i) => t(`sblocca.casa.voci.${i}`)) },
  { nome: t('sblocca.tecnico.nome'), voci: [1, 2, 3, 4, 5].map((i) => t(`sblocca.tecnico.voci.${i}`)) },
];

// Scelta del file e importazione (con l'UAC) sono un'operazione sola: mentre e' in corso ogni bottone e' spento,
// cosi' un doppio clic non apre due scelte ne' due richieste di permesso.
export async function importaDaFile(ctx) {
  try {
    const stato = await mentreOccupato((async () => {
      const percorso = await scegliFile({ filters: [{ name: t('sblocca.filtroLicenza'), extensions: ['lic'] }] });
      return percorso ? importaLicenza(percorso) : null;
    })());
    if (!stato) return;
    ctx.stato = stato;
  } catch (e) {
    avviso(e.codice === 'uac_rifiutato' ? t('errori.uacRifiutato') : e.message);
    return;
  }
  disegnaBarra(ctx);
  // Con un livello sopra Gratis si va alla home di quel livello; altrimenti si spiega perche' non e' valida.
  if (almeno(ctx.stato, 'casa')) vaiA(ctx, passoHome(ctx.stato));
  else avviso(testoMotivoLicenza(ctx.stato?.motivo_licenza) || t('sblocca.licenzaNonValida'));
}

function schermataSblocca(ctx) {
  const negozio = ctx.stato?.negozio === true;
  return el('section', { class: 'schermata sblocca' },
    el('h1', {}, t('sblocca.titolo')),
    el('p', {}, t('sblocca.intro')),
    el('div', { class: 'livelli' }, LIVELLI().map((l) => el('div', { class: 'livello-scheda' },
      el('h2', {}, l.nome),
      el('ul', {}, l.voci.map((v) => el('li', {}, v)))))),
    el('div', { class: 'azioni' },
      negozio ? bottone(t('sblocca.compraCasa'), () => apriLink('negozio-casa')) : null,
      negozio ? bottone(t('sblocca.compraTecnico'), () => apriLink('negozio-tecnico')) : null,
      bottone(t('sblocca.hoLicenza'), () => importaDaFile(ctx), { class: negozio ? 'secondario' : '' })),
    el('div', { class: 'azioni' },
      bottone(t('comune.indietro'), () => vaiA(ctx, passoHome(ctx.stato)), { class: 'secondario' })));
}

registraSchermata('sblocca', schermataSblocca);
