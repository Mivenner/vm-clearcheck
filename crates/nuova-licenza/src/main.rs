//! `nuova-licenza`: strumento del proprietario per generare le chiavi e rilasciare le licenze tecnico.

use std::collections::HashMap;
use std::fs::{File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::process::ExitCode;

use base64::{engine::general_purpose::STANDARD, Engine};
use ed25519_dalek::SigningKey;
use licenza::{chiave_pubblica_incorporata, emetti, verifica, DatiLicenza, FileLicenza, Livello};
use rand_core::{OsRng, RngCore};
use time::{Date, Month, OffsetDateTime};

const FILE_PRIVATA: &str = "vmcc-privata.key";
const FILE_PUBBLICA: &str = "chiave-pubblica.txt";
const USO: &str = "Uso:
  nuova-licenza genera-chiavi --cartella <DIR>
  nuova-licenza emetti --chiave <file> --nome <testo> [--id <testo>] [--mesi 12] (--livello casa|tecnico | --permessi a,b) --uscita <file.lic>
  nuova-licenza mostra --file <file.lic> [--pubblica <file>]";

type Esito<T> = Result<T, String>;

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match esegui(&args) {
        Ok(codice) => ExitCode::from(codice),
        Err(messaggio) => {
            eprintln!("{messaggio}");
            ExitCode::from(2)
        }
    }
}

fn esegui(args: &[String]) -> Esito<u8> {
    let (comando, resto) = args.split_first().ok_or_else(|| USO.to_string())?;
    match comando.as_str() {
        "genera-chiavi" => {
            let o = opzioni(resto, &["--cartella"])?;
            genera_chiavi(Path::new(richiesta(&o, "--cartella")?)).map(|_| 0)
        }
        "emetti" => {
            let o = opzioni(
                resto,
                &[
                    "--chiave",
                    "--nome",
                    "--id",
                    "--mesi",
                    "--permessi",
                    "--livello",
                    "--uscita",
                ],
            )?;
            comando_emetti(&o).map(|_| 0)
        }
        "mostra" => {
            let o = opzioni(resto, &["--file", "--pubblica"])?;
            comando_mostra(&o)
        }
        _ => Err(format!("Comando sconosciuto: {comando}.\n{USO}")),
    }
}

fn opzioni(args: &[String], ammesse: &[&str]) -> Esito<HashMap<String, String>> {
    let mut mappa = HashMap::new();
    let mut it = args.iter();
    while let Some(nome) = it.next() {
        if !ammesse.contains(&nome.as_str()) {
            return Err(format!("Opzione non riconosciuta: {nome}.\n{USO}"));
        }
        let valore = it
            .next()
            .ok_or_else(|| format!("Manca il valore di {nome}."))?;
        if mappa.insert(nome.clone(), valore.clone()).is_some() {
            return Err(format!("L'opzione {nome} e' ripetuta."));
        }
    }
    Ok(mappa)
}

fn richiesta<'a>(o: &'a HashMap<String, String>, nome: &str) -> Esito<&'a str> {
    o.get(nome)
        .map(String::as_str)
        .ok_or_else(|| format!("Manca l'opzione {nome}.\n{USO}"))
}

fn oggi() -> Date {
    OffsetDateTime::now_local()
        .unwrap_or_else(|_| OffsetDateTime::now_utc())
        .date()
}

/// Somma `mesi` mesi di calendario; il giorno si riduce all'ultimo del mese di arrivo.
fn aggiungi_mesi(data: Date, mesi: u32) -> Date {
    let totale = data.year() * 12 + (data.month() as i32 - 1) + mesi as i32;
    let anno = totale.div_euclid(12);
    let mese = Month::try_from(totale.rem_euclid(12) as u8 + 1).expect("mese 1-12");
    let giorno = data.day().min(mese.length(anno));
    Date::from_calendar_date(anno, mese, giorno).expect("data valida")
}

fn dentro_git(cartella: &Path) -> Esito<bool> {
    let assoluta = std::path::absolute(cartella)
        .map_err(|e| format!("Percorso non valido: {} ({e}).", cartella.display()))?;
    // la parte non ancora creata non puo' contenere `.git`: si parte dal primo antenato esistente
    let esistente = assoluta
        .ancestors()
        .find(|a| a.exists())
        .unwrap_or(&assoluta)
        .canonicalize()
        .map_err(|e| format!("Percorso non valido: {} ({e}).", cartella.display()))?;
    Ok(esistente.ancestors().any(|a| a.join(".git").exists()))
}

