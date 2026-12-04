# VM ClearCheck

Ottimizzazione guidata dei PC Windows - vm technology.

## Cos'e'

VM ClearCheck guarda come va il PC (avvio, memoria, spazio, programmi che partono da soli, rete), propone un piano di
interventi sicuri, li applica solo dopo conferma e permette di tornare indietro. Alla fine produce un report (HTML e JSON)
con il punteggio prima e dopo, quello che e' stato fatto e come annullarlo.

Questo repository contiene il motore: una riga di comando PowerShell che risponde sempre con una busta JSON. Compatibile
con Windows 10 1809 e Windows 11 (x64), Windows PowerShell 5.1 e PowerShell 7. Nessun dato esce dal PC: le uniche
connessioni sono le prove di rete del comando `rete` e `monitora`.

## La riga di comando

    powershell -NoProfile -ExecutionPolicy Bypass -File engine\clearcheck.ps1 -Comando <comando> [opzioni]

La busta JSON ha sempre questa forma: `strumento`, `versione`, `comando`, `ok`, `dati`, `errori`, `avvisi`.

| Comando | Cosa fa | Amministratore |
|---|---|---|
| `versione` | versione del motore, di PowerShell e di Windows | no |
| `domande` | le domande per capire il PC (con risposta suggerita dal rilevamento automatico) | no |
| `profilo-auto` | rileva da solo stampanti, Bluetooth, dominio, VPN, touch, condivisioni, desktop remoto | no |
| `piano` | elenco delle azioni proposte; `-Modalita cliente` (solo sicure) o `tecnico`; `-Profilo file.json` | no |
| `applica` | applica le azioni indicate con `-Azioni id1,id2` | si' |
| `ripristina` | annulla una sessione (`-Sessione`) o una sola azione (`-Voce`) | si' |
| `sessioni` | storico delle sessioni, con le azioni "non annullabili" segnate | no |
| `misura` | misura del PC (`-Secondi 30`) | no |
| `misura-dopo` | misura dopo il riavvio, salvata nella sessione (la lancia da sola l'attivita' programmata) | no |
| `punteggio` | misura e punteggio da 0 a 100 con le penalita' | no |
| `consigli` | consigli per PC vecchi (disco lento, poca memoria, batteria) | no |
| `avvio` | programmi e attivita' che partono con il PC | no |
| `programmi` | programmi installati e app di Windows rimovibili | no |
| `pulizia` | cosa si puo' pulire e quanto spazio si libera (non cancella nulla) | no |
| `rete` | diagnosi della rete (`-Completa` per le prove lunghe) | no |
| `monitora` | monitoraggio della rete nel tempo (`-Minuti 5 -Intervallo 30`) | no |
| `report` | report HTML e JSON di una sessione; `-Cliente`, `-Tecnico`, `-Semplice` | no |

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

### Codici d'uscita

- `0` tutto a posto
- `1` ci sono avvisi (nei comandi di diagnosi: almeno un avviso; in `applica` e `ripristina`: qualche azione non riuscita)
- `2` ci sono problemi (nei comandi di diagnosi: almeno un problema grave)
- `3` errore dello strumento: parametro mancante o sbagliato, id non valido, mancano i diritti di amministratore, comando
  sconosciuto. Anche in questo caso c'e' sempre la busta JSON, con `ok: false` e il motivo in `errori`.

## Le garanzie

**Cosa si annulla.** Ogni azione reversibile (impostazioni di registro, servizi, programmi all'avvio, attivita'
pianificate, scheda di rete) salva lo stato di partenza su disco *prima* di toccare il sistema. `ripristina` riporta
tutto com'era. Prima della prima azione `applica` crea anche un punto di ripristino di Windows; se la protezione del
sistema e' disattivata o Windows rifiuta (uno ogni 24 ore), la sessione registra `punto_ripristino: false` con il
motivo e si prosegue: il ripristino di VM ClearCheck resta valido.

**Cosa non si annulla.** Le app dello Store rimosse (`appx`), i programmi disinstallati (`disinstalla`), la pulizia dei
file (`pulizia`) e gli azzeramenti di rete (`rete-reset`). Sono segnati "non annullabile" nel report e nello storico.
Le prime due categorie sicure, app e pulizia, sono permesse solo con la regola **mostrato prima e confermato**: il
piano le elenca con il loro effetto (quali app, quanti file e quanto spazio) e si applicano solo se indicate
esplicitamente in `-Azioni`.

**Applicare e ripristinare richiedono amministratore.** Senza, codice 3 e nessuna modifica.

**Utente diverso.** Se chi esegue come amministratore non e' l'utente collegato al PC, le azioni sull'utente (segnate
`hkcu: true` nel piano) cambierebbero l'utente sbagliato: `piano` e `applica` lo segnalano negli `avvisi` della busta.

**Misura dopo il riavvio.** Se un'azione richiede il riavvio, o e' cambiato un servizio o l'avvio, `applica` programma
un'attivita' che al prossimo accesso misura il PC e la cancella da sola.

### Cosa non viene mai toccato

- Nessun servizio viene eliminato. Mai toccati: `WinDefend`, `wscsvc`, `mpssvc`, `BFE`, `wuauserv`, `UsoSvc`, `Audiosrv`,
  `AudioEndpointBuilder`, `Dhcp`, `Dnscache`, `NlaSvc`, `nsi`, `LanmanWorkstation`, `Wcmsvc`, `WlanSvc`, `CryptSvc`,
  `EventLog`, `RpcSs`, `Schedule`, `Winmgmt` (il catalogo viene controllato contro questo elenco).
- La pulizia non tocca Download, Documenti, Desktop e le cache dei browser.
- Le azioni "sicure" (le uniche visibili al cliente) non toccano rete, sicurezza, aggiornamenti o dati.
- Nessun dato viene inviato in rete.

## Dati e test

I dati stanno in `%ProgramData%\VM ClearCheck\` (`sessioni\`, `misure\`, `report\`, `motore\`), cartella scrivibile solo
dagli amministratori; si sposta con la variabile d'ambiente `VMCC_DATA` (la usano i test). Il test dei diritti di
amministratore si simula con `VMCC_FORCE_NONADMIN=1`. I test (Pester 5) girano su Windows con GitHub Actions
(`.github/workflows/motore.yml`).
