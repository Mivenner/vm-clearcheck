# VM ClearCheck 0.4.0 - Prestazioni, controlli avanzati e passaggio a SSD

Data: 2026-12-08. Autore: Mike Venneri (vm technology), con Claude.
Stato: in attesa di approvazione. Base: `main` a 0.3.3 (`c419317`). Progetto generale: `2026-12-04-vm-clearcheck-design.md`.

## 1. Perché

Mike vuole che VM ClearCheck "alleggerisca di molto Windows e dia performance". Ha chiesto anche controlli avanzati
e un aiuto per clonare il disco o passare da un disco meccanico (HDD) a un SSD.

La ricerca su GitHub ha trovato gli strumenti più usati: Win11Debloat (MIT), winutil (MIT), Sophia Script (MIT),
Optimizer (GPL-3), tiny11builder e Atlas-OS. Le prove indipendenti (es. PCMag) dicono che i "debloat" danno guadagni
piccoli. Il guadagno vero su un PC vecchio viene da altre cose:
- un SSD al posto dell'HDD;
- un disco sano;
- un Windows non danneggiato;
- meno programmi in sottofondo.

Questo pacchetto fa quelle cose, restando fedele ai principi del progetto: ogni modifica è spiegata, misurata e,
quando si può, annullabile.

MAS (attivazione non autorizzata di Windows/Office) è escluso per scelta: è aggirare licenze. Mike ha accettato.

Successo:
- Un tecnico, in pochi clic, ottiene:
  - "Prestazioni" applicato e annullabile dallo Storico;
  - Windows riparato con SFC/DISM e l'esito spiegato in italiano;
  - la salute dei dischi a colpo d'occhio;
  - un percorso guidato e controllato per passare a SSD.
- Un cliente vede solo le parti sicure e viene avvisato se il disco sta per guastarsi.

## 2. Obiettivi, non obiettivi, anti-obiettivi

Obiettivi (versione 0.4.0):

1. **Profilo prestazioni.** Un gruppo di azioni di catalogo, annullabili:
   - piano energetico prestazioni elevate;
   - effetti visivi ridotti;
   - app in background spente;
   - Widget, Copilot e ricerca Bing nel menu Start spenti.
2. **Lista bloatware ampliata.** Si prendono i nomi dei pacchetti dalla lista di Win11Debloat (MIT, con attribuzione).
3. **Pulizia profonda.**
   - Pulizia dei componenti di Windows (WinSxS, con `DISM /StartComponentCleanup`).
   - File di ibernazione, tolto solo dove non serve.
4. **Ripara Windows.**
   - `DISM /RestoreHealth`, poi `SFC /scannow`.
   - Esito spiegato in parole semplici.
5. **Salute dischi.**
   - Mostra stato, usura, temperatura, errori e ore di accensione per ogni disco fisico.
   - Avvisa prima del guasto.
6. **Assistente passaggio a SSD / clonazione.**
   - Controlli prima.
   - Guida passo passo con Rescuezilla, su chiavetta avviabile.
   - Controlli dopo, con correzioni.

Non obiettivi (per ora):
- Clonazione eseguita dall'app dentro Windows.
- Creazione della chiavetta da parte dell'app.
- Download automatico della ISO.
- Controllo dello stato della licenza di Windows/Office (prossimo pacchetto).
- Driver, aggiornamenti, BIOS.
- ISO "alleggerite" (tiny11).

Anti-obiettivi (il prodotto fallisce anche se funziona):
- Modifiche "miracolose" non misurabili, cioè:
  - page file spento;
  - SysMain spento sempre;
  - "network throttling";
  - deframmentazione dell'SSD spenta;
  - Defender o aggiornamenti spenti.
- Eseguire script di terzi scaricati (winutil, Win11Debloat) o codice remoto.
- Perdere dati del cliente durante la migrazione, o lasciare un PC che non si avvia, o con BitLocker bloccato senza
  chiave di ripristino.
- Promettere percentuali di miglioramento. Si mostra solo il punteggio prima/dopo già esistente.
- Riparazioni o pulizie lunghe lanciate senza dire quanto durano.

## 3. Vincoli

Tutti i vincoli del progetto generale restano validi:
- Windows 10 1809+ e 11 a 64 bit;
- solo italiano;
- CSP senza attributi `style`;
- `prefers-reduced-motion`;
- motore PowerShell 5.1 compatibile;
- riga UAC ≤ 2000 caratteri;
- dati solo in locale;
- sessioni in JSON.

