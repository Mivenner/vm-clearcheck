# Profilo d'uso salvato per utente Windows: risposte alle domande si-no,
# archiviate in due copie stabili dell'utente, locale
# (%LOCALAPPDATA%\VM ClearCheck\profilo-uso.json) e roaming
# (%APPDATA%\VM ClearCheck\profilo-uso.json). Un aggiornamento che cancella
# una delle due (per esempio la cartella locale) non fa riproporre le
# domande: si legge la copia rimasta e la si ricopia su quella mancante.
# Ai rilanci l'app chiede solo il motivo e mostra il riepilogo modificabile.
# Scade dopo 180 giorni o se cambia il computer (nome macchina diverso).
$script:CCProfiloUsoGiorni = 180
function Get-CCProfiloUsoPercorso {
    $base = [System.Environment]::GetFolderPath('LocalApplicationData')
    if (-not $base) { return '' }
    Join-Path (Join-Path $base 'VM ClearCheck') 'profilo-uso.json'
}
function Get-CCProfiloUsoPercorsoRoaming {
    $base = [System.Environment]::GetFolderPath('ApplicationData')
    if (-not $base) { return '' }
    Join-Path (Join-Path $base 'VM ClearCheck') 'profilo-uso.json'
}
# Le due copie stabili, locale per prima; doppioni (cartelle reindirizzate
# sullo stesso percorso) e basi vuote si tolgono.
function Get-CCProfiloUsoPercorsi {
    $percorsi = @()
    $visti = @{}
    foreach ($p in @((Get-CCProfiloUsoPercorso), (Get-CCProfiloUsoPercorsoRoaming))) {
        if (-not $p) { continue }
        $chiave = $p.ToLowerInvariant()
        if ($visti.ContainsKey($chiave)) { continue }
        $visti[$chiave] = $true
        $percorsi += $p
    }
    @($percorsi)
}
# I percorsi da usare: -Percorsi (prove) ha la precedenza, poi -Percorso
# singolo (comportamento di sempre, una copia sola), altrimenti le due
# copie stabili dell'utente.
function Resolve-CCProfiloUsoPercorsi {
    param([string]$Percorso, [string[]]$Percorsi)
    if ($null -ne $Percorsi) {
        $scelti = @()
        $visti = @{}
        foreach ($p in @($Percorsi)) {
            if (-not $p) { continue }
            $chiave = ([string]$p).ToLowerInvariant()
            if ($visti.ContainsKey($chiave)) { continue }
            $visti[$chiave] = $true
            $scelti += [string]$p
        }
        return @($scelti)
    }
    if ($Percorso) { return @($Percorso) }
    @(Get-CCProfiloUsoPercorsi)
}
# Una copia letta dal disco: $null se manca o non e' un profilo valido,
# altrimenti data di salvataggio e risultato pronto per l'app. Scaduto se
# oltre 180 giorni o salvato su un altro computer (confronto del nome
# macchina senza distinzione tra maiuscole e minuscole).
function Read-CCProfiloUsoFile {
    param([string]$Percorso)
    if (-not $Percorso -or -not (Test-Path -LiteralPath $Percorso)) { return $null }
    try {
        $dati = @(Read-CCJson -Percorso $Percorso)[0]
        if ($null -eq $dati -or $null -eq $dati.risposte) { return $null }
        # PowerShell 7 puo' aver gia' trasformato il testo della data in DateTime.
        if ($dati.salvato_il -is [datetime]) { $salvato = [datetime]$dati.salvato_il }
        elseif ($dati.salvato_il -is [System.DateTimeOffset]) { $salvato = $dati.salvato_il.LocalDateTime }
        else { $salvato = [datetime]::Parse([string]$dati.salvato_il, [System.Globalization.CultureInfo]::InvariantCulture) }
        $scaduto = ((Get-Date) - $salvato).TotalDays -gt $script:CCProfiloUsoGiorni
        if ($dati.PSObject.Properties['computer'] -and [string]$dati.computer -and [string]$dati.computer -ine [string]$env:COMPUTERNAME) { $scaduto = $true }
        [pscustomobject][ordered]@{
            percorso  = $Percorso
            salvato   = $salvato
            risultato = [pscustomobject][ordered]@{
                presente = $true; scaduto = [bool]$scaduto; risposte = $dati.risposte
                etichette = @(ConvertTo-CCList $dati.etichette); salvato_il = [string]$dati.salvato_il
            }
        }
    }
    catch { $null }
}
function Get-CCProfiloUsoSalvato {
    param([string]$Percorso, [string[]]$Percorsi)
    $vuoto = [pscustomobject][ordered]@{ presente = $false; scaduto = $false; risposte = $null; etichette = @(); salvato_il = $null }
    $percorsi = @(Resolve-CCProfiloUsoPercorsi -Percorso $Percorso -Percorsi $Percorsi)
    $copie = @()
    foreach ($p in $percorsi) {
        $copia = Read-CCProfiloUsoFile -Percorso $p
        if ($null -ne $copia) { $copie += $copia }
    }
    if ($copie.Count -eq 0) { return $vuoto }
    # Vince la copia valida piu' recente; una copia ancora buona (non scaduta,
    # stesso computer) vale piu' di una piu' nuova ma scaduta o di un altro
    # computer arrivata dal roaming.
    $buone = @($copie | Where-Object { -not $_.risultato.scaduto })
    $candidate = if ($buone.Count -gt 0) { $buone } else { $copie }
    $scelta = @($candidate | Sort-Object -Property salvato -Descending)[0]
    # Migrazione best-effort: la copia scelta e ancora buona si ricopia su
    # ogni percorso mancante (per esempio la locale cancellata da un
    # aggiornamento), senza mai sovrascrivere una copia esistente.
    if (-not $scelta.risultato.scaduto) {
        foreach ($p in $percorsi) {
            if ($p -ieq $scelta.percorso) { continue }
            if (Test-Path -LiteralPath $p) { continue }
            try {
                $cartella = Split-Path -Parent $p
                if ($cartella -and -not (Test-Path -LiteralPath $cartella)) { $null = New-Item -ItemType Directory -Path $cartella -Force -ErrorAction Stop }
                [IO.File]::Copy($scelta.percorso, $p, $false)
            }
            catch { $null = $_ }
        }
    }
    $scelta.risultato
}
function Write-CCProfiloUsoFile {
    param([string]$Percorso, [string]$Testo)
    $cartella = Split-Path -Parent $Percorso
    if ($cartella -and -not (Test-Path -LiteralPath $cartella)) { $null = New-Item -ItemType Directory -Path $cartella -Force -ErrorAction Stop }
    [IO.File]::WriteAllText($Percorso, $Testo, (New-Object System.Text.UTF8Encoding($false)))
}
function Save-CCProfiloUso {
    param([Parameter(Mandatory)]$Dati, [string]$Percorso, [string[]]$Percorsi)
    $percorsi = @(Resolve-CCProfiloUsoPercorsi -Percorso $Percorso -Percorsi $Percorsi)
    if ($percorsi.Count -eq 0) { throw (Get-CCTesto -Chiave 'profilo.cartellaNonTrovata') }
    $risposte = $Dati.risposte
    if ($null -eq $risposte) { throw (Get-CCTesto -Chiave 'profilo.risposteMancanti') }
    # Solo risposte si-no note: niente dati liberi nel file.
    $note = @('stampa', 'bluetooth', 'gioco', 'aziendale', 'remoto', 'condivisione', 'touch')
    $pulite = [ordered]@{}
    foreach ($id in $note) {
        if ($risposte.PSObject.Properties[$id]) { $pulite[$id] = [bool]$risposte.$id }
    }
    $etichette = @(ConvertTo-CCList $Dati.etichette | Where-Object { @('stampa','bluetooth','gaming','aziendale','remoto','condivisione','touch') -contains $_ })
    $contenuto = [ordered]@{
        versione = 1; salvato_il = (Get-Date).ToString('o'); computer = [string]$env:COMPUTERNAME
        risposte = [pscustomobject]$pulite; etichette = @($etichette)
    }
    # Stesso contenuto in ogni copia: la prima (locale) deve riuscire, le
    # altre (roaming) sono best-effort e un loro errore non perde il profilo.
    $testo = $contenuto | ConvertTo-Json -Depth 5
    Write-CCProfiloUsoFile -Percorso $percorsi[0] -Testo $testo
    for ($i = 1; $i -lt $percorsi.Count; $i++) {
        try { Write-CCProfiloUsoFile -Percorso $percorsi[$i] -Testo $testo } catch { $null = $_ }
    }
    Get-CCProfiloUsoSalvato -Percorsi $percorsi
}
