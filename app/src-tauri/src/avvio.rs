//! Prima di aprire la finestra: c'e' WebView2? Se manca, le scelte del dialogo di ripiego
//! (`fallback.rs`, solo Windows) e i testi che mostra. Qui niente chiamate a Windows.

// Fuori da Windows il ripiego non c'e': queste funzioni servono solo ai test.
#![cfg_attr(not(windows), allow(dead_code))]

use std::path::{Path, PathBuf};

use motore_client::Busta;

use crate::comandi::percorso_script;

/// La pagina di Microsoft per scaricare WebView2 (Evergreen Bootstrapper).
pub const URL_WEBVIEW2: &str = "https://go.microsoft.com/fwlink/p/?LinkId=2124703";

/// I valori di `IDYES` e `IDNO` di `MessageBoxW` (controllati in `fallback.rs`).
pub const ID_SI: i32 = 6;
pub const ID_NO: i32 = 7;

/// Cosa si fa quando manca WebView2.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SceltaFallback {
    Installa,
    ReportOffline,
    Esci,
}

/// WebView2 e' installato? Si chiede prima di costruire l'app; fuori da Windows c'e' sempre.
pub fn webview2_presente() -> bool {
    #[cfg(windows)]
    {
        tauri::webview_version().is_ok()
    }
    #[cfg(not(windows))]
    {
        true
    }
}

pub fn testo_dialogo() -> &'static str {
    "Per l'interfaccia grafica serve Microsoft WebView2, che su questo PC manca.\n\nSi': apri la pagina per installarlo (serve internet).\nNo: crea subito un report del PC senza interfaccia (serve il permesso di amministratore).\nAnnulla: esci."
}

/// La scelta dal codice restituito da `MessageBoxW`: Si' installa, No fa il report, il resto esce.
pub fn scelta_da_codice(codice: i32) -> SceltaFallback {
    match codice {
        ID_SI => SceltaFallback::Installa,
        ID_NO => SceltaFallback::ReportOffline,
        _ => SceltaFallback::Esci,
    }
}

/// Lo script del motore senza Tauri (niente `resource_dir()` prima del builder). Su Windows Tauri
/// mette le risorse accanto all'exe (`<exe>\motore\...`, anche nell'installazione NSIS) e la
/// versione portatile ha lo stesso schema; se li' non c'e', `<exe>\resources\motore\...`. Se non
/// c'e' nessuno dei due, il primo: l'errore "manca il motore" indica quello.
pub fn script_motore_accanto(cartella_exe: &Path, esiste: impl Fn(&Path) -> bool) -> PathBuf {
    let accanto = percorso_script(cartella_exe);
    if esiste(&accanto) {
        return accanto;
    }
    let in_resources = percorso_script(&cartella_exe.join("resources"));
    if esiste(&in_resources) {
        in_resources
    } else {
        accanto
    }
}

/// Il testo di un errore senza il codice davanti (`codice::testo`): il dialogo nativo
/// mostra solo il testo, il codice serve all'interfaccia grafica.
fn senza_codice(testo: &str) -> &str {
    match testo.split_once("::") {
        Some((codice, resto))
            if !codice.is_empty()
                && codice.chars().all(|c| c.is_ascii_lowercase() || c == '_') =>
        {
            resto
        }
        _ => testo,
    }
}

/// Il file html del report dalla risposta del motore, oppure il messaggio d'errore in italiano.
pub fn html_del_report(risposta: Result<Busta, String>) -> Result<PathBuf, String> {
    let busta = risposta.map_err(|e| senza_codice(&e).to_string())?;
    if !busta.ok {
        return Err(if busta.errori.is_empty() {
            "Il report non e' stato creato.".to_string()
        } else {
            busta
                .errori
                .iter()
                .map(|e| senza_codice(e))
                .collect::<Vec<_>>()
                .join(" ")
        });
    }
    busta
        .dati
        .get("html")
        .and_then(|h| h.as_str())
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .ok_or_else(|| "Il motore non ha indicato dove ha salvato il report.".to_string())
}

