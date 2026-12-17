//! Lancio del motore: `powershell.exe -File clearcheck.ps1 ...`, normale o elevato con l'UAC.

use std::path::{Path, PathBuf};

use crate::{
    argomenti, interpreta, richiede_admin, riga_di_comando, Contesto, ErroreMotore, Esito,
    Richiesta,
};

/// Lunghezza massima della riga di comando per l'avvio con l'UAC (in caratteri).
const RIGA_ELEVATA_MAX: usize = 2000;

/// Chi lancia davvero il motore. `args` sono quelli di [`argomenti`] (dopo `-File <script>`).
/// Con `elevato` il motore parte con l'UAC e scrive la busta nel file di `out_id`
/// (`-Out <guid>`); senza, la busta si legge da stdout e `out_id` non si usa.
pub trait Esecutore {
    fn esegui(
        &self,
        args: &[String],
        elevato: bool,
        out_id: Option<&str>,
    ) -> Result<Esito, ErroreMotore>;

    /// Come [`Esecutore::esegui`], ma ogni riga di progresso della misura
    /// (`{"progresso":true,...}`) arriva a `progresso` appena il motore la
    /// scrive, prima della busta finale. L'implementazione predefinita
    /// delega a `esegui` e non segnala niente: la sovrascrive chi legge
    /// stdout riga per riga (l'esecutore Windows, per i comandi non elevati).
    fn esegui_con_progresso(
        &self,
        args: &[String],
        elevato: bool,
        out_id: Option<&str>,
        progresso: &(dyn Fn(serde_json::Value) + Sync),
    ) -> Result<Esito, ErroreMotore> {
        let _ = progresso;
        self.esegui(args, elevato, out_id)
    }
}

/// L'unica strada per l'app: costruisce gli argomenti con le regole della modalita' e chiede
/// l'UAC solo per i comandi che ne hanno bisogno, con un id d'uscita nuovo ogni volta.
pub fn esegui_richiesta(
    esecutore: &dyn Esecutore,
    r: &Richiesta,
    c: &Contesto,
) -> Result<Esito, ErroreMotore> {
    let args = argomenti(r, c)?;
    let elevato = richiede_admin(r);
    let out_id = elevato.then(|| uuid::Uuid::new_v4().hyphenated().to_string());
    esecutore.esegui(&args, elevato, out_id.as_deref())
}

/// Come [`esegui_richiesta`], ma le righe di progresso della misura arrivano
/// a `progresso` mentre il motore gira (misura e punteggio, non elevati):
/// l'interfaccia chiude ogni area quando il motore la chiude davvero.
pub fn esegui_richiesta_con_progresso(
    esecutore: &dyn Esecutore,
    r: &Richiesta,
    c: &Contesto,
    progresso: &(dyn Fn(serde_json::Value) + Sync),
) -> Result<Esito, ErroreMotore> {
    let args = argomenti(r, c)?;
    let elevato = richiede_admin(r);
    let out_id = elevato.then(|| uuid::Uuid::new_v4().hyphenated().to_string());
    esecutore.esegui_con_progresso(&args, elevato, out_id.as_deref(), progresso)
}

/// Come [`esegui_richiesta`], ma con l'id del lavoro scelto dall'app (per l'avanzamento e il
/// "Ferma" di un `applica`). Vale solo per i comandi da amministratore.
pub fn esegui_richiesta_con_id(
    esecutore: &dyn Esecutore,
    r: &Richiesta,
    c: &Contesto,
    id: &str,
) -> Result<Esito, ErroreMotore> {
    if !id_uscita_valido(id) {
        return Err(ErroreMotore::ParametroNonValido(
            "id del lavoro non valido.".into(),
        ));
    }
    if !richiede_admin(r) {
        return Err(ErroreMotore::ParametroNonValido(
            "l'id del lavoro vale solo per i comandi da amministratore.".into(),
        ));
    }
    let args = argomenti(r, c)?;
    esecutore.esegui(&args, true, Some(id))
}

/// `%ProgramData%\VM ClearCheck`. Fuori da Windows (solo per i test): `$PROGRAMDATA/VM ClearCheck`
/// oppure `/tmp/vmcc/VM ClearCheck`.
pub fn cartella_dati_predefinita() -> PathBuf {
    #[cfg(windows)]
    let base = windows::program_data();
    #[cfg(not(windows))]
    let base = std::env::var_os("PROGRAMDATA")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("/tmp/vmcc"));
    base.join("VM ClearCheck")
}

