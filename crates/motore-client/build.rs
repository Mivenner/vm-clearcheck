//! Genera il manifesto SHA-256 dei file del motore (`../../engine`) da incorporare
//! nell'eseguibile: vedi `src/integrita.rs`. I percorsi sono relativi alla cartella
//! del motore con `/`, ordinati, cosi' il manifesto e' stabile tra build.

use std::path::{Path, PathBuf};

use sha2::{Digest, Sha256};

fn raccogli(cartella: &Path, base: &Path, voci: &mut Vec<(String, String)>) {
    println!("cargo:rerun-if-changed={}", cartella.display());
    let mut elementi: Vec<PathBuf> = std::fs::read_dir(cartella)
        .unwrap_or_else(|e| panic!("cartella motore non leggibile {}: {e}", cartella.display()))
        .map(|v| v.expect("voce cartella motore").path())
        .collect();
    elementi.sort();
    for percorso in elementi {
        if percorso.is_dir() {
            raccogli(&percorso, base, voci);
        } else if percorso.is_file() {
            println!("cargo:rerun-if-changed={}", percorso.display());
            let relativo = percorso
                .strip_prefix(base)
                .expect("file sotto la cartella motore")
                .to_string_lossy()
                .replace('\\', "/");
            let byte = std::fs::read(&percorso)
                .unwrap_or_else(|e| panic!("file motore non leggibile {}: {e}", percorso.display()));
            voci.push((relativo, format!("{:x}", Sha256::digest(&byte))));
        }
    }
}

fn main() {
    let manifest_dir = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR"));
    let motore = manifest_dir.join("../../engine");
    let motore = motore
        .canonicalize()
        .unwrap_or_else(|e| panic!("cartella motore non trovata {}: {e}", motore.display()));
    let mut voci = Vec::new();
    raccogli(&motore, &motore, &mut voci);
    voci.sort();
    assert!(
        voci.iter().any(|(p, _)| p == "clearcheck.ps1"),
        "clearcheck.ps1 assente dal manifesto motore"
    );
    let mut testo = String::from("pub(crate) static MANIFESTO_MOTORE: &[(&str, &str)] = &[\n");
    for (percorso, hash) in &voci {
        testo.push_str(&format!("    ({percorso:?}, {hash:?}),\n"));
    }
    testo.push_str("];\n");
    let out = PathBuf::from(std::env::var("OUT_DIR").expect("OUT_DIR")).join("manifesto_motore.rs");
    std::fs::write(&out, testo).expect("scrittura manifesto motore");
}
