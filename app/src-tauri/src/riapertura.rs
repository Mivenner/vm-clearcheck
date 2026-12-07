//! Dopo un'applicazione con la misura "dopo" programmata al prossimo accesso, l'app si riapre una
//! volta sola sulla schermata del confronto: un valore in `HKCU\...\RunOnce`, che Windows toglie da
//! solo dopo averlo eseguito. Si scrive dall'app (non elevata), quindi nell'hive dell'utente
//! davanti al PC, non in quello del motore elevato.

// Fuori da Windows il registro non c'e': le funzioni pure servono ai test.
#![cfg_attr(not(windows), allow(dead_code))]

use std::ffi::OsString;
use std::path::Path;

use motore_client::Busta;
use serde_json::Value;

use crate::avvio::id_sessione_valido;

/// Il nome del valore in RunOnce: uno solo, l'ultima sessione vince (la schermata del confronto
/// elenca comunque tutte le sessioni pronte).
pub const NOME_VALORE: &str = "VMClearCheckConfronto";
const CHIAVE_RUNONCE: &str = r"Software\Microsoft\Windows\CurrentVersion\RunOnce";

/// La riga di comando registrata: `"<exe>" --confronto <sessione>` (exe tra virgolette). Resta un
/// `OsString` fino al registro, cosi' il percorso non perde caratteri (niente `display()`).
pub fn valore_runonce(exe: &Path, sessione: &str) -> OsString {
    let mut valore = OsString::from("\"");
    valore.push(exe.as_os_str());
    valore.push("\" --confronto ");
    valore.push(sessione);
    valore
}

/// La sessione restituita da `applica` chiede la riapertura? Solo se la misura dopo il riavvio e'
/// programmata, l'id e' valido e l'app non e' la versione portatile.
pub fn da_programmare(sessione: &Value, portatile: bool) -> bool {
    !portatile
        && sessione.get("misura_dopo_programmata") == Some(&Value::Bool(true))
        && sessione
            .get("id")
            .and_then(Value::as_str)
            .is_some_and(id_sessione_valido)
}

/// Dopo `applica`: se serve, programma la riapertura con `programma(id)`. Se non riesce l'applicazione
/// resta riuscita: si aggiunge solo un avviso in italiano.
pub fn dopo_applica(
    busta: &mut Busta,
    portatile: bool,
    programma: impl FnOnce(&str) -> Result<(), String>,
) {
    if !busta.ok || !da_programmare(&busta.dati, portatile) {
        return;
    }
    let Some(id) = busta.dati.get("id").and_then(Value::as_str) else {
        return;
    };
    if let Err(e) = programma(id) {
        busta.avvisi.push(format!(
            "L'app non si riaprira' da sola dopo il riavvio ({e}): il confronto prima/dopo lo trovi nello Storico appena la misura dopo il riavvio sara' completata."
        ));
    }
}

/// Programma la riapertura di questo eseguibile per la sessione `sessione`.
pub fn riapri_dopo_riavvio(sessione: &str) -> Result<(), String> {
    #[cfg(windows)]
    {
        let exe = std::env::current_exe()
            .map_err(|e| format!("percorso del programma non trovato: {e}"))?;
        programma_riapertura(dunce::simplified(&exe), sessione)
    }
    #[cfg(not(windows))]
    {
        let _ = sessione;
        Err("la riapertura dopo il riavvio c'e' solo su Windows".into())
    }
}

