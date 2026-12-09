//! Il lavoro di un `applica` elevato: l'id (lo stesso GUID di `-Out`), l'avanzamento che il
//! motore scrive in `<dati>\uscite\<id>.avanzamento.json` e il "Ferma", che cancella il permesso
//! di proseguire `<dati>\uscite\<id>.continua`. L'app non segue mai un collegamento.

use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use crate::esegui::id_uscita_valido;
use crate::ErroreMotore;

/// A che punto e' l'applica, come lo scrive il motore.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Avanzamento {
    pub fase: String,
    pub indice: u32,
    pub totale: u32,
    pub titolo: String,
    pub tipo: String,
    /// Il nome del programma in disinstallazione (solo con `tipo` "disinstalla"): il
    /// titolo e' gia' tradotto, il nome no. Assente negli avanzamenti dei motori vecchi.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nome: Option<String>,
}

/// Il file di avanzamento piu' grande che si legge (quello del motore sta ben sotto).
const AVANZAMENTO_MAX: u64 = 4096;
/// Quante modifiche al massimo puo' avere un applica, per l'app.
const TOTALE_MAX: u32 = 1000;
/// Quanti caratteri al massimo ha il titolo (il motore lo taglia a 200).
const TITOLO_MAX: usize = 200;

/// Un id nuovo per un lavoro: un GUID v4 con i trattini, come lo vuole `-Out`.
pub fn nuovo_id_lavoro() -> String {
    uuid::Uuid::new_v4().hyphenated().to_string()
}

/// `<dati>/uscite/<id>.avanzamento.json`.
pub fn percorso_avanzamento(dati: &Path, id: &str) -> PathBuf {
    dati.join("uscite").join(format!("{id}.avanzamento.json"))
}

/// `<dati>/uscite/<id>.continua`.
pub fn percorso_consenso(dati: &Path, id: &str) -> PathBuf {
    dati.join("uscite").join(format!("{id}.continua"))
}

fn controlla_id(id: &str) -> Result<(), ErroreMotore> {
    if id_uscita_valido(id) {
        Ok(())
    } else {
        Err(ErroreMotore::ParametroNonValido(
            "id del lavoro non valido.".into(),
        ))
    }
}

/// Vero se i metadati (letti senza seguire collegamenti) sono di un collegamento o di un
/// reparse point di Windows (giunzione, collegamento simbolico, ...).
fn e_collegamento(m: &std::fs::Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x400;
        if m.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT != 0 {
            return true;
        }
    }
    m.file_type().is_symlink()
}

/// Un file normale e piccolo, se c'e'; altrimenti `None` (mancante, collegamento, cartella,
/// troppo grande, illeggibile).
fn metadati_di_file(p: &Path) -> Option<std::fs::Metadata> {
    let m = std::fs::symlink_metadata(p).ok()?;
    (!e_collegamento(&m) && m.is_file()).then_some(m)
}

/// Apre il file senza seguire un reparse point (Windows) e ricontrolla quello che si e' aperto.
fn apri_senza_collegamenti(p: &Path) -> Option<std::fs::File> {
    let mut opzioni = std::fs::OpenOptions::new();
    opzioni.read(true);
    #[cfg(windows)]
    {
        use std::os::windows::fs::OpenOptionsExt;
        const FILE_FLAG_OPEN_REPARSE_POINT: u32 = 0x0020_0000;
        opzioni.custom_flags(FILE_FLAG_OPEN_REPARSE_POINT);
    }
    let file = opzioni.open(p).ok()?;
    let m = file.metadata().ok()?;
    (!e_collegamento(&m) && m.is_file()).then_some(file)
}

/// Il contenuto del file, solo se e' un file normale di al massimo [`AVANZAMENTO_MAX`] byte.
fn leggi_piccolo(p: &Path) -> Option<Vec<u8>> {
    use std::io::Read;
    if metadati_di_file(p)?.len() > AVANZAMENTO_MAX {
        return None;
    }
    let file = apri_senza_collegamenti(p)?;
    let mut byte = Vec::new();
    file.take(AVANZAMENTO_MAX + 1).read_to_end(&mut byte).ok()?;
    (byte.len() as u64 <= AVANZAMENTO_MAX).then_some(byte)
}

