//! La busta JSON che il motore scrive su stdout (o nel file di `-Out`).

use serde::{Deserialize, Serialize};

use crate::ErroreMotore;

/// Quanti caratteri di un'uscita non valida finiscono nel messaggio d'errore.
const ANTEPRIMA: usize = 200;

#[derive(Debug, Clone, PartialEq, Deserialize, Serialize)]
pub struct Busta {
    pub strumento: String,
    #[serde(default)]
    pub versione: Option<String>,
    #[serde(default)]
    pub comando: Option<String>,
    pub ok: bool,
    #[serde(default)]
    pub dati: serde_json::Value,
    #[serde(default)]
    pub errori: Vec<String>,
    #[serde(default)]
    pub avvisi: Vec<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Esito {
    pub busta: Busta,
    /// 0 ok, 1 avvisi, 2 problemi, 3 errore dello strumento.
    pub codice: i32,
}

/// Legge la busta dall'uscita del motore. `codice` e' il codice d'uscita del processo
/// (`None` se il processo non ne ha dato uno).
pub fn interpreta(stdout: &[u8], codice: Option<i32>) -> Result<Esito, ErroreMotore> {
    let byte = stdout.strip_prefix(b"\xEF\xBB\xBF").unwrap_or(stdout);
    let testo = String::from_utf8_lossy(byte);
    let testo = testo.trim();
    if testo.is_empty() {
        return Err(ErroreMotore::UscitaNonValida("nessuna risposta.".into()));
    }
    let busta: Busta = serde_json::from_str(testo).map_err(|_| {
        let inizio: String = testo.chars().take(ANTEPRIMA).collect();
        ErroreMotore::UscitaNonValida(format!("la risposta inizia con \"{inizio}\""))
    })?;
    // Un codice che il motore non usa (o nessun codice) vuol dire che qualcosa e' andato storto.
    let codice = codice.filter(|c| (0..=3).contains(c)).unwrap_or(3);
    Ok(Esito { busta, codice })
}

#[cfg(test)]
mod test {
    use super::*;

    const BUSTA: &str = r#"{"strumento":"VM ClearCheck","versione":"0.2.0","comando":"avvio","ok":true,
        "dati":[{"nome":"OneDrive","stato":"WARN"}],"errori":[],"avvisi":["un avviso"]}"#;

    #[test]
    fn busta_valida_codice_1() {
        let e = interpreta(BUSTA.as_bytes(), Some(1)).unwrap();
        assert_eq!(e.codice, 1);
        assert_eq!(e.busta.strumento, "VM ClearCheck");
        assert_eq!(e.busta.versione.as_deref(), Some("0.2.0"));
        assert_eq!(e.busta.comando.as_deref(), Some("avvio"));
        assert!(e.busta.ok);
        assert_eq!(e.busta.dati[0]["nome"], "OneDrive");
        assert!(e.busta.errori.is_empty());
        assert_eq!(e.busta.avvisi, vec!["un avviso".to_string()]);
    }

    #[test]
    fn spazi_e_a_capo_attorno_accettati() {
        let testo = format!("\r\n  {BUSTA}\r\n");
        assert_eq!(interpreta(testo.as_bytes(), Some(0)).unwrap().codice, 0);
    }

    #[test]
    fn stdout_vuoto_uscita_non_valida() {
        assert!(matches!(
            interpreta(b"", Some(0)),
            Err(ErroreMotore::UscitaNonValida(_))
        ));
        assert!(matches!(
            interpreta(b" \r\n", Some(3)),
            Err(ErroreMotore::UscitaNonValida(_))
        ));
        assert!(matches!(
            interpreta(b"\xEF\xBB\xBF", Some(0)),
            Err(ErroreMotore::UscitaNonValida(_))
        ));
    }

    #[test]
    fn stdout_non_json_uscita_non_valida() {
        let testo = format!("Impossibile caricare il file {}FINE", "x".repeat(300));
        match interpreta(testo.as_bytes(), Some(1)) {
            Err(ErroreMotore::UscitaNonValida(m)) => {
                let primi: String = testo.chars().take(200).collect();
                assert!(m.contains(&primi), "{m}");
                assert!(!m.contains("FINE"), "{m}");
            }
            altro => panic!("{altro:?}"),
        }
    }

    #[test]
    fn json_senza_strumento_o_ok_non_valido() {
        assert!(matches!(
            interpreta(b"{\"ok\":true}", Some(0)),
            Err(ErroreMotore::UscitaNonValida(_))
        ));
        assert!(matches!(
            interpreta(b"{\"strumento\":\"VM ClearCheck\"}", Some(0)),
            Err(ErroreMotore::UscitaNonValida(_))
        ));
        assert!(matches!(
            interpreta(b"[1,2]", Some(0)),
            Err(ErroreMotore::UscitaNonValida(_))
        ));
    }

    #[test]
    fn bom_utf8_accettato() {
        let mut b = vec![0xEF, 0xBB, 0xBF];
        b.extend_from_slice(BUSTA.as_bytes());
        assert_eq!(interpreta(&b, Some(2)).unwrap().codice, 2);
    }

    #[test]
    fn campi_mancanti_diventano_vuoti() {
        // La busta di riserva del motore quando anche Write-CCEnvelope fallisce.
        let e = interpreta(
            br#"{"strumento":"VM ClearCheck","ok":false,"errori":["errore dello strumento"]}"#,
            Some(3),
        )
        .unwrap();
        assert_eq!(e.busta.versione, None);
        assert_eq!(e.busta.comando, None);
        assert!(e.busta.dati.is_null());
        assert_eq!(e.busta.errori, vec!["errore dello strumento".to_string()]);
        assert!(e.busta.avvisi.is_empty());
        let e = interpreta(br#"{"strumento":"VM ClearCheck","ok":true}"#, Some(0)).unwrap();
        assert!(e.busta.errori.is_empty());
    }

    #[test]
    fn codice_none_diventa_3() {
        assert_eq!(interpreta(BUSTA.as_bytes(), None).unwrap().codice, 3);
    }

    #[test]
    fn codice_fuori_scala_diventa_3() {
        assert_eq!(interpreta(BUSTA.as_bytes(), Some(-1)).unwrap().codice, 3);
        assert_eq!(interpreta(BUSTA.as_bytes(), Some(4)).unwrap().codice, 3);
        assert_eq!(
            interpreta(BUSTA.as_bytes(), Some(-1073741510))
                .unwrap()
                .codice,
            3
        );
    }
}
