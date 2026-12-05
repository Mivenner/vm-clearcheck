//! I comandi Tauri che l'interfaccia chiama con `window.__TAURI__.core.invoke`.
//!
//! Convenzione degli errori (vale per tutti i comandi, `api.js` deve seguirla): ogni comando
//! restituisce `Result<T, String>`. Se va bene la promessa di `invoke` si risolve con `T` in
//! JSON; se va male la promessa viene **rifiutata** con il messaggio in italiano (una stringa,
//! per il motore il Display di `ErroreMotore`). Non c'e' quindi un oggetto `{ errore }` nelle
//! risposte: un errore e' sempre una promessa rifiutata con un testo. Una busta del motore con
//! `ok: false` invece non e' un errore del comando: arriva come risposta normale.
//!
//! Il motore si lancia sempre dentro `spawn_blocking`: `esegui_richiesta` aspetta la fine di
//! PowerShell (e dell'UAC) e non deve fermare il resto dell'app.

use std::path::{Path, PathBuf};
use std::sync::Mutex;

use motore_client::{cartella_dati_predefinita, Busta, Contesto, Richiesta};
use serde_json::Value;
use tauri::{AppHandle, Manager, State};
use tauri_plugin_opener::OpenerExt;

use crate::stato::{stato_da, StatoApp};

/// Lo stato della licenza, deciso all'avvio e a ogni `ricarica_licenza`.
pub struct Licenza(Mutex<StatoApp>);

impl Licenza {
    pub fn nuova(stato: StatoApp) -> Self {
        Licenza(Mutex::new(stato))
    }

    fn leggi(&self) -> StatoApp {
        self.0.lock().unwrap_or_else(|e| e.into_inner()).clone()
    }

    fn scrivi(&self, stato: StatoApp) {
        *self.0.lock().unwrap_or_else(|e| e.into_inner()) = stato;
    }
}

/// Cerca la licenza del tecnico accanto all'eseguibile e nella cartella dati.
pub fn cerca_licenza() -> StatoApp {
    let cartella_dati = cartella_dati_predefinita();
    let cartella_exe = std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(Path::to_path_buf))
        .unwrap_or_else(|| cartella_dati.clone());
    let oggi = time::OffsetDateTime::now_local()
        .unwrap_or_else(|_| time::OffsetDateTime::now_utc())
        .date();
    let chiave = licenza::chiave_pubblica_incorporata();
    stato_da(licenza::cerca(
        &cartella_exe,
        &cartella_dati,
        chiave.as_ref(),
        oggi,
    ))
}

const ERRORE_INTERNO: &str = "Errore interno di VM ClearCheck";

#[tauri::command]
pub async fn stato_app(licenza: State<'_, Licenza>) -> Result<StatoApp, String> {
    Ok(licenza.leggi())
}

#[tauri::command]
pub async fn ricarica_licenza(licenza: State<'_, Licenza>) -> Result<StatoApp, String> {
    let stato = tauri::async_runtime::spawn_blocking(cerca_licenza)
        .await
        .map_err(|e| format!("{ERRORE_INTERNO}: {e}"))?;
    licenza.scrivi(stato.clone());
    Ok(stato)
}

#[tauri::command]
pub async fn motore(
    app: AppHandle,
    licenza: State<'_, Licenza>,
    richiesta: Value,
) -> Result<Busta, String> {
    let contesto = licenza.leggi().contesto();
    let script = script_motore(&app)?;
    tauri::async_runtime::spawn_blocking(move || {
        let r = richiesta_da_json(richiesta, scrivi_profilo)?;
        let esito = esegui_bloccante(&script, &r, &contesto);
        // Il motore copia il profilo nella sessione: il file temporaneo non serve piu'.
        if let Richiesta::Piano { profilo } | Richiesta::Applica { profilo, .. } = &r {
            let _ = std::fs::remove_file(profilo);
        }
        esito
    })
    .await
    .map_err(|e| format!("{ERRORE_INTERNO}: {e}"))?
}