/// Gli argomenti completi di powershell.exe.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn argomenti_powershell(
    script: &Path,
    args: &[String],
) -> Result<Vec<String>, ErroreMotore> {
    let script = script
        .to_str()
        .ok_or_else(|| ErroreMotore::MotoreMancante(script.to_path_buf()))?;
    let mut tutti: Vec<String> = [
        "-NoProfile",
        "-NonInteractive",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        script,
    ]
    .iter()
    .map(|s| s.to_string())
    .collect();
    tutti.extend(args.iter().cloned());
    // Un NUL troncherebbe la riga di comando passata a ShellExecuteExW.
    if tutti.iter().any(|a| a.contains('\0')) {
        return Err(ErroreMotore::ParametroNonValido(
            "argomento con un carattere nullo.".into(),
        ));
    }
    Ok(tutti)
}

/// La riga di comando di powershell.exe per l'avvio con l'UAC, con `-Out <id>` in fondo.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn riga_elevata(
    script: &Path,
    args: &[String],
    id: &str,
) -> Result<String, ErroreMotore> {
    let mut tutti = argomenti_powershell(script, args)?;
    tutti.extend(["-Out".to_string(), id.to_string()]);
    let riga = riga_di_comando(&tutti);
    // ShellExecuteExW puo' tagliare i parametri troppo lunghi: meglio fermarsi prima di partire.
    if riga.chars().count() > RIGA_ELEVATA_MAX {
        return Err(ErroreMotore::ParametroNonValido(
            "troppe azioni scelte insieme: applicale in due volte.".into(),
        ));
    }
    Ok(riga)
}

/// Un GUID con i trattini (8-4-4-4-12 cifre esadecimali), come lo vuole `-Out`.
pub(crate) fn id_uscita_valido(id: &str) -> bool {
    let gruppi: Vec<&str> = id.split('-').collect();
    gruppi.len() == 5
        && gruppi
            .iter()
            .zip([8, 4, 4, 4, 12])
            .all(|(g, n)| g.len() == n && g.bytes().all(|c| c.is_ascii_hexdigit()))
}

/// `<cartella_dati>\uscite\<id>.json`, dove il motore elevato scrive la busta.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn percorso_uscita(cartella_dati: &Path, id: &str) -> PathBuf {
    cartella_dati.join("uscite").join(format!("{id}.json"))
}

/// Legge la busta scritta dal motore elevato. Un file che non c'e' e' `UscitaMancante`.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn leggi_uscita(percorso: &Path, codice: Option<i32>) -> Result<Esito, ErroreMotore> {
    match std::fs::read(percorso) {
        Ok(byte) => interpreta(&byte, codice),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Err(ErroreMotore::UscitaMancante),
        Err(e) => Err(ErroreMotore::Io(format!("{}: {e}", percorso.display()))),
    }
}

#[cfg(windows)]
pub use windows::{con_com, EsecutoreWindows};

#[cfg(windows)]
mod windows {
    use std::ffi::OsStr;
    use std::os::windows::ffi::OsStrExt;
    use std::os::windows::process::CommandExt;
    use std::path::{Path, PathBuf};
    use std::process::{Command, Stdio};

    use windows_sys::Win32::Foundation::{CloseHandle, GetLastError, ERROR_CANCELLED};
    use windows_sys::Win32::System::Com::{
        CoInitializeEx, CoTaskMemFree, CoUninitialize, COINIT_APARTMENTTHREADED,
        COINIT_DISABLE_OLE1DDE,
    };
    use windows_sys::Win32::System::Threading::{
        GetExitCodeProcess, WaitForSingleObject, INFINITE,
    };
    use windows_sys::Win32::UI::Shell::{
        FOLDERID_ProgramData, SHGetKnownFolderPath, ShellExecuteExW, SEE_MASK_NOASYNC,
        SEE_MASK_NOCLOSEPROCESS, SHELLEXECUTEINFOW,
    };
    use windows_sys::Win32::UI::WindowsAndMessaging::SW_HIDE;

    use super::{
        argomenti_powershell, id_uscita_valido, leggi_uscita, percorso_uscita, riga_elevata,
        Esecutore,
    };
    use crate::{interpreta, ErroreMotore, Esito};

