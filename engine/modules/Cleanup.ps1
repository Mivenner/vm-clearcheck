# Modulo Pulizia: esecutore 'pulizia' e bersagli (file temporanei, cache di Windows, cestino).
# Regole: mai Download, Documenti, Desktop, cache dei browser; mai seguire junction o collegamenti;
# mai cancellare le cartelle bersaglio, solo il loro contenuto.

$script:CCBersagli = @('temp-utente', 'temp-sistema', 'wu-cache', 'do-cache', 'dump', 'miniature', 'cestino')

function Get-CCCleanupWinDir {
    # VMCC_WINDIR esiste solo per i test (stessa idea di VMCC_DATA).
    if ($env:VMCC_WINDIR) { return [string]$env:VMCC_WINDIR }
    if ($env:SystemRoot) { return [string]$env:SystemRoot }
    'C:\Windows'
}

# Cartelle dell'utente che la pulizia non deve mai toccare: profilo e cartelle note (Desktop, Documenti,
# Download, Immagini, Musica, Video, OneDrive). Si usano sia le cartelle di Windows sia le variabili d'ambiente.
function Get-CCCartelleUtente {
    $profilo = New-Object System.Collections.ArrayList
    foreach ($p in @([string]$env:USERPROFILE, [System.Environment]::GetFolderPath('UserProfile'))) { if ($p) { $null = $profilo.Add($p) } }
    $note = New-Object System.Collections.ArrayList
    foreach ($nome in 'Desktop', 'DesktopDirectory', 'MyDocuments', 'MyPictures', 'MyMusic', 'MyVideos', 'CommonDesktopDirectory', 'CommonDocuments') {
        try { $p = [System.Environment]::GetFolderPath($nome) } catch { $p = '' }
        if ($p) { $null = $note.Add($p) }
    }
    foreach ($base in @($profilo)) {
        foreach ($nome in 'Desktop', 'Documents', 'Downloads', 'Pictures', 'Music', 'Videos', 'OneDrive') { $null = $note.Add((Join-Path $base $nome)) }
    }
    try {
        # Download non ha una voce in GetFolderPath: si legge la cartella nota dal registro dell'utente.
        $v = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop
        $d = $v.PSObject.Properties['{374DE290-123F-4565-9164-39C4925E467B}']
        if ($null -ne $d -and $d.Value) { $null = $note.Add([System.Environment]::ExpandEnvironmentVariables([string]$d.Value)) }
    }
    catch { $null = $_ }
    foreach ($p in @($env:OneDrive, $env:OneDriveConsumer, $env:OneDriveCommercial)) { if ($p) { $null = $note.Add([string]$p) } }
    [pscustomobject]@{ Profilo = @($profilo); Note = @($note) }
}