#[tauri::command]
pub async fn importa_licenza(
    app: AppHandle,
    licenza: State<'_, Licenza>,
    percorso: String,
) -> Result<StatoApp, String> {
    let contesto = licenza.leggi().contesto();
    let script = script_motore(&app)?;
    let r = Richiesta::ImportaLicenza {
        percorso: PathBuf::from(percorso),
    };
    let busta =
        tauri::async_runtime::spawn_blocking(move || esegui_bloccante(&script, &r, &contesto))
            .await
            .map_err(|e| format!("{ERRORE_INTERNO}: {e}"))??;
    if !busta.ok {
        return Err(if busta.errori.is_empty() {
            "Importazione della licenza non riuscita.".to_string()
        } else {
            busta.errori.join(" ")
        });
    }
    ricarica_licenza(licenza).await
}

#[tauri::command]
pub async fn apri_percorso(app: AppHandle, percorso: String) -> Result<(), String> {
    let p = dentro_cartella_dati(Path::new(&percorso), &cartella_dati_predefinita())?;
    if !apribile(&p) {
        return Err(format!(
            "Si aprono solo cartelle e report (html, json o pdf): {}.",
            p.display()
        ));
    }
    // L'apertura passa da ShellExecute: thread a parte, con COM inizializzato.
    tauri::async_runtime::spawn_blocking(move || {
        con_com(|| app.opener().open_path(p.to_string_lossy(), None::<&str>))
            .map_err(|e| format!("Non si riesce ad aprire {}: {e}", p.display()))
    })
    .await
    .map_err(|e| format!("{ERRORE_INTERNO}: {e}"))?
}

#[cfg(windows)]
use motore_client::con_com;

#[cfg(not(windows))]
fn con_com<T>(f: impl FnOnce() -> T) -> T {
    f()
}

#[tauri::command]
pub async fn salva_copia(origine: String, destinazione: String) -> Result<(), String> {
    let o = dentro_cartella_dati(Path::new(&origine), &cartella_dati_predefinita())?;
    if !o.is_file() {
        return Err(format!("{} non e' un file.", o.display()));
    }
    let d = PathBuf::from(destinazione);
    destinazione_valida(&o, &d)?;
    tauri::async_runtime::spawn_blocking(move || {
        std::fs::copy(&o, &d)
            .map(|_| ())
            .map_err(|e| format!("Copia in {} non riuscita: {e}", d.display()))
    })
    .await
    .map_err(|e| format!("{ERRORE_INTERNO}: {e}"))?
}

/// `<resource_dir>/motore/clearcheck.ps1` (in `tauri dev` la stessa mappatura).
fn script_motore(app: &AppHandle) -> Result<PathBuf, String> {
    let risorse = app
        .path()
        .resource_dir()
        .map_err(|e| format!("Cartella del programma non trovata: {e}"))?;
    Ok(risorse.join("motore").join("clearcheck.ps1"))
}

#[cfg(windows)]
fn esegui_bloccante(script: &Path, r: &Richiesta, c: &Contesto) -> Result<Busta, String> {
    let esecutore = motore_client::EsecutoreWindows {
        script: script.to_path_buf(),
        cartella_dati: cartella_dati_predefinita(),
    };
    motore_client::esegui_richiesta(&esecutore, r, c)
        .map(|esito| esito.busta)
        .map_err(|e| e.to_string())
}

#[cfg(not(windows))]
fn esegui_bloccante(_script: &Path, r: &Richiesta, c: &Contesto) -> Result<Busta, String> {
    // Fuori da Windows si controllano comunque gli argomenti, poi ci si ferma.
    motore_client::argomenti(r, c).map_err(|e| e.to_string())?;
    Err("Il motore di VM ClearCheck funziona solo su Windows.".into())
}

/// Scrive il profilo del cliente in `%LOCALAPPDATA%\VM ClearCheck\profilo-<guid>.json`.
fn scrivi_profilo(profilo: &Value) -> Result<PathBuf, String> {
    let cartella = dirs::data_local_dir()
        .filter(|p| p.is_absolute())
        .ok_or("Cartella dei dati locali dell'utente non trovata.")?
        .join("VM ClearCheck");
    std::fs::create_dir_all(&cartella)
        .map_err(|e| format!("Non si riesce a creare {}: {e}", cartella.display()))?;
    let percorso = cartella.join(format!(
        "profilo-{}.json",
        uuid::Uuid::new_v4().hyphenated()
    ));
    let testo = serde_json::to_vec(profilo).map_err(|e| format!("Profilo non valido: {e}"))?;
    std::fs::write(&percorso, testo)
        .map_err(|e| format!("Non si riesce a scrivere {}: {e}", percorso.display()))?;
    Ok(percorso)
}

