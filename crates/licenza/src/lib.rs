//! Licenza tecnico di VM ClearCheck: formato firmato Ed25519, verifica offline e ricerca.

use std::fmt;
use std::io::Read;
use std::path::{Path, PathBuf};

use base64::{engine::general_purpose::STANDARD, Engine};
use ed25519_dalek::{Signature, Signer, SigningKey, VerifyingKey};
use serde::{Deserialize, Serialize};
use time::Date;

pub const DIMENSIONE_MAX: u64 = 16384;

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
pub struct DatiLicenza {
    pub nome: String,
    pub id: String,
    /// AAAA-MM-GG
    pub emessa: String,
    /// AAAA-MM-GG; null = nessuna scadenza (licenze una tantum, es. bundle Casa)
    #[serde(default)]
    pub scadenza: Option<String>,
    pub permessi: Vec<String>,
}

#[derive(Serialize, Deserialize)]
pub struct FileLicenza {
    pub formato: u32,
    /// base64(JSON di DatiLicenza)
    pub licenza: String,
    /// base64(firma Ed25519 dei byte decodificati di `licenza`)
    pub firma: String,
}

#[derive(Debug, Clone, PartialEq)]
pub enum ErroreLicenza {
    Formato(String),
    Firma,
    Scaduta(String),
    NonAncoraValida(String),
    ChiaveMancante,
    TroppoGrande,
}

impl fmt::Display for ErroreLicenza {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ErroreLicenza::Formato(d) => write!(f, "File di licenza non valido: {d}."),
            ErroreLicenza::Firma => write!(f, "Firma della licenza non valida."),
            ErroreLicenza::Scaduta(d) => write!(f, "Licenza scaduta il {}.", data_italiana(d)),
            ErroreLicenza::NonAncoraValida(d) => {
                write!(
                    f,
                    "Licenza non ancora valida: valida dal {}.",
                    data_italiana(d)
                )
            }
            ErroreLicenza::ChiaveMancante => write!(
                f,
                "Questa versione non contiene la chiave pubblica per verificare le licenze."
            ),
            ErroreLicenza::TroppoGrande => write!(f, "File di licenza troppo grande."),
        }
    }
}

impl std::error::Error for ErroreLicenza {}

impl ErroreLicenza {
    /// Il codice stabile dell'errore: l'interfaccia compone il testo nella sua lingua
    /// da codice, data e dettaglio, senza confrontare il testo italiano.
    pub fn codice(&self) -> &'static str {
        match self {
            ErroreLicenza::Formato(_) => "formato",
            ErroreLicenza::Firma => "firma",
            ErroreLicenza::Scaduta(_) => "scaduta",
            ErroreLicenza::NonAncoraValida(_) => "non_ancora_valida",
            ErroreLicenza::ChiaveMancante => "chiave_mancante",
            ErroreLicenza::TroppoGrande => "troppo_grande",
        }
    }

    /// La data ISO (`AAAA-MM-GG`) dell'errore, per `scaduta` e `non_ancora_valida`.
    pub fn data(&self) -> Option<&str> {
        match self {
            ErroreLicenza::Scaduta(d) | ErroreLicenza::NonAncoraValida(d) => Some(d),
            _ => None,
        }
    }

    /// Il dettaglio dell'errore di formato (testo tecnico, non tradotto).
    pub fn dettaglio(&self) -> Option<&str> {
        match self {
            ErroreLicenza::Formato(d) => Some(d),
            _ => None,
        }
    }

    /// L'errore come motivo per l'interfaccia.
    pub fn motivo(&self) -> MotivoLicenza {
        MotivoLicenza {
            codice: self.codice().to_string(),
            data: self.data().map(str::to_string),
            dettaglio: self.dettaglio().map(str::to_string),
        }
    }
}

/// Perche' una licenza non e' attiva, in codici: l'interfaccia lo traduce.
/// Serializzato come oggetto `{codice, data, dettaglio}` (`data` e `dettaglio`
/// possono essere null).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MotivoLicenza {
    pub codice: String,
    /// Data ISO `AAAA-MM-GG`, quando il motivo ne ha una (scadenza, inizio validita').
    pub data: Option<String>,
    /// Dettaglio tecnico, per il solo codice `formato`.
    pub dettaglio: Option<String>,
}