/// `^[a-z][a-z-]{0,39}$`
fn tipo_valido(tipo: &str) -> bool {
    let b = tipo.as_bytes();
    (1..=40).contains(&b.len())
        && b[0].is_ascii_lowercase()
        && b.iter().all(|c| c.is_ascii_lowercase() || *c == b'-')
}

/// Le regole dell'avanzamento: altrimenti l'app lo ignora.
fn in_regola(a: &Avanzamento) -> bool {
    let fase = match a.fase.as_str() {
        "ripristino" => a.indice == 0,
        "modifica" => 1 <= a.indice && a.indice <= a.totale,
        _ => false,
    };
    fase && a.totale <= TOTALE_MAX
        && a.titolo.chars().count() <= TITOLO_MAX
        && (a.tipo.is_empty() || tipo_valido(&a.tipo))
        && a.nome
            .as_ref()
            .is_none_or(|n| n.chars().count() <= TITOLO_MAX)
}

/// Legge l'avanzamento del lavoro `id`. Un file mancante, a meta', troppo grande, che non e' un
/// file normale o con valori fuori regola da' `Ok(None)`: l'app tiene l'ultimo testo buono.
pub fn leggi_avanzamento(dati: &Path, id: &str) -> Result<Option<Avanzamento>, ErroreMotore> {
    controlla_id(id)?;
    let Some(byte) = leggi_piccolo(&percorso_avanzamento(dati, id)) else {
        return Ok(None);
    };
    let testo = byte.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(&byte);
    Ok(serde_json::from_slice::<Avanzamento>(testo)
        .ok()
        .filter(in_regola))
}

/// "Ferma": cancella il file `.continua` del lavoro `id`, cosi' il motore si ferma dopo la modifica
/// in corso. `Ok(false)` se il file non c'e' (il motore non l'ha ancora creato o ha gia' finito).
/// Un collegamento o una cartella si rifiutano senza cancellare niente.
pub fn ferma_lavoro(dati: &Path, id: &str) -> Result<bool, ErroreMotore> {
    controlla_id(id)?;
    let p = percorso_consenso(dati, id);
    let m = match std::fs::symlink_metadata(&p) {
        Ok(m) => m,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(false),
        Err(e) => return Err(ErroreMotore::Io(format!("{}: {e}", p.display()))),
    };
    if e_collegamento(&m) || !m.is_file() {
        return Err(ErroreMotore::ParametroNonValido(
            "il segnale di stop non e' un file normale.".into(),
        ));
    }
    match std::fs::remove_file(&p) {
        Ok(()) => Ok(true),
        // Il motore ha appena finito e ha tolto il file da solo.
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(false),
        Err(e) => Err(ErroreMotore::Io(format!("{}: {e}", p.display()))),
    }
}

#[cfg(test)]
mod test {
    use super::*;

    const ID: &str = "0f8fad5b-d9cb-469f-a165-70867728950e";

    /// Una cartella dati finta con `uscite` gia' creata.
    fn dati() -> tempfile::TempDir {
        let d = tempfile::tempdir().unwrap();
        std::fs::create_dir(d.path().join("uscite")).unwrap();
        d
    }

    fn scrivi_avanzamento(d: &Path, contenuto: &[u8]) {
        std::fs::write(percorso_avanzamento(d, ID), contenuto).unwrap();
    }

    #[test]
    fn nuovo_id_lavoro_valido_e_diverso() {
        let (a, b) = (nuovo_id_lavoro(), nuovo_id_lavoro());
        assert!(id_uscita_valido(&a), "{a}");
        assert!(id_uscita_valido(&b), "{b}");
        assert_ne!(a, b);
    }

    #[test]
    fn percorsi_del_lavoro() {
        let d = Path::new("dati");
        assert_eq!(
            percorso_avanzamento(d, ID),
            d.join("uscite").join(format!("{ID}.avanzamento.json"))
        );
        assert_eq!(
            percorso_consenso(d, ID),
            d.join("uscite").join(format!("{ID}.continua"))
        );
    }

    #[test]
    fn avanzamento_letto() {
        let d = dati();
        scrivi_avanzamento(
            d.path(),
            br#"{"fase":"modifica","indice":3,"totale":8,"titolo":"Disinstalla Foo","tipo":"disinstalla"}"#,
        );
        assert_eq!(
            leggi_avanzamento(d.path(), ID).unwrap(),
            Some(Avanzamento {
                fase: "modifica".into(),
                indice: 3,
                totale: 8,
                titolo: "Disinstalla Foo".into(),
                tipo: "disinstalla".into(),
                // Un motore vecchio non scrive il nome: resta None.
                nome: None,
            })
        );
    }

