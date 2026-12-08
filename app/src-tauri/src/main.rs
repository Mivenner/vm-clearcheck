//! VM ClearCheck: la finestra dell'app (Tauri 2) e i comandi che lanciano il motore.

// In release niente finestra della console dietro all'app.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod aggiornamenti;
mod avvio;
mod chiavetta;
mod comandi;
#[cfg(windows)]
mod fallback;
mod riapertura;
mod stato;

fn main() {
    // Senza WebView2 la finestra resterebbe bianca: prima ancora del builder, il dialogo nativo.
    #[cfg(windows)]
    if !avvio::webview2_presente() {
        std::process::exit(fallback::esegui_fallback(&comandi::cartella_exe()));
    }
    let contesto = tauri::generate_context!();
    // La chiave dell'updater si legge una volta, all'avvio: vuota = niente aggiornamenti. Il plugin
    // non fa nessuna richiesta di rete da solo (solo i comandi, su clic del tecnico).
    let chiave_aggiornamenti = aggiornamenti::chiave_da_config(contesto.config());
    let mut stato = comandi::cerca_licenza();
    // Riaperta dopo il riavvio (RunOnce): si parte dalla schermata del confronto.
    // args_os: env::args() si fermerebbe su un argomento non Unicode (qui diventa un id non valido).
    let argomenti: Vec<String> = std::env::args_os()
        .map(|a| a.to_string_lossy().into_owned())
        .collect();
    stato.confronto = avvio::sessione_da_argomenti(&argomenti);
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(tauri_plugin_process::init())
        .manage(comandi::Licenza::nuova(stato, chiave_aggiornamenti))
        .manage(comandi::LavoroApplica::default())
        .invoke_handler(tauri::generate_handler![
            comandi::stato_app,
            comandi::ricarica_licenza,
            comandi::motore,
            comandi::importa_licenza,
            comandi::avanzamento_applica,
            comandi::ferma_applica,
            comandi::apri_percorso,
            comandi::apri_link,
            comandi::salva_copia,
            aggiornamenti::cerca_aggiornamento,
            aggiornamenti::installa_aggiornamento,
        ])
        .run(contesto)
        .expect("avvio di VM ClearCheck non riuscito");
}