impl MotivoLicenza {
    /// Nessuna licenza trovata: non e' un problema, l'interfaccia non lo segnala.
    pub fn nessuna() -> Self {
        MotivoLicenza {
            codice: "nessuna".to_string(),
            data: None,
            dettaglio: None,
        }
    }
}

pub struct EsitoRicerca {
    pub licenza: Option<(DatiLicenza, PathBuf)>,
    pub motivo: Option<MotivoLicenza>,
}

const CHIAVE_PUBBLICA_B64: &str = include_str!("../chiave-pubblica.txt");

const FORMATO_DATA: &[time::format_description::BorrowedFormatItem<'static>] =
    time::macros::format_description!("[year]-[month]-[day]");

/// `AAAA-MM-GG` diventa `GG/MM/AAAA`; un testo diverso resta com'e'.
pub fn data_italiana(iso: &str) -> String {
    let b = iso.as_bytes();
    let cifre = |r: std::ops::Range<usize>| b[r].iter().all(u8::is_ascii_digit);
    if b.len() == 10 && b[4] == b'-' && b[7] == b'-' && cifre(0..4) && cifre(5..7) && cifre(8..10) {
        format!("{}/{}/{}", &iso[8..10], &iso[5..7], &iso[0..4])
    } else {
        iso.to_string()
    }
}

/// Chiave pubblica compilata nell'app; `None` se il file e' vuoto o non valido.
pub fn chiave_pubblica_incorporata() -> Option<[u8; 32]> {
    decodifica_chiave(CHIAVE_PUBBLICA_B64)
}

/// La chiave pubblica dal testo base64 di `chiave-pubblica.txt`; `None` se vuoto o non valido.
pub fn decodifica_chiave(testo: &str) -> Option<[u8; 32]> {
    let testo = testo.trim();
    if testo.is_empty() {
        return None;
    }
    let byte = STANDARD.decode(testo).ok()?;
    let chiave: [u8; 32] = byte.try_into().ok()?;
    VerifyingKey::from_bytes(&chiave).ok()?;
    Some(chiave)
}

/// Emette il testo del file `.lic` firmando i byte del payload JSON.
pub fn emetti(chiave_privata: &[u8; 32], dati: &DatiLicenza) -> String {
    let payload = serde_json::to_vec(dati).expect("DatiLicenza e' sempre serializzabile");
    let firma = SigningKey::from_bytes(chiave_privata).sign(&payload);
    let file = FileLicenza {
        formato: 1,
        licenza: STANDARD.encode(&payload),
        firma: STANDARD.encode(firma.to_bytes()),
    };
    serde_json::to_string_pretty(&file).expect("FileLicenza e' sempre serializzabile")
}

fn leggi_data(testo: &str, campo: &str) -> Result<Date, ErroreLicenza> {
    Date::parse(testo, FORMATO_DATA).map_err(|_| {
        ErroreLicenza::Formato(format!("data di {campo} non valida (atteso AAAA-MM-GG)"))
    })
}

/// Verifica firma e date. `oggi` e' il giorno corrente; la licenza vale per tutto il giorno di scadenza.
pub fn verifica(
    testo: &[u8],
    chiave: Option<&[u8; 32]>,
    oggi: Date,
) -> Result<DatiLicenza, ErroreLicenza> {
    if testo.len() as u64 > DIMENSIONE_MAX {
        return Err(ErroreLicenza::TroppoGrande);
    }
    let chiave = chiave.ok_or(ErroreLicenza::ChiaveMancante)?;
    let file: FileLicenza = serde_json::from_slice(testo)
        .map_err(|_| ErroreLicenza::Formato("il file non e' una licenza".into()))?;
    if file.formato != 1 {
        return Err(ErroreLicenza::Formato(format!(
            "versione del formato non supportata ({})",
            file.formato
        )));
    }
    let payload = STANDARD
        .decode(&file.licenza)
        .map_err(|_| ErroreLicenza::Formato("contenuto illeggibile".into()))?;
    let firma = STANDARD
        .decode(&file.firma)
        .ok()
        .and_then(|b| Signature::from_slice(&b).ok())
        .ok_or_else(|| ErroreLicenza::Formato("firma illeggibile".into()))?;
    let verificatore = VerifyingKey::from_bytes(chiave).map_err(|_| ErroreLicenza::Firma)?;
    verificatore
        .verify_strict(&payload, &firma)
        .map_err(|_| ErroreLicenza::Firma)?;
    let dati: DatiLicenza = serde_json::from_slice(&payload)
        .map_err(|_| ErroreLicenza::Formato("dati della licenza non validi".into()))?;
    let emessa = leggi_data(&dati.emessa, "emissione")?;
    if let Some(scadenza_testo) = &dati.scadenza {
        let scadenza = leggi_data(scadenza_testo, "scadenza")?;
        if scadenza < oggi {
            return Err(ErroreLicenza::Scaduta(scadenza_testo.clone()));
        }
    }
    // un giorno di tolleranza per i fusi orari
    if emessa > oggi.saturating_add(time::Duration::days(1)) {
        return Err(ErroreLicenza::NonAncoraValida(dati.emessa));
    }
    // I permessi decidono il livello: un valore sconosciuto (per esempio un refuso
    // in emissione) non deve dare il livello massimo, la licenza non e' valida.
    // Anche l'elenco vuoto non e' valido: nessuna licenza reale e' mai stata
    // emessa senza livello, e un elenco vuoto non dichiara nessun livello.
    if dati.permessi.is_empty() {
        return Err(ErroreLicenza::Formato(
            "permessi mancanti: la licenza non dichiara il livello".into(),
        ));
    }
    for p in &dati.permessi {
        if p != "casa" && p != "tecnico" {
            return Err(ErroreLicenza::Formato(format!(
                "permesso non riconosciuto ({p})"
            )));
        }
    }
    Ok(dati)
}

fn leggi_limitato(percorso: &Path) -> Result<Vec<u8>, ErroreLicenza> {
    let errore = |e: std::io::Error| ErroreLicenza::Formato(format!("file non leggibile ({e})"));
    let mut file = std::fs::File::open(percorso).map_err(errore)?;
    if file.metadata().map_err(errore)?.len() > DIMENSIONE_MAX {
        return Err(ErroreLicenza::TroppoGrande);
    }
    let mut buffer = Vec::new();
    file.by_ref()
        .take(DIMENSIONE_MAX + 1)
        .read_to_end(&mut buffer)
        .map_err(errore)?;
    Ok(buffer)
}

/// Legge (al massimo [`DIMENSIONE_MAX`] byte) e verifica un file di licenza.
pub fn verifica_file(
    percorso: &Path,
    chiave: Option<&[u8; 32]>,
    oggi: Date,
) -> Result<DatiLicenza, ErroreLicenza> {
    leggi_limitato(percorso).and_then(|b| verifica(&b, chiave, oggi))
}

/// Livello di una licenza: Tecnico include tutto cio' che offre Casa.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Livello {
    Casa,
    Tecnico,
}