    #[test]
    fn avanzamento_con_nome_letto_e_serializzato() {
        let d = dati();
        scrivi_avanzamento(
            d.path(),
            br#"{"fase":"modifica","indice":3,"totale":8,"titolo":"Disinstalla Foo","tipo":"disinstalla","nome":"Foo"}"#,
        );
        let a = leggi_avanzamento(d.path(), ID).unwrap().unwrap();
        assert_eq!(a.nome.as_deref(), Some("Foo"));
        // Verso l'interfaccia il nome viaggia; senza nome il campo non c'e' proprio.
        assert_eq!(serde_json::to_value(&a).unwrap()["nome"], "Foo");
        let senza = Avanzamento {
            nome: None,
            ..a
        };
        assert!(serde_json::to_value(&senza).unwrap().get("nome").is_none());
    }

    #[test]
    fn avanzamento_con_bom_letto() {
        let d = dati();
        let mut b = vec![0xEF, 0xBB, 0xBF];
        b.extend_from_slice(
            br#"{"fase":"ripristino","indice":0,"totale":5,"titolo":"","tipo":""}"#,
        );
        scrivi_avanzamento(d.path(), &b);
        let a = leggi_avanzamento(d.path(), ID).unwrap().unwrap();
        assert_eq!(a.fase, "ripristino");
        assert_eq!((a.indice, a.totale), (0, 5));
    }

    #[test]
    fn avanzamento_mancante_e_none() {
        let d = dati();
        assert_eq!(leggi_avanzamento(d.path(), ID), Ok(None));
        // Anche senza la cartella uscite.
        let vuota = tempfile::tempdir().unwrap();
        assert_eq!(leggi_avanzamento(vuota.path(), ID), Ok(None));
    }