fn crea_nuovo(percorso: &Path, privato: bool) -> std::io::Result<File> {
    let mut o = OpenOptions::new();
    o.write(true).create_new(true);
    #[cfg(unix)]
    if privato {
        use std::os::unix::fs::OpenOptionsExt;
        o.mode(0o600);
    }
    // su Windows la chiave eredita i permessi della cartella
    #[cfg(not(unix))]
    let _ = privato;
    o.open(percorso)
}

fn scrivi_nuovo(percorso: &Path, contenuto: &str, privato: bool) -> Esito<()> {
    let mut f = crea_nuovo(percorso, privato).map_err(|e| {
        if e.kind() == std::io::ErrorKind::AlreadyExists {
            format!("{} esiste gia': non lo sovrascrivo.", percorso.display())
        } else {
            format!("Impossibile scrivere {} ({e}).", percorso.display())
        }
    })?;
    f.write_all(contenuto.as_bytes())
        .map_err(|e| format!("Impossibile scrivere {} ({e}).", percorso.display()))
}

fn genera_chiavi(cartella: &Path) -> Esito<()> {
    if dentro_git(cartella)? {
        return Err("La chiave privata non va mai dentro un repository git.".into());
    }
    let privata = cartella.join(FILE_PRIVATA);
    let pubblica = cartella.join(FILE_PUBBLICA);
    for p in [&privata, &pubblica] {
        if p.exists() {
            return Err(format!("{} esiste gia': non lo sovrascrivo.", p.display()));
        }
    }
    std::fs::create_dir_all(cartella)
        .map_err(|e| format!("Impossibile creare {} ({e}).", cartella.display()))?;
    let mut seme = [0u8; 32];
    OsRng.fill_bytes(&mut seme);
    let chiave_pubblica = STANDARD.encode(SigningKey::from_bytes(&seme).verifying_key().to_bytes());
    scrivi_nuovo(&privata, &format!("{}\n", STANDARD.encode(seme)), true)?;
    scrivi_nuovo(&pubblica, &format!("{chiave_pubblica}\n"), false)?;
    println!("Chiave privata: {}", privata.display());
    println!("Chiave pubblica: {}", pubblica.display());
    println!("{chiave_pubblica}");
    println!(
        "Copia {FILE_PUBBLICA} in crates/licenza/chiave-pubblica.txt; tieni la chiave privata fuori dal repository."
    );
    Ok(())
}

fn leggi_chiave(percorso: &Path) -> Esito<[u8; 32]> {
    let testo = std::fs::read_to_string(percorso)
        .map_err(|e| format!("Impossibile leggere {} ({e}).", percorso.display()))?;
    STANDARD
        .decode(testo.trim())
        .ok()
        .and_then(|b| <[u8; 32]>::try_from(b).ok())
        .ok_or_else(|| format!("{} non contiene una chiave valida.", percorso.display()))
}

fn id_casuale() -> String {
    let mut b = [0u8; 8];
    OsRng.fill_bytes(&mut b);
    b.iter().map(|x| format!("{x:02x}")).collect()
}

/// Scadenza della licenza Casa: di fatto senza scadenza.
const SCADENZA_CASA: &str = "2099-12-31";

