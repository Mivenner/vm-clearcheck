//! Lo stato dell'app che vede l'interfaccia: modalita' (Cliente o Tecnico) e licenza.

use licenza::EsitoRicerca;
use motore_client::{Contesto, Modalita};
use serde::Serialize;

/// La versione dell'app: una sola fonte, `version` di `app/src-tauri/Cargo.toml`. Un test controlla
/// che `tauri.conf.json`, `package.json` e `package-lock.json` dicano lo stesso numero.
pub const VERSIONE: &str = env!("CARGO_PKG_VERSION");

const NESSUNA_LICENZA: &str = "Nessuna licenza tecnico trovata.";

/// Il tecnico preso dalla licenza valida.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Tecnico {
    pub nome: String,
    pub id: String,
    pub scadenza: String,
}

/// La risposta di `stato_app` (e di `ricarica_licenza` e `importa_licenza`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct StatoApp {
    /// `"cliente"` oppure `"tecnico"`.
    pub modalita: &'static str,
    pub tecnico: Option<Tecnico>,
    pub motivo_licenza: Option<String>,
    pub versione: &'static str,
    /// Versione portatile (c'e' il file `portatile` accanto all'exe).
    pub portatile: bool,
    /// Tecnico, app installata e chiave dell'updater presente: deciso in Rust (`Licenza`), i comandi
    /// degli aggiornamenti lo ricontrollano.
    pub aggiornamenti_disponibili: bool,
    /// La sessione da confrontare se l'app si e' riaperta dopo il riavvio (`--confronto <id>`).
    pub confronto: Option<String>,
}

impl StatoApp {
    /// Il contesto con cui si lancia il motore: Tecnico solo con una licenza valida.
    pub fn contesto(&self) -> Contesto {
        match &self.tecnico {
            Some(t) => Contesto {
                modalita: Modalita::Tecnico,
                tecnico: Some(t.nome.clone()),
            },
            None => Contesto {
                modalita: Modalita::Cliente,
                tecnico: None,
            },
        }
    }
}

/// Lo stato dell'app dal risultato della ricerca della licenza. Senza licenza valida: Cliente.
pub fn stato_da(esito: EsitoRicerca) -> StatoApp {
    match esito.licenza {
        Some((dati, _percorso)) => StatoApp {
            modalita: "tecnico",
            tecnico: Some(Tecnico {
                nome: dati.nome,
                id: dati.id,
                scadenza: dati.scadenza,
            }),
            motivo_licenza: None,
            versione: VERSIONE,
            portatile: false,
            aggiornamenti_disponibili: false,
            confronto: None,
        },
        None => StatoApp {
            modalita: "cliente",
            tecnico: None,
            motivo_licenza: Some(esito.motivo.unwrap_or_else(|| NESSUNA_LICENZA.to_string())),
            versione: VERSIONE,
            portatile: false,
            aggiornamenti_disponibili: false,
            confronto: None,
        },
    }
}

#[cfg(test)]
mod test {
    use std::path::PathBuf;

    use licenza::{DatiLicenza, ErroreLicenza};

    use super::*;

    #[test]
    fn versione_uguale_in_tutti_i_file() {
        let json = |testo: &str| serde_json::from_str::<serde_json::Value>(testo).unwrap();
        let conf = json(include_str!("../tauri.conf.json"));
        let pacchetto = json(include_str!("../../package.json"));
        let blocco = json(include_str!("../../package-lock.json"));
        assert_eq!(conf["version"], VERSIONE, "tauri.conf.json");
        assert_eq!(pacchetto["version"], VERSIONE, "package.json");
        assert_eq!(blocco["version"], VERSIONE, "package-lock.json");
        assert_eq!(
            blocco["packages"][""]["version"], VERSIONE,
            "package-lock.json"
        );
    }

    #[test]
    fn senza_licenza_cliente_con_motivo() {
        let s = stato_da(EsitoRicerca {
            licenza: None,
            motivo: Some("Nessuna licenza tecnico trovata.".into()),
        });
        assert_eq!(s.modalita, "cliente");
        assert_eq!(s.tecnico, None);
        assert_eq!(
            s.motivo_licenza.as_deref(),
            Some("Nessuna licenza tecnico trovata.")
        );
        assert_eq!(s.versione, VERSIONE);
        assert_eq!(s.contesto().modalita, Modalita::Cliente);
        assert_eq!(s.contesto().tecnico, None);
    }

    #[test]
    fn licenza_valida_tecnico_con_nome() {
        let dati = DatiLicenza {
            nome: "Mario Rossi".into(),
            id: "VM-0001".into(),
            emessa: "2026-01-01".into(),
            scadenza: "2027-12-31".into(),
            permessi: vec!["tecnico".into()],
        };
        let s = stato_da(EsitoRicerca {
            licenza: Some((dati, PathBuf::from("E:/tecnico.lic"))),
            motivo: None,
        });
        assert_eq!(s.modalita, "tecnico");
        assert_eq!(
            s.tecnico,
            Some(Tecnico {
                nome: "Mario Rossi".into(),
                id: "VM-0001".into(),
                scadenza: "2027-12-31".into(),
            })
        );
        assert_eq!(s.motivo_licenza, None);
        assert_eq!(s.contesto().modalita, Modalita::Tecnico);
        assert_eq!(s.contesto().tecnico.as_deref(), Some("Mario Rossi"));
        // La forma JSON che legge l'interfaccia.
        let json = serde_json::to_value(&s).unwrap();
        assert_eq!(
            json,
            serde_json::json!({
                "modalita": "tecnico",
                "tecnico": {"nome": "Mario Rossi", "id": "VM-0001", "scadenza": "2027-12-31"},
                "motivo_licenza": null,
                "versione": VERSIONE,
                "portatile": false,
                "aggiornamenti_disponibili": false,
                "confronto": null
            })
        );
    }

    #[test]
    fn stato_app_espone_portatile() {
        let mut s = stato_da(EsitoRicerca {
            licenza: None,
            motivo: None,
        });
        assert!(!s.portatile);
        s.portatile = true;
        assert_eq!(serde_json::to_value(&s).unwrap()["portatile"], true);
    }

    #[test]
    fn stato_app_espone_confronto() {
        let mut s = stato_da(EsitoRicerca {
            licenza: None,
            motivo: None,
        });
        assert_eq!(s.confronto, None);
        s.confronto = Some("20261206-101500-ab12".into());
        assert_eq!(
            serde_json::to_value(&s).unwrap()["confronto"],
            "20261206-101500-ab12"
        );
    }

    #[test]
    fn motivo_chiave_mancante_in_italiano() {
        let s = stato_da(EsitoRicerca {
            licenza: None,
            motivo: Some(ErroreLicenza::ChiaveMancante.to_string()),
        });
        assert_eq!(s.modalita, "cliente");
        assert_eq!(
            s.motivo_licenza.as_deref(),
            Some("Questa versione non contiene la chiave pubblica per verificare le licenze.")
        );
    }

    #[test]
    fn senza_licenza_e_senza_motivo_c_e_comunque_un_motivo() {
        let s = stato_da(EsitoRicerca {
            licenza: None,
            motivo: None,
        });
        assert_eq!(s.modalita, "cliente");
        assert_eq!(
            s.motivo_licenza.as_deref(),
            Some("Nessuna licenza tecnico trovata.")
        );
    }
}
