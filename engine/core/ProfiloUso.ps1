# Profilo d'uso salvato per utente Windows: risposte alle domande si-no,
# archiviate in %LOCALAPPDATA%\VM ClearCheck\profilo-uso.json. Ai rilanci
# l'app chiede solo il motivo e mostra il riepilogo modificabile. Scade dopo
# 180 giorni o se cambia il computer (nome macchina diverso).
$script:CCProfiloUsoGiorni = 180
function Get-CCProfiloUsoPercorso {
    $base = [System.Environment]::GetFolderPath('LocalApplicationData')
    if (-not $base) { return '' }
    Join-Path (Join-Path $base 'VM ClearCheck') 'profilo-uso.json'
}
function Get-CCProfiloUsoSalvato {
    param([string]$Percorso)
    if (-not $Percorso) { $Percorso = Get-CCProfiloUsoPercorso }
    $vuoto = [pscustomobject][ordered]@{ presente = $false; scaduto = $false; risposte = $null; etichette = @(); salvato_il = $null }
    if (-not $Percorso -or -not (Test-Path -LiteralPath $Percorso)) { return $vuoto }
    try {
        $dati = @(Read-CCJson -Percorso $Percorso)[0]
        if ($null -eq $dati -or $null -eq $dati.risposte) { return $vuoto }
        $salvato = [datetime]::Parse([string]$dati.salvato_il)
        $scaduto = ((Get-Date) - $salvato).TotalDays -gt $script:CCProfiloUsoGiorni
        if ($dati.PSObject.Properties['computer'] -and [string]$dati.computer -and [string]$dati.computer -ne [string]$env:COMPUTERNAME) { $scaduto = $true }
        [pscustomobject][ordered]@{
            presente = $true; scaduto = [bool]$scaduto; risposte = $dati.risposte
            etichette = @(ConvertTo-CCList $dati.etichette); salvato_il = [string]$dati.salvato_il
        }
    }
    catch { $vuoto }
}
function Save-CCProfiloUso {
    param([Parameter(Mandatory)]$Dati, [string]$Percorso)
    if (-not $Percorso) { $Percorso = Get-CCProfiloUsoPercorso }
    if (-not $Percorso) { throw (Get-CCTesto -Chiave 'profilo.cartellaNonTrovata') }
    $risposte = $Dati.risposte
    if ($null -eq $risposte) { throw (Get-CCTesto -Chiave 'profilo.risposteMancanti') }
    # Solo risposte si-no note: niente dati liberi nel file.
    $note = @('stampa', 'bluetooth', 'gioco', 'aziendale', 'remoto', 'condivisione', 'touch')
    $pulite = [ordered]@{}
    foreach ($id in $note) {
        if ($risposte.PSObject.Properties[$id]) { $pulite[$id] = [bool]$risposte.$id }
    }
    $etichette = @(ConvertTo-CCList $Dati.etichette | Where-Object { @('stampa','bluetooth','gaming','aziendale','remoto','condivisione','touch') -contains $_ })
    $cartella = Split-Path -Parent $Percorso
    if (-not (Test-Path -LiteralPath $cartella)) { $null = New-Item -ItemType Directory -Path $cartella -Force -ErrorAction Stop }
    $contenuto = [ordered]@{
        versione = 1; salvato_il = (Get-Date).ToString('o'); computer = [string]$env:COMPUTERNAME
        risposte = [pscustomobject]$pulite; etichette = @($etichette)
    }
    [IO.File]::WriteAllText($Percorso, ($contenuto | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    Get-CCProfiloUsoSalvato -Percorso $Percorso
}
