# Attese sotto controllo mentre applico le modifiche (0.5.2) — progetto

Approvato da Mike il 2026-12-08.

## Perche'

Al primo collaudo della 0.5.1 Mike ha avviato il percorso guidato. La licenza Tecnico era rimasta salvata dalla
versione precedente. La schermata "Creo un punto di ripristino e applico le modifiche..." e' rimasta ferma per oltre
24 minuti, senza un modo per fermarla. La causa era DISM: il piano guidato Tecnico conteneva "Pulisci i componenti di
Windows" (WinSxS). Per Mike "e' comunque troppo per un utente normale".

Cosa non va oggi:
- Il percorso guidato non deve mai far aspettare mezz'ora, a nessun livello di licenza.
- Durante l'applicazione bisogna sempre vedere cosa sta succedendo.
- Bisogna poter fermare l'applicazione senza lasciare il PC a meta'.

## Obiettivi

1. **Niente operazioni lunghe nel percorso guidato.**
   - Le azioni del catalogo che durano piu' di qualche minuto hanno `"lunga": true`. Sono:
     - `pulizia-componenti`
     - `riparazione-dism`
     - `riparazione-sfc`
     - ogni altra azione del catalogo con "Richiede N minuti" e N >= 5 nella spiegazione.
   - Il piano del percorso guidato (modalita' cliente) le esclude a ogni livello, Tecnico compreso.
   - Nella Home tecnico restano disponibili, con un'etichetta ben visibile: "Lunga: fino a un'ora".
2. **Si vede sempre cosa sta facendo.**
   - Durante l'applicazione la schermata mostra la fase in corso:
     - "Creo il punto di ripristino..."
     - "Modifica 3 di 8: <titolo>"
   - I dati arrivano dal motore: un file di avanzamento che l'app legge circa ogni secondo.
   - Vale anche per l'applicazione dalla Home tecnico.
3. **Tempo massimo per il punto di ripristino: 3 minuti.**
   - Passato il limite, il processo che crea il punto viene chiuso e il motore prosegue con le modifiche.
   - Il motivo registrato e mostrato e': "Windows non ha creato il punto di ripristino entro 3 minuti". Le modifiche
     restano annullabili dallo Storico.
4. **Pulsante "Ferma".**
   - Ferma l'applicazione tra una modifica e l'altra: la modifica in corso finisce, le successive non partono.
   - Nello Storico le modifiche non partite risultano "saltata" con il motivo "Fermato da te".
   - Dopo la pressione il pulsante si disattiva e la schermata dice "Mi fermo appena finisce la modifica in corso...".
5. **Finestre di disinstallazione.**
   - Quando la modifica in corso e' di tipo `disinstalla`, la schermata dice: "Si e' aperta la finestra di rimozione
     di <programma>: se ti chiede qualcosa, rispondi li'."
   - La finestra di rimozione si apre in primo piano (`-WindowStyle Normal`), non nascosta dietro l'app.

## Non obiettivi

- Nessun annullamento a meta' di una modifica: niente uccisione di DISM, di SFC o dei disinstallatori.
- Nessuna percentuale finta. Si mostra solo "N di M".
- Nessun cambiamento alla memorizzazione della licenza. Che la licenza Tecnico resti salvata e' voluto; un comando
  "Esci dalla licenza" e' un'altra richiesta.

## Vincoli

- **Sicurezza.** Il file di avanzamento e il segnale di stop vivono nella stessa cartella dati delle buste del motore
  (`<ProgramData>\VM ClearCheck\uscite`) e usano lo stesso id GUID validato di `-Out`.
  - Il motore elevato tratta il segnale di stop solo come presenza o assenza di un file: non ne legge il contenuto.
  - L'avanzamento contiene solo indice, totale, fase, titolo e tipo dell'azione corrente, tutti presi dal catalogo.
- **CSP.** Niente attributi `style`, niente `innerHTML`.
- **Test.**
  - Pester per il motore (che gira solo nella CI Windows), vitest per la UI, cargo test per Rust.
  - Prima i test che falliscono, poi il codice.
- **Versione.** 0.5.2 in tutti i file di versione.
- **Testi.** I testi UI sono in italiano semplice, con lo stile dell'app (apostrofo ASCII per gli accenti, tranne "Sì").

## Approcci

- **Scelto: file di avanzamento piu' file di stop nella cartella delle uscite.** Funziona anche con il motore
  elevato dall'UAC, dove l'app non legge lo stdout. Il meccanismo e' gia' usato per la busta finale.
- **Scartato: leggere lo stdout in diretta.** Con l'UAC (`ShellExecuteExW`) lo stdout non arriva all'app.
- **Scartato: spezzare l'applicazione in un comando per ogni modifica.** Comparirebbe un prompt UAC per ogni modifica
  e il punto di ripristino andrebbe gestito a parte.

## Lasciato a chi costruisce

- Come l'app conosce l'id del lavoro in corso. Esempio: `motore-client` genera l'id prima del lancio e lo rende
  leggibile da due comandi Tauri, `avanzamento_applica` e `ferma_applica`.
- La forma esatta del file di avanzamento.
- Come applicare il tempo massimo al processo figlio di Windows PowerShell, per esempio `WaitForExit(180000)`
  seguito da `Kill`.
