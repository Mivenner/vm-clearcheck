//! I comandi Tauri che l'interfaccia chiama con `window.__TAURI__.core.invoke`.
//!
//! Convenzione degli errori (vale per tutti i comandi, `api.js` deve seguirla): ogni comando
//! restituisce `Result<T, String>`. Se va bene la promessa di `invoke` si risolve con `T` in
//! JSON; se va male la promessa viene **rifiutata** con il messaggio in italiano (una stringa,
//! per il motore il Display di `ErroreMotore`). Gli errori con un codice stabile lo portano
//! davanti al testo (`codice::testo`, es. `uac_rifiutato::...`): `api.js` lo stacca e lo mette
//! in `Error.codice`, cosi' l'interfaccia riconosce l'errore in ogni lingua. Non c'e' quindi un oggetto `{ errore }` nelle
//! risposte: un errore e' sempre una promessa rifiutata con un testo. Una busta del motore con
//! `ok: false` invece non e' un errore del comando: arriva come risposta normale.
//!
//! Il motore si lancia sempre dentro `spawn_blocking`: `esegui_richiesta` aspetta la fine di
//! PowerShell (e dell'UAC) e non deve fermare il resto dell'app.

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use motore_client::{
    cartella_dati_predefinita, ferma_lavoro, leggi_avanzamento, nuovo_id_lavoro, Avanzamento,
    Busta, Contesto, Richiesta,
};
use serde_json::Value;
use tauri::{AppHandle, Emitter, Manager, State};
use tauri_plugin_opener::OpenerExt;

use crate::aggiornamenti::disponibili;
use crate::avvio::portatile;
use crate::chiavetta::{copia_dalla_busta, nome_computer};
use crate::riapertura::{dopo_applica, riapri_dopo_riavvio};
use crate::stato::{stato_da, StatoApp};

/// Lo stato della licenza, deciso all'avvio e a ogni `ricarica_licenza`, con la chiave pubblica
/// dell'updater letta dalla configurazione all'avvio: da qui `aggiornamenti_disponibili`.
pub struct Licenza {
    stato: Mutex<StatoApp>,
    chiave_aggiornamenti: String,
}

impl Licenza {
    pub fn nuova(stato: StatoApp, chiave_aggiornamenti: String) -> Self {
        let licenza = Licenza {
            stato: Mutex::new(stato.clone()),
            chiave_aggiornamenti,
        };
        licenza.scrivi(stato);
        licenza
    }

    pub fn leggi(&self) -> StatoApp {
        self.stato.lock().unwrap_or_else(|e| e.into_inner()).clone()
    }

    /// Salva lo stato con `aggiornamenti_disponibili` deciso qui e lo restituisce.
    fn scrivi(&self, mut stato: StatoApp) -> StatoApp {
        stato.aggiornamenti_disponibili =
            disponibili(stato.livello, stato.portatile, &self.chiave_aggiornamenti);
        stato.negozio = negozio_aperto();
        let mut attuale = self.stato.lock().unwrap_or_else(|e| e.into_inner());
        // La sessione da confrontare viene dagli argomenti dell'avvio: ricaricare la licenza non la cambia.
        if stato.confronto.is_none() {
            stato.confronto = attuale.confronto.clone();
        }
        *attuale = stato.clone();
        stato
    }
}

/// Cerca la licenza (Casa o Tecnico) accanto all'eseguibile e nella cartella dati.
pub fn cerca_licenza() -> StatoApp {
    cerca_licenza_in(&cartella_exe())
}

/// Come [`cerca_licenza`], con la cartella dell'eseguibile gia' nota.
pub fn cerca_licenza_in(cartella_exe: &Path) -> StatoApp {
    let chiave = licenza::chiave_pubblica_incorporata();
    let mut stato = stato_da(licenza::cerca(
        cartella_exe,
        &cartella_dati_predefinita(),
        chiave.as_ref(),
        oggi(),
    ));
    stato.portatile = portatile(cartella_exe);
    stato
}

/// La cartella dell'eseguibile (la chiavetta nella versione portatile). Se non si trova, la
/// cartella dati: li' non c'e' ne' una licenza accanto all'exe ne' il motore.
pub fn cartella_exe() -> PathBuf {
    std::env::current_exe()
        .ok()
        .and_then(|p| cartella_di(&p))
        .unwrap_or_else(cartella_dati_predefinita)
}

/// La cartella che contiene `file`, senza il prefisso `\\?\` (dunce).
fn cartella_di(file: &Path) -> Option<PathBuf> {
    dunce::simplified(file).parent().map(Path::to_path_buf)
}

fn oggi() -> time::Date {
    time::OffsetDateTime::now_local()
        .unwrap_or_else(|_| time::OffsetDateTime::now_utc())
        .date()
}

/// Prima dell'UAC: la licenza scelta deve essere un percorso completo e una licenza valida (firma e
/// date). Altrimenti il motivo in italiano, e nessuna richiesta di permessi.
pub fn licenza_importabile(
    percorso: &Path,
    chiave: Option<&[u8; 32]>,
    oggi: time::Date,
) -> Result<licenza::DatiLicenza, String> {
    if !percorso.is_absolute() {
        return Err(format!(
            "Serve il percorso completo del file di licenza, non {:?}.",
            percorso.display().to_string()
        ));
    }
    licenza::verifica_file(percorso, chiave, oggi).map_err(|e| e.to_string())
}