/// La `Richiesta` del motore dal JSON dell'interfaccia: `{ tipo, ...campi }`, con `tipo` il nome
/// della variante in snake_case e i campi con i nomi di `Richiesta` (tranne `importa_licenza`,
/// rifiutato: ha il suo comando). Per `piano` e `applica`
/// `profilo` e' un oggetto JSON: lo salva `salva_profilo`, che restituisce il percorso del file.
pub fn richiesta_da_json(
    v: Value,
    salva_profilo: impl FnOnce(&Value) -> Result<PathBuf, String>,
) -> Result<Richiesta, String> {
    let Value::Object(campi) = v else {
        return Err(format!("{NON_VALIDA}: serve un oggetto JSON."));
    };
    let tipo = campi
        .get("tipo")
        .and_then(Value::as_str)
        .ok_or_else(|| format!("{NON_VALIDA}: manca il \"tipo\"."))?;
    let r = match tipo {
        "versione" => Richiesta::Versione,
        "domande" => Richiesta::Domande,
        "profilo_auto" => Richiesta::ProfiloAuto,
        "misura" => Richiesta::Misura,
        "punteggio" => Richiesta::Punteggio,
        "consigli" => Richiesta::Consigli,
        "avvio" => Richiesta::Avvio,
        "programmi" => Richiesta::Programmi,
        "pulizia" => Richiesta::Pulizia,
        "sessioni" => Richiesta::Sessioni,
        "rete" => Richiesta::Rete {
            completa: campo(&campi, "completa", "vero o falso", Value::as_bool)?,
        },
        "monitora" => Richiesta::Monitora {
            minuti: campo(&campi, "minuti", "un numero intero", intero)?,
            intervallo: campo(&campi, "intervallo", "un numero intero", intero)?,
        },
        "piano" => Richiesta::Piano {
            profilo: salva_profilo(profilo(&campi)?)?,
        },
        "applica" => {
            let azioni = campo(&campi, "azioni", "un elenco di testi", elenco_di_testi)?;
            Richiesta::Applica {
                azioni,
                profilo: salva_profilo(profilo(&campi)?)?,
            }
        }
        "ripristina" => Richiesta::Ripristina {
            sessione: campo(&campi, "sessione", "un testo", testo)?,
            voce: match campi.get("voce") {
                None | Some(Value::Null) => None,
                Some(_) => Some(campo(&campi, "voce", "un testo", testo)?),
            },
        },
        "report" => Richiesta::Report {
            sessione: campo(&campi, "sessione", "un testo", testo)?,
            cliente: campo(&campi, "cliente", "un testo", testo)?,
        },
        // Solo dal comando `importa_licenza`, che dopo ricarica la licenza: da qui la modalita'
        // dell'app non corrisponderebbe piu' alla licenza sul disco.
        "importa_licenza" => {
            return Err(format!(
                "{NON_VALIDA}: \"importa_licenza\" ha un comando suo, non passa dal motore."
            ))
        }
        altro => return Err(format!("{NON_VALIDA}: tipo \"{altro}\" sconosciuto.")),
    };
    Ok(r)
}

const NON_VALIDA: &str = "Richiesta non valida";

type Campi = serde_json::Map<String, Value>;

/// Il campo `nome` letto con `leggi`; se manca o e' del tipo sbagliato, un errore che lo nomina.
fn campo<T>(
    campi: &Campi,
    nome: &str,
    atteso: &str,
    leggi: impl Fn(&Value) -> Option<T>,
) -> Result<T, String> {
    campi
        .get(nome)
        .and_then(leggi)
        .ok_or_else(|| format!("{NON_VALIDA}: il campo \"{nome}\" deve essere {atteso}."))
}

fn profilo(campi: &Campi) -> Result<&Value, String> {
    campi
        .get("profilo")
        .filter(|v| v.is_object())
        .ok_or_else(|| format!("{NON_VALIDA}: il campo \"profilo\" deve essere un oggetto."))
}

fn intero(v: &Value) -> Option<u32> {
    v.as_u64().and_then(|n| u32::try_from(n).ok())
}

fn testo(v: &Value) -> Option<String> {
    v.as_str().map(str::to_string)
}

fn elenco_di_testi(v: &Value) -> Option<Vec<String>> {
    v.as_array()?.iter().map(testo).collect()
}