    const CREATE_NO_WINDOW: u32 = 0x0800_0000;

    /// Lancia `powershell.exe -File <script>`; con l'UAC legge la busta da `<cartella_dati>\uscite`.
    pub struct EsecutoreWindows {
        pub script: PathBuf,
        pub cartella_dati: PathBuf,
    }

    impl EsecutoreWindows {
        /// PowerShell e script del motore con percorso completo, o l'errore
        /// per l'interfaccia se uno dei due manca.
        fn prepara(&self) -> Result<(PathBuf, PathBuf), ErroreMotore> {
            let ps = powershell();
            if !ps.is_file() {
                return Err(ErroreMotore::PowershellMancante);
            }
            if !self.script.is_file() {
                return Err(ErroreMotore::MotoreMancante(self.script.clone()));
            }
            // Il processo elevato parte in System32: lo script va dato con il percorso completo.
            let script = std::path::absolute(&self.script)
                .map_err(|_| ErroreMotore::MotoreMancante(self.script.clone()))?;
            Ok((ps, script))
        }
    }

    impl Esecutore for EsecutoreWindows {
        fn esegui(
            &self,
            args: &[String],
            elevato: bool,
            out_id: Option<&str>,
        ) -> Result<Esito, ErroreMotore> {
            let (ps, script) = self.prepara()?;
            if !elevato {
                return esegui_normale(&ps, &argomenti_powershell(&script, args)?, &|_| {});
            }
            // Prima dell'UAC: i file del motore devono essere quelli di questa
            // build (nella portatile la cartella e' scrivibile). Copre anche la
            // registrazione di MisuraDopo, che avviene dentro l'applica elevato.
            crate::verifica_motore(&script)?;
            let id = match out_id {
                Some(id) if id_uscita_valido(id) => id.to_string(),
                Some(id) => {
                    return Err(ErroreMotore::ParametroNonValido(format!(
                        "id d'uscita non valido: {id:?}."
                    )))
                }
                None => uuid::Uuid::new_v4().hyphenated().to_string(),
            };
            let riga = riga_elevata(&script, args, &id)?;
            let codice = esegui_elevato(&ps, &riga)?;
            leggi_uscita(&percorso_uscita(&self.cartella_dati, &id), Some(codice))
        }

        fn esegui_con_progresso(
            &self,
            args: &[String],
            elevato: bool,
            out_id: Option<&str>,
            progresso: &(dyn Fn(serde_json::Value) + Sync),
        ) -> Result<Esito, ErroreMotore> {
            // Elevato la busta arriva da file: niente righe da seguire.
            if elevato {
                return self.esegui(args, elevato, out_id);
            }
            let (ps, script) = self.prepara()?;
            esegui_normale(&ps, &argomenti_powershell(&script, args)?, progresso)
        }
    }