Vincoli specifici:
- **Cosa annulla lo Storico.** Le modifiche reversibili si annullano dallo Storico, con lo stato salvato prima. Quelle
  non reversibili (DISM, SFC, pulizia componenti, estensione partizione) lo dicono prima di partire con "Non si può
  annullare". In Cliente non compaiono.
- **Durata.**
  - Le operazioni lunghe, cioè DISM RestoreHealth (fino a 30 minuti) e SFC (10-20 minuti), dicono la durata stimata
    prima della conferma.
  - Durante l'attesa usano `attesa()`, con frasi nuove.
  - Il client Rust aspetta senza limite (`WaitForSingleObject INFINITE`): non serve cambiarlo.
- **Uso della rete.** L'app non scarica nulla. Per Rescuezilla apre solo la pagina ufficiale nel browser, da una lista
  fissa di indirizzi.
- **Conflitto con l'avvio rapido.** Ibernazione spenta = anche avvio rapido spento. Si dice nella spiegazione e si
  tiene conto dell'azione esistente `avvio-avvio-rapido` (non la si propone insieme come se fossero indipendenti).
- **Livelli e modalità.** Si usano il livello `sicura`/`avanzata` e il campo `bloccata_da` già esistenti:
  - Cliente vede solo `sicura`;
  - Tecnico vede tutto.

## 4. Approcci considerati

### 4.1 Prestazioni

| Approccio | Pro | Contro | Scelta |
|---|---|---|---|
| A. Azioni nostre nel catalogo (registro, servizio, piano energia), una per modifica | Spiegate una per una, annullabili dallo Storico, misurate col punteggio | Più lavoro di catalogo | **Scelto** |
| B. Lanciare winutil o Win11Debloat dall'app | Tanto in poco | Codice remoto, cambi non annullabili uno per uno, fuori dal nostro controllo | Scartato |
| C. Ricostruire Windows alleggerito (tiny11) | Sistema minimo | Reinstallazione, licenza dubbia, fuori scopo | Scartato |

Da Win11Debloat si prendono solo **dati**: i nomi dei pacchetti Store. Si cita la fonte e la licenza MIT.

### 4.2 Clonazione / passaggio a SSD

| Approccio | Pro | Contro | Scelta |
|---|---|---|---|
| A. Assistente nell'app + Rescuezilla (GPL-3, gratuito, da chiavetta) | Il disco non è in uso durante la copia, strumento maturo, nessun codice di clonazione nostro | Serve una chiavetta USB e un riavvio | **Scelto** |
| B. Clonare da dentro Windows (VSS + scrittura del disco) | Tutto in un'app | Rischio altissimo, enorme da scrivere, errori = PC che non parte | Scartato |
| C. Mandare agli strumenti del produttore dell'SSD (Samsung, Crucial...) | Spesso gratis con l'SSD | Diversi per marca, alcuni a pagamento, non controllabili | Solo citato nella guida come alternativa |

## 5. Il come deciso

### 5.1 Profilo prestazioni

**Modulo e azioni.** Nuovo modulo di catalogo `prestazioni`, da aggiungere a `$script:CCModuliValidi`.

| Azione | Cosa fa | Esecutore | Livello |
|---|---|---|---|
| `prestazioni-piano-energia` | Attiva "Prestazioni elevate" | **nuovo** `piano-energia` | avanzata |
| `prestazioni-effetti-visivi-*` | Effetti visivi ridotti | `registro` esistente | sicura |
| `lentezza-app-in-background` | App in background spente | esistente, passa a modulo `prestazioni` | avanzata (resta) |
| `prestazioni-widget` | Widget spenti | `registro` | sicura |
| `prestazioni-copilot` | Copilot spento | `registro` | sicura |
| `prestazioni-bing-start` | Ricerca Bing nel menu Start spenta | `registro` | sicura |

Dettagli per azione:
- **Effetti visivi ridotti.** Sono alcuni valori HKCU, ognuno un'azione `registro` annullabile. Insieme vanno nel gruppo
  `effetti-visivi`. Valgono dal prossimo accesso: va detto nella spiegazione.