/// Una copia di report va solo in un file con la stessa estensione (html, json o pdf).
pub fn destinazione_valida(origine: &Path, destinazione: &Path) -> Result<(), String> {
    if !destinazione.is_absolute() {
        return Err("Scegliere dove salvare la copia.".into());
    }
    match (estensione_report(origine), estensione(destinazione)) {
        (Some(o), Some(d)) if o == d => Ok(()),
        _ => Err(format!(
            "Si possono salvare solo copie dei report (html, json o pdf), con la stessa estensione: {}.",
            destinazione.display()
        )),
    }
}

const ESTENSIONI_REPORT: [&str; 3] = ["html", "json", "pdf"];

fn estensione(p: &Path) -> Option<String> {
    p.extension()
        .and_then(|e| e.to_str())
        .map(str::to_ascii_lowercase)
}

fn estensione_report(p: &Path) -> Option<String> {
    estensione(p).filter(|e| ESTENSIONI_REPORT.contains(&e.as_str()))
}

/// Si aprono solo cartelle e report (html, json, pdf), mai programmi o collegamenti.
pub fn apribile(percorso: &Path) -> bool {
    percorso.is_dir() || (percorso.is_file() && estensione_report(percorso).is_some())
}

/// Il percorso reale (canonico) di `percorso`, solo se sta dentro `base`.
pub fn dentro_cartella_dati(percorso: &Path, base: &Path) -> Result<PathBuf, String> {
    let fuori = || {
        format!(
            "Si possono aprire solo i file di VM ClearCheck (nella cartella {}).",
            base.display()
        )
    };
    let base = dunce::canonicalize(base).map_err(|_| fuori())?;
    let reale =
        dunce::canonicalize(percorso).map_err(|_| format!("{} non esiste.", percorso.display()))?;
    if !reale.starts_with(&base) {
        return Err(fuori());
    }
    Ok(reale)
}

#[cfg(test)]
mod test {
    use serde_json::json;

    use super::*;

    fn senza_profilo(_: &Value) -> Result<PathBuf, String> {
        panic!("il profilo non doveva essere salvato")
    }

    fn profilo_finto(p: &Value) -> Result<PathBuf, String> {
        assert!(p.is_object());
        Ok(PathBuf::from("C:/dati/profilo-1.json"))
    }

    #[test]
    fn tipo_sconosciuto_rifiutato() {
        let e = richiesta_da_json(json!({"tipo": "formatta_disco"}), senza_profilo).unwrap_err();
        assert!(e.contains("formatta_disco"), "{e}");
        assert!(e.contains("sconosciuto"), "{e}");
        let e = richiesta_da_json(json!({"completa": true}), senza_profilo).unwrap_err();
        assert!(e.contains("tipo"), "{e}");
        let e = richiesta_da_json(json!("misura"), senza_profilo).unwrap_err();
        assert!(e.contains("Richiesta non valida"), "{e}");
    }

    #[test]
    fn campi_mancanti_rifiutati() {
        let casi = [
            (json!({"tipo": "rete"}), "completa"),
            (json!({"tipo": "monitora", "minuti": 5}), "intervallo"),
            (
                json!({"tipo": "monitora", "minuti": -1, "intervallo": 5}),
                "minuti",
            ),
            (json!({"tipo": "applica", "profilo": {}}), "azioni"),
            (
                json!({"tipo": "applica", "azioni": ["a", 3], "profilo": {}}),
                "azioni",
            ),
            (json!({"tipo": "ripristina"}), "sessione"),
            (
                json!({"tipo": "ripristina", "sessione": "s", "voce": 4}),
                "voce",
            ),
            (json!({"tipo": "report", "sessione": "s"}), "cliente"),
            (json!({"tipo": "rete", "completa": "si"}), "completa"),
        ];
        for (v, campo) in casi {
            let e = richiesta_da_json(v.clone(), senza_profilo).unwrap_err();
            assert!(e.contains(&format!("\"{campo}\"")), "{v}: {e}");
            assert!(e.starts_with("Richiesta non valida"), "{v}: {e}");
        }
    }