impl Livello {
    pub fn testo(self) -> &'static str {
        match self {
            Livello::Casa => "casa",
            Livello::Tecnico => "tecnico",
        }
    }

    pub fn nome_file(self) -> &'static str {
        match self {
            Livello::Casa => "casa.lic",
            Livello::Tecnico => "tecnico.lic",
        }
    }
}

/// Livello dai soli `permessi`: "tecnico" e' Tecnico, "casa" senza "tecnico" e'
/// Casa. Permessi vuoti o sconosciuti rendono la licenza non valida in
/// `verifica`; qui, per dati non verificati, non concedono mai piu' di Casa.
pub fn livello_di(d: &DatiLicenza) -> Livello {
    let ha = |p: &str| d.permessi.iter().any(|x| x == p);
    if ha("tecnico") {
        Livello::Tecnico
    } else {
        Livello::Casa
    }
}

/// Cerca `tecnico.lic` e `casa.lic` accanto all'eseguibile e in
/// `<cartella_dati>/licenze` e restituisce la licenza valida di livello piu' alto
/// (a parita', la prima trovata; il livello viene dai permessi, non dal nome del file).
/// Senza licenze valide, il motivo e' quello del primo errore incontrato. Con una
/// Casa valida e una Tecnico non valida, il motivo spiega il ripiego su Casa.
pub fn cerca(
    cartella_exe: &Path,
    cartella_dati: &Path,
    chiave: Option<&[u8; 32]>,
    oggi: Date,
) -> EsitoRicerca {
    let candidati = [
        cartella_exe.join(Livello::Tecnico.nome_file()),
        cartella_dati
            .join("licenze")
            .join(Livello::Tecnico.nome_file()),
        cartella_exe.join(Livello::Casa.nome_file()),
        cartella_dati
            .join("licenze")
            .join(Livello::Casa.nome_file()),
    ];
    let mut migliore: Option<(DatiLicenza, PathBuf)> = None;
    let mut primo_errore: Option<ErroreLicenza> = None;
    let mut errore_tecnico: Option<ErroreLicenza> = None;
    for (i, percorso) in candidati.into_iter().enumerate() {
        if !percorso.is_file() {
            continue;
        }
        match verifica_file(&percorso, chiave, oggi) {
            Ok(dati) => {
                let meglio = migliore
                    .as_ref()
                    .is_none_or(|(m, _)| livello_di(&dati) > livello_di(m));
                if meglio {
                    migliore = Some((dati, percorso));
                }
            }
            Err(e) => {
                // I primi due candidati sono i file tecnico.lic.
                if i < 2 && errore_tecnico.is_none() {
                    errore_tecnico = Some(e.clone());
                }
                primo_errore.get_or_insert(e);
            }
        }
    }
    if let Some((dati, _)) = &migliore {
        // Ripiego su Casa con una Tecnico non valida: si dice perche' le funzioni
        // Tecnico sono bloccate, invece di farlo in silenzio.
        let motivo = match (livello_di(dati), &errore_tecnico) {
            (Livello::Casa, Some(ErroreLicenza::Scaduta(d))) => Some(MotivoLicenza {
                codice: "tecnico_scaduta_casa_attiva".to_string(),
                data: Some(d.clone()),
                dettaglio: None,
            }),
            (Livello::Casa, Some(_)) => Some(MotivoLicenza {
                codice: "tecnico_non_valida_casa_attiva".to_string(),
                data: None,
                dettaglio: None,
            }),
            _ => None,
        };
        return EsitoRicerca {
            licenza: migliore,
            motivo,
        };
    }
    EsitoRicerca {
        licenza: None,
        motivo: Some(match primo_errore {
            Some(e) => e.motivo(),
            None => MotivoLicenza::nessuna(),
        }),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use base64::{engine::general_purpose::STANDARD, Engine};
    use ed25519_dalek::SigningKey;
    use time::macros::date;

    const SEME: [u8; 32] = [7u8; 32];

    fn pubblica(seme: &[u8; 32]) -> [u8; 32] {
        SigningKey::from_bytes(seme).verifying_key().to_bytes()
    }

    fn dati(emessa: &str, scadenza: &str) -> DatiLicenza {
        DatiLicenza {
            nome: "Mario Rossi".into(),
            id: "VM-0001".into(),
            emessa: emessa.into(),
            scadenza: Some(scadenza.into()),
            permessi: vec!["tecnico".into()],
        }
    }

    #[test]
    fn scadenza_null_significa_senza_scadenza() {
        // Bundle Casa: scadenza null nel payload firmato, la licenza non scade.
        let mut d = dati("2026-12-08", "2099-12-31");
        d.scadenza = None;
        let testo = emetti(&SEME, &d);
        let out = verifica(testo.as_bytes(), Some(&pubblica(&SEME)), date!(2040 - 01 - 01)).unwrap();
        assert_eq!(out.scadenza, None);
    }

    fn lic(emessa: &str, scadenza: &str) -> String {
        emetti(&SEME, &dati(emessa, scadenza))
    }

    const OGGI: Date = date!(2026 - 12 - 05);

    #[test]
    fn valida_restituisce_i_dati() {
        let k = pubblica(&SEME);
        let r = verifica(lic("2026-01-01", "2027-01-01").as_bytes(), Some(&k), OGGI);
        assert_eq!(r, Ok(dati("2026-01-01", "2027-01-01")));
    }

    #[test]
    fn payload_alterato_firma_non_valida() {
        let k = pubblica(&SEME);
        let mut f: FileLicenza = serde_json::from_str(&lic("2026-01-01", "2027-01-01")).unwrap();
        let mut c: Vec<char> = f.licenza.chars().collect();
        c[10] = if c[10] == 'A' { 'B' } else { 'A' };
        f.licenza = c.into_iter().collect();
        let testo = serde_json::to_string(&f).unwrap();
        let r = verifica(testo.as_bytes(), Some(&k), OGGI);
        assert!(matches!(
            r,
            Err(ErroreLicenza::Firma) | Err(ErroreLicenza::Formato(_))
        ));
    }

    #[test]
    fn chiave_sbagliata_firma_non_valida() {
        let k = pubblica(&[8u8; 32]);
        let r = verifica(lic("2026-01-01", "2027-01-01").as_bytes(), Some(&k), OGGI);
        assert_eq!(r, Err(ErroreLicenza::Firma));
    }

    #[test]
    fn scaduta_ieri() {
        let k = pubblica(&SEME);
        let r = verifica(lic("2025-01-01", "2026-12-04").as_bytes(), Some(&k), OGGI);
        assert_eq!(r, Err(ErroreLicenza::Scaduta("2026-12-04".into())));
        assert_eq!(r.unwrap_err().to_string(), "Licenza scaduta il 04/12/2026.");
    }

    #[test]
    fn scade_oggi_e_valida() {
        let k = pubblica(&SEME);
        assert!(verifica(lic("2025-01-01", "2026-12-05").as_bytes(), Some(&k), OGGI).is_ok());
    }

    #[test]
    fn emessa_dopodomani_non_ancora_valida() {
        let k = pubblica(&SEME);
        let r = verifica(lic("2026-12-07", "2027-12-07").as_bytes(), Some(&k), OGGI);
        assert_eq!(r, Err(ErroreLicenza::NonAncoraValida("2026-12-07".into())));
        assert_eq!(
            r.unwrap_err().to_string(),
            "Licenza non ancora valida: valida dal 07/12/2026."
        );
        // domani e' ancora accettata (tolleranza di un giorno per i fusi orari)
        assert!(verifica(lic("2026-12-06", "2027-12-07").as_bytes(), Some(&k), OGGI).is_ok());
    }

    #[test]
    fn base64_rotto_formato() {
        let k = pubblica(&SEME);
        let testo = r#"{"formato":1,"licenza":"!!!non base64","firma":"AAAA"}"#;
        let r = verifica(testo.as_bytes(), Some(&k), OGGI);
        assert!(matches!(r, Err(ErroreLicenza::Formato(_))));
        let r = verifica(b"non json", Some(&k), OGGI);
        assert!(matches!(r, Err(ErroreLicenza::Formato(_))));
    }

    #[test]
    fn data_non_valida_formato() {
        let k = pubblica(&SEME);
        let r = verifica(lic("2026-01-01", "domani").as_bytes(), Some(&k), OGGI);
        assert!(matches!(r, Err(ErroreLicenza::Formato(_))));
    }

    #[test]
    fn formato_2_rifiutato() {
        let k = pubblica(&SEME);
        let mut f: FileLicenza = serde_json::from_str(&lic("2026-01-01", "2027-01-01")).unwrap();
        f.formato = 2;
        let testo = serde_json::to_string(&f).unwrap();
        let r = verifica(testo.as_bytes(), Some(&k), OGGI);
        assert!(matches!(r, Err(ErroreLicenza::Formato(_))));
    }

    #[test]
    fn chiave_mancante() {
        let r = verifica(lic("2026-01-01", "2027-01-01").as_bytes(), None, OGGI);
        assert_eq!(r, Err(ErroreLicenza::ChiaveMancante));
        assert!(ErroreLicenza::ChiaveMancante
            .to_string()
            .contains("chiave pubblica"));
    }

    #[test]
    fn troppo_grande_in_verifica() {
        let k = pubblica(&SEME);
        let grande = vec![b' '; DIMENSIONE_MAX as usize + 1];
        assert_eq!(
            verifica(&grande, Some(&k), OGGI),
            Err(ErroreLicenza::TroppoGrande)
        );
    }

    #[test]
    fn firma_sui_byte_decodificati() {
        // la firma copre i byte del payload cosi' come sono, senza canonicalizzazione
        let f: FileLicenza = serde_json::from_str(&lic("2026-01-01", "2027-01-01")).unwrap();
        assert_eq!(f.formato, 1);
        assert!(STANDARD.decode(&f.licenza).is_ok());
        assert_eq!(STANDARD.decode(&f.firma).unwrap().len(), 64);
    }

    #[test]
    fn decodifica_chiave_vuota_o_non_valida_e_none() {
        // Nessuna verifica sul contenuto di chiave-pubblica.txt: vale sia vuoto sia con la chiave vera.
        for testo in [
            "",
            "  \n",
            "non base64!",
            "QUFBQQ==",
            &STANDARD.encode([0u8; 31]),
        ] {
            assert_eq!(decodifica_chiave(testo), None, "{testo:?}");
        }
    }

    #[test]
    fn decodifica_chiave_valida_anche_con_spazi_e_a_capo() {
        let k = pubblica(&SEME);
        let testo = format!("  {}\r\n", STANDARD.encode(k));
        assert_eq!(decodifica_chiave(&testo), Some(k));
    }

    #[test]
    fn data_italiana_da_iso() {
        assert_eq!(data_italiana("2026-12-04"), "04/12/2026");
        // Un testo che non e' una data AAAA-MM-GG resta com'e'.
        assert_eq!(data_italiana("domani"), "domani");
        assert_eq!(data_italiana("2026-1-4"), "2026-1-4");
    }

    fn scrivi(percorso: &Path, testo: &str) {
        std::fs::create_dir_all(percorso.parent().unwrap()).unwrap();
        std::fs::write(percorso, testo).unwrap();
    }

    #[test]
    fn cerca_preferisce_accanto_all_exe() {
        let k = pubblica(&SEME);
        let exe = tempfile::tempdir().unwrap();
        let dat = tempfile::tempdir().unwrap();
        let mut a = dati("2026-01-01", "2027-01-01");
        a.nome = "Accanto".into();
        scrivi(&exe.path().join("tecnico.lic"), &emetti(&SEME, &a));
        scrivi(
            &dat.path().join("licenze").join("tecnico.lic"),
            &lic("2026-01-01", "2027-01-01"),
        );
        let e = cerca(exe.path(), dat.path(), Some(&k), OGGI);
        let (d, p) = e.licenza.unwrap();
        assert_eq!(d.nome, "Accanto");
        assert_eq!(p, exe.path().join("tecnico.lic"));
        assert_eq!(e.motivo, None);
    }

    #[test]
    fn cerca_salta_la_scaduta_e_usa_l_importata() {
        let k = pubblica(&SEME);
        let exe = tempfile::tempdir().unwrap();
        let dat = tempfile::tempdir().unwrap();
        scrivi(
            &exe.path().join("tecnico.lic"),
            &lic("2024-01-01", "2025-01-01"),
        );
        let imp = dat.path().join("licenze").join("tecnico.lic");
        scrivi(&imp, &lic("2026-01-01", "2027-01-01"));
        let e = cerca(exe.path(), dat.path(), Some(&k), OGGI);
        assert_eq!(e.licenza.unwrap().1, imp);
    }

    #[test]
    fn cerca_motivo_del_primo_errore() {
        let k = pubblica(&SEME);
        let exe = tempfile::tempdir().unwrap();
        let dat = tempfile::tempdir().unwrap();
        scrivi(
            &exe.path().join("tecnico.lic"),
            &lic("2024-01-01", "2025-01-01"),
        );
        let e = cerca(exe.path(), dat.path(), Some(&k), OGGI);
        assert!(e.licenza.is_none());
        assert_eq!(
            e.motivo,
            Some(MotivoLicenza {
                codice: "scaduta".into(),
                data: Some("2025-01-01".into()),
                dettaglio: None,
            })
        );
    }

    #[test]
    fn cerca_file_troppo_grande() {
        let k = pubblica(&SEME);
        let exe = tempfile::tempdir().unwrap();
        let dat = tempfile::tempdir().unwrap();
        std::fs::write(exe.path().join("tecnico.lic"), vec![b'x'; 16385]).unwrap();
        let e = cerca(exe.path(), dat.path(), Some(&k), OGGI);
        assert!(e.licenza.is_none());
        assert_eq!(e.motivo, Some(ErroreLicenza::TroppoGrande.motivo()));
        assert_eq!(
            e.motivo.unwrap().codice,
            "troppo_grande"
        );
    }

    #[test]
    fn verifica_file_valida_scaduta_e_mancante() {
        let k = pubblica(&SEME);
        let dir = tempfile::tempdir().unwrap();
        let buona = dir.path().join("buona.lic");
        scrivi(&buona, &lic("2026-01-01", "2027-01-01"));
        assert_eq!(
            verifica_file(&buona, Some(&k), OGGI),
            Ok(dati("2026-01-01", "2027-01-01"))
        );
        let vecchia = dir.path().join("vecchia.lic");
        scrivi(&vecchia, &lic("2024-01-01", "2025-01-01"));
        assert_eq!(
            verifica_file(&vecchia, Some(&k), OGGI)
                .unwrap_err()
                .to_string(),
            "Licenza scaduta il 01/01/2025."
        );
        let grande = dir.path().join("grande.lic");
        std::fs::write(&grande, vec![b'x'; 16385]).unwrap();
        assert_eq!(
            verifica_file(&grande, Some(&k), OGGI),
            Err(ErroreLicenza::TroppoGrande)
        );
        assert!(matches!(
            verifica_file(&dir.path().join("manca.lic"), Some(&k), OGGI),
            Err(ErroreLicenza::Formato(_))
        ));
    }

    #[test]
    fn cerca_niente_trovato_motivo() {
        let k = pubblica(&SEME);
        let exe = tempfile::tempdir().unwrap();
        let dat = tempfile::tempdir().unwrap();
        let e = cerca(exe.path(), dat.path(), Some(&k), OGGI);
        assert!(e.licenza.is_none());
        assert_eq!(e.motivo, Some(MotivoLicenza::nessuna()));
        assert_eq!(e.motivo.unwrap().codice, "nessuna");
    }

    fn con_permessi(permessi: &[&str]) -> DatiLicenza {
        let mut d = dati("2026-01-01", "2027-01-01");
        d.permessi = permessi.iter().map(|p| p.to_string()).collect();
        d
    }

    #[test]
    fn livello_da_permessi() {
        assert_eq!(livello_di(&con_permessi(&[])), Livello::Casa);
        assert_eq!(livello_di(&con_permessi(&["tecnico"])), Livello::Tecnico);
        assert_eq!(livello_di(&con_permessi(&["casa"])), Livello::Casa);
        assert_eq!(
            livello_di(&con_permessi(&["casa", "tecnico"])),
            Livello::Tecnico
        );
        // Un permesso sconosciuto non concede mai Tecnico (e `verifica` lo rifiuta).
        assert_eq!(livello_di(&con_permessi(&["altro"])), Livello::Casa);
        assert!(Livello::Tecnico > Livello::Casa);
        assert_eq!(Livello::Casa.testo(), "casa");
        assert_eq!(Livello::Tecnico.testo(), "tecnico");
        assert_eq!(Livello::Casa.nome_file(), "casa.lic");
        assert_eq!(Livello::Tecnico.nome_file(), "tecnico.lic");
    }

    #[test]
    fn cerca_preferisce_tecnico_a_casa() {
        let k = pubblica(&SEME);
        let exe = tempfile::tempdir().unwrap();
        let dat = tempfile::tempdir().unwrap();
        scrivi(
            &exe.path().join("casa.lic"),
            &emetti(&SEME, &con_permessi(&["casa"])),
        );
        let tec = dat.path().join("licenze").join("tecnico.lic");
        scrivi(&tec, &lic("2026-01-01", "2027-01-01"));
        let e = cerca(exe.path(), dat.path(), Some(&k), OGGI);
        let (d, p) = e.licenza.unwrap();
        assert_eq!(livello_di(&d), Livello::Tecnico);
        assert_eq!(p, tec);
    }

    #[test]
    fn cerca_tecnico_scaduta_ripiega_su_casa() {
        let k = pubblica(&SEME);
        let exe = tempfile::tempdir().unwrap();
        let dat = tempfile::tempdir().unwrap();
        scrivi(
            &exe.path().join("tecnico.lic"),
            &lic("2024-01-01", "2025-01-01"),
        );
        let casa = dat.path().join("licenze").join("casa.lic");
        scrivi(&casa, &emetti(&SEME, &con_permessi(&["casa"])));
        let e = cerca(exe.path(), dat.path(), Some(&k), OGGI);
        let (d, p) = e.licenza.unwrap();
        assert_eq!(livello_di(&d), Livello::Casa);
        assert_eq!(p, casa);
        // Il ripiego su Casa si spiega: la Tecnico e' scaduta (codice e data ISO).
        assert_eq!(
            e.motivo,
            Some(MotivoLicenza {
                codice: "tecnico_scaduta_casa_attiva".into(),
                data: Some("2025-01-01".into()),
                dettaglio: None,
            })
        );
    }

    #[test]
    fn cerca_tecnico_non_valida_ripiega_su_casa() {
        let k = pubblica(&SEME);
        let exe = tempfile::tempdir().unwrap();
        let dat = tempfile::tempdir().unwrap();
        // Una Tecnico con la firma di un'altra chiave: non valida, non scaduta.
        scrivi(
            &exe.path().join("tecnico.lic"),
            &emetti(&[8u8; 32], &dati("2026-01-01", "2027-01-01")),
        );
        let casa = dat.path().join("licenze").join("casa.lic");
        scrivi(&casa, &emetti(&SEME, &con_permessi(&["casa"])));
        let e = cerca(exe.path(), dat.path(), Some(&k), OGGI);
        assert_eq!(livello_di(&e.licenza.unwrap().0), Livello::Casa);
        assert_eq!(
            e.motivo,
            Some(MotivoLicenza {
                codice: "tecnico_non_valida_casa_attiva".into(),
                data: None,
                dettaglio: None,
            })
        );
    }

    #[test]
    fn codici_data_e_dettaglio_degli_errori() {
        // Ogni errore ha il suo codice stabile; il Display resta l'italiano di sempre
        // (lo usa la CLI nuova-licenza).
        let casi = [
            (
                ErroreLicenza::Formato("contenuto illeggibile".into()),
                "formato",
                None,
                Some("contenuto illeggibile"),
                "File di licenza non valido: contenuto illeggibile.",
            ),
            (
                ErroreLicenza::Firma,
                "firma",
                None,
                None,
                "Firma della licenza non valida.",
            ),
            (
                ErroreLicenza::Scaduta("2026-12-04".into()),
                "scaduta",
                Some("2026-12-04"),
                None,
                "Licenza scaduta il 04/12/2026.",
            ),
            (
                ErroreLicenza::NonAncoraValida("2026-12-07".into()),
                "non_ancora_valida",
                Some("2026-12-07"),
                None,
                "Licenza non ancora valida: valida dal 07/12/2026.",
            ),
            (
                ErroreLicenza::ChiaveMancante,
                "chiave_mancante",
                None,
                None,
                "Questa versione non contiene la chiave pubblica per verificare le licenze.",
            ),
            (
                ErroreLicenza::TroppoGrande,
                "troppo_grande",
                None,
                None,
                "File di licenza troppo grande.",
            ),
        ];
        for (errore, codice, data, dettaglio, testo) in casi {
            assert_eq!(errore.codice(), codice, "{errore:?}");
            assert_eq!(errore.data(), data, "{errore:?}");
            assert_eq!(errore.dettaglio(), dettaglio, "{errore:?}");
            assert_eq!(errore.to_string(), testo, "{errore:?}");
            let motivo = errore.motivo();
            assert_eq!(motivo.codice, codice);
            assert_eq!(motivo.data.as_deref(), data);
            assert_eq!(motivo.dettaglio.as_deref(), dettaglio);
        }
        // La forma JSON che legge l'interfaccia: {codice, data, dettaglio}.
        assert_eq!(
            serde_json::to_value(ErroreLicenza::Scaduta("2026-12-04".into()).motivo()).unwrap(),
            serde_json::json!({"codice": "scaduta", "data": "2026-12-04", "dettaglio": null})
        );
    }

    #[test]
    fn verifica_rifiuta_permessi_sconosciuti() {
        let k = pubblica(&SEME);
        for permessi in [&["altro"][..], &["casaa"][..], &["casa", "altro"][..]] {
            let testo = emetti(&SEME, &con_permessi(permessi));
            let e = verifica(testo.as_bytes(), Some(&k), OGGI).unwrap_err();
            assert!(
                e.to_string().contains("permesso non riconosciuto"),
                "{permessi:?}: {e}"
            );
        }
        // Anche l'elenco vuoto e' rifiutato: nessuna licenza reale e' mai stata
        // emessa senza livello.
        let testo = emetti(&SEME, &con_permessi(&[]));
        let e = verifica(testo.as_bytes(), Some(&k), OGGI).unwrap_err();
        assert!(e.to_string().contains("permessi mancanti"), "{e}");
    }

    #[test]
    fn cerca_casa_salvata_come_tecnico_lic() {
        let k = pubblica(&SEME);
        let exe = tempfile::tempdir().unwrap();
        let dat = tempfile::tempdir().unwrap();
        scrivi(
            &exe.path().join("tecnico.lic"),
            &emetti(&SEME, &con_permessi(&["casa"])),
        );
        let e = cerca(exe.path(), dat.path(), Some(&k), OGGI);
        assert_eq!(livello_di(&e.licenza.unwrap().0), Livello::Casa);
    }
}