- **Widget** (`TaskbarDa=0` in Explorer\Advanced). Sulle versioni di Windows 11 che proteggono questo valore la
  scrittura può fallire. In quel caso l'esito è un errore spiegato, non un crash.
- **Copilot** (`ShowCopilotButton=0`).
- **Ricerca Bing nel menu Start** (`BingSearchEnabled=0`). Si aggiunge all'esistente `popup-suggerimenti-ricerca`.

**Esecutore `piano-energia`** (reversibile):
- GetState: GUID del piano attivo (`powercfg /getactivescheme`).
- Apply: attiva lo schema "Prestazioni elevate" (`8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c`). Se manca, lo crea
  duplicandolo con un GUID fisso (`powercfg /duplicatescheme 8c5e7fda-... 6c3f2b4a-7d1e-4c9b-9a0f-5e8d2c1b7a30`) e attiva
  la copia; se la copia c'e' gia' la riusa. Fatto = piano attivo uguale all'originale o alla copia.
- Restore: riattiva il GUID salvato, se esiste ancora. Altrimenti torna a "Bilanciato".
- Sui portatili (batteria presente) il piano non viene preselezionato. La spiegazione dice che consuma più batteria.
- Su PC con "Modern Standby", dove il piano non è disponibile, l'azione non si propone (`Esiste` = falso).

**Profilo = gruppo.** In Tecnico, nuova tessera **Prestazioni** (schermata `tecnico-prestazioni`) con le caselle di tutte
le azioni del modulo:
- sono preselezionate quelle consigliate;
- il bottone è "Applica il profilo prestazioni";
- si usa `schermataModuloApplicabile` già esistente.

In Cliente le azioni `sicura` entrano nel piano normale tramite `sintomi` (es. "lento").

### 5.2 Lista bloatware ampliata

Le voci si aggiungono a `engine/catalog/bloatware.json` (`store`: `{pacchetto, nome}`), prese dalla lista app di
Win11Debloat:
- **Nomi.** Il nome leggibile è in italiano.
- **Esclusioni.** Non si aggiunge mai nulla che serve:
  - Microsoft Store;
  - Calcolatrice;
  - Foto;
  - Blocco note;
  - Terminale;
  - Paint;
  - Strumento di cattura;
  - estensioni codec/HEIF/WebP;
  - Xbox Identity se c'è il gioco (già bloccato da `gaming`);
  - app del produttore dei driver.
- **Attribuzione.** Nuovo file `THIRD-PARTY-NOTICES.md` con licenza MIT e link al progetto.

La rimozione resta quella attuale: per l'utente corrente, non reversibile, l'app si reinstalla dallo Store.

### 5.3 Pulizia profonda

**Nuovo esecutore `manutenzione`** (non reversibile). `parametri.operazione` deve stare in una lista fissa:

| Operazione | Comando | Livello | Durata |
|---|---|---|---|
| `componenti` | `DISM /Online /Cleanup-Image /StartComponentCleanup` (mai `/ResetBase`, così gli aggiornamenti restano disinstallabili) | avanzata | ~5-15 min |
| `ripara-dism` | `DISM /Online /Cleanup-Image /RestoreHealth` | avanzata | ~10-30 min, serve Internet |
| `ripara-sfc` | `sfc /scannow` | avanzata | ~10-20 min |

**Nuovo esecutore `ibernazione`** (reversibile):
- GetState: ibernazione attiva sì/no e dimensione di `hiberfil.sys`.
- Apply: `powercfg /hibernate off`.
- Restore: `powercfg /hibernate on`.
- Si propone solo:
  - se `hiberfil.sys` esiste;
  - se è più grande di 1 GB;
  - se il PC **non** è un portatile.
- Livello avanzata. La spiegazione dice che spegne anche l'avvio rapido.

**Pulizia componenti.** Prima di proporla si stima lo spazio recuperabile con
`DISM /Online /Cleanup-Image /AnalyzeComponentStore`, sola lettura, nel comando `pulizia` già esistente. Si propone se
recupera almeno 500 MB oppure se il comando dice "Pulizia consigliata: Sì".

### 5.4 Ripara Windows

Nuova tessera **Ripara Windows** in Tecnico, che esegue nell'ordine:
1. Lettura veloce: `DISM /CheckHealth`, pochi secondi, nel nuovo comando `salute` (vedi 5.5).
2. Se c'è un danno, oppure se il tecnico lo chiede comunque, applica `ripara-dism`, poi `ripara-sfc`, in una sola
   richiesta `applica`, già in quest'ordine.

