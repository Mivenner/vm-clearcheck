# VM ClearCheck

Ottimizzazione guidata dei PC Windows — VM Technology.

*Guided Windows PC optimization: it measures your PC, explains each fix, applies only with your confirmation, and lets you undo everything. Italian/English, open source (MIT).*

**Sito:** <https://mivenner.github.io/vm-clearcheck-sito/> · **Scarica:** [ultima versione stabile](https://github.com/Mivenner/vm-clearcheck/releases/latest) · **Wiki:** [guide e FAQ](https://github.com/Mivenner/vm-clearcheck/wiki) · **Licenza:** MIT

VM ClearCheck guarda come va il PC (avvio, memoria, spazio, programmi che partono da soli, rete), propone un piano di
interventi sicuri, li applica solo dopo conferma e permette di tornare indietro. Alla fine produce un report (HTML e JSON)
con il punteggio prima e dopo, quello che e' stato fatto e come annullarlo.

Pensata per chi assiste PC di casa e di clienti: un percorso guidato per i non esperti e una home tecnico con i dati
in tabella per chi fa assistenza. Dalla versione 0.6.0 l'interfaccia, il motore e i rapporti sono **bilingui
italiano/inglese**, con rilevamento automatico della lingua di Windows e selettore manuale.

## Scarica

