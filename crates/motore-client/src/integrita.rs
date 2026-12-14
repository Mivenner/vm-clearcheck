//! Manifesto SHA-256 dei file del motore, generato in build da `build.rs` e
//! incorporato nell'eseguibile. Prima di ogni lancio elevato l'app verifica che
//! i file in `motore\` siano quelli di questa build: nella versione portatile la
//! cartella e' scrivibile dall'utente, e senza controllo uno script alterato
//! girerebbe come amministratore al primo UAC (e finirebbe copiato in ProgramData
//! per l'attivita' MisuraDopo). Gli script restano leggibili: cambia solo che una
//! modifica silenziosa ferma l'elevazione con un messaggio chiaro.

use std::path::Path;

use sha2::{Digest, Sha256};

use crate::ErroreMotore;

include!(concat!(env!("OUT_DIR"), "/manifesto_motore.rs"));

/// Verifica tutti i file del manifesto nella cartella dello script.
/// `Ok(())` solo se ogni file c'e' ed e' identico a quello della build.
pub fn verifica_motore(script: &Path) -> Result<(), ErroreMotore> {
    let cartella = script
        .parent()
        .ok_or_else(|| ErroreMotore::MotoreMancante(script.to_path_buf()))?;
    verifica_con_manifesto(cartella, MANIFESTO_MOTORE)
}

fn verifica_con_manifesto(
    cartella: &Path,
    manifesto: &[(&str, &str)],
) -> Result<(), ErroreMotore> {
    for (relativo, atteso) in manifesto {
        let percorso = cartella.join(relativo.replace('/', std::path::MAIN_SEPARATOR_STR));
        let byte = std::fs::read(&percorso)
            .map_err(|_| ErroreMotore::MotoreAlterato(relativo.to_string()))?;
        let calcolato = format!("{:x}", Sha256::digest(&byte));
        if calcolato != *atteso {
            return Err(ErroreMotore::MotoreAlterato(relativo.to_string()));
        }
    }
    Ok(())
}

#[cfg(test)]
mod test {
    use super::*;

    fn manifesto_di(contenuto: &[u8]) -> String {
        format!("{:x}", Sha256::digest(contenuto))
    }

    #[test]
    fn motore_integro_passa() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join("clearcheck.ps1"), b"script").unwrap();
        let hash = manifesto_di(b"script");
        let manifesto = [("clearcheck.ps1", hash.as_str())];
        assert!(verifica_con_manifesto(dir.path(), &manifesto).is_ok());
    }

    #[test]
    fn script_alterato_rifiutato() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join("clearcheck.ps1"), b"manomesso").unwrap();
        let hash = manifesto_di(b"script");
        let manifesto = [("clearcheck.ps1", hash.as_str())];
        assert_eq!(
            verifica_con_manifesto(dir.path(), &manifesto),
            Err(ErroreMotore::MotoreAlterato("clearcheck.ps1".into()))
        );
    }

    #[test]
    fn file_mancante_rifiutato() {
        let dir = tempfile::tempdir().unwrap();
        let hash = manifesto_di(b"script");
        let manifesto = [("core/Apply.ps1", hash.as_str())];
        assert_eq!(
            verifica_con_manifesto(dir.path(), &manifesto),
            Err(ErroreMotore::MotoreAlterato("core/Apply.ps1".into()))
        );
    }

    #[test]
    fn manifesto_copre_lo_script_principale() {
        assert!(MANIFESTO_MOTORE.iter().any(|(p, _)| *p == "clearcheck.ps1"));
        assert!(MANIFESTO_MOTORE.len() > 20);
    }
}