    #[test]
    fn piano_profilo_oggetto_richiesto() {
        for v in [
            json!({"tipo": "piano"}),
            json!({"tipo": "piano", "profilo": "C:/profilo.json"}),
            json!({"tipo": "piano", "profilo": null}),
            json!({"tipo": "applica", "azioni": ["x"], "profilo": [1]}),
        ] {
            let e = richiesta_da_json(v.clone(), senza_profilo).unwrap_err();
            assert!(e.contains("\"profilo\""), "{v}: {e}");
        }
        let r = richiesta_da_json(
            json!({"tipo": "piano", "profilo": {"stampanti": true}}),
            profilo_finto,
        )
        .unwrap();
        assert_eq!(
            r,
            Richiesta::Piano {
                profilo: PathBuf::from("C:/dati/profilo-1.json")
            }
        );
    }

    #[test]
    fn ogni_tipo_diventa_la_sua_richiesta() {
        let semplici = [
            ("versione", Richiesta::Versione),
            ("domande", Richiesta::Domande),
            ("profilo_auto", Richiesta::ProfiloAuto),
            ("misura", Richiesta::Misura),
            ("punteggio", Richiesta::Punteggio),
            ("consigli", Richiesta::Consigli),
            ("avvio", Richiesta::Avvio),
            ("programmi", Richiesta::Programmi),
            ("pulizia", Richiesta::Pulizia),
            ("sessioni", Richiesta::Sessioni),
        ];
        for (tipo, attesa) in semplici {
            assert_eq!(
                richiesta_da_json(json!({ "tipo": tipo }), senza_profilo).unwrap(),
                attesa
            );
        }
        let casi = [
            (
                json!({"tipo": "rete", "completa": true}),
                Richiesta::Rete { completa: true },
            ),
            (
                json!({"tipo": "monitora", "minuti": 10, "intervallo": 30}),
                Richiesta::Monitora {
                    minuti: 10,
                    intervallo: 30,
                },
            ),
            (
                json!({"tipo": "ripristina", "sessione": "s1"}),
                Richiesta::Ripristina {
                    sessione: "s1".into(),
                    voce: None,
                },
            ),
            (
                json!({"tipo": "ripristina", "sessione": "s1", "voce": null}),
                Richiesta::Ripristina {
                    sessione: "s1".into(),
                    voce: None,
                },
            ),
            (
                json!({"tipo": "ripristina", "sessione": "s1", "voce": "v1"}),
                Richiesta::Ripristina {
                    sessione: "s1".into(),
                    voce: Some("v1".into()),
                },
            ),
            (
                json!({"tipo": "report", "sessione": "s1", "cliente": "Rossi"}),
                Richiesta::Report {
                    sessione: "s1".into(),
                    cliente: "Rossi".into(),
                },
            ),
        ];
        for (v, attesa) in casi {
            assert_eq!(richiesta_da_json(v, senza_profilo).unwrap(), attesa);
        }
        assert_eq!(
            richiesta_da_json(
                json!({"tipo": "applica", "azioni": ["a1", "a2"], "profilo": {}}),
                profilo_finto
            )
            .unwrap(),
            Richiesta::Applica {
                azioni: vec!["a1".into(), "a2".into()],
                profilo: PathBuf::from("C:/dati/profilo-1.json"),
            }
        );
    }

    #[test]
    fn errore_nel_salvare_il_profilo_arriva_all_interfaccia() {
        let e = richiesta_da_json(json!({"tipo": "piano", "profilo": {}}), |_| {
            Err("disco pieno".to_string())
        })
        .unwrap_err();
        assert_eq!(e, "disco pieno");
    }

    #[test]
    fn percorso_dentro_la_cartella_dati_accettato() {
        let base = tempfile::tempdir().unwrap();
        let report = base.path().join("report");
        std::fs::create_dir(&report).unwrap();
        let file = report.join("r.html");
        std::fs::write(&file, "x").unwrap();
        let p = dentro_cartella_dati(&file, base.path()).unwrap();
        assert_eq!(p, dunce::canonicalize(&file).unwrap());
        assert!(dentro_cartella_dati(&report, base.path()).is_ok());
    }