/// Scrive `HKCU\Software\Microsoft\Windows\CurrentVersion\RunOnce\VMClearCheckConfronto` (REG_SZ):
/// con piu' sessioni resta solo l'ultima.
#[cfg(windows)]
pub fn programma_riapertura(exe: &Path, sessione: &str) -> Result<(), String> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Foundation::ERROR_SUCCESS;
    use windows_sys::Win32::System::Registry::{
        RegCloseKey, RegCreateKeyExW, RegSetValueExW, HKEY, HKEY_CURRENT_USER, KEY_SET_VALUE,
        REG_OPTION_NON_VOLATILE, REG_SZ,
    };

    if !id_sessione_valido(sessione) {
        return Err(format!("id di sessione non valido: {sessione}"));
    }
    let wide = |s: &str| s.encode_utf16().chain(Some(0)).collect::<Vec<u16>>();
    let chiave = wide(CHIAVE_RUNONCE);
    let nome = wide(NOME_VALORE);
    let valore: Vec<u16> = valore_runonce(exe, sessione)
        .encode_wide()
        .chain(Some(0))
        .collect();
    let byte =
        u32::try_from(valore.len() * 2).map_err(|_| "percorso del programma troppo lungo")?;
    let mut hkey: HKEY = std::ptr::null_mut();
    // SAFETY: stringhe UTF-16 terminate da zero che vivono fino alla fine della funzione; hkey e'
    // scritto da RegCreateKeyExW e chiuso una volta sola.
    unsafe {
        let r = RegCreateKeyExW(
            HKEY_CURRENT_USER,
            chiave.as_ptr(),
            0,
            std::ptr::null(),
            REG_OPTION_NON_VOLATILE,
            KEY_SET_VALUE,
            std::ptr::null(),
            &mut hkey,
            std::ptr::null_mut(),
        );
        if r != ERROR_SUCCESS {
            return Err(format!("chiave RunOnce non aperta, errore di Windows {r}"));
        }
        let r = RegSetValueExW(hkey, nome.as_ptr(), 0, REG_SZ, valore.as_ptr().cast(), byte);
        RegCloseKey(hkey);
        if r != ERROR_SUCCESS {
            return Err(format!("valore RunOnce non scritto, errore di Windows {r}"));
        }
    }
    Ok(())
}

#[cfg(test)]
mod test {
    use std::path::PathBuf;

    use serde_json::json;

    use super::*;

    const ID: &str = "20261206-101500-ab12";

    #[test]
    fn valore_runonce_tra_virgolette() {
        let exe = PathBuf::from(if cfg!(windows) {
            r"C:\Program Files\VM ClearCheck\vm-clearcheck.exe"
        } else {
            "/opt/VM ClearCheck/vm-clearcheck"
        });
        assert_eq!(
            valore_runonce(&exe, ID),
            OsString::from(format!("\"{}\" --confronto {ID}", exe.display()))
        );
    }

    #[test]
    fn riapertura_solo_se_misura_programmata_e_non_portatile() {
        let programmata = json!({"id": ID, "misura_dopo_programmata": true});
        assert!(da_programmare(&programmata, false));
        assert!(!da_programmare(&programmata, true));
        for s in [
            json!({"id": ID, "misura_dopo_programmata": false}),
            json!({"id": ID}),
            json!({"id": ID, "misura_dopo_programmata": "true"}),
            json!({"id": "../x", "misura_dopo_programmata": true}),
            json!({"misura_dopo_programmata": true}),
            Value::Null,
        ] {
            assert!(!da_programmare(&s, false), "{s}");
        }
    }

    fn busta(ok: bool, dati: Value) -> Busta {
        Busta {
            strumento: "VM ClearCheck".into(),
            versione: Some("0.3.0".into()),
            comando: Some("applica".into()),
            ok,
            dati,
            errori: Vec::new(),
            avvisi: vec!["prima".into()],
        }
    }

    #[test]
    fn dopo_applica_programma_la_sessione() {
        let mut b = busta(true, json!({"id": ID, "misura_dopo_programmata": true}));
        let mut chiesta = None;
        dopo_applica(&mut b, false, |id| {
            chiesta = Some(id.to_string());
            Ok(())
        });
        assert_eq!(chiesta.as_deref(), Some(ID));
        assert_eq!(b.avvisi, vec!["prima".to_string()]);
        assert!(b.ok);
    }

    #[test]
    fn dopo_applica_errore_diventa_avviso() {
        let mut b = busta(true, json!({"id": ID, "misura_dopo_programmata": true}));
        dopo_applica(&mut b, false, |_| Err("accesso negato".into()));
        assert!(b.ok);
        assert_eq!(b.avvisi.len(), 2);
        assert!(b.avvisi[1].contains("accesso negato"), "{:?}", b.avvisi);
        assert!(b.avvisi[1].contains("Storico"), "{:?}", b.avvisi);
    }

    #[test]
    fn dopo_applica_non_programma_se_non_serve() {
        for (ok, dati, portatile) in [
            (
                false,
                json!({"id": ID, "misura_dopo_programmata": true}),
                false,
            ),
            (
                true,
                json!({"id": ID, "misura_dopo_programmata": true}),
                true,
            ),
            (
                true,
                json!({"id": ID, "misura_dopo_programmata": false}),
                false,
            ),
        ] {
            let mut b = busta(ok, dati);
            dopo_applica(&mut b, portatile, |_| panic!("non doveva programmare"));
            assert_eq!(b.avvisi, vec!["prima".to_string()]);
        }
    }
}