/// Ricava i dati della licenza dalle opzioni, senza toccare il disco.
fn dati_da_opzioni(o: &HashMap<String, String>, oggi: Date) -> Esito<DatiLicenza> {
    let nome = richiesta(o, "--nome")?;
    let lunghezza = nome.chars().count();
    if !(1..=80).contains(&lunghezza) || nome.chars().any(char::is_control) {
        return Err("Il nome deve avere da 1 a 80 caratteri, senza caratteri di controllo.".into());
    }
    let livello = match o.get("--livello").map(String::as_str) {
        None => None,
        Some("casa") => Some(Livello::Casa),
        Some("tecnico") => Some(Livello::Tecnico),
        Some(_) => return Err("--livello vuole casa o tecnico.".into()),
    };
    if livello.is_some() && o.contains_key("--permessi") {
        return Err("--livello non si usa insieme a --permessi.".into());
    }
    if livello == Some(Livello::Casa) && o.contains_key("--mesi") {
        return Err(
            "--livello casa non si usa insieme a --mesi: la licenza Casa non scade.".into(),
        );
    }
    let mesi: u32 = match o.get("--mesi") {
        None => 12,
        Some(m) => m
            .parse()
            .ok()
            .filter(|m| (1..=36).contains(m))
            .ok_or("--mesi deve essere un numero da 1 a 36.")?,
    };
    let id = match o.get("--id") {
        Some(i) if i.is_empty() || i.chars().any(char::is_control) => {
            return Err("--id non puo' essere vuoto ne' contenere caratteri di controllo.".into())
        }
        Some(i) => i.clone(),
        None => id_casuale(),
    };
    let permessi: Vec<String> = match livello {
        Some(l) => vec![l.testo().to_string()],
        None => {
            let permessi: Vec<String> = o
                .get("--permessi")
                .map(|p| {
                    p.split(',')
                        .map(str::trim)
                        .filter(|x| !x.is_empty())
                        .map(String::from)
                        .collect()
                })
                .unwrap_or_default();
            // Senza livello ne' permessi non si emette: prima l'elenco vuoto
            // valeva Tecnico in silenzio, e dimenticare --livello casa dava
            // al cliente il livello sbagliato. Il livello si sceglie sempre.
            if permessi.is_empty() {
                return Err(
                    "--livello o --permessi obbligatorio: scegli casa o tecnico.".into(),
                );
            }
            // Un refuso non deve emettere una licenza dal livello sbagliato:
            // l'app rifiuta i permessi sconosciuti, qui si fermano prima.
            for p in &permessi {
                if p != "casa" && p != "tecnico" {
                    return Err(format!(
                        "--permessi vuole solo casa o tecnico (separati da virgola), non \"{p}\"."
                    ));
                }
            }
            permessi
        }
    };
    let scadenza = if livello == Some(Livello::Casa) {
        Some(SCADENZA_CASA.to_string())
    } else {
        Some(formatta(aggiungi_mesi(oggi, mesi)))
    };
    Ok(DatiLicenza {
        nome: nome.to_string(),
        id,
        emessa: formatta(oggi),
        scadenza,
        permessi,
    })
}

fn comando_emetti(o: &HashMap<String, String>) -> Esito<()> {
    let dati = dati_da_opzioni(o, oggi())?;
    let uscita = PathBuf::from(richiesta(o, "--uscita")?);
    if uscita.exists() {
        return Err(format!(
            "{} esiste gia': non lo sovrascrivo.",
            uscita.display()
        ));
    }
    let chiave = leggi_chiave(Path::new(richiesta(o, "--chiave")?))?;
    scrivi_nuovo(&uscita, &emetti(&chiave, &dati), false)?;
    println!("Licenza creata: {}", uscita.display());
    stampa_dati(&dati);
    Ok(())
}

fn formatta(d: Date) -> String {
    format!("{:04}-{:02}-{:02}", d.year(), d.month() as u8, d.day())
}

fn stampa_dati(d: &DatiLicenza) {
    println!("Nome:      {}", d.nome);
    println!("Scadenza:  {}", d.scadenza.as_deref().unwrap_or("nessuna"));
    println!("Emessa:    {}", d.emessa);
    println!("Permessi:  {}", d.permessi.join(", "));
    println!("ID:        {}", d.id);
}

/// Legge i dati senza controllarne la firma, solo per mostrarli anche quando la licenza non e' valida.
fn dati_non_verificati(testo: &[u8]) -> Option<DatiLicenza> {
    let file: FileLicenza = serde_json_da(testo)?;
    let payload = STANDARD.decode(file.licenza).ok()?;
    serde_json_da(&payload)
}

fn serde_json_da<T: serde::de::DeserializeOwned>(byte: &[u8]) -> Option<T> {
    serde_json::from_slice(byte).ok()
}

