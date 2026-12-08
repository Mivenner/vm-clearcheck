use std::path::Path;
use std::process::{Command, Output};

fn esegui(args: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_nuova-licenza"))
        .args(args)
        .output()
        .unwrap()
}

fn testo(o: &Output) -> String {
    format!(
        "{}{}",
        String::from_utf8_lossy(&o.stdout),
        String::from_utf8_lossy(&o.stderr)
    )
}

fn s(p: &Path) -> &str {
    p.to_str().unwrap()
}

fn genera(dir: &Path) -> Output {
    esegui(&["genera-chiavi", "--cartella", s(dir)])
}

#[test]
fn genera_chiavi_crea_i_due_file() {
    let t = tempfile::tempdir().unwrap();
    let o = genera(t.path());
    assert_eq!(o.status.code(), Some(0), "{}", testo(&o));
    let privata = std::fs::read_to_string(t.path().join("vmcc-privata.key")).unwrap();
    let pubblica = std::fs::read_to_string(t.path().join("chiave-pubblica.txt")).unwrap();
    assert_eq!(base64_len(&privata), 32);
    assert_eq!(base64_len(&pubblica), 32);
    assert!(testo(&o).contains(pubblica.trim()));
}

fn base64_len(t: &str) -> usize {
    use base64::{engine::general_purpose::STANDARD, Engine};
    STANDARD.decode(t.trim()).unwrap().len()
}

#[cfg(unix)]
#[test]
fn chiave_privata_ha_permessi_600() {
    use std::os::unix::fs::PermissionsExt;
    let t = tempfile::tempdir().unwrap();
    genera(t.path());
    let m = std::fs::metadata(t.path().join("vmcc-privata.key")).unwrap();
    assert_eq!(m.permissions().mode() & 0o777, 0o600);
}

#[test]
fn genera_chiavi_non_sovrascrive() {
    let t = tempfile::tempdir().unwrap();
    assert_eq!(genera(t.path()).status.code(), Some(0));
    let prima = std::fs::read(t.path().join("vmcc-privata.key")).unwrap();
    let o = genera(t.path());
    assert_eq!(o.status.code(), Some(2));
    assert_eq!(
        std::fs::read(t.path().join("vmcc-privata.key")).unwrap(),
        prima
    );
    // anche con un solo file presente
    std::fs::remove_file(t.path().join("chiave-pubblica.txt")).unwrap();
    assert_eq!(genera(t.path()).status.code(), Some(2));
    assert!(!t.path().join("chiave-pubblica.txt").exists());
}

#[test]
fn genera_chiavi_rifiuta_dentro_git() {
    let t = tempfile::tempdir().unwrap();
    std::fs::create_dir(t.path().join(".git")).unwrap();
    let figlia = t.path().join("sotto").join("ancora");
    let o = genera(&figlia);
    assert_eq!(o.status.code(), Some(2));
    assert!(testo(&o).contains("La chiave privata non va mai dentro un repository git."));
    assert!(!figlia.join("vmcc-privata.key").exists());
}

fn emetti(dir: &Path, extra: &[&str], uscita: &str) -> Output {
    let chiave = dir.join("vmcc-privata.key");
    let mut a = vec![
        "emetti",
        "--chiave",
        s(&chiave),
        "--nome",
        "Mario Rossi",
        "--uscita",
        uscita,
    ];
    a.extend_from_slice(extra);
    esegui(&a)
}

#[test]
fn emetti_e_mostra_valida() {
    let t = tempfile::tempdir().unwrap();
    genera(t.path());
    let lic = t.path().join("tecnico.lic");
    let o = emetti(t.path(), &["--permessi", "tecnico"], s(&lic));
    assert_eq!(o.status.code(), Some(0), "{}", testo(&o));
    let pubblica = t.path().join("chiave-pubblica.txt");
    let m = esegui(&["mostra", "--file", s(&lic), "--pubblica", s(&pubblica)]);
    let out = testo(&m);
    assert_eq!(m.status.code(), Some(0), "{out}");
    assert!(out.contains("Mario Rossi"));
    assert!(out.contains("licenza valida"), "{out}");
    assert!(!out.contains("NON valida"), "{out}");
}