const ERRORE_INTERNO: &str = "Errore interno di VM ClearCheck";

/// L'`applica` in corso: l'id del lavoro (il GUID di `-Out`) finche' il motore gira. Uno alla volta.
#[derive(Clone, Default)]
pub struct LavoroApplica(Arc<Mutex<Option<String>>>);

/// Tiene occupato il posto del lavoro: quando si lascia (anche per un errore) il posto si libera.
pub struct FineLavoro(LavoroApplica);

impl LavoroApplica {
    /// Occupa il posto con `id`. Se c'e' gia' un applica in corso, errore.
    pub fn inizia(&self, id: String) -> Result<FineLavoro, String> {
        let mut posto = self.posto();
        if posto.is_some() {
            return Err("Un'applicazione e' gia' in corso: aspetta che finisca.".into());
        }
        *posto = Some(id);
        Ok(FineLavoro(self.clone()))
    }

    /// L'id del lavoro in corso, se c'e'.
    pub fn id(&self) -> Option<String> {
        self.posto().clone()
    }

    fn posto(&self) -> std::sync::MutexGuard<'_, Option<String>> {
        self.0.lock().unwrap_or_else(|e| e.into_inner())
    }
}

impl Drop for FineLavoro {
    fn drop(&mut self) {
        *self.0.posto() = None;
    }
}

/// L'avanzamento del lavoro in corso, letto in `dati`; senza lavoro `None`.
pub fn avanzamento_in(l: &LavoroApplica, dati: &Path) -> Result<Option<Avanzamento>, String> {
    match l.id() {
        Some(id) => leggi_avanzamento(dati, &id).map_err(|e| e.to_string()),
        None => Ok(None),
    }
}

/// "Ferma" del lavoro in corso, in `dati`; senza lavoro `false`.
pub fn ferma_in(l: &LavoroApplica, dati: &Path) -> Result<bool, String> {
    match l.id() {
        Some(id) => ferma_lavoro(dati, &id).map_err(|e| e.to_string()),
        None => Ok(false),
    }
}

/// A che punto e' l'`applica` in corso (l'interfaccia lo chiede ogni secondo).
#[tauri::command]
pub async fn avanzamento_applica(
    lavoro: State<'_, LavoroApplica>,
) -> Result<Option<Avanzamento>, String> {
    avanzamento_in(&lavoro, &cartella_dati_predefinita())
}

/// "Ferma": il motore si ferma appena finisce la modifica in corso.
#[tauri::command]
pub async fn ferma_applica(lavoro: State<'_, LavoroApplica>) -> Result<bool, String> {
    ferma_in(&lavoro, &cartella_dati_predefinita())
}

#[tauri::command]
pub async fn stato_app(licenza: State<'_, Licenza>) -> Result<StatoApp, String> {
    Ok(licenza.leggi())
}

#[tauri::command]
pub async fn ricarica_licenza(licenza: State<'_, Licenza>) -> Result<StatoApp, String> {
    let stato = tauri::async_runtime::spawn_blocking(cerca_licenza)
        .await
        .map_err(|e| format!("{ERRORE_INTERNO}: {e}"))?;
    Ok(licenza.scrivi(stato))
}

