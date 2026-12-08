//! Ponte tra l'app di VM ClearCheck e il motore PowerShell (`engine/clearcheck.ps1`).
//!
//! Decide quali righe di comando del motore sono permesse e come si costruiscono
//! ([`argomenti`]), applica le regole delle modalita' Cliente e Tecnico (l'interfaccia non
//! puo' aggirarle), quota gli argomenti per Windows ([`quota_argomento`], [`riga_di_comando`]),
//! legge la busta JSON del motore ([`interpreta`]) e lancia il motore ([`Esecutore`]); i
//! comandi che cambiano il sistema passano dall'UAC.

use std::fmt;
use std::path::PathBuf;

mod busta;
mod comandi;
mod esegui;
mod lavoro;
mod quota;

pub use busta::{interpreta, Busta, Esito};
pub use comandi::{argomenti, richiede_admin, Contesto, Modalita, Richiesta};
pub use esegui::{cartella_dati_predefinita, esegui_richiesta, esegui_richiesta_con_id, Esecutore};
#[cfg(windows)]
pub use esegui::{con_com, EsecutoreWindows};
pub use lavoro::{
    ferma_lavoro, leggi_avanzamento, nuovo_id_lavoro, percorso_avanzamento, percorso_consenso,
    Avanzamento,
};
pub use quota::{quota_argomento, riga_di_comando};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ErroreMotore {
    /// L'utente ha detto no alla richiesta dell'UAC.
    UacRifiutato,
    PowershellMancante,
    MotoreMancante(PathBuf),
    UscitaNonValida(String),
    UscitaMancante,
    ParametroNonValido(String),
    Io(String),
}

impl fmt::Display for ErroreMotore {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ErroreMotore::UacRifiutato => {
                write!(f, "Serve il permesso di amministratore: nessuna modifica fatta.")
            }
            ErroreMotore::PowershellMancante => write!(
                f,
                "Windows PowerShell non e' stato trovato su questo PC: senza PowerShell VM ClearCheck non puo' fare i controlli."
            ),
            ErroreMotore::MotoreMancante(p) => write!(
                f,
                "Manca il motore di VM ClearCheck ({}): reinstallare il programma.",
                p.display()
            ),
            ErroreMotore::UscitaNonValida(d) => {
                write!(f, "Il motore ha dato una risposta che non si riesce a leggere: {d}")
            }
            ErroreMotore::UscitaMancante => write!(
                f,
                "Il motore non ha restituito una risposta: l'operazione potrebbe non essere stata completata. Se riguardava modifiche al PC, controlla lo Storico."
            ),
            ErroreMotore::ParametroNonValido(d) => write!(f, "Valore non accettato: {d}"),
            ErroreMotore::Io(d) => write!(f, "Errore di lettura o di avvio del motore: {d}"),
        }
    }
}

impl std::error::Error for ErroreMotore {}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn uac_rifiutato_testo_esatto() {
        assert_eq!(
            ErroreMotore::UacRifiutato.to_string(),
            "Serve il permesso di amministratore: nessuna modifica fatta."
        );
    }

    #[test]
    fn uscita_mancante_vale_per_ogni_comando_elevato() {
        // applica, ripristina, report e importa-licenza: non solo le modifiche.
        assert_eq!(
            ErroreMotore::UscitaMancante.to_string(),
            "Il motore non ha restituito una risposta: l'operazione potrebbe non essere stata completata. Se riguardava modifiche al PC, controlla lo Storico."
        );
    }

    #[test]
    fn ogni_errore_ha_un_testo_in_italiano() {
        let casi = [
            (ErroreMotore::PowershellMancante, "PowerShell"),
            (
                ErroreMotore::MotoreMancante(PathBuf::from("X:/motore/clearcheck.ps1")),
                "X:/motore/clearcheck.ps1",
            ),
            (ErroreMotore::UscitaNonValida("boh".into()), "boh"),
            (ErroreMotore::UscitaMancante, "risposta"),
            (ErroreMotore::ParametroNonValido("nome".into()), "nome"),
            (ErroreMotore::Io("disco".into()), "disco"),
        ];
        for (errore, atteso) in casi {
            let testo = errore.to_string();
            assert!(testo.contains(atteso), "{testo:?} non contiene {atteso:?}");
            // Parole italiane, niente testi di sistema inglesi.
            assert!(
                ["non", "il", "del", "di"]
                    .iter()
                    .any(|p| testo.split(|c: char| !c.is_alphanumeric()).any(|w| w == *p)),
                "{testo:?} non sembra italiano"
            );
        }
    }
}
