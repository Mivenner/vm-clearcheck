//! Versione portatile: ogni report si copia anche sulla chiavetta, in
//! `<cartella dell'exe>\dati\report\<computer>-<sessione>\`.

use std::path::{Path, PathBuf};

use motore_client::Busta;

const MAX_COMPUTER: usize = 40;
const COMPUTER_SCONOSCIUTO: &str = "PC";

/// Il nome del computer da usare in un nome di cartella: solo `[A-Za-z0-9-_]` (il resto diventa
/// `_`), al massimo 40 caratteri.
pub fn nome_computer_ripulito(computer: &str) -> String {
    computer
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .take(MAX_COMPUTER)
        .collect()
}

/// Il nome di questo computer (`COMPUTERNAME`), o `PC` se non c'e'.
pub fn nome_computer() -> String {
    std::env::var("COMPUTERNAME")
        .ok()
        .filter(|n| !n.trim().is_empty())
        .unwrap_or_else(|| COMPUTER_SCONOSCIUTO.to_string())
}

/// Copia `html` e `json` in `<cartella_exe>\dati\report\<computer>-<sessione>\` (creata se serve)
/// e restituisce quella cartella.
pub fn copia_report_su_chiavetta(
    cartella_exe: &Path,
    html: &Path,
    json: &Path,
    computer: &str,
    sessione: &str,
) -> Result<PathBuf, String> {
    let nome = format!(
        "{}-{}",
        nome_computer_ripulito(computer),
        nome_computer_ripulito(sessione)
    );
    let cartella = cartella_exe.join("dati").join("report").join(nome);
    for origine in [html, json] {
        if !origine.is_file() {
            return Err(format!("Il file {} non c'e'", origine.display()));
        }
    }
    std::fs::create_dir_all(&cartella)
        .map_err(|e| format!("Non si riesce a creare {}: {e}", cartella.display()))?;
    for origine in [html, json] {
        let nome_file = origine
            .file_name()
            .ok_or_else(|| format!("Il file {} non ha un nome", origine.display()))?;
        let destinazione = cartella.join(nome_file);
        std::fs::copy(origine, &destinazione)
            .map_err(|e| format!("Non si riesce a copiare {}: {e}", destinazione.display()))?;
    }
    Ok(cartella)
}

pub fn avviso_copia_riuscita(cartella: &Path) -> String {
    format!(
        "Copia del report salvata sulla chiavetta: {}.",
        cartella.display()
    )
}

pub fn avviso_copia_fallita(motivo: &str) -> String {
    format!("Report creato sul PC, ma la copia sulla chiavetta non e' riuscita: {motivo}.")
}

/// Se la busta e' di un report riuscito, lo copia sulla chiavetta e aggiunge l'avviso (di
/// riuscita o di fallimento) agli `avvisi`. `sessione_richiesta` serve quando il motore non
/// indica la sessione nei dati (comando `report`). Restituisce la cartella della copia.
pub fn copia_dalla_busta(
    busta: &mut Busta,
    cartella_exe: &Path,
    computer: &str,
    sessione_richiesta: Option<&str>,
) -> Option<PathBuf> {
    if !busta.ok {
        return None;
    }
    let campo = |nome: &str| {
        busta
            .dati
            .get(nome)
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .map(str::to_string)
    };
    let (Some(html), Some(json)) = (campo("html"), campo("json")) else {
        return None;
    };
    let sessione = campo("sessione")
        .or_else(|| sessione_richiesta.map(str::to_string))
        .unwrap_or_else(|| "sessione".to_string());
    match copia_report_su_chiavetta(
        cartella_exe,
        Path::new(&html),
        Path::new(&json),
        computer,
        &sessione,
    ) {
        Ok(cartella) => {
            busta.avvisi.push(avviso_copia_riuscita(&cartella));
            Some(cartella)
        }
        Err(motivo) => {
            busta.avvisi.push(avviso_copia_fallita(&motivo));
            None
        }
    }
}

#[cfg(test)]
mod test {
    use super::*;

    fn scrivi(cartella: &Path, nome: &str) -> PathBuf {
        let p = cartella.join(nome);
        std::fs::write(&p, nome).unwrap();
        p
    }

    #[test]
    fn nome_computer_ripulito() {
        use super::nome_computer_ripulito as ripulisci;
        assert_eq!(ripulisci("PC/..\\x"), "PC____x");
        assert_eq!(ripulisci("MARIO-PC_1"), "MARIO-PC_1");
        assert_eq!(ripulisci(&"a".repeat(80)).len(), 40);
    }

    #[test]
    fn copia_crea_la_cartella_e_i_due_file() {
        let exe = tempfile::tempdir().unwrap();
        let src = tempfile::tempdir().unwrap();
        let html = scrivi(src.path(), "r.html");
        let json = scrivi(src.path(), "r.json");
        let c = copia_report_su_chiavetta(exe.path(), &html, &json, "PC/1", "S1").unwrap();
        assert_eq!(c, exe.path().join("dati").join("report").join("PC_1-S1"));
        assert_eq!(std::fs::read_to_string(c.join("r.html")).unwrap(), "r.html");
        assert_eq!(std::fs::read_to_string(c.join("r.json")).unwrap(), "r.json");
    }