fn comando_mostra(o: &HashMap<String, String>) -> Esito<u8> {
    let percorso = Path::new(richiesta(o, "--file")?);
    let mut testo = Vec::new();
    File::open(percorso)
        .and_then(|f| f.take(licenza::DIMENSIONE_MAX + 1).read_to_end(&mut testo))
        .map_err(|e| format!("Impossibile leggere {} ({e}).", percorso.display()))?;
    let chiave = match o.get("--pubblica") {
        Some(p) => Some(leggi_chiave(Path::new(p))?),
        None => chiave_pubblica_incorporata(),
    };
    match verifica(&testo, chiave.as_ref(), oggi()) {
        Ok(dati) => {
            stampa_dati(&dati);
            println!("Verdetto:  licenza valida.");
            Ok(0)
        }
        Err(errore) => {
            match dati_non_verificati(&testo) {
                Some(dati) => {
                    println!("(dati non verificati)");
                    stampa_dati(&dati);
                }
                None => println!("Dati non leggibili."),
            }
            println!("Verdetto:  licenza NON valida. {errore}");
            Ok(2)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use time::macros::date;

    #[test]
    fn mesi_con_riduzione_del_giorno() {
        assert_eq!(
            aggiungi_mesi(date!(2027 - 01 - 31), 1),
            date!(2027 - 02 - 28)
        );
        assert_eq!(
            aggiungi_mesi(date!(2028 - 01 - 31), 1),
            date!(2028 - 02 - 29)
        );
        assert_eq!(
            aggiungi_mesi(date!(2026 - 12 - 05), 12),
            date!(2027 - 12 - 05)
        );
        assert_eq!(
            aggiungi_mesi(date!(2026 - 11 - 30), 3),
            date!(2027 - 02 - 28)
        );
        assert_eq!(
            aggiungi_mesi(date!(2026 - 12 - 31), 36),
            date!(2029 - 12 - 31)
        );
    }

    fn opz(coppie: &[(&str, &str)]) -> HashMap<String, String> {
        coppie
            .iter()
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .collect()
    }

    const OGGI: Date = date!(2026 - 12 - 08);

    #[test]
    fn livello_casa_senza_scadenza_vicina() {
        let d = dati_da_opzioni(&opz(&[("--nome", "Mario"), ("--livello", "casa")]), OGGI).unwrap();
        assert_eq!(d.permessi, vec!["casa"]);
        assert_eq!(d.scadenza.as_deref(), Some("2099-12-31"));
        assert_eq!(d.emessa, "2026-12-08");
    }

    #[test]
    fn livello_tecnico_dodici_mesi() {
        let d =
            dati_da_opzioni(&opz(&[("--nome", "Mario"), ("--livello", "tecnico")]), OGGI).unwrap();
        assert_eq!(d.permessi, vec!["tecnico"]);
        assert_eq!(d.scadenza.as_deref(), Some("2027-12-08"));
        let d = dati_da_opzioni(
            &opz(&[
                ("--nome", "Mario"),
                ("--livello", "tecnico"),
                ("--mesi", "6"),
            ]),
            OGGI,
        )
        .unwrap();
        assert_eq!(d.scadenza.as_deref(), Some("2027-06-08"));
    }

    #[test]
    fn livello_e_permessi_insieme_errore() {
        for livello in ["casa", "tecnico"] {
            let e = dati_da_opzioni(
                &opz(&[
                    ("--nome", "Mario"),
                    ("--livello", livello),
                    ("--permessi", "a"),
                ]),
                OGGI,
            )
            .unwrap_err();
            assert_eq!(e, "--livello non si usa insieme a --permessi.");
        }
    }

    #[test]
    fn livello_casa_e_mesi_insieme_errore() {
        let e = dati_da_opzioni(
            &opz(&[("--nome", "Mario"), ("--livello", "casa"), ("--mesi", "6")]),
            OGGI,
        )
        .unwrap_err();
        assert_eq!(
            e,
            "--livello casa non si usa insieme a --mesi: la licenza Casa non scade."
        );
    }

    #[test]
    fn livello_sconosciuto_errore() {
        let e = dati_da_opzioni(&opz(&[("--nome", "Mario"), ("--livello", "gratis")]), OGGI)
            .unwrap_err();
        assert_eq!(e, "--livello vuole casa o tecnico.");
    }

    #[test]
    fn senza_livello_resta_il_comportamento_precedente() {
        let d =
            dati_da_opzioni(&opz(&[("--nome", "Mario"), ("--permessi", "tecnico")]), OGGI).unwrap();
        assert_eq!(d.permessi, vec!["tecnico"]);
        assert_eq!(d.scadenza.as_deref(), Some("2027-12-08"));
    }

    #[test]
    fn senza_livello_ne_permessi_errore() {
        // Dimenticare --livello casa non deve emettere una Tecnico in silenzio.
        let e = dati_da_opzioni(&opz(&[("--nome", "Mario")]), OGGI).unwrap_err();
        assert!(e.contains("--livello o --permessi obbligatorio"), "{e}");
        let e = dati_da_opzioni(
            &opz(&[("--nome", "Mario"), ("--permessi", ",")]),
            OGGI,
        )
        .unwrap_err();
        assert!(e.contains("--livello o --permessi obbligatorio"), "{e}");
    }

    #[test]
    fn permessi_sconosciuti_errore() {
        for permessi in ["a, b", "casaa", "casa,altro"] {
            let e = dati_da_opzioni(
                &opz(&[("--nome", "Mario"), ("--permessi", permessi)]),
                OGGI,
            )
            .unwrap_err();
            assert!(e.contains("--permessi vuole solo casa o tecnico"), "{e}");
        }
    }
}