    fn powershell() -> PathBuf {
        let radice = std::env::var_os("SystemRoot")
            .or_else(|| std::env::var_os("windir"))
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from(r"C:\Windows"));
        radice.join(r"System32\WindowsPowerShell\v1.0\powershell.exe")
    }

    /// Lancia PowerShell e legge stdout riga per riga: le righe di progresso
    /// della misura vanno subito a `progresso`, il resto si accumula e alla
    /// fine e' la busta da interpretare col codice d'uscita. Stderr si
    /// drena in un thread a parte, cosi' un motore che scrive molto su
    /// stderr non si blocca sulla pipe piena mentre leggiamo stdout.
    fn esegui_normale(
        ps: &Path,
        args: &[String],
        progresso: &(dyn Fn(serde_json::Value) + Sync),
    ) -> Result<Esito, ErroreMotore> {
        use std::io::{BufRead, BufReader, Read};

        let mut figlio = Command::new(ps)
            .args(args)
            .creation_flags(CREATE_NO_WINDOW)
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .map_err(|e| match e.kind() {
                std::io::ErrorKind::NotFound => ErroreMotore::PowershellMancante,
                _ => ErroreMotore::Io(format!("avvio di PowerShell non riuscito: {e}")),
            })?;
        let mut stderr = figlio.stderr.take();
        let drena_stderr = std::thread::spawn(move || {
            if let Some(stderr) = stderr.as_mut() {
                let mut scarto = Vec::new();
                let _ = stderr.read_to_end(&mut scarto);
            }
        });
        let mut busta: Vec<u8> = Vec::new();
        let mut lettura = Ok(());
        if let Some(stdout) = figlio.stdout.take() {
            let mut righe = BufReader::new(stdout);
            loop {
                let mut riga: Vec<u8> = Vec::new();
                match righe.read_until(b'\n', &mut riga) {
                    Ok(0) => break,
                    Ok(_) => {
                        let testo = String::from_utf8_lossy(&riga);
                        match crate::busta::progresso_da_riga(&testo) {
                            Some(valore) => progresso(valore),
                            None => busta.extend_from_slice(&riga),
                        }
                    }
                    Err(e) => {
                        lettura = Err(e);
                        break;
                    }
                }
            }
        }
        let stato = figlio.wait();
        let _ = drena_stderr.join();
        if let Err(e) = lettura {
            return Err(ErroreMotore::Io(format!(
                "lettura della risposta del motore non riuscita: {e}"
            )));
        }
        let stato = stato.map_err(|e| {
            ErroreMotore::Io(format!("attesa del motore non riuscita: {e}"))
        })?;
        interpreta(&busta, stato.code())
    }

    fn largo(s: &OsStr) -> Vec<u16> {
        s.encode_wide().chain(std::iter::once(0)).collect()
    }

    /// Esegue `f` con COM inizializzato sul thread (STA, come chiede ShellExecute), poi lo chiude.
    pub fn con_com<T>(f: impl FnOnce() -> T) -> T {
        // SAFETY: nessun requisito; se riesce (S_OK o S_FALSE) va chiuso con CoUninitialize.
        let com = unsafe {
            CoInitializeEx(
                std::ptr::null(),
                (COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE) as u32,
            )
        };
        let risultato = f();
        if com >= 0 {
            // SAFETY: bilancia il CoInitializeEx riuscito qui sopra, sullo stesso thread.
            unsafe { CoUninitialize() };
        }
        risultato
    }

    /// Lancia PowerShell con l'UAC, aspetta la fine e restituisce il codice d'uscita.
    fn esegui_elevato(ps: &Path, parametri: &str) -> Result<i32, ErroreMotore> {
        let verbo = largo(OsStr::new("runas"));
        let file = largo(ps.as_os_str());
        let parametri = largo(OsStr::new(parametri));
        // SAFETY: SHELLEXECUTEINFOW e' una struttura C semplice; tutto zero e' un valore valido.
        let mut info: SHELLEXECUTEINFOW = unsafe { std::mem::zeroed() };
        info.cbSize = std::mem::size_of::<SHELLEXECUTEINFOW>() as u32;
        info.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC;
        info.lpVerb = verbo.as_ptr();
        info.lpFile = file.as_ptr();
        info.lpParameters = parametri.as_ptr();
        info.nShow = SW_HIDE;
        let (avviato, errore) = con_com(|| {
            // SAFETY: `info` e le stringhe a cui punta restano vive per tutta la chiamata.
            let avviato = unsafe { ShellExecuteExW(&mut info) };
            // Subito, prima che altro possa cambiare l'ultimo errore del thread.
            // SAFETY: nessun requisito.
            (avviato, unsafe { GetLastError() })
        });
        if avviato == 0 {
            if errore == ERROR_CANCELLED {
                return Err(ErroreMotore::UacRifiutato);
            }
            return Err(ErroreMotore::Io(format!(
                "avvio del motore come amministratore non riuscito (codice {errore})."
            )));
        }
        if info.hProcess.is_null() {
            return Err(ErroreMotore::Io(
                "il processo del motore non e' disponibile.".into(),
            ));
        }
        let mut codice: u32 = 0;
        // SAFETY: hProcess e' un handle valido (SEE_MASK_NOCLOSEPROCESS) e si chiude una sola volta.
        let letto = unsafe {
            WaitForSingleObject(info.hProcess, INFINITE);
            let letto = GetExitCodeProcess(info.hProcess, &mut codice);
            CloseHandle(info.hProcess);
            letto
        };
        if letto == 0 {
            return Err(ErroreMotore::Io(
                "codice d'uscita del motore non leggibile.".into(),
            ));
        }
        Ok(codice as i32)
    }

    /// La cartella ProgramData di Windows (FOLDERID_ProgramData).
    pub(super) fn program_data() -> PathBuf {
        let mut p: windows_sys::core::PWSTR = std::ptr::null_mut();
        // SAFETY: `p` riceve una stringa allocata da Windows, liberata con CoTaskMemFree anche in caso di errore.
        unsafe {
            let hr = SHGetKnownFolderPath(&FOLDERID_ProgramData, 0, std::ptr::null_mut(), &mut p);
            let mut trovato = None;
            if hr >= 0 && !p.is_null() {
                let mut n = 0;
                while *p.add(n) != 0 {
                    n += 1;
                }
                let testo = std::slice::from_raw_parts(p, n);
                trovato = Some(PathBuf::from(String::from_utf16_lossy(testo)));
            }
            CoTaskMemFree(p as *const _);
            trovato
        }
        .or_else(|| std::env::var_os("ProgramData").map(PathBuf::from))
        .unwrap_or_else(|| PathBuf::from(r"C:\ProgramData"))
    }
}