/// Il messaggio finale: dove si trova il report (e se non si e' aperto da solo), poi gli avvisi
/// (la copia sulla chiavetta).
pub fn testo_report_pronto(html: &Path, aperto: bool, avvisi: &[String]) -> String {
    let mut t = format!("Il report e' pronto. Lo trovi in:\n{}", html.display());
    if !aperto {
        t.push_str("\n\nNon si e' aperto da solo: aprilo da quella cartella.");
    }
    for a in avvisi {
        t.push_str("\n\n");
        t.push_str(a);
    }
    t
}

/// Versione portatile: accanto all'exe c'e' il file `portatile`.
pub fn portatile(cartella_exe: &Path) -> bool {
    cartella_exe.join("portatile").is_file()
}

/// L'id di una sessione del motore (`Test-CCSessionId`): `^\d{8}-\d{6}-[A-Za-z0-9]{4}$`. Finisce in un
/// percorso e in una riga di comando: niente altro.
pub fn id_sessione_valido(id: &str) -> bool {
    let b = id.as_bytes();
    let cifre = |r: std::ops::Range<usize>| b[r].iter().all(u8::is_ascii_digit);
    b.len() == 20
        && cifre(0..8)
        && b[8] == b'-'
        && cifre(9..15)
        && b[15] == b'-'
        && b[16..].iter().all(u8::is_ascii_alphanumeric)
}

/// La sessione da confrontare se l'app e' stata aperta con `--confronto <id>` (dalla riapertura dopo il
/// riavvio). `args` come `std::env::args()`, con l'eseguibile per primo. Qualsiasi altra cosa: None.
pub fn sessione_da_argomenti(args: &[String]) -> Option<String> {
    match args {
        [_exe, opzione, id] if opzione == "--confronto" && id_sessione_valido(id) => {
            Some(id.clone())
        }
        _ => None,
    }
}