#[test]
fn mostra_con_chiave_sbagliata_esce_2() {
    let t = tempfile::tempdir().unwrap();
    let altra = tempfile::tempdir().unwrap();
    genera(t.path());
    genera(altra.path());
    let lic = t.path().join("tecnico.lic");
    emetti(t.path(), &["--livello", "tecnico"], s(&lic));
    let pubblica = altra.path().join("chiave-pubblica.txt");
    let m = esegui(&["mostra", "--file", s(&lic), "--pubblica", s(&pubblica)]);
    let out = testo(&m);
    assert_eq!(m.status.code(), Some(2));
    assert!(out.contains("Mario Rossi"));
    assert!(out.contains("Firma della licenza non valida."));
}

#[test]
fn emetti_mesi_fuori_intervallo() {
    let t = tempfile::tempdir().unwrap();
    genera(t.path());
    for mesi in ["0", "37", "abc"] {
        let lic = t.path().join(format!("m{mesi}.lic"));
        let o = emetti(t.path(), &["--livello", "tecnico", "--mesi", mesi], s(&lic));
        assert_eq!(o.status.code(), Some(2), "mesi={mesi}");
        assert!(!lic.exists());
    }
    for mesi in ["1", "36"] {
        let lic = t.path().join(format!("m{mesi}.lic"));
        assert_eq!(
            emetti(t.path(), &["--livello", "tecnico", "--mesi", mesi], s(&lic)).status.code(),
            Some(0)
        );
    }
}

#[test]
fn emetti_non_sovrascrive() {
    let t = tempfile::tempdir().unwrap();
    genera(t.path());
    let lic = t.path().join("tecnico.lic");
    assert_eq!(emetti(t.path(), &["--livello", "tecnico"], s(&lic)).status.code(), Some(0));
    let prima = std::fs::read(&lic).unwrap();
    assert_eq!(emetti(t.path(), &["--livello", "tecnico"], s(&lic)).status.code(), Some(2));
    assert_eq!(std::fs::read(&lic).unwrap(), prima);
}

#[test]
fn emetti_nome_non_valido() {
    let t = tempfile::tempdir().unwrap();
    genera(t.path());
    let chiave = t.path().join("vmcc-privata.key");
    let lic = t.path().join("x.lic");
    for nome in ["", "a\nb", &"x".repeat(81)] {
        let o = esegui(&[
            "emetti",
            "--chiave",
            s(&chiave),
            "--nome",
            nome,
            "--uscita",
            s(&lic),
        ]);
        assert_eq!(o.status.code(), Some(2), "nome={nome:?}");
    }
    assert!(!lic.exists());
}

#[test]
fn emetti_senza_id_ne_genera_uno_casuale() {
    let t = tempfile::tempdir().unwrap();
    genera(t.path());
    let a = t.path().join("a.lic");
    let b = t.path().join("b.lic");
    emetti(t.path(), &["--livello", "tecnico"], s(&a));
    emetti(t.path(), &["--livello", "tecnico", "--id", "VM-0007"], s(&b));
    let pubblica = t.path().join("chiave-pubblica.txt");
    let ma = testo(&esegui(&[
        "mostra",
        "--file",
        s(&a),
        "--pubblica",
        s(&pubblica),
    ]));
    let mb = testo(&esegui(&[
        "mostra",
        "--file",
        s(&b),
        "--pubblica",
        s(&pubblica),
    ]));
    assert!(mb.contains("VM-0007"));
    let riga = ma.lines().find(|l| l.contains("ID")).unwrap();
    let id = riga.split_whitespace().last().unwrap();
    assert_eq!(id.len(), 16);
    assert!(id.chars().all(|c| c.is_ascii_hexdigit()));
}