#[tauri::command]
pub async fn motore(
    app: AppHandle,
    licenza: State<'_, Licenza>,
    lavoro: State<'_, LavoroApplica>,
    richiesta: Value,
) -> Result<Busta, String> {
    let lavoro = LavoroApplica::clone(&lavoro);
    let stato = licenza.leggi();
    let mut contesto = stato.contesto();
    // La lingua attiva dell'interfaccia viaggia con la richiesta: i testi del motore la seguono.
    contesto.lingua = lingua_dalla_richiesta(&richiesta);
    let livello = stato.livello;
    let portatile = stato.portatile;
    let script = script_motore(&app)?;
    // Per gli eventi di progresso della misura, emessi dal thread bloccante.
    let app_progresso = app.clone();
    tauri::async_runtime::spawn_blocking(move || {
        // Profilo e misura "prima" passano al motore in file temporanei: si tolgono sempre dopo la
        // chiamata (il motore copia nella sessione quello che serve), anche se qualcosa va storto.
        let mut scritti = Vec::new();
        let r = richiesta_da_json(richiesta, |nome, valore| {
            let p = scrivi_json(nome, valore)?;
            scritti.push(p.clone());
            Ok(p)
        });
        let esito = r.and_then(|r| {
            // Il livello si ricontrolla qui, come per gli aggiornamenti: nascondere
            // le tessere in interfaccia non basta a chiudere le funzioni a pagamento.
            consenti_motore(&r, livello)?;
            // Un applica ha il suo id di lavoro (avanzamento e "Ferma") e occupa il posto finche'
            // il motore non finisce, anche se fallisce o l'UAC viene rifiutato.
            let mut busta = if matches!(r, Richiesta::Applica { .. }) {
                let id = nuovo_id_lavoro();
                let _fine = lavoro.inizia(id.clone())?;
                esegui_bloccante(&script, &r, &contesto, Some(&id))?
            } else if matches!(r, Richiesta::Punteggio | Richiesta::Misura) {
                // Progresso reale: ogni area chiusa dal motore diventa un
                // evento per l'interfaccia, coi valori appena misurati.
                esegui_bloccante_con_progresso(&script, &r, &contesto, &app_progresso)?
            } else {
                esegui_bloccante(&script, &r, &contesto, None)?
            };
            // Misura "dopo" al prossimo accesso: l'app si riapre una volta sul confronto (non portatile).
            if matches!(r, Richiesta::Applica { .. }) {
                dopo_applica(&mut busta, portatile, riapri_dopo_riavvio);
            }
            if portatile {
                let sessione = match &r {
                    Richiesta::Report { sessione, .. } => Some(sessione.as_str()),
                    Richiesta::ReportDiagnosi { .. } => None,
                    _ => return Ok(busta),
                };
                copia_dalla_busta(&mut busta, &cartella_exe(), &nome_computer(), sessione);
            }
            Ok(busta)
        });
        togli_file(&scritti);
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
    let percorso = PathBuf::from(percorso);
    let busta = tauri::async_runtime::spawn_blocking(move || {
        // Una licenza non valida si rifiuta qui, senza chiedere il permesso di amministratore.
        let chiave = licenza::chiave_pubblica_incorporata();
        let dati = licenza_importabile(&percorso, chiave.as_ref(), oggi())?;
        // Il livello (casa o tecnico) lo decidono i permessi della licenza.
        let r = Richiesta::ImportaLicenza {
            percorso,
            livello: licenza::livello_di(&dati).testo().into(),
        };
        esegui_bloccante(&script, &r, &contesto, None)
    })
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

/// Collegamenti ammessi per `apri_link`: la UI passa solo l'id, mai un indirizzo.
const LINK: [(&str, &str); 5] = [
    ("rescuezilla", "https://rescuezilla.com/download"),
    ("rufus", "https://rufus.ie/"),
    ("etcher", "https://etcher.balena.io/"),
    ("negozio-casa", NEGOZIO_CASA),
    ("negozio-tecnico", NEGOZIO_TECNICO),
];

/// Pagina di acquisto della licenza Casa. Vuota: Mike la compila quando il negozio apre.
const NEGOZIO_CASA: &str = "";
/// Pagina di acquisto della licenza Tecnico. Vuota: Mike la compila quando il negozio apre.
const NEGOZIO_TECNICO: &str = "";

/// Un indirizzo vuoto vale "non disponibile": nessun collegamento.
fn url_link(id: &str) -> Option<&'static str> {
    LINK.iter()
        .find(|(i, _)| *i == id)
        .map(|(_, u)| *u)
        .filter(|u| !u.is_empty())
}

/// Il negozio e' aperto quando entrambi gli indirizzi sono compilati.
fn negozio_aperto() -> bool {
    !NEGOZIO_CASA.is_empty() && !NEGOZIO_TECNICO.is_empty()
}

#[tauri::command]
pub async fn apri_link(app: AppHandle, id: String) -> Result<(), String> {
    let url = url_link(&id).ok_or_else(|| "Collegamento non ammesso.".to_string())?;
    tauri::async_runtime::spawn_blocking(move || {
        con_com(|| app.opener().open_url(url, None::<&str>))
            .map_err(|e| format!("Non si riesce ad aprire il collegamento: {e}"))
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
    Ok(percorso_script(&risorse))
}

/// `<risorse>/motore/clearcheck.ps1` senza il prefisso `\\?\`: `-File` di powershell.exe non lo vuole.
pub(crate) fn percorso_script(risorse: &Path) -> PathBuf {
    dunce::simplified(risorse)
        .join("motore")
        .join("clearcheck.ps1")
}

/// Lancia il motore e aspetta la fine. Con `id` (solo per un applica) il lavoro usa quell'id.
#[cfg(windows)]
pub(crate) fn esegui_bloccante(
    script: &Path,
    r: &Richiesta,
    c: &Contesto,
    id: Option<&str>,
) -> Result<Busta, String> {
    let esecutore = motore_client::EsecutoreWindows {
        script: script.to_path_buf(),
        cartella_dati: cartella_dati_predefinita(),
    };
    match id {
        Some(id) => motore_client::esegui_richiesta_con_id(&esecutore, r, c, id),
        None => motore_client::esegui_richiesta(&esecutore, r, c),
    }
    .map(|esito| esito.busta)
    // Con il codice davanti (`uac_rifiutato::...`) quando l'errore ne ha uno.
    .map_err(|e| e.testo_con_codice())
}

#[cfg(not(windows))]
fn esegui_bloccante(
    _script: &Path,
    r: &Richiesta,
    c: &Contesto,
    _id: Option<&str>,
) -> Result<Busta, String> {
    // Fuori da Windows si controllano comunque gli argomenti, poi ci si ferma.
    motore_client::argomenti(r, c).map_err(|e| e.testo_con_codice())?;
    Err("Il motore di VM ClearCheck funziona solo su Windows.".into())
}

/// Come [`esegui_bloccante`] per misura e punteggio: ogni riga di progresso
/// del motore diventa un evento `progresso-misura` per l'interfaccia, con
/// il JSON del motore come payload (`area`, `stato`, `valori`).
#[cfg(windows)]
fn esegui_bloccante_con_progresso(
    script: &Path,
    r: &Richiesta,
    c: &Contesto,
    app: &AppHandle,
) -> Result<Busta, String> {
    let esecutore = motore_client::EsecutoreWindows {
        script: script.to_path_buf(),
        cartella_dati: cartella_dati_predefinita(),
    };
    let app = app.clone();
    motore_client::esegui_richiesta_con_progresso(&esecutore, r, c, &move |valore| {
        // Un evento non consegnato non deve fermare la misura.
        let _ = app.emit("progresso-misura", valore);
    })
    .map(|esito| esito.busta)
    .map_err(|e| e.testo_con_codice())
}

#[cfg(not(windows))]
fn esegui_bloccante_con_progresso(
    script: &Path,
    r: &Richiesta,
    c: &Contesto,
    _app: &AppHandle,
) -> Result<Busta, String> {
    esegui_bloccante(script, r, c, None)
}

/// Scrive `valore` in `%LOCALAPPDATA%\VM ClearCheck\<nome>-<guid>.json` (profilo o misura "prima").
fn scrivi_json(nome: &str, valore: &Value) -> Result<PathBuf, String> {
    let cartella = dirs::data_local_dir()
        .filter(|p| p.is_absolute())
        .ok_or("Cartella dei dati locali dell'utente non trovata.")?
        .join("VM ClearCheck");
    scrivi_json_in(&cartella, nome, valore)
}

fn scrivi_json_in(cartella: &Path, nome: &str, valore: &Value) -> Result<PathBuf, String> {
    std::fs::create_dir_all(cartella)
        .map_err(|e| format!("Non si riesce a creare {}: {e}", cartella.display()))?;
    let percorso = cartella.join(format!("{nome}-{}.json", uuid::Uuid::new_v4().hyphenated()));
    let testo = serde_json::to_vec(valore).map_err(|e| format!("Dati non validi ({nome}): {e}"))?;
    std::fs::write(&percorso, testo)
        .map_err(|e| format!("Non si riesce a scrivere {}: {e}", percorso.display()))?;
    Ok(percorso)
}

fn togli_file(percorsi: &[PathBuf]) {
    for p in percorsi {
        let _ = std::fs::remove_file(p);
    }
}

/// Il livello minimo per una richiesta del motore. Piano e applica restano a ogni
/// livello: e' il motore a filtrare le azioni per modalita'. Rete e monitoraggio
/// servono al percorso guidato, quindi restano Gratis.
fn livello_minimo(r: &Richiesta) -> &'static str {
    match r {
        Richiesta::Registro | Richiesta::Consigli => "tecnico",
        Richiesta::Avvio
        | Richiesta::Programmi
        | Richiesta::Pulizia
        | Richiesta::Salute
        | Richiesta::Migrazione { .. } => "casa",
        _ => "gratis",
    }
}

fn ordine_livello(livello: &str) -> u8 {
    match livello {
        "casa" => 1,
        "tecnico" => 2,
        _ => 0,
    }
}

/// Le funzioni dei livelli a pagamento si chiudono qui in Rust, non solo in interfaccia.
fn consenti_motore(r: &Richiesta, livello: &str) -> Result<(), String> {
    let minimo = livello_minimo(r);
    if ordine_livello(livello) >= ordine_livello(minimo) {
        Ok(())
    } else {
        Err(format!(
            "Questa funzione e' disponibile con {}.",
            if minimo == "casa" { "Casa" } else { "Tecnico" }
        ))
    }
}

/// La lingua della richiesta JSON dell'interfaccia (`"lingua": "it"`): assente, non
/// un testo o vuota vale `it`. La forma del codice la controlla `argomenti` del
/// motore-client, che rifiuta i codici non validi.
pub fn lingua_dalla_richiesta(v: &Value) -> String {
    match v.get("lingua").and_then(Value::as_str).map(str::trim) {
        Some(lingua) if !lingua.is_empty() => lingua.to_string(),
        _ => "it".to_string(),
    }
}

/// La `Richiesta` del motore dal JSON dell'interfaccia: `{ tipo, ...campi }`, con `tipo` il nome
/// della variante in snake_case e i campi con i nomi di `Richiesta` (tranne `importa_licenza`,
/// rifiutato: ha il suo comando). Per `piano` e `applica` `profilo` e' un oggetto JSON; per
/// `applica` anche `misura_prima` (facoltativo: un oggetto, oppure assente o `null`). Li salva
/// `salva(nome, valore)` (`nome` e' `"profilo"`, `"azioni"` o `"misura"`), che restituisce il percorso del file.
pub fn richiesta_da_json(
    v: Value,
    mut salva: impl FnMut(&str, &Value) -> Result<PathBuf, String>,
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
        "profilo_salvato" => Richiesta::ProfiloSalvato,
        "profilo_salva" => Richiesta::ProfiloSalva { profilo: salva("profilo", profilo(&campi)?)? },
        "misura" => Richiesta::Misura,
        "punteggio" => Richiesta::Punteggio,
        "consigli" => Richiesta::Consigli,
        "avvio" => Richiesta::Avvio,
        "registro" => Richiesta::Registro,
        "salute" => Richiesta::Salute,
        "migrazione" => Richiesta::Migrazione {
            fase: match campi.get("fase") {
                None | Some(Value::Null) => None,
                Some(_) => Some(campo(&campi, "fase", "un testo", testo)?),
            },
        },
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
            profilo: salva("profilo", profilo(&campi)?)?,
        },
        "applica" => {
            let azioni = campo(&campi, "azioni", "un elenco di testi", elenco_di_testi)?;
            let misura = match campi.get("misura_prima") {
                None | Some(Value::Null) => None,
                Some(m) if m.is_object() => Some(m),
                Some(_) => {
                    return Err(format!(
                        "{NON_VALIDA}: il campo \"misura_prima\" deve essere un oggetto."
                    ))
                }
            };
            let profilo = salva("profilo", profilo(&campi)?)?;
            // Gli id passano anche in un file: con l'UAC la riga di comando ha un limite.
            let elenco = salva("azioni", &Value::from(azioni.clone()))?;
            Richiesta::Applica {
                azioni,
                profilo,
                misura_prima: misura.map(|m| salva("misura", m)).transpose()?,
                elenco: Some(elenco),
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
        "report_diagnosi" => Richiesta::ReportDiagnosi {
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

    fn senza_profilo(_: &str, _: &Value) -> Result<PathBuf, String> {
        panic!("il profilo non doveva essere salvato")
    }

    fn profilo_finto(nome: &str, p: &Value) -> Result<PathBuf, String> {
        assert_eq!(nome, "profilo");
        assert!(p.is_object());
        Ok(PathBuf::from("C:/dati/profilo-1.json"))
    }

    /// Salva profilo e misura in finto e ricorda cosa e' stato salvato.
    fn salva_finto(
        salvati: &mut Vec<(String, Value)>,
    ) -> impl FnMut(&str, &Value) -> Result<PathBuf, String> + '_ {
        |nome, v| {
            salvati.push((nome.to_string(), v.clone()));
            Ok(PathBuf::from(format!("C:/dati/{nome}-1.json")))
        }
    }

    #[test]
    fn lingua_dalla_richiesta_assente_o_vuota_vale_it() {
        assert_eq!(lingua_dalla_richiesta(&json!({"tipo": "misura"})), "it");
        assert_eq!(lingua_dalla_richiesta(&json!({"lingua": ""})), "it");
        assert_eq!(lingua_dalla_richiesta(&json!({"lingua": "  "})), "it");
        assert_eq!(lingua_dalla_richiesta(&json!({"lingua": 3})), "it");
        assert_eq!(lingua_dalla_richiesta(&json!("misura")), "it");
        assert_eq!(lingua_dalla_richiesta(&json!({"lingua": "en"})), "en");
        assert_eq!(lingua_dalla_richiesta(&json!({"lingua": "it"})), "it");
    }

    #[test]
    fn applica_con_misura_prima_la_salva_a_parte() {
        let mut salvati = Vec::new();
        let misura = json!({"data": "2026-12-05T10:00:00", "processi": 120});
        let r = richiesta_da_json(
            json!({"tipo": "applica", "azioni": ["a"], "profilo": {}, "misura_prima": misura}),
            salva_finto(&mut salvati),
        )
        .unwrap();
        assert_eq!(
            r,
            Richiesta::Applica {
                azioni: vec!["a".into()],
                profilo: PathBuf::from("C:/dati/profilo-1.json"),
                misura_prima: Some(PathBuf::from("C:/dati/misura-1.json")),
                elenco: Some(PathBuf::from("C:/dati/azioni-1.json")),
            }
        );
        assert_eq!(salvati.len(), 3);
        assert_eq!(salvati[1], ("azioni".to_string(), json!(["a"])));
        assert_eq!(salvati[2], ("misura".to_string(), misura));
    }

    #[test]
    fn applica_senza_misura_prima_non_la_passa() {
        for v in [
            json!({"tipo": "applica", "azioni": ["a"], "profilo": {}}),
            json!({"tipo": "applica", "azioni": ["a"], "profilo": {}, "misura_prima": null}),
        ] {
            let mut salvati = Vec::new();
            let r = richiesta_da_json(v.clone(), salva_finto(&mut salvati)).unwrap();
            assert!(
                matches!(
                    r,
                    Richiesta::Applica {
                        misura_prima: None,
                        ..
                    }
                ),
                "{v}"
            );
            assert_eq!(salvati.len(), 2, "{v}");
        }
    }

    #[test]
    fn applica_con_misura_prima_non_oggetto_rifiutata() {
        for m in [json!("C:/misura.json"), json!(5), json!([1])] {
            let mut salvati = Vec::new();
            let e = richiesta_da_json(
                json!({"tipo": "applica", "azioni": ["a"], "profilo": {}, "misura_prima": m}),
                salva_finto(&mut salvati),
            )
            .unwrap_err();
            assert!(e.contains("\"misura_prima\""), "{e}");
        }
    }

    #[test]
    fn file_json_scritto_e_tolto() {
        let dir = tempfile::tempdir().unwrap();
        let p = scrivi_json_in(dir.path(), "misura", &json!({"processi": 3})).unwrap();
        assert!(p.is_absolute());
        let nome = p.file_name().unwrap().to_str().unwrap().to_string();
        assert!(
            nome.starts_with("misura-") && nome.ends_with(".json"),
            "{nome}"
        );
        let letto: Value = serde_json::from_slice(&std::fs::read(&p).unwrap()).unwrap();
        assert_eq!(letto, json!({"processi": 3}));
        togli_file(std::slice::from_ref(&p));
        assert!(!p.exists());
    }

    #[test]
    fn licenza_da_importare_controllata_prima_dell_uac() {
        use ed25519_dalek::SigningKey;
        let seme = [9u8; 32];
        let chiave = SigningKey::from_bytes(&seme).verifying_key().to_bytes();
        let oggi = time::macros::date!(2026 - 12 - 05);
        let dati = |scadenza: &str| licenza::DatiLicenza {
            nome: "Mario Rossi".into(),
            id: "VM-0001".into(),
            emessa: "2026-01-01".into(),
            scadenza: Some(scadenza.into()),
            permessi: vec!["tecnico".into()],
        };
        let dir = tempfile::tempdir().unwrap();
        let buona = dir.path().join("buona.lic");
        std::fs::write(&buona, licenza::emetti(&seme, &dati("2027-01-01"))).unwrap();
        assert!(licenza_importabile(&buona, Some(&chiave), oggi).is_ok());
        let scaduta = dir.path().join("scaduta.lic");
        std::fs::write(&scaduta, licenza::emetti(&seme, &dati("2026-12-04"))).unwrap();
        assert_eq!(
            licenza_importabile(&scaduta, Some(&chiave), oggi).unwrap_err(),
            "Licenza scaduta il 04/12/2026."
        );
        let altra = dir.path().join("altra.lic");
        std::fs::write(&altra, licenza::emetti(&[1u8; 32], &dati("2027-01-01"))).unwrap();
        assert_eq!(
            licenza_importabile(&altra, Some(&chiave), oggi).unwrap_err(),
            "Firma della licenza non valida."
        );
        assert!(licenza_importabile(&buona, None, oggi)
            .unwrap_err()
            .contains("chiave pubblica"));
        let e = licenza_importabile(Path::new("tecnico.lic"), Some(&chiave), oggi).unwrap_err();
        assert!(e.contains("percorso completo"), "{e}");
    }

    #[test]
    fn licenza_da_importare_restituisce_i_dati_col_livello() {
        use ed25519_dalek::SigningKey;
        let seme = [9u8; 32];
        let chiave = SigningKey::from_bytes(&seme).verifying_key().to_bytes();
        let oggi = time::macros::date!(2026 - 12 - 05);
        let dir = tempfile::tempdir().unwrap();
        for (permessi, livello) in [(vec!["casa"], "casa"), (vec!["tecnico"], "tecnico")] {
            let dati = licenza::DatiLicenza {
                nome: "Anna Bianchi".into(),
                id: "VM-0002".into(),
                emessa: "2026-01-01".into(),
                scadenza: Some("2027-01-01".into()),
                permessi: permessi.into_iter().map(String::from).collect(),
            };
            let f = dir.path().join(format!("{livello}.lic"));
            std::fs::write(&f, licenza::emetti(&seme, &dati)).unwrap();
            let letti = licenza_importabile(&f, Some(&chiave), oggi).unwrap();
            assert_eq!(licenza::livello_di(&letti).testo(), livello);
        }
    }

    #[test]
    fn cerca_licenza_in_tecnico_scaduta_e_casa_valida() {
        use ed25519_dalek::SigningKey;
        let seme = [9u8; 32];
        let chiave = SigningKey::from_bytes(&seme).verifying_key().to_bytes();
        let oggi = time::macros::date!(2026 - 12 - 05);
        let dati = |scadenza: &str, permessi: &[&str]| licenza::DatiLicenza {
            nome: "Anna Bianchi".into(),
            id: "VM-0002".into(),
            emessa: "2026-01-01".into(),
            scadenza: Some(scadenza.into()),
            permessi: permessi.iter().map(|p| p.to_string()).collect(),
        };
        let exe = tempfile::tempdir().unwrap();
        let dati_dir = tempfile::tempdir().unwrap();
        std::fs::write(
            exe.path().join("tecnico.lic"),
            licenza::emetti(&seme, &dati("2026-12-04", &["tecnico"])),
        )
        .unwrap();
        std::fs::write(
            exe.path().join("casa.lic"),
            licenza::emetti(&seme, &dati("2027-12-31", &["casa"])),
        )
        .unwrap();
        let stato = stato_da(licenza::cerca(
            exe.path(),
            dati_dir.path(),
            Some(&chiave),
            oggi,
        ));
        assert_eq!(stato.livello, "casa");
        assert_eq!(
            stato.motivo_licenza,
            Some(licenza::MotivoLicenza {
                codice: "tecnico_scaduta_casa_attiva".into(),
                data: Some("2026-12-04".into()),
                dettaglio: None,
            })
        );
        assert_eq!(stato.contesto().modalita, motore_client::Modalita::Casa);
    }

    #[test]
    fn script_del_motore_nella_cartella_risorse() {
        let base = if cfg!(windows) {
            r"C:\Programmi\VM ClearCheck"
        } else {
            "/opt/vm"
        };
        assert_eq!(
            percorso_script(Path::new(base)),
            Path::new(base).join("motore").join("clearcheck.ps1")
        );
    }

    #[cfg(windows)]
    #[test]
    fn script_del_motore_senza_prefisso_esteso() {
        // -File di powershell.exe non deve mai ricevere un percorso \\?\.
        let p = percorso_script(Path::new(r"\\?\C:\Programmi\VM ClearCheck"));
        assert_eq!(
            p,
            Path::new(r"C:\Programmi\VM ClearCheck\motore\clearcheck.ps1")
        );
        let exe = cartella_di(Path::new(r"\\?\E:\chiavetta\vm-clearcheck.exe")).unwrap();
        assert_eq!(exe, Path::new(r"E:\chiavetta"));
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
            (json!({"tipo": "report_diagnosi"}), "cliente"),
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
    fn url_link_solo_dalla_lista_fissa() {
        assert_eq!(
            url_link("rescuezilla"),
            Some("https://rescuezilla.com/download")
        );
        assert_eq!(url_link("rufus"), Some("https://rufus.ie/"));
        assert_eq!(url_link("etcher"), Some("https://etcher.balena.io/"));
        assert_eq!(url_link("https://evil"), None);
        assert_eq!(url_link(""), None);
    }

    #[test]
    fn url_link_negozio_vuoto_e_none() {
        // Finche' Mike non apre il negozio gli indirizzi sono vuoti: il collegamento non c'e'.
        assert_eq!(url_link("negozio-casa"), None);
        assert_eq!(url_link("negozio-tecnico"), None);
        assert!(LINK.iter().any(|(i, _)| *i == "negozio-casa"));
        assert!(LINK.iter().any(|(i, _)| *i == "negozio-tecnico"));
        assert_eq!(
            negozio_aperto(),
            !NEGOZIO_CASA.is_empty() && !NEGOZIO_TECNICO.is_empty()
        );
    }

    #[test]
    fn motore_chiuso_per_livello() {
        // Gratis: percorso guidato si', funzioni a pagamento no.
        for r in [
            Richiesta::Piano {
                profilo: PathBuf::from("p.json"),
            },
            Richiesta::Rete { completa: true },
            Richiesta::Sessioni,
        ] {
            assert!(consenti_motore(&r, "gratis").is_ok(), "{r:?}");
        }
        for r in [
            Richiesta::Salute,
            Richiesta::Avvio,
            Richiesta::Registro,
            Richiesta::Consigli,
        ] {
            assert!(consenti_motore(&r, "gratis").is_err(), "{r:?}");
        }
        // Casa: salute e moduli di casa si', registro e consigli no.
        assert!(consenti_motore(&Richiesta::Salute, "casa").is_ok());
        assert!(consenti_motore(&Richiesta::Migrazione { fase: None }, "casa").is_ok());
        assert_eq!(
            consenti_motore(&Richiesta::Registro, "casa").unwrap_err(),
            "Questa funzione e' disponibile con Tecnico."
        );
        // Tecnico: tutto.
        assert!(consenti_motore(&Richiesta::Registro, "tecnico").is_ok());
        assert!(consenti_motore(&Richiesta::Consigli, "tecnico").is_ok());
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
            ("registro", Richiesta::Registro),
            ("salute", Richiesta::Salute),
            ("migrazione", Richiesta::Migrazione { fase: None }),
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
                json!({"tipo": "migrazione", "fase": "dopo"}),
                Richiesta::Migrazione {
                    fase: Some("dopo".into()),
                },
            ),
            (
                json!({"tipo": "migrazione", "fase": null}),
                Richiesta::Migrazione { fase: None },
            ),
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
            (
                json!({"tipo": "report_diagnosi", "cliente": "Bar Rossi"}),
                Richiesta::ReportDiagnosi {
                    cliente: "Bar Rossi".into(),
                },
            ),
        ];
        for (v, attesa) in casi {
            assert_eq!(richiesta_da_json(v, senza_profilo).unwrap(), attesa);
        }
        let mut salvati = Vec::new();
        assert_eq!(
            richiesta_da_json(
                json!({"tipo": "applica", "azioni": ["a1", "a2"], "profilo": {}}),
                salva_finto(&mut salvati)
            )
            .unwrap(),
            Richiesta::Applica {
                azioni: vec!["a1".into(), "a2".into()],
                profilo: PathBuf::from("C:/dati/profilo-1.json"),
                misura_prima: None,
                elenco: Some(PathBuf::from("C:/dati/azioni-1.json")),
            }
        );
    }

    #[test]
    fn errore_nel_salvare_il_profilo_arriva_all_interfaccia() {
        let e = richiesta_da_json(json!({"tipo": "piano", "profilo": {}}), |_, _| {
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

    fn stato_tecnico(portatile: bool) -> StatoApp {
        let tecnico = crate::stato::Tecnico {
            nome: "Mario Rossi".into(),
            id: "VM-0001".into(),
            scadenza: "2027-12-31".into(),
        };
        StatoApp {
            livello: "tecnico",
            modalita: "tecnico",
            tecnico: Some(tecnico.clone()),
            intestatario: Some(tecnico),
            negozio: false,
            motivo_licenza: None,
            versione: crate::stato::VERSIONE,
            portatile,
            aggiornamenti_disponibili: false,
            confronto: None,
        }
    }

    #[test]
    fn ricaricando_la_licenza_resta_il_confronto() {
        let mut iniziale = stato_tecnico(false);
        iniziale.confronto = Some("20261206-101500-ab12".into());
        let licenza = Licenza::nuova(iniziale, String::new());
        let cliente = crate::stato::stato_da(licenza::EsitoRicerca {
            licenza: None,
            motivo: None,
        });
        assert_eq!(
            licenza.scrivi(cliente).confronto.as_deref(),
            Some("20261206-101500-ab12")
        );
        assert_eq!(
            licenza.leggi().confronto.as_deref(),
            Some("20261206-101500-ab12")
        );
    }

    #[test]
    fn licenza_decide_aggiornamenti_in_rust() {
        let chiave = "dW50cnVzdGVkIGNvbW1lbnQ=".to_string();
        assert!(
            Licenza::nuova(stato_tecnico(false), chiave.clone())
                .leggi()
                .aggiornamenti_disponibili
        );
        assert!(
            !Licenza::nuova(stato_tecnico(true), chiave.clone())
                .leggi()
                .aggiornamenti_disponibili
        );
        assert!(
            !Licenza::nuova(stato_tecnico(false), String::new())
                .leggi()
                .aggiornamenti_disponibili
        );
        // Un flag acceso da fuori non conta: lo ricalcola sempre Licenza.
        let mut acceso = stato_tecnico(false);
        acceso.aggiornamenti_disponibili = true;
        assert!(
            !Licenza::nuova(acceso, " ".into())
                .leggi()
                .aggiornamenti_disponibili
        );
        // Ricaricando la licenza (es. ora Cliente) il flag segue lo stato nuovo.
        let licenza = Licenza::nuova(stato_tecnico(false), chiave);
        let cliente = crate::stato::stato_da(licenza::EsitoRicerca {
            licenza: None,
            motivo: None,
        });
        assert!(!licenza.scrivi(cliente).aggiornamenti_disponibili);
        assert!(!licenza.leggi().aggiornamenti_disponibili);
    }

    const ID_LAVORO: &str = "0f8fad5b-d9cb-469f-a165-70867728950e";

    #[test]
    fn lavoro_uno_alla_volta() {
        let l = LavoroApplica::default();
        assert_eq!(l.id(), None);
        let _fine = l.inizia(ID_LAVORO.into()).unwrap();
        assert_eq!(l.id().as_deref(), Some(ID_LAVORO));
        // Anche da un'altra copia dello stato (come i comandi Tauri).
        let altra = l.clone();
        assert_eq!(
            altra.inizia(nuovo_id_lavoro()).err().as_deref(),
            Some("Un'applicazione e' gia' in corso: aspetta che finisca.")
        );
        assert_eq!(l.id().as_deref(), Some(ID_LAVORO));
    }

    #[test]
    fn lavoro_liberato_quando_finisce() {
        let l = LavoroApplica::default();
        let fine = l.inizia(ID_LAVORO.into()).unwrap();
        drop(fine);
        assert_eq!(l.id(), None);
        let _di_nuovo = l.inizia(nuovo_id_lavoro()).unwrap();
        assert!(l.id().is_some());
    }

    #[test]
    fn lavoro_liberato_anche_se_il_motore_fallisce() {
        let l = LavoroApplica::default();
        let lancia = |l: &LavoroApplica| -> Result<Busta, String> {
            let _fine = l.inizia(nuovo_id_lavoro())?;
            // Come un UAC rifiutato o un motore che non risponde: all'interfaccia
            // l'errore arriva con il codice davanti.
            Err(motore_client::ErroreMotore::UacRifiutato.testo_con_codice())
        };
        assert!(lancia(&l).is_err());
        assert_eq!(l.id(), None);
        // Il secondo "Applica" non risponde "gia' in corso".
        assert_eq!(
            lancia(&l),
            Err("uac_rifiutato::Serve il permesso di amministratore: nessuna modifica fatta."
                .into())
        );
        assert_eq!(l.id(), None);
    }

    #[test]
    fn avanzamento_senza_lavoro_e_none() {
        let d = tempfile::tempdir().unwrap();
        assert_eq!(
            avanzamento_in(&LavoroApplica::default(), d.path()),
            Ok(None)
        );
    }

    #[test]
    fn ferma_senza_lavoro_e_false() {
        let d = tempfile::tempdir().unwrap();
        assert_eq!(ferma_in(&LavoroApplica::default(), d.path()), Ok(false));
    }

    #[test]
    fn avanzamento_e_ferma_del_lavoro_in_corso() {
        let d = tempfile::tempdir().unwrap();
        let uscite = d.path().join("uscite");
        std::fs::create_dir(&uscite).unwrap();
        let l = LavoroApplica::default();
        let _fine = l.inizia(ID_LAVORO.into()).unwrap();
        // Prima che il motore scriva qualcosa: niente avanzamento e niente da fermare.
        assert_eq!(avanzamento_in(&l, d.path()), Ok(None));
        assert_eq!(ferma_in(&l, d.path()), Ok(false));
        std::fs::write(
            uscite.join(format!("{ID_LAVORO}.avanzamento.json")),
            r#"{"fase":"modifica","indice":3,"totale":8,"titolo":"Disattiva SysMain","tipo":"servizio"}"#,
        )
        .unwrap();
        let continua = uscite.join(format!("{ID_LAVORO}.continua"));
        std::fs::write(&continua, b"").unwrap();
        let a = avanzamento_in(&l, d.path()).unwrap().unwrap();
        assert_eq!((a.indice, a.totale), (3, 8));
        assert_eq!(a.titolo, "Disattiva SysMain");
        // Un file a meta' non e' un errore: si ignora.
        std::fs::write(
            uscite.join(format!("{ID_LAVORO}.avanzamento.json")),
            r#"{"fase":"#,
        )
        .unwrap();
        assert_eq!(avanzamento_in(&l, d.path()), Ok(None));
        assert_eq!(ferma_in(&l, d.path()), Ok(true));
        assert!(!continua.exists());
        // Una cartella al posto del segnale: errore e niente cancellato.
        std::fs::create_dir(&continua).unwrap();
        assert!(ferma_in(&l, d.path()).is_err());
        assert!(continua.is_dir());
    }
}