/// Il messaggio se la pagina di WebView2 non si apre: l'indirizzo da scrivere a mano.
pub fn testo_installa_non_riuscito() -> String {
    format!("Non si riesce ad aprire la pagina per installare WebView2. Indirizzo:\n{URL_WEBVIEW2}")
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn testo_dialogo_spiega_le_tre_scelte() {
        let t = testo_dialogo();
        for parola in ["WebView2", "Si'", "No", "Annulla"] {
            assert!(t.contains(parola), "{t:?} non contiene {parola:?}");
        }
        assert_eq!(
            t,
            "Per l'interfaccia grafica serve Microsoft WebView2, che su questo PC manca.\n\nSi': apri la pagina per installarlo (serve internet).\nNo: crea subito un report del PC senza interfaccia (serve il permesso di amministratore).\nAnnulla: esci."
        );
    }

    #[test]
    fn scelta_da_codice_messagebox() {
        assert_eq!(scelta_da_codice(6), SceltaFallback::Installa);
        assert_eq!(scelta_da_codice(7), SceltaFallback::ReportOffline);
        for altro in [0, 1, 2, 3, 5, 8, -1] {
            assert_eq!(scelta_da_codice(altro), SceltaFallback::Esci, "{altro}");
        }
    }

    fn base() -> PathBuf {
        PathBuf::from(if cfg!(windows) {
            r"E:\chiavetta"
        } else {
            "/media/chiavetta"
        })
    }

    #[test]
    fn motore_accanto_all_exe_prima_di_resources() {
        let accanto = base().join("motore").join("clearcheck.ps1");
        let resources = base()
            .join("resources")
            .join("motore")
            .join("clearcheck.ps1");
        assert_eq!(script_motore_accanto(&base(), |_| true), accanto);
        assert_eq!(
            script_motore_accanto(&base(), |p| p == resources.as_path()),
            resources
        );
        // Nessuno dei due: il percorso principale, per il messaggio "manca il motore".
        assert_eq!(script_motore_accanto(&base(), |_| false), accanto);
    }

    fn busta(ok: bool, dati: serde_json::Value, errori: &[&str]) -> Busta {
        Busta {
            strumento: "VM ClearCheck".into(),
            versione: Some("0.3.0".into()),
            comando: Some("report-diagnosi".into()),
            ok,
            dati,
            errori: errori.iter().map(|e| e.to_string()).collect(),
            avvisi: Vec::new(),
        }
    }

    #[test]
    fn html_del_report_dalla_busta() {
        let html = base().join("report.html");
        let dati =
            serde_json::json!({"sessione": "20261206-101500-Ab12", "html": html, "json": "x"});
        assert_eq!(html_del_report(Ok(busta(true, dati, &[]))).unwrap(), html);
    }

    #[test]
    fn html_del_report_errori_in_italiano() {
        let uac = "Serve il permesso di amministratore: nessuna modifica fatta.";
        // Dal motore l'UAC rifiutato arriva con il codice davanti: il dialogo nativo
        // mostra solo il testo.
        assert_eq!(
            html_del_report(Err(format!("uac_rifiutato::{uac}"))).unwrap_err(),
            uac
        );
        assert_eq!(html_del_report(Err(uac.into())).unwrap_err(), uac);
        let e = html_del_report(Ok(busta(
            false,
            serde_json::Value::Null,
            &["Errore dello strumento: x", "y"],
        )));
        assert_eq!(e.unwrap_err(), "Errore dello strumento: x y");
        let e = html_del_report(Ok(busta(false, serde_json::Value::Null, &[])));
        assert_eq!(e.unwrap_err(), "Il report non e' stato creato.");
        for dati in [
            serde_json::Value::Null,
            serde_json::json!({"html": ""}),
            serde_json::json!({"html": "report.html"}),
            serde_json::json!({"html": 3}),
        ] {
            let e = html_del_report(Ok(busta(true, dati.clone(), &[]))).unwrap_err();
            assert!(e.contains("report"), "{dati}: {e}");
        }
    }

    #[test]
    fn portatile_con_file_marcatore() {
        let d = tempfile::tempdir().unwrap();
        std::fs::write(d.path().join("portatile"), "").unwrap();
        assert!(portatile(d.path()));
    }

    #[test]
    fn non_portatile_senza_marcatore() {
        let d = tempfile::tempdir().unwrap();
        assert!(!portatile(d.path()));
        // Una cartella con quel nome non e' il marcatore.
        std::fs::create_dir(d.path().join("portatile")).unwrap();
        assert!(!portatile(d.path()));
    }

    fn argomenti(a: &[&str]) -> Vec<String> {
        a.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn argomento_confronto_valido() {
        assert_eq!(
            sessione_da_argomenti(&argomenti(&[
                "vm-clearcheck.exe",
                "--confronto",
                "20261206-101500-Ab12"
            ])),
            Some("20261206-101500-Ab12".to_string())
        );
        assert!(id_sessione_valido("20261206-101500-ab12"));
    }

    #[test]
    fn argomento_confronto_non_valido_ignorato() {
        for a in [
            &["exe", "--confronto", "../x"][..],
            &["exe", "--confronto"],
            &["exe", "--altro", "20261206-101500-ab12"],
            &["exe"],
            &[],
            &["exe", "--confronto", "20261206-101500-ab12", "--altro"],
            &["exe", "--confronto", "20261206-101500-ab1"],
            &["exe", "--confronto", "20261206-101500-ab12\n"],
            &["exe", "--confronto", "20261206-101500-ab1\\"],
            &["exe", "--confronto", "2026120a-101500-ab12"],
            &["exe", "--confronto", "20261206-101500-ab12 "],
            &["exe", "--confronto", "20261206-101500-àb1"],
            &["exe", "--confronto", "20261206_101500-ab12"],
        ] {
            assert_eq!(sessione_da_argomenti(&argomenti(a)), None, "{a:?}");
        }
    }

    #[test]
    fn testo_report_pronto_dice_dove() {
        let html = base().join("report.html");
        let t = testo_report_pronto(&html, true, &[]);
        assert!(t.contains(&html.display().to_string()), "{t}");
        assert!(!t.contains("Non si e' aperto"), "{t}");
        assert!(testo_report_pronto(&html, false, &[]).contains("Non si e' aperto"));
        let avvisi = vec!["Copia del report salvata sulla chiavetta: E:\\dati.".to_string()];
        assert!(testo_report_pronto(&html, true, &avvisi)
            .ends_with("\n\nCopia del report salvata sulla chiavetta: E:\\dati."));
        assert!(testo_installa_non_riuscito().contains(URL_WEBVIEW2));
    }
}
