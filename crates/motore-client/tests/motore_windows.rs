//! Prove con il vero `powershell.exe` 5.1 e il motore del repository (`engine/clearcheck.ps1`): gli argomenti
//! costruiti da [`argomenti`] arrivano al motore come devono (spazi, accenti, virgolette, barre, `-Azioni a,b`).
//!
//! Solo Windows e solo a richiesta (`#[ignore]`): la CI le lancia con
//! `cargo test -p motore-client --test motore_windows -- --ignored --test-threads=1`.
//! Le prove che scrivono nella cartella dati vera (`%ProgramData%\VM ClearCheck`: sessione e report di prova,
//! licenza importata) partono solo con `VMCC_PROVE_CARTELLA_DATI=1`, da amministratore, su una macchina usa e getta
//! (la CI); quella che passa davvero dall'UAC (`ShellExecuteExW` con `runas`) solo con `VMCC_PROVA_UAC=1`.
#![cfg(windows)]

use std::path::{Path, PathBuf};
use std::sync::{Mutex, MutexGuard};

use ed25519_dalek::SigningKey;
use motore_client::{
    argomenti, cartella_dati_predefinita, esegui_richiesta, Contesto, Esecutore, EsecutoreWindows,
    Esito, Modalita, Richiesta,
};

/// Un motore alla volta: le prove condividono la cartella dati.
static IN_FILA: Mutex<()> = Mutex::new(());

fn in_fila() -> MutexGuard<'static, ()> {
    IN_FILA.lock().unwrap_or_else(|e| e.into_inner())
}

fn esecutore() -> EsecutoreWindows {
    let script = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("engine")
        .join("clearcheck.ps1");
    EsecutoreWindows {
        // GetFullPathNameW: niente `..` e niente prefisso \\?\.
        script: std::path::absolute(script).unwrap(),
        cartella_dati: cartella_dati_predefinita(),
    }
}

fn cliente() -> Contesto {
    Contesto {
        modalita: Modalita::Cliente,
        tecnico: None,
        lingua: "it".into(),
    }
}

fn tecnico() -> Contesto {
    Contesto {
        modalita: Modalita::Tecnico,
        tecnico: Some("Mario Bianchi".into()),
        lingua: "it".into(),
    }
}

/// Il motore lanciato senza UAC (come i comandi di lettura), con gli argomenti esatti di `argomenti()`.
fn senza_uac(r: &Richiesta, c: &Contesto) -> Esito {
    let args = argomenti(r, c).unwrap();
    esecutore().esegui(&args, false, None).unwrap()
}

fn errori(e: &Esito) -> String {
    e.busta.errori.join(" ")
}

/// Nessun errore di lettura dei parametri di powershell.exe o del motore.
fn nessun_errore_di_parametri(e: &Esito) {
    let t = errori(e);
    for segno in [
        "Parametro non riconosciuto",
        "parameter",
        "Manca -",
        "non trovato",
    ] {
        assert!(!t.contains(segno), "{segno:?} in {t:?}");
    }
}

fn prove_cartella_dati() -> bool {
    let si = std::env::var("VMCC_PROVE_CARTELLA_DATI").as_deref() == Ok("1");
    if !si {
        eprintln!(
            "saltata: serve VMCC_PROVE_CARTELLA_DATI=1 (scrive in %ProgramData%\\VM ClearCheck)"
        );
    }
    si
}

/// Una cartella temporanea con spazi e lettere accentate nel nome.
fn cartella_strana() -> tempfile::TempDir {
    tempfile::Builder::new()
        .prefix("prova \u{e8} \u{e0} ")
        .tempdir()
        .unwrap()
}

#[test]
#[ignore = "lancia il vero powershell.exe: solo in CI su Windows"]
fn versione() {
    let _f = in_fila();
    let e = esegui_richiesta(&esecutore(), &Richiesta::Versione, &cliente()).unwrap();
    assert!(e.busta.ok, "{}", errori(&e));
    assert_eq!(e.codice, 0);
    assert_eq!(e.busta.comando.as_deref(), Some("versione"));
    // La versione del motore e' la sua (engine/core/Output.ps1), non quella del crate.
    let versione = e.busta.dati["versione"].as_str().unwrap();
    assert!(
        versione.split('.').count() == 3
            && versione
                .split('.')
                .all(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit())),
        "{versione:?}"
    );
    assert!(e.busta.dati["powershell"]
        .as_str()
        .unwrap()
        .starts_with("5.1"));
}

