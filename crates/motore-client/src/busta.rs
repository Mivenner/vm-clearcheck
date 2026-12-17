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

/// Una riga di progresso della misura (`{"progresso":true,"area":...}`), se
/// `riga` e' esattamente un oggetto JSON con `progresso` vero. Una riga della
/// busta multilinea (per esempio `"progresso": true,` dentro `dati`) non e'
/// un oggetto JSON da sola e non viene riconosciuta.
pub(crate) fn progresso_da_riga(riga: &str) -> Option<serde_json::Value> {
    let riga = riga.trim().trim_start_matches('\u{feff}').trim();
    let valore: serde_json::Value = serde_json::from_str(riga).ok()?;
    if valore.get("progresso") == Some(&serde_json::Value::Bool(true)) {
        Some(valore)
    } else {
        None
    }
}

/// Legge la busta dall'uscita del motore. `codice` e' il codice d'uscita del processo
/// (`None` se il processo non ne ha dato uno). Le righe di progresso della
/// misura che precedono la busta (una per riga, JSON compatto) si tolgono:
/// la busta resta quella di sempre, anche se e' su piu' righe.
pub fn interpreta(stdout: &[u8], codice: Option<i32>) -> Result<Esito, ErroreMotore> {
    let byte = stdout.strip_prefix(b"\xEF\xBB\xBF").unwrap_or(stdout);
    let testo = String::from_utf8_lossy(byte);
    let senza_progresso: String = testo
        .lines()
        .filter(|riga| progresso_da_riga(riga).is_none())
        .collect::<Vec<_>>()
        .join("\n");
    let testo = senza_progresso.trim();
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
    fn righe_di_progresso_prima_della_busta_tollerate() {
        // Come le scrive il motore: righe compatte di progresso, poi la busta
        // multilinea di ConvertTo-Json.
        let busta = "{\n  \"strumento\": \"VM ClearCheck\",\n  \"comando\": \"punteggio\",\n  \"ok\": true,\n  \"dati\": { \"punteggio\": 90 },\n  \"errori\": [],\n  \"avvisi\": []\n}";
        let testo = format!(
            "{{\"progresso\":true,\"area\":\"dischi\",\"stato\":\"attiva\",\"valori\":{{}}}}\r\n{{\"progresso\":true,\"area\":\"dischi\",\"stato\":\"fatta\",\"valori\":{{\"spazio_libero_gb\":42.5}}}}\n{{\"progresso\" : true, \"area\" : \"rete\", \"stato\" : \"fatta\", \"valori\" : {{\"critici\":0,\"avvisi\":1}}}}\n{busta}\n"
        );
        let e = interpreta(testo.as_bytes(), Some(0)).unwrap();
        assert_eq!(e.busta.comando.as_deref(), Some("punteggio"));
        assert_eq!(e.busta.dati["punteggio"], 90);
    }

    #[test]
    fn progresso_da_riga_solo_oggetti_con_progresso_vero() {
        let v = progresso_da_riga(
            "{\"progresso\":true,\"area\":\"sistema\",\"stato\":\"fatta\",\"valori\":{\"ram_usata_pct\":61.2}}",
        )
        .unwrap();
        assert_eq!(v["area"], "sistema");
        assert_eq!(v["valori"]["ram_usata_pct"], 61.2);
        // Non progresso: falso, assente, o solo una riga dentro la busta.
        assert!(progresso_da_riga("{\"progresso\":false,\"area\":\"rete\"}").is_none());
        assert!(progresso_da_riga("{\"area\":\"rete\"}").is_none());
        assert!(progresso_da_riga("\"progresso\": true,").is_none());
        assert!(progresso_da_riga("\"valori\": {\"progresso\":true},").is_none());
        assert!(progresso_da_riga("").is_none());
        assert!(progresso_da_riga("non json").is_none());
    }

    #[test]
    fn solo_progresso_senza_busta_non_valido() {
        let testo = "{\"progresso\":true,\"area\":\"rete\",\"stato\":\"fatta\",\"valori\":{}}\n";
        assert!(matches!(
            interpreta(testo.as_bytes(), Some(0)),
            Err(ErroreMotore::UscitaNonValida(_))
        ));
        // Una riga JSON che non e' progresso non si toglie: rovina la busta.
        let testo = format!("{{\"progresso\":false}}\n{BUSTA}");
        assert!(matches!(
            interpreta(testo.as_bytes(), Some(0)),
            Err(ErroreMotore::UscitaNonValida(_))
        ));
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
