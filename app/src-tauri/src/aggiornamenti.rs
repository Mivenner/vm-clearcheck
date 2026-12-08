//! Aggiornamenti dell'app installata da GitHub Releases (updater di Tauri, pacchetti firmati).
//!
//! Solo con licenza Casa o Tecnico, solo nella versione installata (mai nella portatile) e solo se questa
//! versione contiene la chiave pubblica dell'updater. Nessun controllo automatico: la rete si usa
//! solo quando il tecnico preme "Cerca aggiornamenti" (o "Installa e riavvia"). La decisione si
//! prende qui in Rust (`StatoApp.aggiornamenti_disponibili`) e i comandi la ricontrollano: il flag
//! che vede l'interfaccia non basta.

use std::time::Duration;

use serde::Serialize;
use tauri::{AppHandle, State};
use tauri_plugin_updater::{Error as ErroreUpdater, Update, UpdaterExt};

use crate::comandi::Licenza;
use crate::stato::StatoApp;

pub const NON_DISPONIBILI: &str = "Aggiornamenti non disponibili in questa versione.";
const NESSUN_AGGIORNAMENTO: &str =
    "Nessun aggiornamento da installare: hai gia' l'ultima versione.";
/// Oltre questo tempo una richiesta a GitHub si considera non riuscita.
const ATTESA_MASSIMA: Duration = Duration::from_secs(60);

/// Gli aggiornamenti si possono cercare solo con licenza Casa o Tecnico, sull'app installata, con la chiave pubblica.
pub fn disponibili(livello: &str, portatile: bool, pubkey: &str) -> bool {
    matches!(livello, "casa" | "tecnico") && !portatile && !pubkey.trim().is_empty()
}

/// La chiave pubblica dell'updater (`plugins.updater.pubkey` di tauri.conf.json), vuota se manca.
pub fn chiave_da_config(config: &tauri::Config) -> String {
    config
        .plugins
        .0
        .get("updater")
        .and_then(|u| u.get("pubkey"))
        .and_then(|k| k.as_str())
        .unwrap_or_default()
        .to_string()
}

/// I comandi rifiutano tutto se lo stato deciso in Rust non consente gli aggiornamenti.
pub fn consenti(stato: &StatoApp) -> Result<(), String> {
    if stato.aggiornamenti_disponibili {
        Ok(())
    } else {
        Err(NON_DISPONIBILI.to_string())
    }
}

/// La risposta di `cerca_aggiornamento`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Ricerca {
    pub disponibile: bool,
    pub versione: Option<String>,
    pub note: Option<String>,
}

impl Ricerca {
    fn da(update: Option<&Update>) -> Self {
        match update {
            Some(u) => Ricerca {
                disponibile: true,
                versione: Some(u.version.clone()),
                note: u.body.clone().filter(|n| !n.trim().is_empty()),
            },
            None => Ricerca {
                disponibile: false,
                versione: None,
                note: None,
            },
        }
    }
}

/// Il motivo di un errore dell'updater in parole semplici, sempre in italiano: i casi rari (o futuri:
/// l'enum e' `non_exhaustive`) finiscono in un motivo generico.
fn motivo(e: &ErroreUpdater) -> String {
    match e {
        ErroreUpdater::Reqwest(_) | ErroreUpdater::Network(_) | ErroreUpdater::Http(_) => {
            "connessione a GitHub non riuscita".to_string()
        }
        ErroreUpdater::ReleaseNotFound
        | ErroreUpdater::Serialization(_)
        | ErroreUpdater::Semver(_)
        | ErroreUpdater::UrlParse(_) => "risposta del server non valida".to_string(),
        ErroreUpdater::TargetNotFound(_) | ErroreUpdater::TargetsNotFound(_) => {
            "nella versione pubblicata manca il pacchetto per Windows".to_string()
        }
        ErroreUpdater::Minisign(_)
        | ErroreUpdater::Base64(_)
        | ErroreUpdater::SignatureUtf8(_)
        | ErroreUpdater::SignedVersionMismatch { .. }
        | ErroreUpdater::MissingSignedVersion => "firma del pacchetto non valida".to_string(),
        ErroreUpdater::Io(_)
        | ErroreUpdater::TempDirNotFound
        | ErroreUpdater::TempDirNotOnSameMountPoint
        | ErroreUpdater::FailedToDetermineExtractPath => {
            "errore nel leggere o scrivere i file dell'aggiornamento".to_string()
        }
        _ => "errore imprevisto dell'aggiornamento".to_string(),
    }
}