#[cfg(test)]
mod test {
    use std::cell::RefCell;

    use super::*;
    use crate::Modalita;

    const BUSTA: &str = r#"{"strumento":"VM ClearCheck","versione":"0.2.0","comando":"applica","ok":true,"dati":null,"errori":[],"avvisi":[]}"#;

    /// Argomenti, elevato, id d'uscita.
    type Chiamata = (Vec<String>, bool, Option<String>);

    struct Finto {
        chiamate: RefCell<Vec<Chiamata>>,
    }

    impl Esecutore for Finto {
        fn esegui(
            &self,
            args: &[String],
            elevato: bool,
            out_id: Option<&str>,
        ) -> Result<Esito, ErroreMotore> {
            self.chiamate
                .borrow_mut()
                .push((args.to_vec(), elevato, out_id.map(str::to_string)));
            interpreta(BUSTA.as_bytes(), Some(0))
        }
    }

    fn finto() -> Finto {
        Finto {
            chiamate: RefCell::new(Vec::new()),
        }
    }

    fn cliente() -> Contesto {
        Contesto {
            modalita: Modalita::Cliente,
            tecnico: None,
            lingua: "it".into(),
        }
    }

    #[test]
    fn richiesta_normale_senza_uac_e_senza_out() {
        let f = finto();
        esegui_richiesta(&f, &Richiesta::Misura, &cliente()).unwrap();
        let ch = f.chiamate.borrow();
        assert_eq!(ch.len(), 1);
        assert_eq!(ch[0].0, argomenti(&Richiesta::Misura, &cliente()).unwrap());
        assert!(!ch[0].1);
        assert_eq!(ch[0].2, None);
    }

    #[test]
    fn richiesta_con_progresso_delega_alle_esegui_predefinita() {
        // Un esecutore che non sa seguire le righe: la variante con progresso
        // si comporta come esegui_richiesta e non chiama mai la callback.
        let f = finto();
        let visti = std::sync::Mutex::new(Vec::new());
        esegui_richiesta_con_progresso(&f, &Richiesta::Punteggio, &cliente(), &|v| {
            visti.lock().unwrap().push(v)
        })
        .unwrap();
        assert!(visti.lock().unwrap().is_empty());
        let ch = f.chiamate.borrow();
        assert_eq!(ch.len(), 1);
        assert_eq!(ch[0].0, argomenti(&Richiesta::Punteggio, &cliente()).unwrap());
        assert!(!ch[0].1);
        assert_eq!(ch[0].2, None);
    }

    #[test]
    fn richiesta_con_progresso_gira_le_righe_alla_callback() {
        struct FintoProgresso;
        impl Esecutore for FintoProgresso {
            fn esegui(
                &self,
                _args: &[String],
                _elevato: bool,
                _out_id: Option<&str>,
            ) -> Result<Esito, ErroreMotore> {
                interpreta(BUSTA.as_bytes(), Some(0))
            }
            fn esegui_con_progresso(
                &self,
                args: &[String],
                elevato: bool,
                out_id: Option<&str>,
                progresso: &(dyn Fn(serde_json::Value) + Sync),
            ) -> Result<Esito, ErroreMotore> {
                assert!(!elevato);
                assert_eq!(out_id, None);
                assert!(args.iter().any(|a| a == "punteggio"));
                for riga in [
                    r#"{"progresso":true,"area":"dischi","stato":"fatta","valori":{"spazio_libero_gb":42.5}}"#,
                    r#"{"progresso":true,"area":"sistema","stato":"fatta","valori":{"ram_usata_pct":61.2}}"#,
                ] {
                    progresso(crate::busta::progresso_da_riga(riga).unwrap());
                }
                self.esegui(args, elevato, out_id)
            }
        }
        let visti = std::sync::Mutex::new(Vec::new());
        let e = esegui_richiesta_con_progresso(
            &FintoProgresso,
            &Richiesta::Punteggio,
            &cliente(),
            &|v| visti.lock().unwrap().push(v),
        )
        .unwrap();
        assert_eq!(e.codice, 0);
        let visti = visti.lock().unwrap();
        assert_eq!(visti.len(), 2);
        assert_eq!(visti[0]["area"], "dischi");
        assert_eq!(visti[0]["valori"]["spazio_libero_gb"], 42.5);
        assert_eq!(visti[1]["area"], "sistema");
        assert_eq!(visti[1]["stato"], "fatta");
    }

