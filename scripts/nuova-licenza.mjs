// Gemello di crates/nuova-licenza in JavaScript: stesso formato di chiavi e licenze.
// Serve sui PC dove non si puo' compilare Rust (per esempio con "Controllo intelligente delle app" di Windows).
// Richiede solo Node.js 18 o successivo, nessun pacchetto.
//
//   node scripts/nuova-licenza.mjs genera-chiavi --cartella <DIR>
//   node scripts/nuova-licenza.mjs emetti --chiave <file> --nome <testo> [--id <testo>] [--mesi 12] (--livello casa|tecnico | --permessi a,b) --uscita <file.lic>
//   node scripts/nuova-licenza.mjs chiave-pubblica --chiave <file>
//
// Per controllare una licenza con la chiave incorporata nell'app usa `nuova-licenza mostra` (Rust).

import { createPrivateKey, createPublicKey, randomBytes, sign } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';

const FILE_PRIVATA = 'vmcc-privata.key';
const FILE_PUBBLICA = 'chiave-pubblica.txt';
const USO = `Uso:
  node scripts/nuova-licenza.mjs genera-chiavi --cartella <DIR>
  node scripts/nuova-licenza.mjs emetti --chiave <file> --nome <testo> [--id <testo>] [--mesi 12] (--livello casa|tecnico | --permessi a,b) --uscita <file.lic>
  node scripts/nuova-licenza.mjs chiave-pubblica --chiave <file>`;

// PKCS#8 di una chiave Ed25519: questo prefisso seguito dai 32 byte del seme.
const PREFISSO_PKCS8 = Buffer.from('302e020100300506032b657004220420', 'hex');

class Errore extends Error {}

function opzioni(args, ammesse) {
  const mappa = new Map();
  for (let i = 0; i < args.length; i += 2) {
    const nome = args[i];
    if (!ammesse.includes(nome)) throw new Errore(`Opzione non riconosciuta: ${nome}.\n${USO}`);
    if (i + 1 >= args.length) throw new Errore(`Manca il valore di ${nome}.`);
    if (mappa.has(nome)) throw new Errore(`L'opzione ${nome} e' ripetuta.`);
    mappa.set(nome, args[i + 1]);
  }
  return mappa;
}

function richiesta(o, nome) {
  if (!o.has(nome)) throw new Errore(`Manca l'opzione ${nome}.\n${USO}`);
  return o.get(nome);
}

function chiavePrivata(seme) {
  return createPrivateKey({ key: Buffer.concat([PREFISSO_PKCS8, seme]), format: 'der', type: 'pkcs8' });
}

function pubblicaDaSeme(seme) {
  const spki = createPublicKey(chiavePrivata(seme)).export({ format: 'der', type: 'spki' });
  return spki.subarray(spki.length - 32);
}

function dentroGit(cartella) {
  let p = resolve(cartella);
  while (!existsSync(p) && dirname(p) !== p) p = dirname(p);
  for (;;) {
    if (existsSync(join(p, '.git'))) return true;
    const su = dirname(p);
    if (su === p) return false;
    p = su;
  }
}

function scriviNuovo(percorso, contenuto) {
  try {
    writeFileSync(percorso, contenuto, { flag: 'wx', mode: 0o600 });
  } catch (e) {
    if (e.code === 'EEXIST') throw new Errore(`${percorso} esiste gia': non lo sovrascrivo.`);
    throw new Errore(`Impossibile scrivere ${percorso} (${e.message}).`);
  }
}

function leggiSeme(percorso) {
  let testo;
  try {
    testo = readFileSync(percorso, 'utf8');
  } catch (e) {
    throw new Errore(`Impossibile leggere ${percorso} (${e.message}).`);
  }
  const t = testo.trim();
  const byte = Buffer.from(t, 'base64');
  if (!/^[A-Za-z0-9+/]+={0,2}$/.test(t) || byte.length !== 32) {
    throw new Errore(`${percorso} non contiene una chiave valida.`);
  }
  return byte;
}

function generaChiavi(o) {
  const cartella = richiesta(o, '--cartella');
  if (dentroGit(cartella)) throw new Errore('La chiave privata non va mai dentro un repository git.');
  const privata = join(cartella, FILE_PRIVATA);
  const pubblica = join(cartella, FILE_PUBBLICA);
  for (const p of [privata, pubblica]) {
    if (existsSync(p)) throw new Errore(`${p} esiste gia': non lo sovrascrivo.`);
  }
  mkdirSync(cartella, { recursive: true });
  const seme = randomBytes(32);
  const chiavePubblica = pubblicaDaSeme(seme).toString('base64');
  scriviNuovo(privata, `${seme.toString('base64')}\n`);
  scriviNuovo(pubblica, `${chiavePubblica}\n`);
  console.log(`Chiave privata: ${privata}`);
  console.log(`Chiave pubblica: ${pubblica}`);
  console.log(chiavePubblica);
  console.log(`Copia ${FILE_PUBBLICA} in crates/licenza/chiave-pubblica.txt; tieni la chiave privata fuori dal repository.`);
}

function due(n) {
  return String(n).padStart(2, '0');
}

function formatta(d) {
  return `${String(d.anno).padStart(4, '0')}-${due(d.mese)}-${due(d.giorno)}`;
}