fn senza_punto(testo: &str) -> &str {
    testo.trim_end().trim_end_matches('.')
}

pub fn errore_controllo(e: &ErroreUpdater) -> String {
    format!(
        "Non riesco a controllare gli aggiornamenti: {}.",
        senza_punto(&motivo(e))
    )
}

pub fn errore_installazione(e: &ErroreUpdater) -> String {
    format!(
        "Non riesco a installare l'aggiornamento: {}.",
        senza_punto(&motivo(e))
    )
}

async fn trova(app: &AppHandle) -> Result<Option<Update>, String> {
    let updater = app
        .updater_builder()
        .timeout(ATTESA_MASSIMA)
        .build()
        .map_err(|e| errore_controllo(&e))?;
    updater.check().await.map_err(|e| errore_controllo(&e))
}

#[tauri::command]
pub async fn cerca_aggiornamento(
    app: AppHandle,
    licenza: State<'_, Licenza>,
) -> Result<Ricerca, String> {
    consenti(&licenza.leggi())?;
    let update = trova(&app).await?;
    Ok(Ricerca::da(update.as_ref()))
}

/// Scarica e installa (installer NSIS in modalita' passiva), poi riavvia l'app.
#[tauri::command]
pub async fn installa_aggiornamento(
    app: AppHandle,
    licenza: State<'_, Licenza>,
) -> Result<(), String> {
    consenti(&licenza.leggi())?;
    let Some(update) = trova(&app).await? else {
        return Err(NESSUN_AGGIORNAMENTO.to_string());
    };
    update
        .download_and_install(|_, _| {}, || {})
        .await
        .map_err(|e| errore_installazione(&e))?;
    // Su Windows l'installer chiude gia' l'app e la riapre; altrove la si riavvia qui.
    app.restart()
}

#[cfg(test)]
mod test {
    use super::*;
    use crate::stato::stato_da;
    use licenza::EsitoRicerca;

    const CHIAVE: &str = "dW50cnVzdGVkIGNvbW1lbnQ6IG1pbmlzaWduIHB1YmxpYyBrZXk=";

    #[test]
    fn gratis_mai() {
        assert!(!disponibili("gratis", false, CHIAVE));
        assert!(!disponibili("gratis", true, CHIAVE));
    }

    #[test]
    fn aggiornamenti_anche_in_casa() {
        assert!(disponibili("casa", false, CHIAVE));
        assert!(!disponibili("casa", true, CHIAVE));
        assert!(!disponibili("casa", false, ""));
    }

    #[test]
    fn portatile_mai() {
        assert!(!disponibili("tecnico", true, CHIAVE));
    }

    #[test]
    fn senza_chiave_mai() {
        assert!(!disponibili("tecnico", false, ""));
        assert!(!disponibili("tecnico", false, "  \n\t"));
    }

    #[test]
    fn tecnico_installato_con_chiave_si() {
        assert!(disponibili("tecnico", false, CHIAVE));
        assert!(disponibili("tecnico", false, &format!("  {CHIAVE}\n")));
    }

    #[test]
    fn comandi_rifiutati_se_non_disponibili() {
        let mut s = stato_da(EsitoRicerca {
            licenza: None,
            motivo: None,
        });
        assert_eq!(consenti(&s), Err(NON_DISPONIBILI.to_string()));
        s.aggiornamenti_disponibili = true;
        assert_eq!(consenti(&s), Ok(()));
    }