L'esito di ciascuno viene tradotto in `dettaglio`:
- **DISM:** codice di uscita 0 = "Immagine di Windows riparata/sana". Errore 0x800f081f o simile = "Windows Update non
  raggiungibile: collega Internet e riprova".
- **SFC:** si leggono le righe `[SR]` di `%windir%\Logs\CBS\CBS.log` scritte dopo l'inizio. Possibili esiti:
  - "nessun file danneggiato";
  - "N file riparati";
  - "N file non riparabili: serve il tecnico".

  Il testo dell'output non si legge, perché è tradotto in varie lingue e ha caratteri strani.
- **Riavvio:** è consigliato dopo la riparazione (`riavvio: true` nel catalogo).

### 5.5 Salute dei dischi

**Nuovo comando** del motore `salute`, in sola lettura, con l'amministratore (serve per i contatori). Restituisce:

```
{ dischi: [ { numero, modello, tipo: HDD|SSD|NVMe|sconosciuto, bus, dimensione_gb, sistema: bool,
              stato_windows, usura_pct, temperatura_c, errori_lettura, ore_accensione, risultati: [CCResult] } ],
  windows: { danneggiato: bool|null, messaggio } }   # da DISM /CheckHealth
```

Fonti: `Get-PhysicalDisk` (HealthStatus, MediaType, BusType) e `Get-StorageReliabilityCounter` (Wear, Temperature,
ReadErrorsUncorrected, PowerOnHours).

Le regole sono in una funzione pura testabile, `Get-CCDiscoGiudizio`:

| Condizione | Stato |
|---|---|
| HealthStatus `Unhealthy` | CRIT: "Il disco si sta guastando: copia subito i dati" |
| HealthStatus `Warning` | WARN |
| Usura ≥ 95 % | CRIT |
| Usura ≥ 80 % | WARN |
| Errori di lettura non corretti > 0 | WARN |
| Temperatura > 60 °C (HDD) o > 70 °C (SSD/NVMe) | WARN |
| Dati non forniti dal controller (USB, RAID) | INFO "Il disco non comunica il suo stato di salute" (mai OK finto) |

**Chi lo vede:**
- Tecnico: nuova tessera **Salute dischi**.
- Cliente: un CRIT del disco di sistema compare nei consigli con testo semplice ("copia le foto e i documenti e chiama
  il tecnico").
- Il report tecnico ha una sezione "Dischi".

### 5.6 Assistente passaggio a SSD / clonazione

**Nuovo comando** del motore `migrazione`, in sola lettura, con l'amministratore. Riconosce la fase: è "dopo" se il
disco di sistema è già SSD/NVMe e il nuovo controllo trova segni di clonazione recente (spazio non allocato, TRIM). Il
tecnico può anche scegliere la fase a mano.

**Fase "prima"** - controlli, ognuno un CCResult:
1. **Disco di sistema:** tipo, modello, dimensione, spazio *usato* di tutte le sue partizioni.
2. **Dischi candidati** (tutti gli altri, anche via USB). Per ognuno il giudizio:
   - "va bene", se la dimensione è ≥ dimensione del disco vecchio;
   - "va bene solo riducendo prima la partizione C:", se è ≥ usato + 10 %;
   - "troppo piccolo", altrimenti.

   Se non c'è nessun candidato collegato: "Collega il nuovo SSD (anche con un adattatore USB)".
3. **Salute del disco vecchio** (da 5.5). Se è CRIT, il consiglio diventa "prima salva un'immagine su un disco
   esterno, poi clona" e la guida mostra quel ramo.
4. **BitLocker** (`Get-BitLockerVolume`). Se è attivo: WARN "Tieni a portata di mano la chiave di ripristino: dopo la
   copia Windows potrebbe chiederla". Sono indicati i posti dove trovarla (account Microsoft, stampa). L'app **non
   mostra** la chiave.
5. **Ibernazione o avvio rapido attivi:** WARN "Prima della copia spegni il PC completamente (Maiusc + Arresta)",
   altrimenti Rescuezilla trova il disco "in uso".
6. **Stile di partizione e avvio** (GPT/UEFI o MBR/BIOS): solo informazione, Rescuezilla li mantiene.

**Guida passo passo** (testi nel motore, mostrati come elenco numerato con caselle di spunta solo visive):
1. Scarica Rescuezilla: bottone "Apri la pagina di Rescuezilla". Apre `https://rescuezilla.com/download` con il nuovo
   comando Tauri `apri_link`, che accetta solo un id da una lista fissa: nessun URL libero dalla UI.
2. Scrivi la ISO su una chiavetta (consigliati Rufus o balenaEtcher, link nella stessa lista).
3. Collega l'SSD, spegni completamente, avvia dalla chiavetta (tasto del menu di avvio: F12/F11/Esc a seconda della
   marca, scritto in base al produttore letto da `Win32_ComputerSystem`).
