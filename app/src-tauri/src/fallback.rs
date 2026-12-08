//! Senza WebView2 (solo Windows): un dialogo nativo al posto della finestra. Si' apre la pagina
//! per installarlo, No fa il report del PC con il motore (con l'UAC), Annulla esce.

use std::ffi::OsStr;
use std::os::windows::ffi::OsStrExt;
use std::path::Path;

use motore_client::{con_com, Richiesta};
use windows_sys::Win32::UI::Shell::ShellExecuteW;
use windows_sys::Win32::UI::WindowsAndMessaging::{
    MessageBoxW, IDNO, IDYES, MB_ICONERROR, MB_ICONINFORMATION, MB_ICONWARNING, MB_OK,
    MB_YESNOCANCEL, MESSAGEBOX_STYLE, SW_SHOWNORMAL,
};

use crate::avvio::{
    html_del_report, scelta_da_codice, script_motore_accanto, testo_dialogo,
    testo_installa_non_riuscito, testo_report_pronto, SceltaFallback, ID_NO, ID_SI, URL_WEBVIEW2,
};
use crate::chiavetta::{copia_dalla_busta, nome_computer};
use crate::comandi::{cerca_licenza_in, esegui_bloccante};

// `scelta_da_codice` usa questi valori senza dipendere da windows-sys.
const _: () = assert!(IDYES == ID_SI && IDNO == ID_NO);

const TITOLO: &str = "VM ClearCheck";

/// Il dialogo e la scelta. Codice d'uscita del processo: 0 fatto, 1 errore, 2 annullato.
pub fn esegui_fallback(cartella_exe: &Path) -> i32 {
    match scelta_da_codice(messaggio(testo_dialogo(), MB_YESNOCANCEL | MB_ICONWARNING)) {
        SceltaFallback::Installa => {
            if apri(OsStr::new(URL_WEBVIEW2)) {
                0
            } else {
                messaggio(&testo_installa_non_riuscito(), MB_OK | MB_ICONERROR);
                1
            }
        }
        SceltaFallback::ReportOffline => report_offline(cartella_exe),
        SceltaFallback::Esci => 2,
    }
}

/// `report-diagnosi` con la modalita' della licenza (come l'app), poi apre il report.
fn report_offline(cartella_exe: &Path) -> i32 {
    let stato = cerca_licenza_in(cartella_exe);
    let contesto = stato.contesto();
    let contesto_portatile = stato.portatile;
    let script = script_motore_accanto(cartella_exe, Path::is_file);
    let richiesta = Richiesta::ReportDiagnosi {
        cliente: String::new(),
    };
    let busta = esegui_bloccante(&script, &richiesta, &contesto, None).map(|mut b| {
        if contesto_portatile {
            copia_dalla_busta(&mut b, cartella_exe, &nome_computer(), None);
        }
        b
    });
    // Gli avvisi della copia vanno nel messaggio finale.
    let avvisi = busta.as_ref().map(|b| b.avvisi.clone()).unwrap_or_default();
    match html_del_report(busta) {
        Ok(html) => {
            let aperto = apri(html.as_os_str());
            messaggio(
                &testo_report_pronto(&html, aperto, &avvisi),
                MB_OK | MB_ICONINFORMATION,
            );
            0
        }
        Err(e) => {
            messaggio(&e, MB_OK | MB_ICONERROR);
            1
        }
    }
}

fn largo(s: &OsStr) -> Vec<u16> {
    s.encode_wide().chain(std::iter::once(0)).collect()
}

fn messaggio(testo: &str, stile: MESSAGEBOX_STYLE) -> i32 {
    let testo = largo(OsStr::new(testo));
    let titolo = largo(OsStr::new(TITOLO));
    // SAFETY: le due stringhe terminano con 0 e restano vive per tutta la chiamata; nessuna finestra madre.
    unsafe { MessageBoxW(std::ptr::null_mut(), testo.as_ptr(), titolo.as_ptr(), stile) }
}

/// `ShellExecuteW "open"` (pagina web o file), con COM inizializzato sul thread.
fn apri(cosa: &OsStr) -> bool {
    let verbo = largo(OsStr::new("open"));
    let file = largo(cosa);
    con_com(|| {
        // SAFETY: le stringhe terminano con 0 e restano vive per tutta la chiamata.
        let r = unsafe {
            ShellExecuteW(
                std::ptr::null_mut(),
                verbo.as_ptr(),
                file.as_ptr(),
                std::ptr::null(),
                std::ptr::null(),
                SW_SHOWNORMAL,
            )
        };
        // Riuscito se il valore e' maggiore di 32 (documentazione di ShellExecuteW).
        r as isize > 32
    })
}