function giorniNelMese(anno, mese) {
  return new Date(Date.UTC(anno, mese, 0)).getUTCDate();
}

// Come aggiungi_mesi in Rust: se il giorno non esiste nel mese d'arrivo si usa l'ultimo del mese.
function aggiungiMesi(d, mesi) {
  const totale = d.anno * 12 + (d.mese - 1) + mesi;
  const anno = Math.floor(totale / 12);
  const mese = (totale % 12) + 1;
  return { anno, mese, giorno: Math.min(d.giorno, giorniNelMese(anno, mese)) };
}

// Scadenza della licenza Casa: di fatto senza scadenza.
const SCADENZA_CASA = '2099-12-31';

const haControllo = (s) => /[\u0000-\u001f\u007f-\u009f]/.test(s);

function emetti(o) {
  const nome = richiesta(o, '--nome');
  const lunghezza = [...nome].length;
  if (lunghezza < 1 || lunghezza > 80 || haControllo(nome)) {
    throw new Errore('Il nome deve avere da 1 a 80 caratteri, senza caratteri di controllo.');
  }
  let livello = null;
  if (o.has('--livello')) {
    livello = o.get('--livello');
    if (livello !== 'casa' && livello !== 'tecnico') throw new Errore('--livello vuole casa o tecnico.');
  }
  if (livello !== null && o.has('--permessi')) throw new Errore('--livello non si usa insieme a --permessi.');
  if (livello === 'casa' && o.has('--mesi')) {
    throw new Errore('--livello casa non si usa insieme a --mesi: la licenza Casa non scade.');
  }
  let mesi = 12;
  if (o.has('--mesi')) {
    const m = o.get('--mesi');
    if (!/^\d+$/.test(m) || Number(m) < 1 || Number(m) > 36) throw new Errore('--mesi deve essere un numero da 1 a 36.');
    mesi = Number(m);
  }
  let id;
  if (o.has('--id')) {
    id = o.get('--id');
    if (id === '' || haControllo(id)) throw new Errore("--id non puo' essere vuoto ne' contenere caratteri di controllo.");
  } else {
    id = randomBytes(8).toString('hex');
  }
  const permessi = livello !== null
    ? [livello]
    : o.has('--permessi')
    ? o.get('--permessi').split(',').map((x) => x.trim()).filter((x) => x !== '')
    : [];
  // Senza livello ne' permessi non si emette: prima l'elenco vuoto valeva
  // Tecnico in silenzio. Il livello si sceglie sempre.
  if (permessi.length === 0) throw new Errore('--livello o --permessi obbligatorio: scegli casa o tecnico.');
  // Un refuso non deve emettere una licenza dal livello sbagliato.
  for (const p of permessi) {
    if (p !== 'casa' && p !== 'tecnico') {
      throw new Errore(`--permessi vuole solo casa o tecnico (separati da virgola), non "${p}".`);
    }
  }
  const uscita = richiesta(o, '--uscita');
  if (existsSync(uscita)) throw new Errore(`${uscita} esiste gia': non lo sovrascrivo.`);
  const seme = leggiSeme(richiesta(o, '--chiave'));
  const adesso = new Date();
  const oggi = { anno: adesso.getFullYear(), mese: adesso.getMonth() + 1, giorno: adesso.getDate() };
  // Stesso ordine dei campi di DatiLicenza in Rust: nome, id, emessa, scadenza, permessi.
  const dati = { nome, id, emessa: formatta(oggi), scadenza: livello === 'casa' ? SCADENZA_CASA : formatta(aggiungiMesi(oggi, mesi)), permessi };
  const payload = Buffer.from(JSON.stringify(dati), 'utf8');
  const firma = sign(null, payload, chiavePrivata(seme));
  const file = { formato: 1, licenza: payload.toString('base64'), firma: firma.toString('base64') };
  scriviNuovo(uscita, JSON.stringify(file, null, 2));
  console.log(`Licenza creata: ${uscita}`);
  console.log(`Nome:      ${dati.nome}`);
  console.log(`Scadenza:  ${dati.scadenza}`);
  console.log(`Emessa:    ${dati.emessa}`);
  console.log(`Permessi:  ${dati.permessi.join(', ')}`);
  console.log(`ID:        ${dati.id}`);
}

function stampaPubblica(o) {
  console.log(pubblicaDaSeme(leggiSeme(richiesta(o, '--chiave'))).toString('base64'));
}

function esegui(args) {
  const [comando, ...resto] = args;
  switch (comando) {
    case 'genera-chiavi':
      return generaChiavi(opzioni(resto, ['--cartella']));
    case 'emetti':
      return emetti(opzioni(resto, ['--chiave', '--nome', '--id', '--mesi', '--permessi', '--livello', '--uscita']));
    case 'chiave-pubblica':
      return stampaPubblica(opzioni(resto, ['--chiave']));
    case undefined:
      throw new Errore(USO);
    default:
      throw new Errore(`Comando sconosciuto: ${comando}.\n${USO}`);
  }
}

try {
  esegui(process.argv.slice(2));
} catch (e) {
  if (!(e instanceof Errore)) throw e;
  console.error(e.message);
  process.exitCode = 2;
}