    #[test]
    fn richiesta_admin_con_uac_e_id_nuovo() {
        let f = finto();
        let r = Richiesta::Applica {
            azioni: vec!["svc.sysmain".into()],
            profilo: PathBuf::new(),
            misura_prima: None,
            elenco: None,
        };
        esegui_richiesta(&f, &r, &cliente()).unwrap();
        esegui_richiesta(&f, &r, &cliente()).unwrap();
        let ch = f.chiamate.borrow();
        assert!(ch[0].1 && ch[1].1);
        let (a, b) = (ch[0].2.clone().unwrap(), ch[1].2.clone().unwrap());
        assert!(id_uscita_valido(&a) && id_uscita_valido(&b));
        assert_ne!(a, b);
        assert!(!ch[0].0.iter().any(|x| x == "-Out"));
    }

    fn applica() -> Richiesta {
        Richiesta::Applica {
            azioni: vec!["svc.sysmain".into()],
            profilo: PathBuf::new(),
            misura_prima: None,
            elenco: None,
        }
    }

    #[test]
    fn esegui_richiesta_con_id_passa_l_id() {
        let f = finto();
        let id = "0f8fad5b-d9cb-469f-a165-70867728950e";
        esegui_richiesta_con_id(&f, &applica(), &cliente(), id).unwrap();
        let ch = f.chiamate.borrow();
        assert_eq!(ch.len(), 1);
        assert_eq!(ch[0].0, argomenti(&applica(), &cliente()).unwrap());
        assert!(ch[0].1);
        assert_eq!(ch[0].2.as_deref(), Some(id));
    }

    #[test]
    fn esegui_richiesta_con_id_non_valido_non_lancia_niente() {
        let f = finto();
        for id in ["", "../x", "0f8fad5b-d9cb-469f-a165-70867728950"] {
            assert_eq!(
                esegui_richiesta_con_id(&f, &applica(), &cliente(), id),
                Err(ErroreMotore::ParametroNonValido(
                    "id del lavoro non valido.".into()
                ))
            );
        }
        assert!(f.chiamate.borrow().is_empty());
    }

    #[test]
    fn esegui_richiesta_con_id_solo_per_admin() {
        let f = finto();
        let id = "0f8fad5b-d9cb-469f-a165-70867728950e";
        assert_eq!(
            esegui_richiesta_con_id(&f, &Richiesta::Misura, &cliente(), id),
            Err(ErroreMotore::ParametroNonValido(
                "l'id del lavoro vale solo per i comandi da amministratore.".into()
            ))
        );
        assert!(f.chiamate.borrow().is_empty());
    }

    #[test]
    fn richiesta_non_valida_non_lancia_niente() {
        let f = finto();
        let r = Richiesta::Report {
            sessione: "x".into(),
            cliente: String::new(),
        };
        assert!(matches!(
            esegui_richiesta(&f, &r, &cliente()),
            Err(ErroreMotore::ParametroNonValido(_))
        ));
        assert!(f.chiamate.borrow().is_empty());
    }

    #[test]
    fn argomenti_di_powershell() {
        let script = Path::new(r"C:\Program Files\VM ClearCheck\motore\clearcheck.ps1");
        let a = argomenti_powershell(script, &["-Comando".into(), "misura".into()]).unwrap();
        assert_eq!(
            a,
            [
                "-NoProfile",
                "-NonInteractive",
                "-ExecutionPolicy",
                "Bypass",
                "-File",
                r"C:\Program Files\VM ClearCheck\motore\clearcheck.ps1",
                "-Comando",
                "misura",
            ]
        );
    }

