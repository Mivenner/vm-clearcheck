//! Lo stato dell'app che vede l'interfaccia: livello (Gratis, Casa o Tecnico), modalita' e licenza.

use licenza::{livello_di, EsitoRicerca, Livello, MotivoLicenza};
use motore_client::{Contesto, Modalita};
use serde::Serialize;

/// La versione dell'app: una sola fonte, `version` di `app/src-tauri/Cargo.toml`. Un test controlla
/// che `tauri.conf.json`, `package.json` e `package-lock.json` dicano lo stesso numero.
pub const VERSIONE: &str = env!("CARGO_PKG_VERSION");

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
    /// `"gratis"`, `"casa"` oppure `"tecnico"`.
    pub livello: &'static str,
    /// `"tecnico"` solo con il livello Tecnico, `"cliente"` negli altri casi.
    pub modalita: &'static str,
    /// Presente solo con il livello Tecnico.
    pub tecnico: Option<Tecnico>,
    /// L'intestatario della licenza Casa o Tecnico.
    pub intestatario: Option<Tecnico>,
    /// I due indirizzi del negozio sono compilati: l'interfaccia puo' mostrare i pulsanti di acquisto.
    pub negozio: bool,
    /// Perche' la licenza non e' attiva, in codici: l'interfaccia compone il testo.
    pub motivo_licenza: Option<MotivoLicenza>,
    pub versione: &'static str,
    /// Versione portatile (c'e' il file `portatile` accanto all'exe).
    pub portatile: bool,
    /// Casa o Tecnico, app installata e chiave dell'updater presente: deciso in Rust (`Licenza`), i comandi
    /// degli aggiornamenti lo ricontrollano.
    pub aggiornamenti_disponibili: bool,
    /// La sessione da confrontare se l'app si e' riaperta dopo il riavvio (`--confronto <id>`).
    pub confronto: Option<String>,
}

impl StatoApp {
    /// Il contesto con cui si lancia il motore: Tecnico o Casa solo con una licenza valida del livello.
    pub fn contesto(&self) -> Contesto {
        match (self.livello, &self.tecnico) {
            ("tecnico", Some(t)) => Contesto {
                modalita: Modalita::Tecnico,
                tecnico: Some(t.nome.clone()),
                lingua: "it".into(),
            },
            ("casa", _) => Contesto {
                modalita: Modalita::Casa,
                tecnico: None,
                lingua: "it".into(),
            },
            _ => Contesto {
                modalita: Modalita::Cliente,
                tecnico: None,
                lingua: "it".into(),
            },
        }
    }
}