    #[test]
    fn avanzamento_a_meta_e_none() {
        let d = dati();
        scrivi_avanzamento(d.path(), br#"{"fase":"#);
        assert_eq!(leggi_avanzamento(d.path(), ID), Ok(None));
        scrivi_avanzamento(d.path(), b"");
        assert_eq!(leggi_avanzamento(d.path(), ID), Ok(None));
    }

    #[test]
    fn avanzamento_troppo_grande_e_none() {
        let d = dati();
        // JSON valido e in regola, ma oltre i 4096 byte.
        let spazi = " ".repeat(4100);
        let testo =
            format!(r#"{{"fase":"modifica","indice":1,"totale":2,"titolo":"A","tipo":""}}{spazi}"#);
        scrivi_avanzamento(d.path(), testo.as_bytes());
        assert_eq!(leggi_avanzamento(d.path(), ID), Ok(None));
    }

    #[test]
    fn avanzamento_fuori_regola_e_none() {
        let d = dati();
        let lungo = "x".repeat(201);
        let casi = [
            r#"{"fase":"modifica","indice":0,"totale":8,"titolo":"A","tipo":""}"#.to_string(),
            r#"{"fase":"modifica","indice":9,"totale":8,"titolo":"A","tipo":""}"#.to_string(),
            r#"{"fase":"boh","indice":1,"totale":8,"titolo":"A","tipo":""}"#.to_string(),
            r#"{"fase":"ripristino","indice":1,"totale":8,"titolo":"","tipo":""}"#.to_string(),
            r#"{"fase":"modifica","indice":1,"totale":1001,"titolo":"A","tipo":""}"#.to_string(),
            r#"{"fase":"modifica","indice":-1,"totale":8,"titolo":"A","tipo":""}"#.to_string(),
            r#"{"fase":"modifica","indice":1,"totale":8,"titolo":"A","tipo":"../x"}"#.to_string(),
            r#"{"fase":"modifica","indice":1,"totale":8,"titolo":"A","tipo":"Disinstalla"}"#
                .to_string(),
            format!(r#"{{"fase":"modifica","indice":1,"totale":8,"titolo":"{lungo}","tipo":""}}"#),
            format!(
                r#"{{"fase":"modifica","indice":1,"totale":8,"titolo":"A","tipo":"disinstalla","nome":"{lungo}"}}"#
            ),
            r#"{"fase":"modifica","indice":1,"totale":8,"titolo":"A"}"#.to_string(),
            r#"[1,2,3]"#.to_string(),
        ];
        for caso in casi {
            scrivi_avanzamento(d.path(), caso.as_bytes());
            assert_eq!(leggi_avanzamento(d.path(), ID), Ok(None), "{caso}");
        }
        // Al limite: 200 caratteri, 1000 modifiche, tipo di 40 caratteri.
        let giusto = "x".repeat(200);
        let tipo = format!("a{}", "-".repeat(39));
        let ok = format!(
            r#"{{"fase":"modifica","indice":1000,"totale":1000,"titolo":"{giusto}","tipo":"{tipo}"}}"#
        );
        scrivi_avanzamento(d.path(), ok.as_bytes());
        assert!(leggi_avanzamento(d.path(), ID).unwrap().is_some());
        let tipo_lungo = format!("a{}", "-".repeat(40));
        let no = format!(
            r#"{{"fase":"modifica","indice":1,"totale":1,"titolo":"A","tipo":"{tipo_lungo}"}}"#
        );
        scrivi_avanzamento(d.path(), no.as_bytes());
        assert_eq!(leggi_avanzamento(d.path(), ID), Ok(None));
    }

    #[test]
    fn avanzamento_id_non_valido_errore() {
        let d = dati();
        for id in ["", "..\\x", "../x", "0f8fad5b-d9cb-469f-a165-70867728950"] {
            assert!(
                matches!(
                    leggi_avanzamento(d.path(), id),
                    Err(ErroreMotore::ParametroNonValido(_))
                ),
                "{id:?}"
            );
        }
    }

    #[cfg(unix)]
    #[test]
    fn avanzamento_collegamento_e_none() {
        let d = dati();
        let vero = d.path().join("vero.json");
        std::fs::write(
            &vero,
            br#"{"fase":"modifica","indice":1,"totale":2,"titolo":"A","tipo":""}"#,
        )
        .unwrap();
        std::os::unix::fs::symlink(&vero, percorso_avanzamento(d.path(), ID)).unwrap();
        assert_eq!(leggi_avanzamento(d.path(), ID), Ok(None));
    }

    #[test]
    fn avanzamento_cartella_e_none() {
        let d = dati();
        std::fs::create_dir(percorso_avanzamento(d.path(), ID)).unwrap();
        assert_eq!(leggi_avanzamento(d.path(), ID), Ok(None));
    }

    #[test]
    fn ferma_toglie_il_file_continua() {
        let d = dati();
        let p = percorso_consenso(d.path(), ID);
        std::fs::write(&p, b"").unwrap();
        assert_eq!(ferma_lavoro(d.path(), ID), Ok(true));
        assert!(!p.exists());
        // Una seconda volta non c'e' piu' niente da togliere.
        assert_eq!(ferma_lavoro(d.path(), ID), Ok(false));
    }

    #[test]
    fn ferma_senza_file_e_false() {
        let d = dati();
        assert_eq!(ferma_lavoro(d.path(), ID), Ok(false));
        let vuota = tempfile::tempdir().unwrap();
        assert_eq!(ferma_lavoro(vuota.path(), ID), Ok(false));
    }

    #[test]
    fn ferma_id_non_valido_errore() {
        let d = dati();
        assert!(matches!(
            ferma_lavoro(d.path(), "../x"),
            Err(ErroreMotore::ParametroNonValido(_))
        ));
    }

    #[cfg(unix)]
    #[test]
    fn ferma_collegamento_rifiutato() {
        let d = dati();
        let vero = d.path().join("vero.txt");
        std::fs::write(&vero, b"tienimi").unwrap();
        let p = percorso_consenso(d.path(), ID);
        std::os::unix::fs::symlink(&vero, &p).unwrap();
        assert_eq!(
            ferma_lavoro(d.path(), ID),
            Err(ErroreMotore::ParametroNonValido(
                "il segnale di stop non e' un file normale.".into()
            ))
        );
        assert!(vero.exists());
        assert!(
            p.symlink_metadata().is_ok(),
            "il collegamento non va toccato"
        );
    }

    #[test]
    fn ferma_cartella_rifiutata() {
        let d = dati();
        let p = percorso_consenso(d.path(), ID);
        std::fs::create_dir(&p).unwrap();
        assert_eq!(
            ferma_lavoro(d.path(), ID),
            Err(ErroreMotore::ParametroNonValido(
                "il segnale di stop non e' un file normale.".into()
            ))
        );
        assert!(p.is_dir());
    }
}
