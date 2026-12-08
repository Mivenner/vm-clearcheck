// Schermata "Sblocca di piu'": cosa fa ogni livello (Gratis, Casa, Tecnico), i bottoni per comprare (solo se il
// negozio e' aperto: i prezzi stanno sulla pagina del negozio, non qui) e l'importazione di una licenza.
import { apriLink, importaLicenza, scegliFile } from './api.js';
import { el } from './dom.js';
import { almeno, passoHome } from './formato.js';
import { avviso, disegnaBarra } from './main.js';
import { mentreOccupato } from './occupato.js';
import { registraSchermata, vaiA, bottone } from './schermate-cliente.js';

const LIVELLI = [
  {
    nome: 'Gratis',
    voci: [
      'Misura del PC e punteggio.',
      'Percorso guidato con il piano di azioni sicure.',
      'Report della sessione e storico delle modifiche.',
    ],
  },
  {
    nome: 'Casa',
    voci: [
      'Tutto il Gratis.',
      "Avvio, programmi, pulizia, prestazioni, salute dei dischi, ripara Windows e passaggio a SSD.",
      'Aggiornamenti dell\'app.',
      'Durata: senza scadenza.',
      'Uso: solo sui PC di casa, la licenza e\' personale.',
    ],
  },
  {
    nome: 'Tecnico',
    voci: [
      'Tutto il Casa.',
      'Registro, rete, consigli e report per i clienti.',
      'Piano completo con le azioni di ogni livello.',
      'Durata: 12 mesi.',
      'Uso: anche sui PC dei clienti, senza limite.',
    ],
  },
];

// Scelta del file e importazione (con l'UAC) sono un'operazione sola: mentre e' in corso ogni bottone e' spento,
// cosi' un doppio clic non apre due scelte ne' due richieste di permesso.
export async function importaDaFile(ctx) {
  try {
    const stato = await mentreOccupato((async () => {
      const percorso = await scegliFile({ filters: [{ name: 'Licenza', extensions: ['lic'] }] });
      return percorso ? importaLicenza(percorso) : null;
    })());
    if (!stato) return;
    ctx.stato = stato;
  } catch (e) {
    avviso(e.message);
    return;
  }
  disegnaBarra(ctx);
  // Con un livello sopra Gratis si va alla home di quel livello; altrimenti si spiega perche' non e' valida.
  if (almeno(ctx.stato, 'casa')) vaiA(ctx, passoHome(ctx.stato));
  else avviso(ctx.stato?.motivo_licenza || 'Licenza non valida.');
}

function schermataSblocca(ctx) {
  const negozio = ctx.stato?.negozio === true;
  return el('section', { class: 'schermata sblocca' },
    el('h1', {}, "Sblocca di piu'"),
    el('p', {}, 'Tre livelli: scegli quello che ti serve. Le licenze funzionano anche senza internet.'),
    el('div', { class: 'livelli' }, LIVELLI.map((l) => el('div', { class: 'livello-scheda' },
      el('h2', {}, l.nome),
      el('ul', {}, l.voci.map((v) => el('li', {}, v)))))),
    el('div', { class: 'azioni' },
      negozio ? bottone('Compra Casa', () => apriLink('negozio-casa')) : null,
      negozio ? bottone('Compra Tecnico', () => apriLink('negozio-tecnico')) : null,
      bottone("Ho gia' una licenza", () => importaDaFile(ctx), { class: negozio ? 'secondario' : '' })),
    el('div', { class: 'azioni' },
      bottone('Indietro', () => vaiA(ctx, passoHome(ctx.stato)), { class: 'secondario' })));
}

registraSchermata('sblocca', schermataSblocca);