    #[test]
    fn origine_mancante_errore() {
        let exe = tempfile::tempdir().unwrap();
        let src = tempfile::tempdir().unwrap();
        let json = scrivi(src.path(), "r.json");
        let e =
            copia_report_su_chiavetta(exe.path(), &src.path().join("no.html"), &json, "PC", "S")
                .unwrap_err();
        assert!(e.starts_with("Il file "), "{e}");
        assert!(!exe.path().join("dati").exists());
    }

    /// Chiavetta piena o protetta: qui `<exe>\dati` e' un file, quindi la cartella non si crea su
    /// nessun sistema (anche da amministratore o da root). Il report resta riuscito, con l'avviso.
    #[test]
    fn destinazione_impossibile_errore_in_italiano_e_report_ok() {
        let exe = tempfile::tempdir().unwrap();
        let src = tempfile::tempdir().unwrap();
        let html = scrivi(src.path(), "r.html");
        let json = scrivi(src.path(), "r.json");
        std::fs::write(exe.path().join("dati"), "non sono una cartella").unwrap();
        let e = copia_report_su_chiavetta(exe.path(), &html, &json, "PC", "S").unwrap_err();
        assert!(e.starts_with("Non si riesce a creare "), "{e}");

        let mut b = busta(true, serde_json::json!({"html": html, "json": json}));
        assert!(copia_dalla_busta(&mut b, exe.path(), "PC", Some("S1")).is_none());
        assert!(b.ok);
        assert_eq!(b.avvisi.len(), 1, "{:?}", b.avvisi);
        assert!(
            b.avvisi[0].starts_with(
                "Report creato sul PC, ma la copia sulla chiavetta non e' riuscita: Non si riesce a creare "
            ),
            "{}",
            b.avvisi[0]
        );
    }

    /// Il file di destinazione non si puo' scrivere (qui e' una cartella): errore in italiano.
    #[test]
    fn copia_del_file_impossibile_errore_in_italiano() {
        let exe = tempfile::tempdir().unwrap();
        let src = tempfile::tempdir().unwrap();
        let html = scrivi(src.path(), "r.html");
        let json = scrivi(src.path(), "r.json");
        let cartella = exe.path().join("dati").join("report").join("PC-S");
        std::fs::create_dir_all(cartella.join("r.html")).unwrap();
        let e = copia_report_su_chiavetta(exe.path(), &html, &json, "PC", "S").unwrap_err();
        assert!(e.starts_with("Non si riesce a copiare "), "{e}");
    }

    #[cfg(unix)]
    #[test]
    fn destinazione_in_sola_lettura_errore_in_italiano() {
        use std::os::unix::fs::PermissionsExt;
        let exe = tempfile::tempdir().unwrap();
        let src = tempfile::tempdir().unwrap();
        let html = scrivi(src.path(), "r.html");
        let json = scrivi(src.path(), "r.json");
        std::fs::set_permissions(exe.path(), std::fs::Permissions::from_mode(0o500)).unwrap();
        // Da root i permessi non valgono: il test non puo' provare nulla.
        let ignora = std::fs::create_dir(exe.path().join("prova")).is_ok();
        let r = copia_report_su_chiavetta(exe.path(), &html, &json, "PC", "S");
        std::fs::set_permissions(exe.path(), std::fs::Permissions::from_mode(0o700)).unwrap();
        if ignora {
            return;
        }
        let e = r.unwrap_err();
        assert!(e.starts_with("Non si riesce a creare "), "{e}");
    }

    fn busta(ok: bool, dati: serde_json::Value) -> Busta {
        Busta {
            strumento: "VM ClearCheck".into(),
            versione: None,
            comando: None,
            ok,
            dati,
            errori: Vec::new(),
            avvisi: Vec::new(),
        }
    }

    #[test]
    fn busta_con_avviso_di_riuscita_e_di_errore() {
        let exe = tempfile::tempdir().unwrap();
        let src = tempfile::tempdir().unwrap();
        let html = scrivi(src.path(), "r.html");
        let json = scrivi(src.path(), "r.json");
        let mut b = busta(true, serde_json::json!({"html": html, "json": json}));
        let c = copia_dalla_busta(&mut b, exe.path(), "PC", Some("S1")).unwrap();
        assert_eq!(
            b.avvisi,
            vec![format!(
                "Copia del report salvata sulla chiavetta: {}.",
                c.display()
            )]
        );
        assert!(c.ends_with("PC-S1"));
        // json mancante sul disco: avviso di fallimento, report comunque ok.
        let mut b = busta(
            true,
            serde_json::json!({"html": html, "json": src.path().join("no.json"), "sessione": "S2"}),
        );
        assert!(copia_dalla_busta(&mut b, exe.path(), "PC", None).is_none());
        assert!(b.ok);
        assert!(b.avvisi[0].starts_with(
            "Report creato sul PC, ma la copia sulla chiavetta non e' riuscita: Il file "
        ));
        assert!(b.avvisi[0].ends_with('.'));
        // Busta non riuscita o senza percorsi: niente da fare.
        let mut b = busta(false, serde_json::json!({"html": html, "json": json}));
        assert!(copia_dalla_busta(&mut b, exe.path(), "PC", None).is_none());
        assert!(b.avvisi.is_empty());
        let mut b = busta(true, serde_json::Value::Null);
        assert!(copia_dalla_busta(&mut b, exe.path(), "PC", None).is_none());
        assert!(b.avvisi.is_empty());
    }
}
