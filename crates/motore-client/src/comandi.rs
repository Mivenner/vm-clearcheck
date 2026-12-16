//! Le righe di comando del motore che l'app puo' lanciare, con le regole delle modalita'.

use std::path::{Path, PathBuf};

use crate::ErroreMotore;

/// Lunghezza massima del nome del cliente (in caratteri).
const CLIENTE_MAX: usize = 80;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Modalita {
    Cliente,
    Casa,
    Tecnico,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Richiesta {
    Versione,
    Domande,
    ProfiloAuto,
    ProfiloSalvato,
    ProfiloSalva { profilo: PathBuf },
    Misura,
    Punteggio,
    Consigli,
    Avvio,
    /// Voci di registro orfane o sospette (in sola lettura).
    Registro,
    /// Salute dei dischi e prestazioni (in sola lettura per il motore, ma scrive nella cartella dati).
    Salute,
    /// Passaggio a SSD: fase "prima" o "dopo" (se assente decide il motore).
    Migrazione {
        fase: Option<String>,
    },
    Programmi,
    Pulizia,
    Sessioni,
    Rete {
        completa: bool,
    },
    Monitora {
        minuti: u32,
        intervallo: u32,
    },
    Piano {
        profilo: PathBuf,
    },
    Applica {
        azioni: Vec<String>,
        profilo: PathBuf,
        /// La misura "prima" che l'app ha gia' mostrato (file JSON scritto dall'app): il motore elevato
        /// la usa al posto di rifarla. Il motore la tratta come dati non fidati.
        misura_prima: Option<PathBuf>,
        /// Gli stessi id in un file JSON (un elenco di testi) scritto dall'app: con l'UAC la riga di
        /// comando ha un limite, e un piano Tecnico completo lo supera. Se c'e', `-Azioni` non si passa.
        elenco: Option<PathBuf>,
    },
    Ripristina {
        sessione: String,
        voce: Option<String>,
    },
    Report {
        sessione: String,
        cliente: String,
    },
    /// Misura, diagnosi e report in un colpo, senza modifiche al PC (il ripiego senza WebView2).
    ReportDiagnosi {
        cliente: String,
    },
    ImportaLicenza {
        percorso: PathBuf,
        /// Livello della licenza: "casa" o "tecnico".
        livello: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Contesto {
    pub modalita: Modalita,
    /// Nome del tecnico preso dalla licenza valida (mai scritto a mano).
    pub tecnico: Option<String>,
    /// Codice della lingua dei testi del motore (`it`, `en`, ...), dalla lingua attiva
    /// dell'interfaccia. Vuota vale `it` (vedi [`argomenti`]).
    pub lingua: String,
}

/// Gli argomenti del motore da mettere dopo `-File <script>`.
pub fn argomenti(r: &Richiesta, c: &Contesto) -> Result<Vec<String>, ErroreMotore> {
    let mut a = vec!["-Comando".to_string(), nome_comando(r).to_string()];
    a.push("-Modalita".into());
    a.push(
        match c.modalita {
            Modalita::Cliente => "cliente",
            Modalita::Casa => "casa",
            Modalita::Tecnico => "tecnico",
        }
        .into(),
    );
    // La lingua va sempre al motore: i suoi testi (busta, rapporti, sessioni) seguono
    // la lingua attiva dell'interfaccia.
    a.push("-Lingua".into());
    a.push(lingua_valida(&c.lingua)?);
    match r {
        Richiesta::Versione
        | Richiesta::Domande
        | Richiesta::ProfiloAuto
        | Richiesta::ProfiloSalvato
        | Richiesta::Misura
        | Richiesta::Punteggio
        | Richiesta::Consigli
        | Richiesta::Avvio
        | Richiesta::Registro
        | Richiesta::Programmi
        | Richiesta::Pulizia
        | Richiesta::Sessioni
        | Richiesta::Salute => {}
        Richiesta::Migrazione { fase } => {
            if let Some(f) = fase {
                if f != "prima" && f != "dopo" {
                    return Err(ErroreMotore::ParametroNonValido(
                        "fase non valida: serve prima o dopo.".into(),
                    ));
                }
                a.extend(["-Fase".into(), f.clone()]);
            }
        }
        Richiesta::Rete { completa } => {
            if *completa {
                a.push("-Completa".into());
            }
        }
        Richiesta::Monitora { minuti, intervallo } => {
            a.extend(["-Minuti".into(), minuti.to_string()]);
            a.extend(["-Intervallo".into(), intervallo.to_string()]);
        }
        Richiesta::Piano { profilo } => aggiungi_profilo(&mut a, profilo)?,
        Richiesta::ProfiloSalva { profilo } => aggiungi_profilo(&mut a, profilo)?,
        Richiesta::Applica {
            azioni,
            profilo,
            misura_prima,
            elenco,
        } => {
            if azioni.is_empty() {
                return Err(ErroreMotore::ParametroNonValido(
                    "nessuna azione scelta.".into(),
                ));
            }
            for id in azioni {
                controlla_id_azione(id, "id di azione non valido")?;
            }
            match elenco {
                Some(f) => a.extend(["-AzioniFile".into(), testo_percorso(f)?]),
                // Il motore divide -Azioni sulle virgole: gli id non ne contengono (controllato sopra).
                None => a.extend(["-Azioni".into(), azioni.join(",")]),
            }
            aggiungi_profilo(&mut a, profilo)?;
            if let Some(m) = misura_prima {
                // Qui un percorso vuoto e' un errore: chi non ha la misura passa None.
                a.extend(["-MisuraPrima".into(), testo_percorso(m)?]);
            }
        }
        Richiesta::Ripristina { sessione, voce } => {
            controlla_sessione(sessione)?;
            a.extend(["-Sessione".into(), sessione.clone()]);
            if let Some(v) = voce {
                // Nel motore la voce e' l'id_azione della sessione: stessa forma degli id di azione.
                controlla_id_azione(v, "voce da ripristinare non valida")?;
                a.extend(["-Voce".into(), v.clone()]);
            }
        }
        Richiesta::Report { sessione, cliente } => {
            controlla_sessione(sessione)?;
            a.extend(["-Sessione".into(), sessione.clone()]);
            aggiungi_cliente_e_tecnico(&mut a, cliente, c)?;
        }
        Richiesta::ReportDiagnosi { cliente } => aggiungi_cliente_e_tecnico(&mut a, cliente, c)?,
        Richiesta::ImportaLicenza { percorso, livello } => {
            if livello != "casa" && livello != "tecnico" {
                return Err(ErroreMotore::ParametroNonValido(
                    "livello della licenza non valido.".into(),
                ));
            }
            a.extend(["-Licenza".into(), testo_percorso(percorso)?]);
            a.extend(["-Livello".into(), livello.clone()]);
        }
    }
    // Rete di sicurezza: un argomento vuoto sparirebbe e sposterebbe tutti quelli dopo.
    if a.iter().any(String::is_empty) {
        return Err(ErroreMotore::ParametroNonValido("valore vuoto.".into()));
    }
    Ok(a)
}

/// Solo i comandi che cambiano il sistema o scrivono nella cartella dati protetta chiedono l'UAC.
pub fn richiede_admin(r: &Richiesta) -> bool {
    matches!(
        r,
        Richiesta::Applica { .. }
            | Richiesta::Ripristina { .. }
            | Richiesta::Report { .. }
            | Richiesta::ReportDiagnosi { .. }
            | Richiesta::ImportaLicenza { .. }
            | Richiesta::Salute
            | Richiesta::Migrazione { .. }
    )
}

/// Il codice lingua da passare al motore: vuoto vale `it`. La forma e' quella di un
/// codice BCP 47 corto (`it`, `en`, `pt-BR`): un testo libero potrebbe cominciare con
/// un trattino e diventare un parametro del motore.
fn lingua_valida(lingua: &str) -> Result<String, ErroreMotore> {
    if lingua.is_empty() {
        return Ok("it".into());
    }
    let mut parti = lingua.split('-');
    let primaria = parti.next().unwrap_or_default();
    let valida = (2..=3).contains(&primaria.len())
        && primaria.chars().all(|c| c.is_ascii_alphabetic())
        && parti.all(|p| (2..=8).contains(&p.len()) && p.chars().all(|c| c.is_ascii_alphanumeric()));
    if valida {
        Ok(lingua.to_string())
    } else {
        Err(ErroreMotore::ParametroNonValido(format!(
            "lingua non valida: {lingua:?}."
        )))
    }
}

fn nome_comando(r: &Richiesta) -> &'static str {
    match r {
        Richiesta::Versione => "versione",
        Richiesta::Domande => "domande",
        Richiesta::ProfiloAuto => "profilo-auto",
        Richiesta::ProfiloSalvato => "profilo-salvato",
        Richiesta::ProfiloSalva { .. } => "profilo-salva",
        Richiesta::Misura => "misura",
        Richiesta::Punteggio => "punteggio",
        Richiesta::Consigli => "consigli",
        Richiesta::Avvio => "avvio",
        Richiesta::Registro => "registro",
        Richiesta::Salute => "salute",
        Richiesta::Migrazione { .. } => "migrazione",
        Richiesta::Programmi => "programmi",
        Richiesta::Pulizia => "pulizia",
        Richiesta::Sessioni => "sessioni",
        Richiesta::Rete { .. } => "rete",
        Richiesta::Monitora { .. } => "monitora",
        Richiesta::Piano { .. } => "piano",
        Richiesta::Applica { .. } => "applica",
        Richiesta::Ripristina { .. } => "ripristina",
        Richiesta::Report { .. } => "report",
        Richiesta::ReportDiagnosi { .. } => "report-diagnosi",
        Richiesta::ImportaLicenza { .. } => "importa-licenza",
    }
}

/// `-Cliente` (se non vuoto) e, per i report, `-Semplice` in Cliente e Casa oppure `-Tecnico` (dalla licenza) in Tecnico.
fn aggiungi_cliente_e_tecnico(
    a: &mut Vec<String>,
    cliente: &str,
    c: &Contesto,
) -> Result<(), ErroreMotore> {
    controlla_testo(cliente, "nome del cliente")?;
    if cliente.chars().count() > CLIENTE_MAX {
        return Err(ErroreMotore::ParametroNonValido(format!(
            "il nome del cliente supera {CLIENTE_MAX} caratteri."
        )));
    }
    // Un valore vuoto non si passa mai (powershell.exe -File lo scarterebbe): per il motore
    // -Cliente e -Tecnico assenti valgono ''.
    if !cliente.is_empty() {
        a.extend(["-Cliente".into(), cliente.to_string()]);
    }
    match c.modalita {
        // In Cliente e in Casa il report e' sempre quello semplice e senza tecnico, qualunque cosa chieda l'interfaccia.
        Modalita::Cliente | Modalita::Casa => a.push("-Semplice".into()),
        Modalita::Tecnico => {
            let nome = c
                .tecnico
                .as_deref()
                .filter(|n| !n.is_empty())
                .ok_or_else(|| {
                    ErroreMotore::ParametroNonValido(
                        "manca il nome del tecnico nella licenza.".into(),
                    )
                })?;
            controlla_testo(nome, "nome del tecnico")?;
            a.extend(["-Tecnico".into(), nome.to_string()]);
        }
    }
    Ok(())
}

/// Per il motore un profilo vuoto e nessun profilo sono la stessa cosa: il vuoto non si passa.
fn aggiungi_profilo(a: &mut Vec<String>, profilo: &Path) -> Result<(), ErroreMotore> {
    if !profilo.as_os_str().is_empty() {
        a.extend(["-Profilo".into(), testo_percorso(profilo)?]);
    }
    Ok(())
}

/// I percorsi passano come sono, ma devono essere completi (assoluti): cosi' non possono
/// nemmeno cominciare con un trattino. Devono anche essere testo valido.
fn testo_percorso(p: &Path) -> Result<String, ErroreMotore> {
    if !p.is_absolute() {
        return Err(ErroreMotore::ParametroNonValido(format!(
            "serve il percorso completo del file, non {:?}.",
            p.display().to_string()
        )));
    }
    p.to_str().map(str::to_string).ok_or_else(|| {
        ErroreMotore::ParametroNonValido(format!("percorso non leggibile: {}", p.display()))
    })
}

/// Un testo libero non deve poter diventare un parametro del motore ne' spezzare la riga.
fn controlla_testo(t: &str, cosa: &str) -> Result<(), ErroreMotore> {
    if t.chars().any(char::is_control) {
        return Err(ErroreMotore::ParametroNonValido(format!(
            "il {cosa} contiene caratteri non ammessi (a capo, tabulazioni...)."
        )));
    }
    // Anche le lineette (en dash, em dash, horizontal bar): PowerShell le legge come il trattino dei parametri.
    if t.starts_with(['-', '\u{2013}', '\u{2014}', '\u{2015}']) {
        return Err(ErroreMotore::ParametroNonValido(format!(
            "il {cosa} non puo' cominciare con un trattino."
        )));
    }
    Ok(())
}

/// Lunghezza massima di un id di azione. Il motore ne genera fino a 89 caratteri (vedi il test
/// `id_piu_lunghi_del_motore_accettati`): 128 lascia margine.
const ID_AZIONE_MAX: usize = 128;

/// `^[a-z0-9][a-z0-9._-]{0,127}$`: gli id del catalogo e quelli generati dal motore (`ConvertTo-CCIdAscii`).
fn controlla_id_azione(id: &str, errore: &str) -> Result<(), ErroreMotore> {
    let ammesso = |c: u8| c.is_ascii_lowercase() || c.is_ascii_digit();
    let b = id.as_bytes();
    let valido = !b.is_empty()
        && b.len() <= ID_AZIONE_MAX
        && ammesso(b[0])
        && b[1..]
            .iter()
            .all(|&c| ammesso(c) || matches!(c, b'.' | b'_' | b'-'));
    if valido {
        Ok(())
    } else {
        Err(ErroreMotore::ParametroNonValido(format!(
            "{errore}: {id:?}."
        )))
    }
}

/// Come `Test-CCSessionId` del motore: `^\d{8}-\d{6}-[A-Za-z0-9]{4}$` (solo cifre ASCII).
fn controlla_sessione(id: &str) -> Result<(), ErroreMotore> {
    let b = id.as_bytes();
    let valido = b.len() == 20
        && b[..8].iter().all(u8::is_ascii_digit)
        && b[8] == b'-'
        && b[9..15].iter().all(u8::is_ascii_digit)
        && b[15] == b'-'
        && b[16..].iter().all(u8::is_ascii_alphanumeric);
    if valido {
        Ok(())
    } else {
        Err(ErroreMotore::ParametroNonValido(format!(
            "id di sessione non valido: {id:?}."
        )))
    }
}

#[cfg(test)]
mod test {
    use super::*;

    const SESSIONE: &str = "20261205-101500-Ab12";

    fn cliente() -> Contesto {
        Contesto {
            modalita: Modalita::Cliente,
            tecnico: None,
            lingua: "it".into(),
        }
    }

    fn casa() -> Contesto {
        Contesto {
            modalita: Modalita::Casa,
            tecnico: None,
            lingua: "it".into(),
        }
    }

    fn tecnico() -> Contesto {
        Contesto {
            modalita: Modalita::Tecnico,
            tecnico: Some("Mario Bianchi".into()),
            lingua: "it".into(),
        }
    }

    /// Percorsi assoluti per il sistema che fa girare i test.
    #[cfg(windows)]
    const PROFILO: &str = r"C:\Dati\profilo 1.json";
    #[cfg(not(windows))]
    const PROFILO: &str = "/dati/profilo 1.json";
    #[cfg(windows)]
    const MISURA: &str = "C:\\Utenti\\Prova \u{e8}\\misura-1.json";
    #[cfg(not(windows))]
    const MISURA: &str = "/dati/prova \u{e8}/misura-1.json";
    #[cfg(windows)]
    const LICENZA: &str = r"E:\tecnico.lic";
    #[cfg(not(windows))]
    const LICENZA: &str = "/media/chiavetta/tecnico.lic";

    fn report(cliente: &str) -> Richiesta {
        Richiesta::Report {
            sessione: SESSIONE.into(),
            cliente: cliente.into(),
        }
    }

    fn s(v: &[&str]) -> Vec<String> {
        v.iter().map(|x| x.to_string()).collect()
    }

    fn valore_di(args: &[String], nome: &str) -> Option<String> {
        let i = args.iter().position(|a| a == nome)?;
        args.get(i + 1).cloned()
    }

    fn non_valido(r: Result<Vec<String>, ErroreMotore>) -> bool {
        matches!(r, Err(ErroreMotore::ParametroNonValido(_)))
    }

    #[test]
    fn cliente_report_forza_semplice() {
        let a = argomenti(&report("Bar Rossi"), &cliente()).unwrap();
        assert_eq!(
            a,
            s(&[
                "-Comando",
                "report",
                "-Modalita",
                "cliente", "-Lingua", "it",
                "-Sessione",
                SESSIONE,
                "-Cliente",
                "Bar Rossi",
                "-Semplice",
            ])
        );
    }

    #[test]
    fn cliente_report_ignora_tecnico() {
        let c = Contesto {
            modalita: Modalita::Cliente,
            tecnico: Some("Mario Bianchi".into()),
            lingua: "it".into(),
        };
        let a = argomenti(&report("Bar Rossi"), &c).unwrap();
        assert!(!a.iter().any(|x| x == "-Tecnico"));
        assert!(a.iter().any(|x| x == "-Semplice"));
        assert!(!a.iter().any(|x| x.contains("Mario")));
    }

    #[test]
    fn tecnico_report_usa_nome_della_licenza() {
        let a = argomenti(&report("Bar Rossi"), &tecnico()).unwrap();
        assert_eq!(
            a,
            s(&[
                "-Comando",
                "report",
                "-Modalita",
                "tecnico", "-Lingua", "it",
                "-Sessione",
                SESSIONE,
                "-Cliente",
                "Bar Rossi",
                "-Tecnico",
                "Mario Bianchi",
            ])
        );
    }

    fn report_diagnosi(cliente: &str) -> Richiesta {
        Richiesta::ReportDiagnosi {
            cliente: cliente.into(),
        }
    }

    #[test]
    fn report_diagnosi_cliente_semplice_senza_tecnico() {
        let c = Contesto {
            modalita: Modalita::Cliente,
            tecnico: Some("Mario Bianchi".into()),
            lingua: "it".into(),
        };
        assert_eq!(
            argomenti(&report_diagnosi("Bar Rossi"), &c).unwrap(),
            s(&[
                "-Comando",
                "report-diagnosi",
                "-Modalita",
                "cliente", "-Lingua", "it",
                "-Cliente",
                "Bar Rossi",
                "-Semplice",
            ])
        );
        // Il cliente vuoto non si passa: nessun argomento vuoto.
        assert_eq!(
            argomenti(&report_diagnosi(""), &c).unwrap(),
            s(&[
                "-Comando",
                "report-diagnosi",
                "-Modalita",
                "cliente", "-Lingua", "it",
                "-Semplice",
            ])
        );
    }

    #[test]
    fn report_diagnosi_tecnico_usa_nome_licenza() {
        assert_eq!(
            argomenti(&report_diagnosi(""), &tecnico()).unwrap(),
            s(&[
                "-Comando",
                "report-diagnosi",
                "-Modalita",
                "tecnico", "-Lingua", "it",
                "-Tecnico",
                "Mario Bianchi",
            ])
        );
        let senza_nome = Contesto {
            modalita: Modalita::Tecnico,
            tecnico: None,
            lingua: "it".into(),
        };
        assert!(non_valido(argomenti(&report_diagnosi(""), &senza_nome)));
        assert!(non_valido(argomenti(
            &report_diagnosi("-Comando"),
            &tecnico()
        )));
    }

    #[test]
    fn report_diagnosi_richiede_admin() {
        assert!(richiede_admin(&report_diagnosi("")));
    }

    #[test]
    fn tecnico_senza_nome_rifiutato() {
        let c = Contesto {
            modalita: Modalita::Tecnico,
            tecnico: None,
            lingua: "it".into(),
        };
        assert!(non_valido(argomenti(&report("Bar Rossi"), &c)));
    }

    #[test]
    fn modalita_sempre_dal_contesto() {
        let tutte = vec![
            Richiesta::Versione,
            Richiesta::Domande,
            Richiesta::ProfiloAuto,
            Richiesta::Misura,
            Richiesta::Punteggio,
            Richiesta::Consigli,
            Richiesta::Avvio,
            Richiesta::Registro,
            Richiesta::Salute,
            Richiesta::Migrazione { fase: None },
            Richiesta::Programmi,
            Richiesta::Pulizia,
            Richiesta::Sessioni,
            Richiesta::Rete { completa: true },
            Richiesta::Monitora {
                minuti: 5,
                intervallo: 30,
            },
            Richiesta::Piano {
                profilo: PathBuf::from(PROFILO),
            },
            Richiesta::Applica {
                azioni: s(&["a"]),
                profilo: PathBuf::from(PROFILO),
                misura_prima: None,
                elenco: None,
            },
            Richiesta::Ripristina {
                sessione: SESSIONE.into(),
                voce: None,
            },
            report("x"),
            report_diagnosi("x"),
            Richiesta::ImportaLicenza {
                percorso: PathBuf::from(LICENZA),
                livello: "tecnico".into(),
            },
        ];
        for r in &tutte {
            for (c, atteso) in [(cliente(), "cliente"), (tecnico(), "tecnico")] {
                let a = argomenti(r, &c).unwrap();
                let n = a.iter().filter(|x| x.as_str() == "-Modalita").count();
                assert_eq!(n, 1, "{r:?}");
                assert_eq!(valore_di(&a, "-Modalita").as_deref(), Some(atteso), "{r:?}");
                // La lingua va sempre al motore, una volta sola.
                let n = a.iter().filter(|x| x.as_str() == "-Lingua").count();
                assert_eq!(n, 1, "{r:?}");
                assert_eq!(valore_di(&a, "-Lingua").as_deref(), Some("it"), "{r:?}");
            }
        }
    }

    #[test]
    fn nomi_dei_comandi() {
        let casi = [
            (Richiesta::Versione, "versione"),
            (Richiesta::Domande, "domande"),
            (Richiesta::ProfiloAuto, "profilo-auto"),
            (Richiesta::Misura, "misura"),
            (Richiesta::Punteggio, "punteggio"),
            (Richiesta::Consigli, "consigli"),
            (Richiesta::Avvio, "avvio"),
            (Richiesta::Registro, "registro"),
            (Richiesta::Salute, "salute"),
            (Richiesta::Migrazione { fase: None }, "migrazione"),
            (Richiesta::Programmi, "programmi"),
            (Richiesta::Pulizia, "pulizia"),
            (Richiesta::Sessioni, "sessioni"),
            (Richiesta::Rete { completa: false }, "rete"),
            (
                Richiesta::Monitora {
                    minuti: 1,
                    intervallo: 10,
                },
                "monitora",
            ),
            (
                Richiesta::Piano {
                    profilo: PathBuf::new(),
                },
                "piano",
            ),
            (
                Richiesta::Ripristina {
                    sessione: SESSIONE.into(),
                    voce: None,
                },
                "ripristina",
            ),
            (report(""), "report"),
            (report_diagnosi(""), "report-diagnosi"),
            (
                Richiesta::ImportaLicenza {
                    percorso: PathBuf::from(LICENZA),
                    livello: "tecnico".into(),
                },
                "importa-licenza",
            ),
        ];
        for (r, nome) in casi {
            let a = argomenti(&r, &cliente()).unwrap();
            assert_eq!(&a[..2], &s(&["-Comando", nome])[..]);
        }
    }

    #[test]
    fn parametri_dei_comandi() {
        let c = tecnico();
        assert_eq!(
            argomenti(&Richiesta::Rete { completa: true }, &c).unwrap(),
            s(&["-Comando", "rete", "-Modalita", "tecnico", "-Lingua", "it", "-Completa"])
        );
        assert_eq!(
            argomenti(&Richiesta::Rete { completa: false }, &c).unwrap(),
            s(&["-Comando", "rete", "-Modalita", "tecnico", "-Lingua", "it"])
        );
        assert_eq!(
            argomenti(
                &Richiesta::Monitora {
                    minuti: 15,
                    intervallo: 60
                },
                &c
            )
            .unwrap(),
            s(&[
                "-Comando",
                "monitora",
                "-Modalita",
                "tecnico", "-Lingua", "it",
                "-Minuti",
                "15",
                "-Intervallo",
                "60"
            ])
        );
        assert_eq!(
            argomenti(
                &Richiesta::Piano {
                    profilo: PathBuf::from(PROFILO)
                },
                &c
            )
            .unwrap(),
            s(&[
                "-Comando",
                "piano",
                "-Modalita",
                "tecnico", "-Lingua", "it",
                "-Profilo",
                PROFILO
            ])
        );
        assert_eq!(
            argomenti(
                &Richiesta::Applica {
                    azioni: s(&["svc.sysmain", "avvio.onedrive"]),
                    profilo: PathBuf::from(PROFILO),
                    misura_prima: None,
                    elenco: None,
                },
                &c
            )
            .unwrap(),
            s(&[
                "-Comando",
                "applica",
                "-Modalita",
                "tecnico", "-Lingua", "it",
                "-Azioni",
                "svc.sysmain,avvio.onedrive",
                "-Profilo",
                PROFILO,
            ])
        );
        assert_eq!(
            argomenti(
                &Richiesta::Ripristina {
                    sessione: SESSIONE.into(),
                    voce: Some("svc.sysmain".into())
                },
                &c
            )
            .unwrap(),
            s(&[
                "-Comando",
                "ripristina",
                "-Modalita",
                "tecnico", "-Lingua", "it",
                "-Sessione",
                SESSIONE,
                "-Voce",
                "svc.sysmain",
            ])
        );
        assert_eq!(
            argomenti(
                &Richiesta::Ripristina {
                    sessione: SESSIONE.into(),
                    voce: None
                },
                &c
            )
            .unwrap(),
            s(&[
                "-Comando",
                "ripristina",
                "-Modalita",
                "tecnico", "-Lingua", "it",
                "-Sessione",
                SESSIONE
            ])
        );
        assert_eq!(
            argomenti(
                &Richiesta::ImportaLicenza {
                    percorso: PathBuf::from(LICENZA),
                    livello: "tecnico".into(),
                },
                &c
            )
            .unwrap(),
            s(&[
                "-Comando",
                "importa-licenza",
                "-Modalita",
                "tecnico", "-Lingua", "it",
                "-Licenza",
                LICENZA,
                "-Livello",
                "tecnico"
            ])
        );
    }

    #[test]
    fn profilo_vuoto_non_passato() {
        // Per il motore "-Profilo ''" e nessun -Profilo sono la stessa cosa: si evita l'argomento vuoto.
        assert_eq!(
            argomenti(
                &Richiesta::Piano {
                    profilo: PathBuf::new()
                },
                &cliente()
            )
            .unwrap(),
            s(&["-Comando", "piano", "-Modalita", "cliente", "-Lingua", "it"])
        );
        assert_eq!(
            argomenti(
                &Richiesta::Applica {
                    azioni: s(&["a"]),
                    profilo: PathBuf::new(),
                    misura_prima: None,
                    elenco: None,
                },
                &cliente()
            )
            .unwrap(),
            s(&[
                "-Comando",
                "applica",
                "-Modalita",
                "cliente", "-Lingua", "it",
                "-Azioni",
                "a"
            ])
        );
    }

    #[test]
    fn nessun_valore_vuoto() {
        // powershell.exe -File scarta gli argomenti vuoti: "-Tecnico ''" si mangerebbe il parametro dopo.
        let vuoto_in_licenza = Contesto {
            modalita: Modalita::Cliente,
            tecnico: Some(String::new()),
            lingua: "it".into(),
        };
        for cl in ["", "Bar Rossi"] {
            for c in [cliente(), tecnico(), vuoto_in_licenza.clone()] {
                let a = argomenti(&report(cl), &c).unwrap();
                assert!(a.iter().all(|x| !x.is_empty()), "{a:?}");
            }
        }
        let a = argomenti(&report(""), &tecnico()).unwrap();
        assert!(!a.iter().any(|x| x == "-Cliente"), "{a:?}");
        let a = argomenti(&report(""), &cliente()).unwrap();
        assert!(
            !a.iter().any(|x| x == "-Cliente" || x == "-Tecnico"),
            "{a:?}"
        );
    }

    #[test]
    fn tecnico_con_nome_vuoto_rifiutato() {
        let c = Contesto {
            modalita: Modalita::Tecnico,
            tecnico: Some(String::new()),
            lingua: "it".into(),
        };
        assert!(non_valido(argomenti(&report("Bar Rossi"), &c)));
    }

    #[test]
    fn percorsi_relativi_rifiutati() {
        let c = tecnico();
        for p in ["p.json", "-Modalita", r"..\p.json", "dati/p.json"] {
            let piano = Richiesta::Piano {
                profilo: PathBuf::from(p),
            };
            assert!(non_valido(argomenti(&piano, &c)), "{p:?}");
            let applica = Richiesta::Applica {
                azioni: s(&["a"]),
                profilo: PathBuf::from(p),
                misura_prima: None,
                elenco: None,
            };
            assert!(non_valido(argomenti(&applica, &c)), "{p:?}");
            let lic = Richiesta::ImportaLicenza {
                percorso: PathBuf::from(p),
                livello: "tecnico".into(),
            };
            assert!(non_valido(argomenti(&lic, &c)), "{p:?}");
        }
        let vuota = Richiesta::ImportaLicenza {
            percorso: PathBuf::new(),
            livello: "tecnico".into(),
        };
        assert!(non_valido(argomenti(&vuota, &c)));
    }

    #[test]
    fn lingua_del_contesto_passa_al_motore() {
        let mut c = cliente();
        c.lingua = "en".into();
        let a = argomenti(&Richiesta::Misura, &c).unwrap();
        assert_eq!(valore_di(&a, "-Lingua").as_deref(), Some("en"));
        c.lingua = "pt-BR".into();
        let a = argomenti(&Richiesta::Misura, &c).unwrap();
        assert_eq!(valore_di(&a, "-Lingua").as_deref(), Some("pt-BR"));
    }

    #[test]
    fn lingua_vuota_vale_it() {
        let mut c = cliente();
        c.lingua = String::new();
        let a = argomenti(&Richiesta::Misura, &c).unwrap();
        assert_eq!(valore_di(&a, "-Lingua").as_deref(), Some("it"));
    }

    #[test]
    fn lingua_non_valida_rifiutata() {
        // Un codice che comincia con un trattino diventerebbe un parametro del motore.
        for lingua in ["-Lingua", "i", "italiano!", "it ", "e n", "123", "it-", "-"] {
            let mut c = cliente();
            c.lingua = lingua.into();
            assert!(non_valido(argomenti(&Richiesta::Misura, &c)), "{lingua:?}");
        }
    }

    #[test]
    fn casa_passa_modalita_casa() {
        let a = argomenti(&Richiesta::Versione, &casa()).unwrap();
        assert_eq!(valore_di(&a, "-Modalita").as_deref(), Some("casa"));
    }

    #[test]
    fn report_in_casa_e_semplice() {
        let a = argomenti(&report("Rossi"), &casa()).unwrap();
        assert!(a.iter().any(|x| x == "-Semplice"));
        assert!(!a.iter().any(|x| x == "-Tecnico"));
    }

    #[test]
    fn importa_licenza_passa_livello() {
        for livello in ["casa", "tecnico"] {
            let r = Richiesta::ImportaLicenza {
                percorso: PathBuf::from(LICENZA),
                livello: livello.into(),
            };
            let a = argomenti(&r, &tecnico()).unwrap();
            assert_eq!(valore_di(&a, "-Livello").as_deref(), Some(livello));
        }
    }

    #[test]
    fn importa_licenza_livello_non_valido() {
        for livello in ["", "gratis", "Casa", "casa -x"] {
            let r = Richiesta::ImportaLicenza {
                percorso: PathBuf::from(LICENZA),
                livello: livello.into(),
            };
            assert!(non_valido(argomenti(&r, &tecnico())), "{livello:?}");
        }
    }

    #[test]
    fn nome_cliente_con_trattino_iniziale_rifiutato() {
        assert!(non_valido(argomenti(&report("-Tecnico"), &tecnico())));
        assert!(non_valido(argomenti(&report("-x"), &cliente())));
    }

    #[test]
    fn nome_cliente_con_a_capo_rifiutato() {
        assert!(non_valido(argomenti(&report("Bar\nRossi"), &tecnico())));
        assert!(non_valido(argomenti(&report("Bar\rRossi"), &tecnico())));
        assert!(non_valido(argomenti(&report("Bar\tRossi"), &cliente())));
        assert!(non_valido(argomenti(&report("Bar\u{0}"), &cliente())));
    }

    #[test]
    fn nome_cliente_81_caratteri_rifiutato() {
        let ottanta = "è".repeat(80);
        assert!(argomenti(&report(&ottanta), &tecnico()).is_ok());
        assert!(non_valido(argomenti(
            &report(&format!("{ottanta}a")),
            &tecnico()
        )));
    }

    #[test]
    fn nome_cliente_vuoto_o_con_virgolette_accettato() {
        assert!(argomenti(&report(""), &tecnico()).is_ok());
        assert!(argomenti(&report(r#"Rossi "Bar" \ & C.\"#), &tecnico()).is_ok());
    }

    #[test]
    fn applica_con_elenco_in_file_non_passa_azioni() {
        let azioni: Vec<String> = (0..100)
            .map(|i| format!("pulizia-voce-numero-{i}"))
            .collect();
        let r = Richiesta::Applica {
            azioni,
            profilo: PathBuf::new(),
            misura_prima: None,
            elenco: Some(PathBuf::from(MISURA)),
        };
        let a = argomenti(&r, &tecnico()).unwrap();
        assert_eq!(valore_di(&a, "-AzioniFile").as_deref(), Some(MISURA));
        assert!(!a.iter().any(|x| x == "-Azioni"));
        // Cento azioni stanno comunque sotto il limite della riga per l'UAC.
        let riga = crate::esegui::riga_elevata(
            std::path::Path::new(r"C:\Program Files\VM ClearCheck\engine\clearcheck.ps1"),
            &a,
            "00000000-0000-0000-0000-000000000000",
        );
        assert!(riga.is_ok());
    }

    #[test]
    fn azione_con_virgola_rifiutata() {
        let r = Richiesta::Applica {
            azioni: s(&["a,b"]),
            profilo: PathBuf::new(),
            misura_prima: None,
            elenco: None,
        };
        assert!(non_valido(argomenti(&r, &tecnico())));
    }

    #[test]
    fn azioni_non_valide_rifiutate() {
        for id in [
            "",
            "-a",
            "A",
            "a b",
            "a\n",
            ".a",
            "a/b",
            r"a\b",
            &"a".repeat(129),
            "a\u{17f}",
            "\u{212a}a",
        ] {
            let r = Richiesta::Applica {
                azioni: s(&["ok", id]),
                profilo: PathBuf::new(),
                misura_prima: None,
                elenco: None,
            };
            assert!(non_valido(argomenti(&r, &cliente())), "{id:?}");
        }
        let r = Richiesta::Applica {
            azioni: s(&[&"a".repeat(128), "x.y_z-1"]),
            profilo: PathBuf::new(),
            misura_prima: None,
            elenco: None,
        };
        assert!(argomenti(&r, &cliente()).is_ok());
    }

    /// Il piu' lungo id che il motore puo' generare: `Get-CCAvvioId` (engine/modules/Startup.ps1) con
    /// origine `run-macchina` e `Run32` (o `cartella-comune`) piu' `ConvertTo-CCIdAscii` al massimo
    /// (60 caratteri, un trattino e 6 cifre esadecimali dell'impronta) = 89 caratteri.
    #[test]
    fn id_piu_lunghi_del_motore_accettati() {
        let nome = format!("{}-a1b2c3", "x".repeat(60));
        let ids = [
            format!("avvio-run-macchina-32-{nome}"),
            format!("avvio-cartella-comune-{nome}"),
            format!("avvio-servizio-terzi-{nome}"),
            format!("avvio-attivita-{nome}"),
            format!("app-desktop-hklm32-{nome}"),
            format!("app-store-{nome}"),
            format!("app-appx-{nome}"),
            "rete-proxy-utente-off".to_string(),
        ];
        assert_eq!(ids[0].len(), 89);
        let r = Richiesta::Applica {
            azioni: ids.to_vec(),
            profilo: PathBuf::new(),
            misura_prima: None,
            elenco: None,
        };
        assert!(argomenti(&r, &cliente()).is_ok());
        for v in &ids {
            let rip = Richiesta::Ripristina {
                sessione: SESSIONE.into(),
                voce: Some(v.clone()),
            };
            assert!(argomenti(&rip, &tecnico()).is_ok(), "{v}");
        }
    }

    #[test]
    fn nome_cliente_con_lineetta_iniziale_rifiutato() {
        // PowerShell tratta en dash, em dash e horizontal bar come il trattino dei parametri.
        for t in ["\u{2013}Tecnico", "\u{2014}Semplice", "\u{2015}x"] {
            assert!(non_valido(argomenti(&report(t), &tecnico())), "{t:?}");
            assert!(non_valido(argomenti(&report(t), &cliente())), "{t:?}");
        }
        // In mezzo al nome vanno bene.
        assert!(argomenti(&report("Bar \u{2013} Rossi"), &tecnico()).is_ok());
    }

    #[test]
    fn misura_prima_passata_come_percorso_completo() {
        let r = Richiesta::Applica {
            azioni: s(&["a"]),
            profilo: PathBuf::from(PROFILO),
            misura_prima: Some(PathBuf::from(MISURA)),
            elenco: None,
        };
        assert_eq!(
            argomenti(&r, &cliente()).unwrap(),
            s(&[
                "-Comando",
                "applica",
                "-Modalita",
                "cliente", "-Lingua", "it",
                "-Azioni",
                "a",
                "-Profilo",
                PROFILO,
                "-MisuraPrima",
                MISURA,
            ])
        );
        let senza = Richiesta::Applica {
            azioni: s(&["a"]),
            profilo: PathBuf::new(),
            misura_prima: None,
            elenco: None,
        };
        assert!(!argomenti(&senza, &cliente())
            .unwrap()
            .iter()
            .any(|x| x == "-MisuraPrima"));
    }

    #[test]
    fn misura_prima_relativa_o_vuota_rifiutata() {
        for p in ["", "misura.json", "-Azioni", r"..\m.json"] {
            let r = Richiesta::Applica {
                azioni: s(&["a"]),
                profilo: PathBuf::new(),
                misura_prima: Some(PathBuf::from(p)),
                elenco: None,
            };
            assert!(non_valido(argomenti(&r, &cliente())), "{p:?}");
        }
    }

    #[test]
    fn nessuna_azione_rifiutata() {
        let r = Richiesta::Applica {
            azioni: vec![],
            profilo: PathBuf::new(),
            misura_prima: None,
            elenco: None,
        };
        assert!(non_valido(argomenti(&r, &tecnico())));
    }

    #[test]
    fn voce_non_valida_rifiutata() {
        for voce in ["-Sessione", "a,b", "a\nb", ""] {
            let r = Richiesta::Ripristina {
                sessione: SESSIONE.into(),
                voce: Some(voce.into()),
            };
            assert!(non_valido(argomenti(&r, &tecnico())), "{voce:?}");
        }
    }

    #[test]
    fn sessione_non_valida_rifiutata() {
        for id in [
            "",
            "20261205-101500",
            "20261205-101500-Ab1",
            "20261205-101500-Ab123",
            "2026120-101500-Ab12",
            "20261205_101500-Ab12",
            "20261205-101500-Ab1-",
            "..\\..\\x",
            "20261205-101500-Ab12\n",
            "-20261205-101500-Ab1",
            "２0261205-101500-Ab12",
        ] {
            let rip = Richiesta::Ripristina {
                sessione: id.into(),
                voce: None,
            };
            assert!(non_valido(argomenti(&rip, &tecnico())), "{id:?}");
            let rep = Richiesta::Report {
                sessione: id.into(),
                cliente: String::new(),
            };
            assert!(non_valido(argomenti(&rep, &tecnico())), "{id:?}");
        }
    }

    #[test]
    fn richiede_admin_solo_per_i_comandi_elevati() {
        let admin = [
            Richiesta::Applica {
                azioni: s(&["a"]),
                profilo: PathBuf::new(),
                misura_prima: None,
                elenco: None,
            },
            Richiesta::Ripristina {
                sessione: SESSIONE.into(),
                voce: None,
            },
            report(""),
            report_diagnosi(""),
            Richiesta::ImportaLicenza {
                percorso: PathBuf::new(),
                livello: "tecnico".into(),
            },
            Richiesta::Salute,
            Richiesta::Migrazione { fase: None },
        ];
        for r in &admin {
            assert!(richiede_admin(r), "{r:?}");
        }
        let normali = [
            Richiesta::Versione,
            Richiesta::Domande,
            Richiesta::ProfiloAuto,
            Richiesta::Misura,
            Richiesta::Punteggio,
            Richiesta::Consigli,
            Richiesta::Avvio,
            Richiesta::Registro,
            Richiesta::Programmi,
            Richiesta::Pulizia,
            Richiesta::Sessioni,
            Richiesta::Rete { completa: true },
            Richiesta::Monitora {
                minuti: 5,
                intervallo: 30,
            },
            Richiesta::Piano {
                profilo: PathBuf::new(),
            },
        ];
        for r in &normali {
            assert!(!richiede_admin(r), "{r:?}");
        }
    }

    #[test]
    fn salute_e_migrazione_richiedono_admin() {
        assert!(richiede_admin(&Richiesta::Salute));
        assert!(richiede_admin(&Richiesta::Migrazione { fase: None }));
    }

    #[test]
    fn migrazione_con_fase_passa_fase() {
        let a = argomenti(
            &Richiesta::Migrazione {
                fase: Some("dopo".into()),
            },
            &cliente(),
        )
        .unwrap();
        let i = a.iter().position(|x| x == "-Fase").unwrap();
        assert_eq!(a[i + 1], "dopo");
        let senza = argomenti(&Richiesta::Migrazione { fase: None }, &cliente()).unwrap();
        assert!(!senza.contains(&"-Fase".to_string()));
    }

    #[test]
    fn migrazione_fase_non_valida_rifiutata() {
        for f in ["x", "", "Prima"] {
            let r = Richiesta::Migrazione {
                fase: Some(f.into()),
            };
            assert!(non_valido(argomenti(&r, &cliente())), "{f:?}");
        }
    }
}