    #[test]
    fn argomento_con_nul_rifiutato() {
        let r = argomenti_powershell(Path::new("c.ps1"), &["-Profilo".into(), "a\0b".into()]);
        assert!(matches!(r, Err(ErroreMotore::ParametroNonValido(_))));
    }

    #[test]
    fn riga_elevata_con_out_in_fondo() {
        let id = "0f8fad5b-d9cb-469f-a165-70867728950e";
        let args: Vec<String> = ["-Comando", "applica", "-Azioni", "a,b"]
            .iter()
            .map(|s| s.to_string())
            .collect();
        let riga = riga_elevata(Path::new(r"C:\m\clearcheck.ps1"), &args, id).unwrap();
        assert_eq!(
            riga,
            format!(
                r"-NoProfile -NonInteractive -ExecutionPolicy Bypass -File C:\m\clearcheck.ps1 -Comando applica -Azioni a,b -Out {id}"
            )
        );
    }

    #[test]
    fn riga_elevata_troppo_lunga_rifiutata() {
        let id = "0f8fad5b-d9cb-469f-a165-70867728950e";
        let azioni: Vec<String> = (0..80)
            .map(|i| format!("azione.molto-lunga.numero-{i:03}"))
            .collect();
        let args = vec![
            "-Comando".to_string(),
            "applica".into(),
            "-Azioni".into(),
            azioni.join(","),
        ];
        match riga_elevata(Path::new(r"C:\m\clearcheck.ps1"), &args, id) {
            Err(ErroreMotore::ParametroNonValido(m)) => {
                assert!(m.contains("applicale in due volte"), "{m}")
            }
            altro => panic!("{altro:?}"),
        }
        let poche = vec![
            "-Comando".to_string(),
            "applica".into(),
            "-Azioni".into(),
            azioni[..10].join(","),
        ];
        assert!(riga_elevata(Path::new(r"C:\m\clearcheck.ps1"), &poche, id).is_ok());
    }

    #[test]
    fn id_di_uscita() {
        assert!(id_uscita_valido("0f8fad5b-d9cb-469f-a165-70867728950e"));
        assert!(id_uscita_valido("0F8FAD5B-D9CB-469F-A165-70867728950E"));
        for id in [
            "",
            "0f8fad5bd9cb469fa16570867728950e",
            "{0f8fad5b-d9cb-469f-a165-70867728950e}",
            "0f8fad5b-d9cb-469f-a165-70867728950",
            "0f8fad5b-d9cb-469f-a165-70867728950e0",
            "0f8fad5g-d9cb-469f-a165-70867728950e",
            "0f8fad5b_d9cb-469f-a165-70867728950e",
            "..\\..\\0f8fad5b-d9cb-469f-a165-7086772",
        ] {
            assert!(!id_uscita_valido(id), "{id:?}");
        }
    }

    #[test]
    fn percorso_del_file_di_uscita() {
        let p = percorso_uscita(Path::new("dati"), "0f8fad5b-d9cb-469f-a165-70867728950e");
        assert_eq!(
            p,
            Path::new("dati")
                .join("uscite")
                .join("0f8fad5b-d9cb-469f-a165-70867728950e.json")
        );
    }

    #[test]
    fn uscita_mancante() {
        let d = tempfile::tempdir().unwrap();
        let r = leggi_uscita(&d.path().join("non-c-e.json"), Some(0));
        assert_eq!(r, Err(ErroreMotore::UscitaMancante));
    }

    #[test]
    fn uscita_letta_dal_file() {
        let d = tempfile::tempdir().unwrap();
        let p = d.path().join("u.json");
        let mut b = vec![0xEF, 0xBB, 0xBF];
        b.extend_from_slice(BUSTA.as_bytes());
        std::fs::write(&p, b).unwrap();
        let e = leggi_uscita(&p, Some(1)).unwrap();
        assert_eq!(e.codice, 1);
        assert_eq!(e.busta.comando.as_deref(), Some("applica"));
        std::fs::write(&p, "rotto").unwrap();
        assert!(matches!(
            leggi_uscita(&p, Some(0)),
            Err(ErroreMotore::UscitaNonValida(_))
        ));
    }

    #[test]
    fn cartella_dati_di_vm_clearcheck() {
        assert!(cartella_dati_predefinita().ends_with("VM ClearCheck"));
    }
}