#[test]
#[ignore = "lancia il vero powershell.exe: solo in CI su Windows"]
fn piano_con_profilo_in_cartella_con_spazi_e_accenti() {
    let _f = in_fila();
    let dir = cartella_strana();
    let profilo = dir.path().join("profilo \u{e8}.json");
    std::fs::write(&profilo, r#"{"etichette":[],"sintomi":["avvio"]}"#).unwrap();
    let r = Richiesta::Piano {
        profilo: profilo.clone(),
    };
    let e = esegui_richiesta(&esecutore(), &r, &cliente()).unwrap();
    // Un percorso arrivato storpiato darebbe "File non trovato" e ok: false.
    assert!(e.busta.ok, "{}", errori(&e));
    assert_eq!(e.busta.comando.as_deref(), Some("piano"));
    assert!(e.busta.dati.is_array());
    assert!(profilo.is_file());
}

#[test]
#[ignore = "lancia il vero powershell.exe: solo in CI su Windows"]
fn applica_divide_le_azioni_sulla_virgola() {
    let _f = in_fila();
    let dir = cartella_strana();
    let profilo = dir.path().join("profilo.json");
    std::fs::write(&profilo, r#"{"etichette":[],"sintomi":[]}"#).unwrap();
    let misura = dir.path().join("misura prima \u{e8}.json");
    std::fs::write(&misura, r#"{"data":"2000-01-01T00:00:00"}"#).unwrap();
    let r = Richiesta::Applica {
        azioni: vec!["id-inesistente-uno".into(), "id-inesistente-due".into()],
        profilo,
        misura_prima: Some(misura),
        elenco: None,
    };
    let args = argomenti(&r, &cliente()).unwrap();
    assert!(args.contains(&"id-inesistente-uno,id-inesistente-due".to_string()));
    // Senza UAC: da amministratore (la CI) il motore arriva al controllo delle azioni e si ferma li', senza
    // cambiare niente; senza diritti si ferma prima. Mai un errore sui parametri.
    let e = esecutore().esegui(&args, false, None).unwrap();
    assert!(!e.busta.ok);
    assert_eq!(e.codice, 3);
    nessun_errore_di_parametri(&e);
    let t = errori(&e);
    if !t.contains("diritti di amministratore") {
        assert!(
            t.contains("Azioni non presenti nel piano: id-inesistente-uno, id-inesistente-due."),
            "{t}"
        );
    }
}

#[test]
#[ignore = "lancia il vero powershell.exe: solo in CI su Windows"]
fn report_id_di_sessione_senza_sessione() {
    let _f = in_fila();
    // Anche se la sessione non c'e', il motore da amministratore crea la cartella dati protetta: come le altre
    // prove che la toccano, parte solo sulla macchina usa e getta.
    if !prove_cartella_dati() {
        return;
    }
    let r = Richiesta::Report {
        sessione: "20000101-000000-zz00".into(),
        cliente: r#"Rossi "Bar" \ & C.\"#.into(),
    };
    let e = senza_uac(&r, &tecnico());
    assert!(!e.busta.ok);
    assert!(
        errori(&e).contains("Sessione non trovata: 20000101-000000-zz00"),
        "{}",
        errori(&e)
    );
}

/// Scrive una sessione minima nella cartella dati vera e la toglie alla fine.
struct SessioneDiProva {
    id: String,
    cartella: PathBuf,
}

impl SessioneDiProva {
    fn nuova() -> Self {
        // La radice nasce (protetta) dal motore da amministratore.
        let s = senza_uac(&Richiesta::Sessioni, &cliente());
        assert!(s.busta.ok, "{}", errori(&s));
        let suffisso: String = uuid::Uuid::new_v4().simple().to_string()[..4].to_string();
        let id = format!("20261205-101500-{suffisso}");
        let cartella = cartella_dati_predefinita().join("sessioni").join(&id);
        std::fs::create_dir_all(&cartella).unwrap();
        let sessione = serde_json::json!({
            "id": id,
            "creata": "2026-12-05T10:15:00.000",
            "descrizione": "prova degli argomenti",
            "voci": [],
            "punto_ripristino": false,
            "punto_ripristino_motivo": "non richiesto",
            "misura_prima": null
        });
        std::fs::write(cartella.join("sessione.json"), sessione.to_string()).unwrap();
        SessioneDiProva { id, cartella }
    }
}

impl Drop for SessioneDiProva {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.cartella);
    }
}

fn leggi_report(e: &Esito) -> serde_json::Value {
    assert!(e.busta.ok, "{}", errori(e));
    let html = PathBuf::from(e.busta.dati["html"].as_str().unwrap());
    let json = PathBuf::from(e.busta.dati["json"].as_str().unwrap());
    let dati = serde_json::from_slice(&std::fs::read(&json).unwrap()).unwrap();
    let _ = std::fs::remove_file(html);
    let _ = std::fs::remove_file(json);
    dati
}

#[test]
#[ignore = "lancia il vero powershell.exe e scrive nella cartella dati: solo in CI su Windows"]
fn report_cliente_con_virgolette_e_barre_arriva_intero() {
    let _f = in_fila();
    if !prove_cartella_dati() {
        return;
    }
    let s = SessioneDiProva::nuova();
    let nome = r#"Rossi "Bar" \ & C.\"#;
    let r = Richiesta::Report {
        sessione: s.id.clone(),
        cliente: nome.into(),
    };
    // Tecnico: -Cliente <nome> -Tecnico <nome della licenza>. Una virgoletta o una barra finale letta male
    // si mangerebbe -Tecnico o lascerebbe argomenti in piu'.
    let dati = leggi_report(&senza_uac(&r, &tecnico()));
    assert_eq!(dati["sessione"], s.id.as_str());
    assert_eq!(dati["cliente"], nome);
    assert_eq!(dati["tecnico"], "Mario Bianchi");
    assert_eq!(dati["semplice"], false);
    // Cliente: -Cliente <nome> -Semplice, niente tecnico.
    let dati = leggi_report(&senza_uac(&r, &cliente()));
    assert_eq!(dati["cliente"], nome);
    assert_eq!(dati["tecnico"], "");
    assert_eq!(dati["semplice"], true);
    // Nome vuoto: -Cliente non si passa e -Semplice resta un interruttore.
    let vuoto = Richiesta::Report {
        sessione: s.id.clone(),
        cliente: String::new(),
    };
    let dati = leggi_report(&senza_uac(&vuoto, &cliente()));
    assert_eq!(dati["cliente"], "");
    assert_eq!(dati["semplice"], true);
}

/// Il giorno di oggi (UTC) e fra un anno, come AAAA-MM-GG.
fn date_licenza() -> (time::Date, String, String) {
    let oggi = time::OffsetDateTime::now_utc().date();
    let testo =
        |d: time::Date| format!("{:04}-{:02}-{:02}", d.year(), u8::from(d.month()), d.day());
    let fra_un_anno = oggi.saturating_add(time::Duration::days(365));
    (oggi, testo(oggi), testo(fra_un_anno))
}

/// Una licenza emessa come la emette `nuova-licenza emetti` (licenza::emetti, `"formato": 1`), in una cartella
/// con spazi e accenti. Restituisce il file, la chiave pubblica, i dati e il giorno di oggi.
fn licenza_di_prova(dir: &Path) -> (PathBuf, [u8; 32], licenza::DatiLicenza, time::Date) {
    let seme = [42u8; 32];
    let pubblica = SigningKey::from_bytes(&seme).verifying_key().to_bytes();
    let (oggi, emessa, scadenza) = date_licenza();
    let dati = licenza::DatiLicenza {
        nome: "Tecnico \u{e8} di Prova".into(),
        id: "VM-CI-0001".into(),
        emessa,
        scadenza: Some(scadenza),
        permessi: vec!["tecnico".into()],
    };
    let testo = licenza::emetti(&seme, &dati);
    assert!(testo.contains("\"formato\": 1"), "{testo}");
    let file = dir.join("tecnico \u{e8}.lic");
    std::fs::write(&file, testo).unwrap();
    (file, pubblica, dati, oggi)
}

/// Custodisce la licenza vera in `licenze\tecnico.lic` mentre una prova la sovrascrive: alla fine (anche se la
/// prova va in panico) rimette il file di prima, oppure toglie quello di prova se prima non c'era.
struct LicenzaCustodita {
    dest: PathBuf,
    originale: Option<Vec<u8>>,
}

impl LicenzaCustodita {
    /// Da creare prima che il motore importi la licenza di prova.
    fn nuova() -> Self {
        let dest = cartella_dati_predefinita()
            .join("licenze")
            .join("tecnico.lic");
        let originale = match std::fs::read(&dest) {
            Ok(b) => Some(b),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
            Err(e) => panic!("licenza esistente illeggibile, non la tocco: {e}"),
        };
        LicenzaCustodita { dest, originale }
    }
}

impl Drop for LicenzaCustodita {
    fn drop(&mut self) {
        // Nel Drop non si va in panico: un errore si segnala, cosi' il tecnico sa di dover sistemare a mano.
        match &self.originale {
            Some(b) => {
                if let Err(e) = std::fs::write(&self.dest, b) {
                    eprintln!(
                        "ATTENZIONE: licenza originale non rimessa in {}: {e}",
                        self.dest.display()
                    );
                }
            }
            None => match std::fs::remove_file(&self.dest) {
                Ok(()) => {}
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
                Err(e) => eprintln!(
                    "ATTENZIONE: licenza di prova non tolta da {}: {e}",
                    self.dest.display()
                ),
            },
        }
    }
}

/// Dopo l'importazione: il file in `licenze\tecnico.lic` e' identico e `licenza::verifica` lo accetta.
fn controlla_importata(
    e: &Esito,
    origine: &Path,
    pubblica: &[u8; 32],
    dati: &licenza::DatiLicenza,
    oggi: time::Date,
) {
    assert!(e.busta.ok, "{}", errori(e));
    let dest = cartella_dati_predefinita()
        .join("licenze")
        .join("tecnico.lic");
    assert_eq!(
        e.busta.dati["percorso"].as_str().map(PathBuf::from),
        Some(dest.clone())
    );
    let importata = std::fs::read(&dest).unwrap();
    assert_eq!(importata, std::fs::read(origine).unwrap());
    assert_eq!(
        licenza::verifica(&importata, Some(pubblica), oggi).as_ref(),
        Ok(dati)
    );
    // Ed e' quella che l'app trova all'avvio (nessuna licenza accanto all'eseguibile).
    let vuota = tempfile::tempdir().unwrap();
    let trovata = licenza::cerca(
        vuota.path(),
        &cartella_dati_predefinita(),
        Some(pubblica),
        oggi,
    );
    assert_eq!(trovata.licenza, Some((dati.clone(), dest)));
}

#[test]
#[ignore = "lancia il vero powershell.exe e scrive nella cartella dati: solo in CI su Windows"]
fn licenza_emessa_importata_dal_motore_e_verificata() {
    let _f = in_fila();
    if !prove_cartella_dati() {
        return;
    }
    let _custodita = LicenzaCustodita::nuova();
    let dir = cartella_strana();
    let (file, pubblica, dati, oggi) = licenza_di_prova(dir.path());
    let r = Richiesta::ImportaLicenza {
        percorso: file.clone(),
        livello: "tecnico".into(),
    };
    // Senza UAC: il processo della CI e' gia' amministratore.
    let e = senza_uac(&r, &cliente());
    controlla_importata(&e, &file, &pubblica, &dati, oggi);
}

#[test]
#[ignore = "passa davvero dall'UAC (ShellExecuteExW runas): solo in CI su Windows"]
fn licenza_importata_con_l_uac_e_busta_dal_file() {
    let _f = in_fila();
    if std::env::var("VMCC_PROVA_UAC").as_deref() != Ok("1") {
        eprintln!("saltata: serve VMCC_PROVA_UAC=1");
        return;
    }
    let _custodita = LicenzaCustodita::nuova();
    let dir = cartella_strana();
    let (file, pubblica, dati, oggi) = licenza_di_prova(dir.path());
    let r = Richiesta::ImportaLicenza {
        percorso: file.clone(),
        livello: "tecnico".into(),
    };
    // La strada dell'app: UAC, -Out <guid>, busta letta da <cartella dati>\uscite.
    let e = motore_client::con_com(|| esegui_richiesta(&esecutore(), &r, &tecnico())).unwrap();
    controlla_importata(&e, &file, &pubblica, &dati, oggi);
}