4. In Rescuezilla scegli "Clone". L'origine è il disco vecchio (modello e dimensione indicati dall'app), la
   destinazione è il nuovo.
5. Spegni, sostituisci o scegli l'SSD come disco di avvio, avvia Windows, riapri VM ClearCheck: "Passaggio a SSD →
   Controlla dopo".

Alternativa citata: lo strumento gratuito del produttore dell'SSD.

**Fase "dopo"** - controlli e correzioni:

| Controllo | Se non va | Azione proposta |
|---|---|---|
| Il disco di sistema è visto come SSD | INFO "Windows non lo ha ancora riconosciuto come SSD" | Nessuna: si spiega di riavviare e rifare il controllo |
| TRIM attivo (valore di registro `DisableDeleteNotification` = 0 in `HKLM\SYSTEM\CurrentControlSet\Control\FileSystem`, leggibile senza amministratore; si cambia con `fsutil behavior set DisableDeleteNotify`) | WARN | `ssd-trim` (nuovo esecutore `trim`, reversibile, sicura) |
| Ottimizzazione unità programmata (attività ScheduledDefrag attiva: sugli SSD fa TRIM, non deframmenta) | WARN | Nessuna nuova: si spiega di non spegnerla |
| Spazio non allocato **subito dopo C:** | WARN "C: non usa tutto l'SSD" | `ssd-estendi-c` (nuovo esecutore `estendi-partizione`, non reversibile, avanzata, solo Tecnico): `Resize-Partition` al massimo supportato |
| Spazio non allocato ma dopo un'altra partizione (es. ripristino) | INFO con spiegazione | Nessuna |
| Allineamento delle partizioni (offset multiplo di 4096) | WARN | Nessuna (solo segnalazione) |

L'uscita di `migrazione` ha anche `correzioni: [ { id, titolo } ]`: le correzioni che i controlli della fase "dopo"
(letti da amministratore) consigliano. Il pannello offre l'unione di queste e delle voci del piano.

**Tessera** in Tecnico: **Passaggio a SSD**, schermata `tecnico-ssd` con due schede, "Prima" e "Dopo".

**Cliente.** Il consiglio esistente "Disco lento: passare a un SSD" in `Get-CCOldPcAdvice` aggiunge "Il tecnico può farlo
con l'assistente di VM ClearCheck".

### 5.7 Interfaccia

- Quattro tessere nuove in Tecnico:
  - Prestazioni;
  - Salute dischi;
  - Ripara Windows;
  - Passaggio a SSD.
- **Riuso:** stessi componenti già esistenti, cioè `schermataModuloApplicabile`, `caselle`, `tabella`, `attesa`,
  `applicatore` e `tabellaEsiti`.
- **Frasi di attesa:** nuovo `FRASI_RIPARA` per le attese lunghe. Il titolo dice la durata stimata, per esempio
  "Riparo Windows (di solito 15-30 minuti)…".
- **Conferma** per le azioni non annullabili: "Questa operazione non si può annullare. Continuare?" con la durata.

### 5.8 Motore e client

**Nuovi comandi CLI:**
- `salute`, non elevato se possibile. Se i contatori richiedono l'amministratore va in `richiede_admin`.
- `migrazione`, con parametro opzionale `-Fase prima|dopo`.

Per entrambi servono la variante `Richiesta` in `crates/motore-client/src/comandi.rs` e la mappatura in
`app/src-tauri/src/comandi.rs`.

**Nuovo comando Tauri `apri_link(id)`:**
- usa `tauri-plugin-opener` (`open_url`), già nelle dipendenze;
- ammette solo gli id `rescuezilla`, `rufus`, `etcher`;
- un id ignoto restituisce un errore.