# Percorso completo, senza barra finale e con i nomi corti 8.3 (RUNNER~1) espansi: il confronto con il profilo
# e le cartelle note deve valere anche se qualcuno scrive il percorso in un altro modo.
function ConvertTo-CCPercorsoPieno {
    param([AllowEmptyString()][string]$Percorso)
    if ([string]::IsNullOrWhiteSpace($Percorso)) { return $null }
    try {
        if (-not [System.IO.Path]::IsPathRooted($Percorso)) { return $null }
        $pieno = [System.IO.Path]::GetFullPath($Percorso)
        $radice = [System.IO.Path]::GetPathRoot($pieno)
        $corrente = $radice
        foreach ($parte in $pieno.Substring($radice.Length).Split([char[]]@('\'), [System.StringSplitOptions]::RemoveEmptyEntries)) {
            if ($parte -match '[*?]') { return $null }
            $lungo = @()
            if ($parte.Contains('~') -and [System.IO.Directory]::Exists($corrente)) {
                try { $lungo = @([System.IO.Directory]::GetFileSystemEntries($corrente, $parte)) } catch { $lungo = @() }
            }
            if ($lungo.Count -eq 1) { $corrente = [string]$lungo[0] } else { $corrente = [System.IO.Path]::Combine($corrente, $parte) }
        }
    }
    catch { return $null }
    $corrente.TrimEnd('\')
}

# $true se una radice di pulizia e' accettabile. Rifiuta la radice di un disco, il profilo o una cartella che lo
# contiene, e qualsiasi cartella nota dell'utente o che ne contiene / e' contenuta in una. Per temp-utente
# la cartella deve anche chiamarsi Temp o Tmp.
function Test-CCRadicePulizia {
    param([AllowEmptyString()][string]$Percorso, [string]$Bersaglio = '')
    $pieno = ConvertTo-CCPercorsoPieno $Percorso
    if (-not $pieno) { return $false }
    $disco = ([string][System.IO.Path]::GetPathRoot($pieno + '\')).TrimEnd('\')
    if (-not $disco -or $pieno -ieq $disco) { return $false }
    $sotto = { param($a, $b) $a.StartsWith($b + '\', [System.StringComparison]::OrdinalIgnoreCase) }
    $utente = Get-CCCartelleUtente
    foreach ($p in @($utente.Profilo)) {
        $pp = ConvertTo-CCPercorsoPieno $p
        if (-not $pp) { continue }
        if ($pieno -ieq $pp -or (& $sotto $pp $pieno)) { return $false }
    }
    foreach ($n in @($utente.Note)) {
        $nn = ConvertTo-CCPercorsoPieno $n
        if (-not $nn) { continue }
        if ($pieno -ieq $nn -or (& $sotto $nn $pieno) -or (& $sotto $pieno $nn)) { return $false }
    }
    if ($Bersaglio -eq 'temp-utente') {
        $foglia = [System.IO.Path]::GetFileName($pieno)
        if (@('Temp', 'Tmp') -notcontains $foglia) { return $false }
    }
    $true
}

function Get-CCCleanupDef {
    param([Parameter(Mandatory)][string]$Id)
    $win = Get-CCCleanupWinDir
    $local = [string]$env:LOCALAPPDATA
    $radici = New-Object System.Collections.ArrayList
    $titolo = ''
    switch ($Id) {
        'temp-utente' {
            $titolo = "File temporanei dell'utente"
            if ($env:TEMP) { $null = $radici.Add([pscustomobject]@{ Percorso = [string]$env:TEMP; Filtro = '*'; Eta = 24 }) }
        }
        'temp-sistema' {
            $titolo = 'File temporanei di Windows'
            $null = $radici.Add([pscustomobject]@{ Percorso = (Join-Path $win 'Temp'); Filtro = '*'; Eta = 24 })
        }
        'wu-cache' {
            $titolo = 'Aggiornamenti di Windows gia'' scaricati'
            $null = $radici.Add([pscustomobject]@{ Percorso = (Join-Path $win 'SoftwareDistribution\Download'); Filtro = '*'; Eta = 0 })
        }
        'do-cache' {
            $titolo = 'Cache di Ottimizzazione recapito'
            $null = $radici.Add([pscustomobject]@{ Percorso = (Join-Path $win 'ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache'); Filtro = '*'; Eta = 0 })
        }
        'dump' {
            $titolo = 'Rapporti di errore di Windows (dump)'
            $null = $radici.Add([pscustomobject]@{ Percorso = (Join-Path $win 'Minidump'); Filtro = '*'; Eta = 0 })
            $null = $radici.Add([pscustomobject]@{ Percorso = (Join-Path $win 'MEMORY.DMP'); Filtro = '*'; Eta = 0 })
            if ($local) { $null = $radici.Add([pscustomobject]@{ Percorso = (Join-Path $local 'CrashDumps'); Filtro = '*'; Eta = 0 }) }
        }
        'miniature' {
            $titolo = 'Cache delle miniature'
            if ($local) { $null = $radici.Add([pscustomobject]@{ Percorso = (Join-Path $local 'Microsoft\Windows\Explorer'); Filtro = 'thumbcache_*.db'; Eta = 0; Ricorsivo = $false }) }
        }
        'cestino' { $titolo = 'Cestino' }
        default { throw "Bersaglio di pulizia sconosciuto: '$Id'" }
    }
    foreach ($r in $radici) {
        $r | Add-Member -NotePropertyName Rifiutata -NotePropertyValue (-not (Test-CCRadicePulizia -Percorso ([string]$r.Percorso) -Bersaglio $Id)) -Force
    }
    [pscustomobject]@{ Id = $Id; Titolo = $titolo; Radici = @($radici) }
}

function Get-CCCleanupItems {
    # Enumera a mano (senza seguire junction o collegamenti): ritorna i file da cancellare e le cartelle vuotabili.
    param(
        [Parameter(Mandatory)][string]$Radice,
        [string]$Filtro = '*',
        [int]$Eta = 0,
        [bool]$Ricorsivo = $true
    )
    $file = New-Object System.Collections.ArrayList
    $cartelle = New-Object System.Collections.ArrayList
    $esito = [pscustomobject]@{ File = $file; Cartelle = $cartelle }
    $info = Get-Item -LiteralPath $Radice -Force -ErrorAction SilentlyContinue
    if ($null -eq $info) { return $esito }
    if ($info.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { return $esito }
    $limite = (Get-Date).AddHours(-$Eta)
    if (-not $info.PSIsContainer) {
        if ($info.Name -like $Filtro -and ($Eta -le 0 -or $info.LastWriteTime -le $limite)) { $null = $file.Add($info) }
        return $esito
    }
    $pila = New-Object System.Collections.Generic.Stack[string]
    $pila.Push($info.FullName)
    while ($pila.Count -gt 0) {
        $corrente = $pila.Pop()
        $figli = @(Get-ChildItem -LiteralPath $corrente -Force -ErrorAction SilentlyContinue)
        foreach ($figlio in $figli) {
            if ($figlio.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }
            if ($figlio.PSIsContainer) {
                if (-not $Ricorsivo) { continue }
                $pila.Push($figlio.FullName)
                if ($Eta -le 0 -or $figlio.LastWriteTime -le $limite) { $null = $cartelle.Add($figlio.FullName) }
            }
            else {
                if ($figlio.Name -notlike $Filtro) { continue }
                if ($Eta -gt 0 -and $figlio.LastWriteTime -gt $limite) { continue }
                $null = $file.Add($figlio)
            }
        }
    }
    $esito
}

function Get-CCCleanupAllItems {
    param([Parameter(Mandatory)][string]$Id)
    $def = Get-CCCleanupDef -Id $Id
    $file = New-Object System.Collections.ArrayList
    $cartelle = New-Object System.Collections.ArrayList
    foreach ($radice in $def.Radici) {
        # Una radice rifiutata (disco intero, profilo, Documenti...) non si elenca: il bersaglio non viene proposto.
        if ($radice.Rifiutata) { continue }
        $ricorsivo = $true
        if ($radice.PSObject.Properties['Ricorsivo']) { $ricorsivo = [bool]$radice.Ricorsivo }
        $trovati = Get-CCCleanupItems -Radice $radice.Percorso -Filtro $radice.Filtro -Eta $radice.Eta -Ricorsivo $ricorsivo
        foreach ($f in $trovati.File) { $null = $file.Add($f) }
        foreach ($c in $trovati.Cartelle) { $null = $cartelle.Add($c) }
    }
    [pscustomobject]@{ File = $file; Cartelle = $cartelle }
}

function Get-CCCleanupRadici {
    param([Parameter(Mandatory)][string]$Id)
    @((Get-CCCleanupDef -Id $Id).Radici | Where-Object { -not $_.Rifiutata } | ForEach-Object { [string]$_.Percorso })
}

function Get-CCRecycleBinState {
    # Solo il Cestino dell'utente corrente (Shell.Application). Se qualcosa non va: 0 file, 0 byte.
    $conta = 0
    $byte = [long]0
    try {
        $shell = New-Object -ComObject Shell.Application
        $cartella = $shell.Namespace(10)
        if ($null -ne $cartella) {
            foreach ($voce in @($cartella.Items())) {
                $conta++
                try { $byte += [long]$voce.Size } catch { $null = $_ }
            }
        }
    }
    catch {
        $conta = 0
        $byte = [long]0
    }
    [pscustomobject][ordered]@{ file = $conta; byte = $byte }
}

function Get-CCCleanupState {
    param([Parameter(Mandatory)][string]$Id)
    if ($Id -eq 'cestino') { return (Get-CCRecycleBinState) }
    $tutti = Get-CCCleanupAllItems -Id $Id
    $byte = [long]0
    foreach ($f in $tutti.File) { $byte += [long]$f.Length }
    [pscustomobject][ordered]@{ file = [int]$tutti.File.Count; byte = $byte }
}

function Get-CCCleanupTargets {
    [CmdletBinding()]
    param()
    foreach ($id in $script:CCBersagli) {
        $def = Get-CCCleanupDef -Id $id
        $stato = Get-CCCleanupState -Id $id
        $percorso = 'Cestino'
        if ($id -ne 'cestino') { $percorso = (@($def.Radici | ForEach-Object { $_.Percorso }) -join '; ') }
        [pscustomobject][ordered]@{
            id       = $id
            titolo   = $def.Titolo
            percorso = $percorso
            file     = $stato.file
            byte     = $stato.byte
        }
    }
}

function Test-CCComandoRecapito {
    $null -ne (Get-Command -Name 'Delete-DeliveryOptimizationCache' -ErrorAction SilentlyContinue)
}

# Subito prima di cancellare: il percorso e' ancora sotto la radice e nessuna cartella fra la radice e
# l'elemento (ne' l'elemento stesso) e' diventata un collegamento dopo l'elenco (race fra controllo e uso).
function Test-CCPercorsoSottoRadice {
    param([Parameter(Mandatory)][string]$Percorso, [Parameter(Mandatory)][string[]]$Radici)
    try { $pieno = [System.IO.Path]::GetFullPath($Percorso).TrimEnd('\') } catch { return $false }
    foreach ($r in @($Radici)) {
        if (-not $r) { continue }
        try { $radice = [System.IO.Path]::GetFullPath($r).TrimEnd('\') } catch { continue }
        $dentro = $pieno.StartsWith($radice + '\', [System.StringComparison]::OrdinalIgnoreCase)
        $uguale = ($pieno -ieq $radice)
        if (-not $dentro -and -not $uguale) { continue }
        try {
            $corrente = $pieno
            while ($true) {
                if ([System.IO.File]::GetAttributes($corrente) -band [System.IO.FileAttributes]::ReparsePoint) { return $false }
                if ($corrente -ieq $radice) { break }
                $su = [System.IO.Path]::GetDirectoryName($corrente)
                if (-not $su -or $su.Length -ge $corrente.Length) { return $false }
                $corrente = $su.TrimEnd('\')
            }
        }
        catch { return $false }
        return $true
    }
    $false
}

function Remove-CCCleanupItems {
    param([Parameter(Mandatory)]$Tutti, [Parameter(Mandatory)][string[]]$Radici)
    $liberati = [long]0
    $saltati = 0
    foreach ($f in $Tutti.File) {
        try {
            if (-not (Test-CCPercorsoSottoRadice -Percorso $f.FullName -Radici $Radici)) { throw 'percorso non piu'' sicuro' }
            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
            $liberati += [long]$f.Length
        }
        catch { $saltati++ }
    }
    # Cartelle rimaste vuote (le piu' profonde per prime); mai la cartella bersaglio.
    $elenco = @($Tutti.Cartelle)
    for ($i = $elenco.Count - 1; $i -ge 0; $i--) {
        try {
            if (-not (Test-CCPercorsoSottoRadice -Percorso $elenco[$i] -Radici $Radici)) { continue }
            if (@(Get-ChildItem -LiteralPath $elenco[$i] -Force -ErrorAction Stop).Count -eq 0) {
                Remove-Item -LiteralPath $elenco[$i] -Force -ErrorAction Stop
            }
        }
        catch { $null = $_ }
    }
    [pscustomobject][ordered]@{ liberati_byte = $liberati; saltati = $saltati }
}

function Invoke-CCCleanupApply {
    param([Parameter(Mandatory)][string]$Id)
    if ($script:CCBersagli -notcontains $Id) { throw "Bersaglio di pulizia sconosciuto: '$Id'" }
    $rifiutate = @((Get-CCCleanupDef -Id $Id).Radici | Where-Object { $_.Rifiutata } | ForEach-Object { [string]$_.Percorso })
    if ($rifiutate.Count -gt 0) { throw ("Cartella non ammessa per la pulizia (disco intero, profilo o cartella dell'utente): " + ($rifiutate -join '; ')) }

    if ($Id -eq 'cestino') {
        $prima = Get-CCRecycleBinState
        Clear-RecycleBin -Force -ErrorAction Stop
        $dopo = Get-CCRecycleBinState
        return [pscustomobject][ordered]@{ liberati_byte = [long][Math]::Max(0, ($prima.byte - $dopo.byte)); saltati = [int]$dopo.file }
    }

    if ($Id -eq 'do-cache' -and (Test-CCComandoRecapito)) {
        $prima = Get-CCCleanupState -Id $Id
        Delete-DeliveryOptimizationCache -Force -ErrorAction Stop
        $dopo = Get-CCCleanupState -Id $Id
        return [pscustomobject][ordered]@{ liberati_byte = [long][Math]::Max(0, ($prima.byte - $dopo.byte)); saltati = [int]$dopo.file }
    }

    if ($Id -eq 'wu-cache') {
        # Si fermano solo i servizi che erano in esecuzione, e si riavviano solo quelli, anche in caso di errore.
        $fermati = New-Object System.Collections.ArrayList
        $risultato = $null
        try {
            foreach ($nome in @('wuauserv', 'bits')) {
                $servizio = Get-Service -Name $nome -ErrorAction SilentlyContinue
                if ($null -ne $servizio -and [string]$servizio.Status -eq 'Running') {
                    $null = $fermati.Add($nome)
                    Stop-Service -Name $nome -Force -ErrorAction Stop
                }
            }
            $risultato = Remove-CCCleanupItems -Tutti (Get-CCCleanupAllItems -Id $Id) -Radici (Get-CCCleanupRadici -Id $Id)
        }
        finally {
            $nonRiavviati = New-Object System.Collections.ArrayList
            foreach ($nome in @($fermati)) {
                try { Start-Service -Name $nome -ErrorAction Stop }
                catch { $null = $nonRiavviati.Add($nome) }
            }
            if ($nonRiavviati.Count -gt 0) { throw ('Servizi non riavviati: ' + (@($nonRiavviati) -join ', ')) }
        }
        return $risultato
    }

    Remove-CCCleanupItems -Tutti (Get-CCCleanupAllItems -Id $Id) -Radici (Get-CCCleanupRadici -Id $Id)
}

Register-CCExecutor -Tipo 'pulizia' -Reversibile $false `
    -GetState {
        param($Azione)
        Get-CCCleanupState -Id ([string]$Azione.parametri.bersaglio)
    } `
    -Apply {
        param($Azione)
        Invoke-CCCleanupApply -Id ([string]$Azione.parametri.bersaglio)
    } `
    -Restore {
        param($Azione, $Stato)
        # I file cancellati non si recuperano: niente da ripristinare.
        $null = $Azione
        $null = $Stato
    } `
    -Esiste {
        param($Azione)
        (Get-CCCleanupState -Id ([string]$Azione.parametri.bersaglio)).file -gt 0
    } `
    -IsDone {
        param($Azione, $Stato)
        $null = $Azione
        if ($null -eq $Stato) { return $false }
        [int]$Stato.file -eq 0
    }