    #[test]
    fn percorso_fuori_dalla_cartella_dati_rifiutato() {
        let radice = tempfile::tempdir().unwrap();
        let base = radice.path().join("VM ClearCheck");
        std::fs::create_dir(&base).unwrap();
        let fuori = radice.path().join("segreto.txt");
        std::fs::write(&fuori, "x").unwrap();
        // Diretto, con `..` e con un nome che inizia come la cartella dati.
        let simile = radice.path().join("VM ClearCheck2");
        std::fs::create_dir(&simile).unwrap();
        for p in [
            fuori.clone(),
            base.join("..").join("segreto.txt"),
            simile.clone(),
        ] {
            let e = dentro_cartella_dati(&p, &base).unwrap_err();
            assert!(e.contains("VM ClearCheck"), "{}: {e}", p.display());
        }
    }

    #[test]
    fn percorso_inesistente_rifiutato() {
        let base = tempfile::tempdir().unwrap();
        let e = dentro_cartella_dati(&base.path().join("non-c-e.html"), base.path()).unwrap_err();
        assert!(e.contains("non-c-e.html"), "{e}");
    }

    #[test]
    fn importa_licenza_rifiutata_dal_comando_motore() {
        // Solo il comando `importa_licenza` importa (e poi ricarica la licenza).
        for v in [
            json!({"tipo": "importa_licenza", "percorso": "E:/tecnico.lic"}),
            json!({"tipo": "importa_licenza"}),
        ] {
            let e = richiesta_da_json(v.clone(), senza_profilo).unwrap_err();
            assert!(e.contains("importa_licenza"), "{v}: {e}");
            assert!(e.starts_with("Richiesta non valida"), "{v}: {e}");
        }
    }

    #[test]
    fn copia_con_la_stessa_estensione_del_report_accettata() {
        for (o, d) in [
            ("C:/dati/report/r.html", "C:/Users/a/Desktop/copia.html"),
            ("C:/dati/report/r.PDF", "C:/Users/a/Desktop/copia.pdf"),
            ("C:/dati/report/r.json", "C:/Users/a/Desktop/copia.JSON"),
        ] {
            let (o, d) = (assoluto(o), assoluto(d));
            assert!(
                destinazione_valida(&o, &d).is_ok(),
                "{} -> {}",
                o.display(),
                d.display()
            );
        }
    }

    #[test]
    fn copia_con_estensione_diversa_o_non_di_report_rifiutata() {
        for (o, d) in [
            // Estensione diversa da quella del report.
            (
                "C:/dati/report/r.html",
                "C:/Users/a/Esecuzione automatica/x.bat",
            ),
            ("C:/dati/report/r.html", "C:/Users/a/Desktop/copia.pdf"),
            ("C:/dati/report/r.html", "C:/Users/a/Desktop/copia"),
            ("C:/dati/report/r.html", "C:/Users/a/Desktop/copia.html.lnk"),
            // Origine che non e' un report.
            (
                "C:/dati/licenze/tecnico.lic",
                "C:/Users/a/Desktop/tecnico.lic",
            ),
            ("C:/dati/report/r.ps1", "C:/Users/a/Desktop/r.ps1"),
            ("C:/dati/report/r", "C:/Users/a/Desktop/r"),
        ] {
            let (o, d) = (assoluto(o), assoluto(d));
            let e = destinazione_valida(&o, &d).unwrap_err();
            assert!(
                e.contains("html, json o pdf"),
                "{} -> {}: {e}",
                o.display(),
                d.display()
            );
        }
    }

    #[test]
    fn copia_in_percorso_relativo_rifiutata() {
        let e = destinazione_valida(&assoluto("C:/dati/report/r.html"), Path::new("copia.html"))
            .unwrap_err();
        assert!(e.contains("Scegliere"), "{e}");
    }

    #[test]
    fn si_aprono_solo_cartelle_e_report() {
        let base = tempfile::tempdir().unwrap();
        assert!(apribile(base.path()));
        for (nome, atteso) in [
            ("r.html", true),
            ("r.PDF", true),
            ("r.json", true),
            ("x.exe", false),
            ("x.ps1", false),
            ("x.lnk", false),
            ("senza-estensione", false),
        ] {
            let f = base.path().join(nome);
            std::fs::write(&f, "x").unwrap();
            assert_eq!(apribile(&f), atteso, "{nome}");
        }
    }

    /// Un percorso assoluto sia su Windows sia altrove (nei test di `destinazione_valida`).
    fn assoluto(p: &str) -> PathBuf {
        if cfg!(windows) {
            PathBuf::from(p)
        } else {
            PathBuf::from(p.replacen("C:", "", 1))
        }
    }
}
