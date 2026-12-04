# VM ClearCheck

Ottimizzazione guidata dei PC Windows - vm technology. In costruzione.

## Motore (riga di comando)

Il motore e' una CLI PowerShell (Windows PowerShell 5.1 o PowerShell 7) che risponde sempre con una busta JSON:

    powershell -NoProfile -File engine\clearcheck.ps1 -Comando versione

Per ora e' disponibile solo il comando `versione`. Codici d'uscita: 0 ok, 1 avvisi, 2 problemi, 3 errore dello strumento
(compreso un comando sconosciuto). I dati vengono salvati in `%ProgramData%\VM ClearCheck\` (o in `VMCC_DATA`).