**Nuovi esecutori e test.**
- Esecutori:
  - `piano-energia`;
  - `ibernazione`;
  - `trim`;
  - `manutenzione`;
  - `estendi-partizione`.

  Tutti con `Get-CCAzioneRipristino` aggiornato per quelli reversibili.
- Test Pester per le parti pure:
  - giudizi disco;
  - giudizi candidati;
  - lettura CBS.log da un file finto;
  - lista fissa delle operazioni;
  - parsing di `powercfg`.

  I comandi di sistema vanno iniettati come scriptblock, come già fatto con `Test-CCFileMancante`.

**Versione.** 0.4.0 in tutti i file della versione: tauri.conf.json, package.json, package-lock.json, Cargo.toml,
Cargo.lock.

**README.** Nuove righe per i comandi `salute` e `migrazione`, e la sezione "Passaggio a SSD".

## 6. Lasciato al costruttore

- I valori HKCU esatti degli effetti visivi. Devono essere valori documentati, uno per azione, annullabili.
- La forma esatta dei testi della guida, nello stile semplice dell'app.
- Come leggere in modo robusto lo spazio recuperabile da `AnalyzeComponentStore` (output localizzato: preferire numeri
  e confronto con soglia; se non si riesce a leggere, proporre comunque l'azione in Tecnico con "spazio non stimato").
- La lista precisa delle voci di Win11Debloat da importare, dentro le esclusioni di 5.2.
- Come riconoscere "portatile" (batteria presente via `Win32_Battery`, o chassis).
- La suddivisione in compiti e l'ordine di costruzione.

## 7. Decisioni prese dopo la rilettura (scelte di Claude, da controllare)

1. **Ripara Windows a catena.**
   - La UI manda prima `ripara-dism` da solo. Se va in errore, SFC **non** parte e si mostra il motivo.
   - Gli errori dell'esecutore `manutenzione` sono lanciati già in italiano, quindi `errore` porta il testo spiegato.
   - Nessun nuovo meccanismo nel motore.
2. **Punto di ripristino.** Le nuove tessere lo chiedono come le altre tessere Tecnico. Se Windows lo rifiuta (uno ogni
   24 ore), vale il comportamento attuale.
3. **Profilo prestazioni.**
   - **Preselezione:** sono preselezionate tutte le azioni `sicura`, più il piano energia sui fissi.
   - **Gruppo:** il gruppo "effetti visivi" è solo il prefisso dell'id: nessun campo nuovo nel catalogo.
   - **Bing:** `prestazioni-bing-start` è un'azione nuova (valore `BingSearchEnabled`, diverso da
     `DisableSearchBoxSuggestions`).
   - **Sintomo:** `lentezza-app-in-background` riceve anche il sintomo "lento".
   - **Ibernazione e avvio rapido:** il conflitto è solo spiegato nel testo, non bloccato.
4. **Amministratore.** `salute` e `migrazione` girano sempre come amministratore (`richiede_admin` vero). Sono righe
   corte, sotto il limite UAC.
5. **Operazioni lunghe.**
   - Non si possono interrompere.
   - Se l'app viene chiusa, il processo continua fino alla fine.
   - L'attesa è solo visiva.
   - Durante l'attesa i bottoni sono già bloccati da `mentreOccupato`.
6. **Fase della migrazione.**
   - La scelta manuale ("Prima" / "Dopo") è il contratto. Il riconoscimento automatico apre solo la scheda "Dopo" se il
     disco di sistema è SSD/NVMe.
   - `ssd-estendi-c` si propone solo se lo spazio libero è subito dopo C:. `Resize-Partition` funziona anche con
     BitLocker attivo.
7. **Dischi.**
   - `Wear` è la "percentuale usata" (anche su NVMe). Se manca, quella regola non si applica.
   - L'INFO "non comunica lo stato" è per disco e compare solo se mancano **tutti** i contatori.
8. **Bloatware.**
   - Le nuove voci seguono le stesse regole delle voci attuali.
   - Non serve verificarle build per build: si propone solo ciò che `Get-AppxPackage` trova installato.
9. **Windows 10.** Widget e Copilot hanno `Esiste` falso sotto la build 22000, quindi non compaiono.
10. **Rilascio.** Si cambia solo la versione, a 0.4.0. Installer e firma restano uguali.