- **Versione stabile (Latest):** la [0.5.6](https://github.com/Mivenner/vm-clearcheck/releases/tag/v0.5.6), promossa
  dopo la prova completa su PC Windows vero, riavvio incluso. Dalla pagina della release scarichi l'installer
  (`...-setup.exe`) o la versione portatile (`...-portatile.zip`, per la chiavetta).
- **In prova:** la 0.6.6 e' in [pre-release](https://github.com/Mivenner/vm-clearcheck/releases/tag/v0.6.6):
  sara' promossa a Latest solo dopo la prova completa su PC vero, riavvio incluso. Le pre-release non arrivano con l'aggiornamento
  automatico: si installano a mano.
- **Aggiornamenti:** l'app installata con licenza Casa o Tecnico controlla le nuove versioni solo quando premi
  **Cerca aggiornamenti** (mai da sola), leggendo `latest.json` dalle release di questo repository.

Gli eseguibili non sono ancora firmati con certificato Authenticode: Windows SmartScreen puo' mostrare un avviso
all'avvio. La firma e' in preparazione (vedi [Code signing policy](#code-signing-policy)).

## Livelli e prezzi

| Livello | Per chi | Prezzo (IVA inclusa) |
|---|---|---|
| **Gratis** | Chiunque: percorso guidato, azioni sicure, report semplice | 0 € |
| **Casa** | Persona di casa, 1–3 PC della famiglia: strumenti avanzati, senza scadenza | 29,90 € una tantum |
| **Tecnico** | Tecnici e negozi: piano completo, rete avanzata, report col nome del tecnico, uso su PC di clienti senza limite | 59 €/anno |

Con **VM Migration Suite** (migrazione completa da un PC all'altro): Casa 39,90 € una tantum per una migrazione,
Tecnico 99 €/anno con migrazioni illimitate. **Bundle** ClearCheck + Migration Suite: 59,90 € (Casa) e 129 €/anno
(Tecnico), con un unico file di licenza per entrambi i prodotti. Dettaglio delle funzioni per livello in
[Livelli](#livelli); l'acquisto online sara' attivato sul [sito](https://mivenner.github.io/vm-clearcheck-sito/).

## Requisiti

- Windows 10 1809 o Windows 11, 64 bit (x64).
- WebView2 (gia' presente in Windows 11 e nei Windows 10 aggiornati; se manca, l'installer lo scarica da Microsoft).
- Diritti di amministratore solo quando servono: applicare e annullare le modifiche, creare il report, importare la
  licenza. L'app parte senza privilegi e Windows chiede il permesso (UAC) al momento giusto.
- Nessun dato esce dal PC: le uniche connessioni sono le prove di rete avviate dall'utente e il controllo
  aggiornamenti su richiesta.

## Sicurezza e metodo

- **Punto di ripristino** di Windows creato prima della prima modifica (attesa massima 3 minuti; se non riesce, lo
  dice e prosegue: l'annullamento dallo Storico resta valido).
- **Stato salvato prima di toccare il sistema**: ogni azione reversibile registra lo stato di partenza; dallo
  **Storico** si annulla la singola azione o l'intera sessione. Le azioni non annullabili (disinstallazioni,
  pulizia file, azzeramenti di rete) sono mostrate prima, con il loro effetto, e richiedono conferma esplicita.
- **Azzeramenti di rete con rete di sicurezza**: prima di un reset Winsock o TCP/IP l'app fotografa la
  configurazione manuale (IP statico, gateway, DNS, proxy), dopo il reset la riapplica e la verifica, e al primo
  accesso dopo il riavvio ricontrolla che l'indirizzo ci sia davvero. Se qualcosa non torna, dichiara l'errore in
  chiaro con i valori da reinserire a mano.
- **Nessuna promozione senza prova su PC vero**: una versione diventa Latest solo dopo una prova completa superata
  su un PC Windows vero, riavvio incluso. Le versioni che non la superano restano Pre-release.
- **Rapporti veritieri**: ogni sessione produce un rapporto con cosa e' stato fatto, cosa e' fallito e come
  annullarlo. Dalla 0.6.0 il rapporto nomina le operazioni pianificate sospette (nome, percorso, eseguibile) invece
  di limitarsi a contarle.

## Case history

Casi reali dalle prove su PC veri, ricostruiti dai rapporti dell'app:

- **L'IP statico che spariva**: tre prove fallite (0.5.3→0.5.5) per tre cause diverse — riapplicazione saltata,
  verifica che si fidava dello stato prima del riavvio, rotta predefinita gia' presente — corrette nella 0.5.6 e
  verificate con la riprova decisiva superata.
- **Il PC cliente compromesso**: una diagnosi che ha distinto, con prove, una compromissione preesistente da un
  effetto dell'app (caso anonimizzato).
- **Il falso allarme MisuraDopo**: l'app segnalava la propria operazione post-riavvio come sospetta; corretta
  riconoscendola dal percorso del motore installato, cosi' un'imitazione resta segnalata.
- **La scheda-energia validata** sul PC vero, con la fonte di verita' giusta per decidere se l'azione entra nel piano.

Il racconto completo, con diagnosi e correzioni, e' in [docs/case-history.md](docs/case-history.md).

## Gli altri strumenti VM Technology

- **VM Migration Suite** — migrazione completa da un PC Windows all'altro (programmi, impostazioni, file), con
  canale cifrato in rete locale e controllo delle versioni dei programmi.
- Gli altri strumenti della famiglia `vm-*` (controlli di rete, salute del sistema, toolkit per server e
  virtualizzazione) sono gratuiti e presentati sul [sito](https://mivenner.github.io/vm-clearcheck-sito/).

## Cos'e' (in dettaglio)

Questo repository contiene l'app (vedi [App](#app)) e il motore: una riga di comando PowerShell che risponde sempre con una busta JSON. Compatibile
con Windows 10 1809 e Windows 11 (x64), Windows PowerShell 5.1 e PowerShell 7. Nessun dato esce dal PC: le uniche
connessioni sono le prove di rete, complete nei comandi `rete` e `monitora` e una prova rapida (due siti noti) dentro
`misura`, `punteggio`, `applica` e `misura-dopo`.

## App

L'app (Windows, 64 bit) e' l'interfaccia grafica del motore: chi la usa non vede mai la riga di comando.

### Installazione

L'installer si scarica dalle [release](https://github.com/Mivenner/vm-clearcheck/releases):

1. apri la [release Latest](https://github.com/Mivenner/vm-clearcheck/releases/latest) e scarica il file
   `VM.ClearCheck_<versione>_x64-setup.exe` (oppure lo zip portatile, vedi sotto);
2. avvia il file `...-setup.exe` (servono i diritti di amministratore: l'installazione e' per tutti gli utenti del PC).
   Il programma si installa in `C:\Program Files\VM ClearCheck\`. Dalla 0.6.0 la lingua (italiano o inglese) segue
   quella di Windows e si puo' cambiare nell'app;
3. se manca WebView2 (gia' presente in Windows 11 e nei Windows 10 aggiornati) l'installer lo scarica e lo installa: serve la rete.

La disinstallazione non cancella mai `%ProgramData%\VM ClearCheck\`: li' ci sono i backup per annullare le modifiche.

**Se manca WebView2** (installata o portatile, per esempio su un Windows 10 mai aggiornato), all'avvio non si apre la
finestra ma un dialogo di Windows con tre scelte: **Si'** apre la pagina di Microsoft per installare WebView2 (serve
internet; poi riapri l'app); **No** crea subito un report del PC senza interfaccia (misura e diagnosi, nessuna modifica:
Windows chiede il permesso di amministratore, ci vuole circa un minuto) e lo apre nel browser, e nella versione
portatile lo copia anche sulla chiavetta; **Annulla** esce senza fare nulla.

### Versione portatile

Per la chiavetta: dalla stessa release scarica `vm-clearcheck-<versione>-portatile.zip` ed estrailo in una cartella, anche su una chiavetta. Dentro ci sono
`vm-clearcheck.exe`, la cartella `motore\`, il file vuoto `portatile` e `LEGGIMI.txt`: devono restare insieme, nella stessa cartella.
Senza `motore\` accanto l'app non funziona; senza il file `portatile` non lavora in modalita' portatile. I report si copiano anche
in `dati\report\` accanto all'exe. Non cerca aggiornamenti.

### Firma del codice

La prima versione esce non firmata (Windows SmartScreen puo' mostrare un avviso). La pipeline e' gia' pronta: `scripts/firma.ps1` e' il
`signCommand` di Tauri e, senza segreti, scrive `Firma non configurata: <file> non firmato.` e non fa nulla. Per attivare la firma, in
GitHub imposta i segreti del repository (Settings, Secrets and variables, Actions):

- `VMCC_FIRMA` = `1` (accende la firma);
- `VMCC_FIRMA_TIMESTAMP` = l'indirizzo del server di marca temporale (per Azure Artifact Signing, `http://timestamp.acs.microsoft.com`);
- `VMCC_FIRMA_ARGOMENTI` = gli argomenti di `signtool` per il certificato o per Azure Artifact Signing (per esempio `/f certificato.pfx /p password`,
  oppure `/dlib ... /dmdf ...`); `signtool` deve essere disponibile sul runner. `VMCC_FIRMA_ARGOMENTI` si divide sugli spazi: gli argomenti non possono contenere spazi (niente percorsi con spazi). Con `VMCC_FIRMA=1`, se `signtool` manca, il timestamp e' vuoto o la firma fallisce, la build fallisce.

`firma.ps1` lancia `signtool sign /fd sha256 /tr <timestamp> /td sha256 <argomenti> <file>` e restituisce il codice di `signtool`.

Sul runner `windows-2022` i segreti non bastano: servono due passi in piu' nei workflow (`app.yml` e `release.yml`),
prima della build.

1. **`signtool` nel PATH.** Non c'e' di base: sta nel Windows SDK, in `C:\Program Files (x86)\Windows Kits\10\bin\<versione>\x64\`.
   Un passo PowerShell lo aggiunge al PATH dei passi successivi:
   ```powershell
   $sdk = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\10.*\x64\signtool.exe' |
     Sort-Object FullName -Descending | Select-Object -First 1
   $sdk.DirectoryName >> $env:GITHUB_PATH
   ```
2. **Il certificato sul runner** (solo con un file `.pfx`, non con Azure Artifact Signing). Il `.pfx` non va nel
   repository: salvalo in base64 nel segreto `VMCC_FIRMA_PFX` (per esempio con
   `[Convert]::ToBase64String([IO.File]::ReadAllBytes('certificato.pfx'))`) e ricrealo in `RUNNER_TEMP`:
   ```powershell
   $pfx = Join-Path $env:RUNNER_TEMP 'certificato.pfx'
   [IO.File]::WriteAllBytes($pfx, [Convert]::FromBase64String($env:VMCC_FIRMA_PFX))
   ```
   con `env: VMCC_FIRMA_PFX: ${{ secrets.VMCC_FIRMA_PFX }}` sul passo. Poi in `VMCC_FIRMA_ARGOMENTI` usa il percorso
   intero: `RUNNER_TEMP` sui runner di GitHub e' di solito `D:\a\_temp` (senza spazi), quindi per esempio `/f D:\a\_temp\certificato.pfx /p <password>`.

### Aggiornamenti

Solo con una licenza **Casa** o **Tecnico** e solo nell'app installata (mai nella portatile): nella home del livello
c'e' la tessera **Aggiornamenti**. L'app non controlla mai da sola: si collega a GitHub solo quando premi **Cerca aggiornamenti**.
Se c'e' una versione nuova la mostra con le note; **Installa e riavvia** (dopo una conferma) scarica il pacchetto,
ne verifica la firma, lo installa e riapre l'app. I pacchetti vengono da GitHub Releases
(`https://github.com/Mivenner/vm-clearcheck/releases/latest/download/latest.json`) e sono firmati con la chiave
dell'updater di Tauri: un pacchetto con una firma diversa viene rifiutato.

Finche' in `app/src-tauri/tauri.conf.json` la chiave pubblica (`plugins.updater.pubkey`) e' vuota, la tessera non
compare e i comandi rispondono `Aggiornamenti non disponibili in questa versione.` Per attivarli (una volta sola):

1. genera la coppia di chiavi **fuori dal repository**, con una password:
   `cd app && npx tauri signer generate -w C:\chiavi\vmcc-updater.key` (il percorso e' un esempio: non dentro il repository);
2. in GitHub (Settings, Secrets and variables, Actions) crea i segreti `TAURI_SIGNING_PRIVATE_KEY` (il contenuto del
   file `.key`, la chiave privata) e `TAURI_SIGNING_PRIVATE_KEY_PASSWORD` (la password scelta). La chiave privata non
   va mai nel repository;
3. incolla la chiave pubblica (il contenuto del file `.key.pub`) in `plugins.updater.pubkey` di
   `app/src-tauri/tauri.conf.json` e fai il commit: la chiave pubblica non e' un segreto.

I pacchetti per l'updater (`.sig` e `latest.json`) li prepara il workflow di rilascio, che usa i due segreti; la
build normale dell'app non li crea (`bundle.createUpdaterArtifacts` e' `false` in `tauri.conf.json`, perche' senza
`TAURI_SIGNING_PRIVATE_KEY` la build fallirebbe).

### Gratis, Casa e Tecnico

- **Gratis** (sempre all'avvio, se non c'e' una licenza valida): un percorso guidato per chi non e' esperto. Mike
  misura il PC, fa qualche domanda, propone solo azioni sicure e le applica dopo una conferma (una seconda conferma per
  quelle che non si possono annullare). Alla fine mostra prima/dopo con i numeri e prepara il report semplice.
- **Casa** (con una licenza Casa valida): la home **Strumenti** con le tessere Avvio, Programmi (consultazione),
  Pulizia, **Prestazioni**, **Salute dischi**, **Ripara Windows**, **Passaggio a SSD** e Aggiornamenti, piu' lo Storico.
  Il percorso guidato resta quello con le sole azioni sicure: le azioni avanzate di Casa si raggiungono dalle tessere.
- **Tecnico** (con una licenza Tecnico valida): la home **Home tecnico** con un riquadro per ogni modulo (misura e
  punteggio, piano completo con tutti i livelli, avvio, programmi, pulizia, rete con monitoraggio, registro, consigli,
  report, storico), piu' le quattro tessere della 0.4.0. I dati sono in tabelle: un clic sull'intestazione ordina, un
  secondo clic inverte. Nel report il nome del tecnico viene dalla licenza e non si puo' scrivere a mano; si scrive
  solo il nome del cliente (massimo 80 caratteri). Resta disponibile anche il percorso guidato, con il piano completo.
- **Storico** (a ogni livello): le sessioni di modifiche dalla piu' recente, con **Annulla tutta la
  sessione** o **Annulla** sulla singola voce, sempre dopo una conferma. Le voci che non si possono annullare (per
  esempio i file cancellati dalla pulizia) sono segnate "non annullabile". Quando la misura "dopo" e' stata fatta dopo il
  riavvio, lo storico mostra il confronto prima/dopo di quella sessione.

**Dopo il riavvio.** Quando un'applicazione chiede la misura "dopo" al prossimo accesso, l'app installata si riapre da
sola, una volta, dopo il riavvio e l'accesso dell'utente, sulla schermata **Prima e dopo il riavvio**: aspetta che
la misura sia finita (ricontrolla ogni 15 secondi) e mostra il confronto. Se dopo un quarto d'ora la misura non e' ancora pronta,
lo dice e offre **Apri lo Storico**, dove il confronto compare appena e' completo. La versione portatile non si riapre da sola
(la chiavetta potrebbe non essere inserita): la misura "dopo" si fa lo stesso, e il confronto si trova nello Storico
alla prossima apertura dell'app.

### Sbloccare Casa e Tecnico

In alto c'e' il badge del livello: `Gratis`, `Casa: <nome>` oppure `Tecnico: <nome> (fino al <scadenza>)`. Per
sbloccare un livello a pagamento:

- metti il file `casa.lic` o `tecnico.lic` **accanto a `vm-clearcheck.exe`** (per esempio sulla chiavetta) e riapri
  l'app; oppure
- premi **Sblocca di piu'...** accanto al badge: la schermata spiega i tre livelli e con **Ho gia' una licenza**
  scegli il file `.lic`. L'app lo importa in `%ProgramData%\VM ClearCheck\licenze\` come `casa.lic` o `tecnico.lic`
  secondo i permessi della licenza (chiede il permesso di amministratore) e passa subito al nuovo livello.

L'app cerca le licenze prima accanto all'eseguibile, poi in `%ProgramData%\VM ClearCheck\licenze\`, e usa la valida
di livello piu' alto: una Tecnico scaduta con una Casa valida fa tornare l'app a Casa, con un avviso che lo spiega.
Una licenza scaduta o non valida senza ripiego lascia l'app in Gratis e il motivo compare in un avviso sotto la
barra. Come si emettono le licenze e' spiegato in [Licenze tecnico](#licenze-tecnico).

### Dati e permessi

- Sessioni, misure, report e licenze importate stanno in `%ProgramData%\VM ClearCheck\` (vedi [Dati e test](#dati-e-test)).
  Nessun dato esce dal PC.
- L'app parte **senza** diritti di amministratore. Windows chiede il permesso (UAC) solo quando serve davvero:
  applicare le modifiche, annullarle (ripristino), creare il report e importare la licenza. Se il permesso viene
  negato non cambia nulla e l'app lo dice. Una licenza non valida (firma, date) viene rifiutata subito, con il
  motivo, senza chiedere il permesso.
- Senza diritti di amministratore l'app non crea e non scrive la cartella dati: le misure fatte prima di applicare
  restano nell'app. Quando applica, l'app passa al motore la misura "prima" che ha mostrato al cliente (un file
  temporaneo in `%LOCALAPPDATA%\VM ClearCheck\`, come il profilo delle risposte, cancellato subito dopo), cosi' il
  confronto prima/dopo usa gli stessi numeri visti sullo schermo e non serve misurare di nuovo.

### Rilasci

I rilasci li crea Mike da GitHub, mai a mano dalla riga di comando:

1. porta `version` al numero del rilascio in **tutti e sei** i punti: `app/package.json`,
   `app/src-tauri/tauri.conf.json`, `app/src-tauri/Cargo.toml` (da qui l'app prende la versione che mostra),
   `engine/core/Output.ps1`, `engine/VMClearCheck.psd1` e `app/package-lock.json` (con `npm install` in `app/` si
   aggiorna anche `app/package-lock.json`; `Cargo.lock` si aggiorna da solo alla prima build). Un test
   (`versione_uguale_in_tutti_i_file`) fallisce se non sono uguali. Poi fai il commit;
2. in GitHub: Releases, **Draft a new release**, scrivi un tag nuovo `vX.Y.Z` (per esempio `v0.3.0`), spunta
   **Set as a pre-release** e **Publish release**. Il tag nasce solo alla pubblicazione (con "Save draft" non succede
   nulla) e la sua creazione fa partire il workflow `Rilascio` (`.github/workflows/release.yml`);
3. il workflow controlla che il tag senza la `v` sia uguale a `version` dei tre file (altrimenti si ferma con `La
   versione del tag (X) non corrisponde a <file> (Y).`), esegue tutti i test (Rust, interfaccia e motore), costruisce l'installer NSIS e **allega a quel
   rilascio** l'installer, lo zip portatile `vm-clearcheck-<versione>-portatile.zip` e, solo se esiste il segreto
   `TAURI_SIGNING_PRIVATE_KEY`, anche i pacchetti dell'updater (`.sig` e `latest.json`). Senza quel segreto la build
   funziona lo stesso, senza `latest.json`;
4. controlla gli allegati e le note, poi togli la spunta di pre-release: da quel momento il rilascio e' il piu'
   recente (`releases/latest`) e l'updater lo vede. Finche' e' pre-release nessuna app installata lo trova. Gli
   eseguibili restano non firmati finche' non configuri i segreti `VMCC_FIRMA*` (vedi "Firma del codice").

Avviare il workflow a mano (Actions, Rilascio, Run workflow) con `prova` spento serve solo per rifare gli allegati di un
tag che esiste gia': se il tag non esiste fallisce con `Il tag vX non esiste: crealo prima su GitHub.`

Un push che modifica `release.yml` su un ramo `claude/**` fa solo una prova: costruisce e controlla le versioni, senza
creare rilasci ne' caricare file.

### Non ancora pronto

Restano da fare, e dipendono da Mike:

- la firma digitale dell'eseguibile (fino ad allora Windows SmartScreen puo' mostrare un avviso all'avvio);
- la prova completa su PC vero della 0.6.0 bilingue (in corso; la 0.5.6 ha gia' superato la sua riprova decisiva
  ed e' la Latest) e alcune prove a mano residue (estensione di C: con BitLocker attivo, SFC con un riavvio in attesa);
- il negozio: gli indirizzi `NEGOZIO_CASA` e `NEGOZIO_TECNICO` in `app/src-tauri/src/comandi.rs` sono vuoti, quindi
  i pulsanti di acquisto non compaiono.

Le chiavi sono gia' configurate: la chiave pubblica delle licenze e' in `crates/licenza/chiave-pubblica.txt` e
quella dell'updater in `app/src-tauri/tauri.conf.json`; il workflow di rilascio produce `latest.json` firmato.

## Livelli

L'app ha tre livelli di licenza: **Gratis**, **Casa** e **Tecnico**. Lo Storico e' disponibile a tutti, anche in Gratis.

| | Gratis | Casa | Tecnico |
|---|---|---|---|
| Per chi | Chiunque | Persona di casa, 1-3 PC della famiglia | Tecnici, negozi, piccole aziende |
| Durata licenza | - | Senza scadenza (aggiornamenti compresi) | 12 mesi, poi torna Casa/Gratis |
| Colloquio, piano e azioni sicure (Cliente di oggi) | si' | si' | si' |
| Punteggio prima/dopo e report semplice | si' | si' | si' |
| Prestazioni (profilo, app inutili, pulizia profonda) | - | si' | si' |
| Salute dischi | - | si' | si' |
| Ripara Windows (DISM, SFC) | - | si' | si' |
| Passaggio a SSD | - | si' | si' |
| Avvio, Programmi, Pulizia dettagliata | - | si' | si' |
| Storico | si' | si' | si' |
| Piano completo con azioni avanzate, Registro, Rete avanzata | - | - | si' |
| Misura con i numeri, Consigli tecnici | - | - | si' |
| Report col nome del tecnico e del cliente, storico di piu' PC | - | - | si' |
| Uso su PC di clienti | - | no (licenza personale) | si', senza limite |

Le azioni lunghe (DISM, SFC, pulizia dei componenti) non compaiono mai nel percorso guidato. Nelle schermate del Tecnico
hanno l'etichetta "Lunga: fino a un'ora".

Prezzi (IVA inclusa): Casa 29,90 € una tantum, Tecnico 59 €/anno. Bundle con VM Migration Suite: 59,90 € (Casa) e
129 €/anno (Tecnico). L'acquisto online sara' attivato sul [sito](https://mivenner.github.io/vm-clearcheck-sito/).

## La riga di comando

    powershell -NoProfile -ExecutionPolicy Bypass -File engine\clearcheck.ps1 -Comando <comando> [opzioni]

La busta JSON ha sempre questa forma: `strumento`, `versione`, `comando`, `ok`, `dati`, `errori`, `avvisi`.

| Comando | Cosa fa | Amministratore |
|---|---|---|
| `versione` | versione del motore, di PowerShell e di Windows | no |
| `domande` | le domande per capire il PC (con risposta suggerita dal rilevamento automatico) | no |
| `profilo-auto` | rileva da solo stampanti, Bluetooth, dominio, VPN, touch, condivisioni, desktop remoto | no |
| `piano` | elenco delle azioni proposte; `-Modalita cliente` (solo sicure), `casa` (sicure e avanzate dei moduli di Casa) o `tecnico`; `-Profilo file.json`. Ogni voce dice se e' `annullabile`; la pulizia anche `file` e `byte` | no |
| `applica` | applica le azioni indicate con `-Azioni id1,id2`; `-Profilo file.json`; `-MisuraPrima file.json` (facoltativo, percorso completo): la misura "prima" gia' fatta (quella che l'app ha mostrato), usata al posto di rifarla se ha meno di 2 ore. Il file e' trattato come dati non fidati: se ne prendono solo la data e i numeri, controllati; se non va bene c'e' un avviso e il PC si misura di nuovo | si' |
| `ripristina` | annulla una sessione (`-Sessione`) o una sola azione (`-Voce`) | si' |
| `importa-licenza` | copia il file di licenza (`-Licenza file`, al massimo 16 KB, oggetto JSON con `formato` uguale al numero `1` e i testi `licenza` e `firma`, come lo scrive `nuova-licenza`) in `%ProgramData%\VM ClearCheck\licenze\casa.lic` o `tecnico.lic` secondo `-Livello casa` o `tecnico` (predefinito `tecnico`); la firma non si verifica qui (la verifica l'app, prima di chiedere il permesso e a ogni lettura) | si' |
| `sessioni` | storico delle sessioni, con le azioni "non annullabili" segnate | no |
| `misura` | misura del PC (`-Secondi 30`); salvata in `misure\` solo da amministratore (`salvata: true`) | no |
| `misura-dopo` | misura dopo il riavvio, salvata in tutte le sessioni in attesa (o in quella di `-Sessione`); la lancia da sola l'attivita' programmata | no |
| `punteggio` | misura e punteggio da 0 a 100 con le penalita' | no |
| `salute` | stato dei dischi (usura, temperatura, errori) e integrita' di Windows | si' |
| `migrazione` | assistente per il passaggio a SSD: `-Fase prima` (controlli e passi prima della copia) o `-Fase dopo` (controlli e correzioni dopo); `-Fase` e' facoltativo: senza, il motore sceglie `dopo` se il disco di sistema e' gia' un SSD, altrimenti `prima` | si' |
| `consigli` | consigli per PC vecchi (disco lento, poca memoria, batteria) | no |
| `avvio` | programmi e attivita' che partono con il PC | no |
| `programmi` | programmi installati e app di Windows rimovibili | no |
| `pulizia` | cosa si puo' pulire e quanto spazio si libera (non cancella nulla) | no |
| `registro` | voci di registro orfane (avvio, programmi installati, percorsi delle app che puntano a file spariti) o sospette (non cancella nulla). In `piano -Modalita tecnico` ognuna diventa un'azione `registro-elimina`, avanzata e annullabile: prima di eliminare se ne salva una copia completa nella sessione | no |
| `rete` | diagnosi della rete (`-Completa` per le prove lunghe) | no |
| `monitora` | monitoraggio della rete nel tempo (`-Minuti 5 -Intervallo 30`); il CSV dei campioni va in `report\` da amministratore, altrimenti in `%LOCALAPPDATA%\VM ClearCheck\monitor\` | no |
| `report` | report HTML e JSON di una sessione; `-Cliente`, `-Tecnico`, `-Semplice` (scrive nella cartella dati protetta) | si' |
| `report-diagnosi` | misura il PC, fa la diagnosi rapida della rete e i consigli e ne fa il report, senza cambiare nulla (crea una sessione senza voci); `-Cliente`, `-Tecnico`, `-Semplice`, `-Secondi` | si' |

Esempi:

    # profilo con un sintomo e piano per il cliente
    '{"etichette":[],"sintomi":["avvio"]}' | Set-Content profilo.json
    powershell -NoProfile -File engine\clearcheck.ps1 -Comando piano -Modalita cliente -Profilo profilo.json

    # applicare due azioni del piano (da amministratore)
    powershell -NoProfile -File engine\clearcheck.ps1 -Comando applica -Profilo profilo.json -Azioni popup-cdm-338389,servizio-fax

    # report per il cliente, senza dettagli tecnici
    powershell -NoProfile -File engine\clearcheck.ps1 -Comando report -Sessione 20261204-101500-ab12 -Cliente "Mario Rossi" -Semplice

    # tornare indietro
    powershell -NoProfile -File engine\clearcheck.ps1 -Comando ripristina -Sessione 20261204-101500-ab12

I report finiscono in `%ProgramData%\VM ClearCheck\report\` come `<computer>_<data>.html` e `.json`. Gli id di sessione
hanno il formato `AAAAMMGG-OOMMSS-xxxx`; un id diverso viene rifiutato.

### Uscita su file

Con `-Out <guid>` la busta JSON viene scritta, oltre che su stdout, anche in `<cartella dati>\uscite\<guid>.json`
(UTF-8 senza BOM). Serve all'app, che lancia il motore con i diritti di amministratore e legge il risultato dal file.
Il valore deve essere un GUID (`xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`): altrimenti il comando esce con 3 e
`Parametro -Out non valido.` senza fare altro. La cartella `uscite` eredita i permessi della cartella dati (gli utenti
leggono soltanto) e a ogni scrittura si cancellano i file piu' vecchi di un'ora (un file `.continua`, dopo 24 ore).

Con `applica` e `-Out` il motore scrive anche `uscite\<guid>.avanzamento.json` (fase, N di M, titolo, tipo) e
`uscite\<guid>.continua`. Chi usa l'app puo' soltanto cancellare `.continua`: cancellarlo ferma la sessione prima della
modifica successiva. Entrambi i file spariscono a fine sessione.

### Codici d'uscita

- `0` tutto a posto
- `1` ci sono avvisi (nei comandi di diagnosi: almeno un avviso; in `applica` e `ripristina`: qualche azione non riuscita)
- `2` ci sono problemi (nei comandi di diagnosi: almeno un problema grave)
- `3` errore dello strumento: parametro mancante o sbagliato, id non valido, mancano i diritti di amministratore, comando
  sconosciuto, oppure (in `applica` e `ripristina`) la cartella dati non si puo' proteggere. Anche in questo caso c'e'
  sempre la busta JSON, con `ok: false` e il motivo in `errori`.

Gli avvisi del motore (per esempio una misura non salvata, una fonte del piano non disponibile) non finiscono mai su
stdout fuori dal JSON: sono nel campo `avvisi` della busta.

## Passaggio a SSD

Nella modalita' Tecnico il riquadro **Passaggio a SSD** (comando `migrazione`) accompagna la sostituzione del disco.

- `-Fase` e' facoltativo: senza, il motore sceglie da solo (`dopo` se il disco di sistema e' gia' un SSD, altrimenti `prima`).
- **Prima** mostra il disco di sistema (tipo, dimensione e spazio usato), i dischi nuovi collegati con il giudizio sulla
  dimensione (va bene, va bene solo riducendo prima C:, troppo piccolo), la salute del disco vecchio, BitLocker (la chiave
  di ripristino non si mostra mai), ibernazione e avvio rapido, lo stile di partizione e il tipo di avvio (GPT/UEFI o
  MBR/BIOS); poi i passi per la copia.
- **Dopo** controlla che Windows veda il disco di sistema come SSD, il TRIM, l'attivita' di ottimizzazione delle unita',
  lo spazio non allocato subito dopo C: (con la correzione che allarga C:) e l'allineamento delle partizioni. Le
  correzioni consigliate (attiva TRIM, allarga C:) sono nel campo `correzioni` e si applicano con `applica`.
- La copia del disco si fa con **Rescuezilla** da una chiavetta USB di avvio, fuori da Windows: l'app guida i passi ma non copia nulla.
- L'app non mostra mai la chiave di ripristino di BitLocker e non scarica nulla: Rescuezilla si prepara a parte.

L'elenco delle app dello Store viene da Win11Debloat (licenza MIT): vedi [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Le garanzie

**Cosa si annulla.** Ogni azione reversibile (impostazioni di registro, servizi, programmi all'avvio, attivita'
pianificate, scheda di rete) salva lo stato di partenza su disco *prima* di toccare il sistema. `ripristina` riporta
tutto com'era; anche un'azione fallita a meta' torna allo stato di partenza, se era stato salvato. Il ripristino non si
fida del file di sessione: le azioni del catalogo si rileggono dal catalogo e le altre si controllano (niente servizi
protetti, solo il file hosts di Windows, solo chiavi di registro del catalogo). Prima della prima azione `applica` crea anche un punto di ripristino di Windows; se la protezione del
sistema e' disattivata o Windows rifiuta (uno ogni 24 ore), la sessione registra `punto_ripristino: false` con il
motivo e si prosegue: il ripristino di VM ClearCheck resta valido.
Il punto di ripristino aspetta al massimo 3 minuti; poi la sessione prosegue e le modifiche si annullano comunque dallo Storico.
"Ferma" non interrompe mai una modifica a meta': la sessione si ferma prima della modifica successiva.

**Cosa non si annulla.** Le app dello Store rimosse (`appx`), i programmi disinstallati (`disinstalla`), la pulizia dei
file (`pulizia`) e gli azzeramenti di rete (`rete-reset`). Sono segnati "non annullabile" nel report e nello storico.
Le prime due categorie sicure, app e pulizia, sono permesse solo con la regola **mostrato prima e confermato**: il
piano le elenca con il loro effetto (quale app con il suo nome; per la pulizia `file` e `byte`, cioe' quanti file e
quanto spazio) con `annullabile: false`, e si applicano solo se indicate esplicitamente in `-Azioni`. Un'app dello Store
e' sicura solo se e' arrivata con Windows (pacchetto predisposto); le altre, che il cliente puo' aver installato
apposta, sono solo per il tecnico.

**Applicare e ripristinare richiedono amministratore.** Senza, codice 3 e nessuna modifica. Codice 3 anche se, da
amministratore, la cartella dati non si puo' proteggere.

**Utente diverso.** Se chi esegue come amministratore non e' l'utente collegato al PC, le azioni sull'utente (segnate
`hkcu: true` nel piano: impostazioni dell'utente, app dello Store, pulizia dei file dell'utente e del Cestino)
cambierebbero l'utente sbagliato: `piano` e `applica` lo segnalano negli `avvisi` della busta. `applica` senza
`-Profilo` lo segnala negli avvisi e salva comunque nella sessione il profilo usato.

**Misura dopo.** Se un'azione richiede il riavvio, o e' cambiato un servizio o l'avvio, `applica` lascia la sessione
in attesa (`misura_dopo_attesa: true`) e programma un'attivita' che al prossimo accesso misura il PC, salva la misura in
tutte le sessioni in attesa e si cancella da sola. Altrimenti `applica` prende subito una misura breve. Il report dice
quale delle due cose e' successa.

### Cosa non viene mai toccato

- Nessun servizio viene eliminato. Mai disattivati ne' cambiati nell'avvio: `WinDefend`, `wscsvc`, `mpssvc`, `BFE`,
  `wuauserv`, `UsoSvc`, `Audiosrv`, `AudioEndpointBuilder`, `Dhcp`, `Dnscache`, `NlaSvc`, `nsi`, `LanmanWorkstation`,
  `Wcmsvc`, `WlanSvc`, `CryptSvc`, `EventLog`, `RpcSs`, `Schedule`, `Winmgmt` (il catalogo e il ripristino vengono
  controllati contro questo elenco). Unica eccezione temporanea: la pulizia degli aggiornamenti gia' scaricati
  (`wu-cache`) ferma per un momento `wuauserv` e `bits`, se erano in funzione, e li riavvia subito dopo.
- La pulizia non tocca Download, Documenti, Desktop e le cache dei browser. Rifiuta anche una cartella di partenza
  pericolosa (la radice di un disco, il profilo, una cartella dell'utente come Documenti o OneDrive, o un `TEMP` che non
  si chiama Temp/Tmp): quel bersaglio non viene proposto e non si applica.
- Le azioni "sicure" (le uniche visibili al cliente) non cambiano impostazioni di rete, sicurezza o aggiornamenti: sulla
  rete svuotano solo le memorie DNS e ARP, che si ricostruiscono da sole. Toccano dati in due casi, entrambi mostrati
  prima e confermati come dice la specifica (par. 9): la pulizia dei file (temporanei e cache) e lo svuotamento del
  Cestino.
- Nessun dato viene inviato in rete.

## Dati e test

I dati stanno in `%ProgramData%\VM ClearCheck\` (`sessioni\`, `misure\`, `report\`, `motore\`), cartella che deve
essere degli Amministratori e scrivibile solo da loro e da SYSTEM (gli utenti normali leggono soltanto). Senza
diritti di amministratore il motore non la crea e non ci scrive mai (le letture trovano una cartella vuota o
assente; una misura fatta senza diritti non si salva e non da' avvisi): nasce solo dal motore elevato, gia'
protetta. Da
amministratore il motore la apre senza seguire collegamenti, ne controlla il proprietario e la tiene bloccata
(non si puo' rinominare ne' sostituire) finche' lavora; poi sistema tutto quello che contiene, elemento per
elemento (proprietario Amministratori, nessuna regola aggiunta), e si ferma se trova junction, link, hard link o
elementi che non sono del programma. Se la cartella c'e' ma non e' degli Amministratori (per esempio l'ha creata un
utente normale) o e' un collegamento, viene messa da parte cosi' com'e', rinominata in
`VM ClearCheck.non-attendibile-<data-ora>`, e non viene piu' letta (sessioni e misure al suo interno non si
usano); al suo posto se ne crea una nuova, gia' protetta nel momento della creazione. Si sposta con la variabile
d'ambiente `VMCC_DATA` (la usano i test), ma da amministratore una cartella scelta cosi' si usa solo se: non e' la
radice di un disco o di una condivisione, non e' dentro o sopra `Windows`, `Programmi`, il profilo dell'utente o le
sue cartelle (Desktop, Documenti, Download...); tutte le cartelle sopra di lei, fino al disco, sono di
Amministratori, SYSTEM o TrustedInstaller e non sono collegamenti; se esiste gia', e' degli Amministratori e
contiene solo le sottocartelle del programma. Una `VMCC_DATA` che non rispetta queste regole non viene mai spostata
ne' toccata e non viene creata: le letture avvisano e `applica`/`ripristina` escono con 3. Il test dei diritti di
amministratore si simula con `VMCC_FORCE_NONADMIN=1`; `VMCC_HOSTS` e `VMCC_TCPIP` indicano ai test un file hosts e una
chiave Tcpip di prova (anche il ripristino accetta solo quelli configurati). I test (Pester 5) girano su Windows con GitHub Actions
(`.github/workflows/motore.yml`).

## Licenze tecnico

Le licenze si emettono con lo strumento `nuova-licenza` (`cargo run -p nuova-licenza -- <comando>`); l'app le verifica offline con la chiave pubblica incorporata.

1. **Una sola volta, genera le chiavi fuori dal repository** (lo strumento rifiuta qualunque cartella dentro un repository git):
   `nuova-licenza genera-chiavi --cartella <DIR>` crea `vmcc-privata.key` (la chiave privata, base64) e `chiave-pubblica.txt`, e non sovrascrive file esistenti. La chiave privata va tenuta fuori dal repository e con una copia di sicurezza offline (chiavetta o supporto custodito altrove): se si perde non si possono piu' emettere licenze, se trapela chiunque puo' farle. Su Linux e macOS il file ha permessi `0600`; su Windows ha i permessi predefiniti della cartella, quindi scegli una cartella solo tua.
2. **Incorpora la chiave pubblica**: copia `chiave-pubblica.txt` in `crates/licenza/chiave-pubblica.txt` e committalo. Non serve cambiare nessun test: i test di `crates/licenza` provano la lettura della chiave su testi di prova e non guardano il contenuto del file.
3. **Emetti una licenza**:
   `nuova-licenza emetti --chiave <DIR>/vmcc-privata.key --nome "Mario Rossi" --mesi 12 --permessi tecnico --uscita tecnico.lic`
   Per il livello Casa o Tecnico si puo' usare `--livello casa|tecnico` al posto di `--permessi` (i due non si usano insieme, e uno dei due e' obbligatorio: senza, l'emissione si ferma invece di dare Tecnico in silenzio): `nuova-licenza emetti --chiave <DIR>/vmcc-privata.key --nome "Mario Rossi" --livello casa --uscita casa.lic` crea una licenza Casa (il file ha il nome dato con `--uscita`, qui `casa.lic`), senza scadenza (non si usa con `--mesi`); `--livello tecnico` crea una licenza Tecnico (anche qui il nome del file e' quello dato con `--uscita`, per esempio `--uscita tecnico.lic`) con la durata di `--mesi`. Lo script Node `scripts/nuova-licenza.mjs` accetta le stesse opzioni, `--livello` compreso.
   Il nome ha da 1 a 80 caratteri; `--mesi` va da 1 a 36 (predefinito 12); `--id` e' casuale se manca; non sovrascrive `--uscita`. Il tecnico mette `tecnico.lic` accanto all'eseguibile o la importa con `importa-licenza`.
4. **Controlla una licenza**: `nuova-licenza mostra --file tecnico.lic [--pubblica chiave-pubblica.txt]` stampa nome, ID, date e se e' valida (codice di uscita 0), oppure il motivo per cui non lo e' (codice 2). Senza `--pubblica` usa la chiave incorporata.

**Senza Rust** (per esempio su un PC Windows con "Controllo intelligente delle app", che blocca i programmi compilati in locale): lo script `scripts/nuova-licenza.mjs` fa le stesse cose con il solo Node.js 18+, stesso formato di chiavi e licenze:
`node scripts/nuova-licenza.mjs genera-chiavi --cartella <DIR>`, `node scripts/nuova-licenza.mjs emetti ...` (stesse opzioni, `--livello` compreso) e `node scripts/nuova-licenza.mjs chiave-pubblica --chiave <DIR>/vmcc-privata.key` (ristampa la chiave pubblica). La CI controlla che le licenze dello script siano accettate da `nuova-licenza mostra`.

## Licenza

VM ClearCheck e' software libero con licenza [MIT](LICENSE): codice, icone e avatar compresi. La lista delle app dello
Store viene da Win11Debloat (MIT), vedi [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

Le "licenze tecnico" descritte sopra non sono licenze del software: sono solo un file firmato che sblocca la modalita'
Tecnico nell'app. Il programma resta MIT per tutti.

## Code signing policy

Free code signing provided by [SignPath.io](https://about.signpath.io/), certificate by [SignPath Foundation](https://signpath.org/).

Ruoli del progetto:

- Autori e revisori (committers and reviewers): [Mike Venneri](https://github.com/Mivenner)
- Approvazione delle firme (approvers): [Mike Venneri](https://github.com/Mivenner)

Ogni versione firmata viene compilata da GitHub Actions a partire da questo repository e approvata a mano prima della firma.

### Privacy

This program will not transfer any information to other networked systems unless specifically requested by the user or
the person installing or operating it.

In pratica:

- i report e lo storico restano sul PC;
- i dati dell'acquisto (nome ed email) li gestiscono il negozio e Mike, solo per inviare la licenza; l'app continua a non inviare nulla;
- nei livelli Casa e Tecnico l'app controlla se c'e' una nuova versione leggendo `latest.json` dalle release di GitHub di
  questo progetto;
- l'installazione puo' scaricare WebView2 da Microsoft se manca;
- solo quando l'utente avvia i controlli di rete, l'app contatta il router, il DNS, 1.1.1.1, 8.8.8.8 e alcuni siti noti
  (Google, Microsoft, Wikipedia, Amazon) per misurare la connessione, senza inviare dati del PC;
- i collegamenti a Rescuezilla, Rufus e balenaEtcher si aprono nel browser solo se l'utente li sceglie.