    #[test]
    fn chiave_letta_da_tauri_conf() {
        let mut config: tauri::Config =
            serde_json::from_str(include_str!("../tauri.conf.json")).unwrap();
        // La chiave configurata e' una chiave pubblica minisign (mai quella privata): in base64
        // comincia con "untrusted comment: minisign public key".
        assert!(
            chiave_da_config(&config)
                .starts_with("dW50cnVzdGVkIGNvbW1lbnQ6IG1pbmlzaWduIHB1YmxpYyBr"),
            "pubkey dell'updater mancante o non pubblica"
        );
        assert_eq!(
            config.plugins.0["updater"]["endpoints"],
            serde_json::json!([
                "https://github.com/Mivenner/vm-clearcheck/releases/latest/download/latest.json"
            ])
        );
        // Un latest.json falsificato non puo' abbinare una versione alta al pacchetto firmato di una vecchia.
        assert_eq!(config.plugins.0["updater"]["requireSignedVersion"], true);
        let letta: tauri_plugin_updater::Config =
            serde_json::from_value(config.plugins.0["updater"].clone()).unwrap();
        assert!(letta.require_signed_version);
        assert_eq!(
            config.plugins.0["updater"]["windows"]["installMode"],
            "passive"
        );
        config.plugins.0.insert(
            "updater".into(),
            serde_json::json!({ "pubkey": CHIAVE, "endpoints": [] }),
        );
        assert_eq!(chiave_da_config(&config), CHIAVE);
        config.plugins.0.remove("updater");
        assert_eq!(chiave_da_config(&config), "");
    }

    #[test]
    fn errori_in_italiano_con_un_punto_solo() {
        assert_eq!(
            errore_controllo(&ErroreUpdater::ReleaseNotFound),
            "Non riesco a controllare gli aggiornamenti: risposta del server non valida."
        );
        assert_eq!(
            errore_controllo(&ErroreUpdater::Network("timeout".into())),
            "Non riesco a controllare gli aggiornamenti: connessione a GitHub non riuscita."
        );
        let parse = serde_json::from_str::<serde_json::Value>("{").unwrap_err();
        assert_eq!(
            errore_controllo(&ErroreUpdater::Serialization(parse)),
            "Non riesco a controllare gli aggiornamenti: risposta del server non valida."
        );
        assert_eq!(
            errore_installazione(&ErroreUpdater::MissingSignedVersion),
            "Non riesco a installare l'aggiornamento: firma del pacchetto non valida."
        );
        let disco = std::io::Error::new(std::io::ErrorKind::StorageFull, "disk full");
        assert_eq!(
            errore_installazione(&ErroreUpdater::Io(disco)),
            "Non riesco a installare l'aggiornamento: errore nel leggere o scrivere i file \
             dell'aggiornamento."
        );
        assert_eq!(
            errore_installazione(&ErroreUpdater::TempDirNotFound),
            "Non riesco a installare l'aggiornamento: errore nel leggere o scrivere i file \
             dell'aggiornamento."
        );
        // Tutti gli altri casi: un motivo generico in italiano, mai il testo inglese dell'updater.
        for e in [
            ErroreUpdater::EmptyEndpoints,
            ErroreUpdater::UnsupportedArch,
            ErroreUpdater::InsecureTransportProtocol,
            ErroreUpdater::FormatDate,
        ] {
            assert_eq!(
                errore_installazione(&e),
                "Non riesco a installare l'aggiornamento: errore imprevisto dell'aggiornamento."
            );
        }
    }

    #[test]
    fn ricerca_senza_aggiornamento() {
        assert_eq!(
            serde_json::to_value(Ricerca::da(None)).unwrap(),
            serde_json::json!({ "disponibile": false, "versione": null, "note": null })
        );
    }
}