/// Lo stato dell'app dal risultato della ricerca della licenza. Senza licenza valida: Gratis.
pub fn stato_da(esito: EsitoRicerca) -> StatoApp {
    match esito.licenza {
        Some((dati, _percorso)) => {
            let livello = livello_di(&dati);
            let persona = Tecnico {
                nome: dati.nome,
                id: dati.id,
                scadenza: dati.scadenza.unwrap_or_default(),
            };
            let tecnico = livello == Livello::Tecnico;
            StatoApp {
                livello: livello.testo(),
                modalita: if tecnico { "tecnico" } else { "cliente" },
                tecnico: tecnico.then(|| persona.clone()),
                intestatario: Some(persona),
                negozio: false,
                // Con il ripiego su Casa il motivo spiega la Tecnico non valida.
                motivo_licenza: esito.motivo,
                versione: VERSIONE,
                portatile: false,
                aggiornamenti_disponibili: false,
                confronto: None,
            }
        }
        None => StatoApp {
            livello: "gratis",
            modalita: "cliente",
            tecnico: None,
            intestatario: None,
            negozio: false,
            motivo_licenza: Some(esito.motivo.unwrap_or_else(MotivoLicenza::nessuna)),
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
        let psd1 = include_str!("../../../engine/VMClearCheck.psd1");
        assert!(
            psd1.contains(&format!("ModuleVersion     = '{VERSIONE}'")),
            "VMClearCheck.psd1"
        );
        let output = include_str!("../../../engine/core/Output.ps1");
        assert!(
            output.contains(&format!("$script:CCVersione = '{VERSIONE}'")),
            "engine/core/Output.ps1"
        );
    }

    #[test]
    fn senza_licenza_cliente_con_motivo() {
        let s = stato_da(EsitoRicerca {
            licenza: None,
            motivo: Some(MotivoLicenza::nessuna()),
        });
        assert_eq!(s.modalita, "cliente");
        assert_eq!(s.tecnico, None);
        assert_eq!(s.motivo_licenza, Some(MotivoLicenza::nessuna()));
        assert_eq!(s.versione, VERSIONE);
        assert_eq!(s.contesto().modalita, Modalita::Cliente);
        assert_eq!(s.contesto().tecnico, None);
        assert_eq!(s.contesto().lingua, "it");
        // La forma JSON che legge l'interfaccia: un oggetto {codice, data, dettaglio}.
        assert_eq!(
            serde_json::to_value(&s).unwrap()["motivo_licenza"],
            serde_json::json!({"codice": "nessuna", "data": null, "dettaglio": null})
        );
    }

    #[test]
    fn licenza_valida_tecnico_con_nome() {
        let dati = DatiLicenza {
            nome: "Mario Rossi".into(),
            id: "VM-0001".into(),
            emessa: "2026-01-01".into(),
            scadenza: Some("2027-12-31".into()),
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
                "livello": "tecnico",
                "modalita": "tecnico",
                "tecnico": {"nome": "Mario Rossi", "id": "VM-0001", "scadenza": "2027-12-31"},
                "intestatario": {"nome": "Mario Rossi", "id": "VM-0001", "scadenza": "2027-12-31"},
                "negozio": false,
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
    fn motivo_chiave_mancante_a_codice() {
        let s = stato_da(EsitoRicerca {
            licenza: None,
            motivo: Some(ErroreLicenza::ChiaveMancante.motivo()),
        });
        assert_eq!(s.modalita, "cliente");
        assert_eq!(
            s.motivo_licenza,
            Some(MotivoLicenza {
                codice: "chiave_mancante".into(),
                data: None,
                dettaglio: None,
            })
        );
    }

    #[test]
    fn motivo_scaduta_con_data_iso_in_json() {
        let s = stato_da(EsitoRicerca {
            licenza: None,
            motivo: Some(ErroreLicenza::Scaduta("2026-12-04".into()).motivo()),
        });
        assert_eq!(
            serde_json::to_value(&s).unwrap()["motivo_licenza"],
            serde_json::json!({"codice": "scaduta", "data": "2026-12-04", "dettaglio": null})
        );
    }

    #[test]
    fn senza_licenza_e_senza_motivo_c_e_comunque_un_motivo() {
        let s = stato_da(EsitoRicerca {
            licenza: None,
            motivo: None,
        });
        assert_eq!(s.modalita, "cliente");
        assert_eq!(s.motivo_licenza, Some(MotivoLicenza::nessuna()));
    }

    fn licenza_con(permessi: &[&str]) -> EsitoRicerca {
        let dati = DatiLicenza {
            nome: "Anna Bianchi".into(),
            id: "VM-0002".into(),
            emessa: "2026-01-01".into(),
            scadenza: Some("2027-12-31".into()),
            permessi: permessi.iter().map(|p| p.to_string()).collect(),
        };
        EsitoRicerca {
            licenza: Some((dati, PathBuf::from("E:/casa.lic"))),
            motivo: None,
        }
    }

    #[test]
    fn stato_casa() {
        let s = stato_da(licenza_con(&["casa"]));
        assert_eq!(s.livello, "casa");
        assert_eq!(s.modalita, "cliente");
        assert_eq!(s.tecnico, None);
        assert_eq!(
            s.intestatario.as_ref().map(|t| t.nome.as_str()),
            Some("Anna Bianchi")
        );
        assert_eq!(s.motivo_licenza, None);
        assert_eq!(s.contesto().modalita, Modalita::Casa);
        assert_eq!(s.contesto().tecnico, None);
        let json = serde_json::to_value(&s).unwrap();
        assert_eq!(json["livello"], "casa");
        assert_eq!(json["intestatario"]["id"], "VM-0002");
    }

    #[test]
    fn stato_tecnico_invariato() {
        // Una licenza Tecnico gia' emessa resta Tecnico.
        let s = stato_da(licenza_con(&["tecnico"]));
        assert_eq!(s.livello, "tecnico");
        assert_eq!(s.modalita, "tecnico");
        assert!(s.tecnico.is_some());
        assert_eq!(s.intestatario, s.tecnico);
        assert_eq!(s.contesto().modalita, Modalita::Tecnico);
    }

    #[test]
    fn stato_gratis() {
        let s = stato_da(EsitoRicerca {
            licenza: None,
            motivo: None,
        });
        assert_eq!(s.livello, "gratis");
        assert_eq!(s.modalita, "cliente");
        assert_eq!(s.tecnico, None);
        assert_eq!(s.intestatario, None);
        assert!(!s.negozio);
        assert_eq!(s.contesto().modalita, Modalita::Cliente);
    }
}
