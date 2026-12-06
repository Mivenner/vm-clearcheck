//! VM ClearCheck: la finestra dell'app (Tauri 2) e i comandi che lanciano il motore.

// In release niente finestra della console dietro all'app.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod avvio;
mod chiavetta;
mod comandi;
#[cfg(windows)]
mod fallback;
mod stato;

fn main() {
    // Senza WebView2 la finestra resterebbe bianca: prima ancora del builder, il dialogo nativo.
    #[cfg(windows)]
    if !avvio::webview2_presente() {
        std::process::exit(fallback::esegui_fallback(&comandi::cartella_exe()));
    }
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .manage(comandi::Licenza::nuova(comandi::cerca_licenza()))
        .invoke_handler(tauri::generate_handler![
            comandi::stato_app,
            comandi::ricarica_licenza,
            comandi::motore,
            comandi::importa_licenza,
            comandi::apri_percorso,
            comandi::salva_copia,
        ])
        .run(tauri::generate_context!())
        .expect("avvio di VM ClearCheck non riuscito");
}
