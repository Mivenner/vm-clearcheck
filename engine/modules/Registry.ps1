# Modulo Registro (solo Tecnico): segnala le voci orfane (puntano a file che non ci sono piu') e quelle
# sospette, e le elimina una per una con l'esecutore 'registro-elimina', che prima ne salva una copia
# completa nella sessione: ogni eliminazione si rimette dallo Storico. Niente "pulizia profonda": si guardano
# solo l'avvio (Run, RunOnce), i programmi installati (Uninstall) e i percorsi delle app (App Paths).

$script:CCRegRadiciValide = @('HKCU', 'HKLM')
# Dove si puo' eliminare: un valore dentro le chiavi 'valore', una sottochiave diretta delle chiavi 'chiave'.
$script:CCRegZone = @(
    [pscustomobject]@{ Percorso = 'Software\Microsoft\Windows\CurrentVersion\Run'; Tipo = 'valore'; Categoria = 'avvio' }
    [pscustomobject]@{ Percorso = 'Software\Microsoft\Windows\CurrentVersion\RunOnce'; Tipo = 'valore'; Categoria = 'avvio' }
    [pscustomobject]@{ Percorso = 'Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Tipo = 'valore'; Categoria = 'avvio' }
    [pscustomobject]@{ Percorso = 'Software\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce'; Tipo = 'valore'; Categoria = 'avvio' }
    [pscustomobject]@{ Percorso = 'Software\Microsoft\Windows\CurrentVersion\Uninstall'; Tipo = 'chiave'; Categoria = 'disinstalla' }
    [pscustomobject]@{ Percorso = 'Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'; Tipo = 'chiave'; Categoria = 'disinstalla' }
    [pscustomobject]@{ Percorso = 'Software\Microsoft\Windows\CurrentVersion\App Paths'; Tipo = 'chiave'; Categoria = 'percorsi-app' }
)
# Limiti della copia di una chiave: oltre, la voce non si elimina (la copia non sarebbe completa).
$script:CCRegCopiaMaxValori = 500
$script:CCRegCopiaMaxProfondita = 4

# Vero solo per un valore dentro una zona 'valore' o per una sottochiave diretta di una zona 'chiave'.
function Test-CCRegistroEliminabile {
    [CmdletBinding()]
    param([string]$Radice, [string]$Percorso, [AllowEmptyString()][string]$Valore = '')
    if ($script:CCRegRadiciValide -notcontains $Radice) { return $false }
    if ([string]::IsNullOrWhiteSpace($Percorso) -or $Percorso -match '(^\\|\\\\|\\$|\.\.|[/*?])') { return $false }
    foreach ($z in $script:CCRegZone) {
        if ($z.Tipo -eq 'valore' -and $Percorso -ieq $z.Percorso -and $Valore -ne '') { return $true }
        if ($z.Tipo -eq 'chiave' -and $Valore -eq '' -and $Percorso.Length -gt ($z.Percorso.Length + 1) -and
            $Percorso.StartsWith($z.Percorso + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
            $resto = $Percorso.Substring($z.Percorso.Length + 1)
            if ($resto -notmatch '\\') { return $true }
        }
    }
    $false
}

function Assert-CCRegistroEliminabile {
    param($Parametri)
    if ($null -eq $Parametri -or -not (Test-CCRegistroEliminabile -Radice ([string]$Parametri.radice) -Percorso ([string]$Parametri.percorso) -Valore ([string]$Parametri.valore))) {
        throw (Get-CCTesto -Chiave 'registro.voceNonAmmessa' -Valori @{ radice = [string]$Parametri.radice; percorso = [string]$Parametri.percorso; valore = [string]$Parametri.valore })
    }
}

function Open-CCRegBase {
    param([string]$Radice)
    $hive = if ($Radice -eq 'HKLM') { [Microsoft.Win32.RegistryHive]::LocalMachine } else { [Microsoft.Win32.RegistryHive]::CurrentUser }
    [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, [Microsoft.Win32.RegistryView]::Registry64)
}

# --- Copia e ripristino dei valori (una forma piatta: la sessione su disco ha profondita' limitata) ---

function ConvertTo-CCRegCopiaValore {
    param([Parameter(Mandatory)]$Chiave, [AllowEmptyString()][string]$Nome, [AllowEmptyString()][string]$Sotto = '')
    $tipo = $Chiave.GetValueKind($Nome)
    $dato = $Chiave.GetValue($Nome, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    switch ($tipo) {
        'String' { $d = [string]$dato }
        'ExpandString' { $d = [string]$dato }
        'DWord' { $d = [int]$dato }
        'QWord' { $d = [long]$dato }
        'MultiString' { $d = @([string[]]$dato) }
        'Binary' { $d = [Convert]::ToBase64String([byte[]]$dato) }
        default { throw (Get-CCTesto -Chiave 'registro.tipoNonGestito' -Valori @{ tipo = [string]$tipo; nome = $Nome }) }
    }
    [pscustomobject][ordered]@{ sotto = $Sotto; nome = $Nome; tipo = [string]$tipo; dati = $d }
}

function ConvertFrom-CCRegCopiaDato {
    param([Parameter(Mandatory)]$Copia)
    switch ([string]$Copia.tipo) {
        'String' { return , [string]$Copia.dati }
        'ExpandString' { return , [string]$Copia.dati }
        'DWord' { return , [int]$Copia.dati }
        'QWord' { return , [long]$Copia.dati }
        'MultiString' { return , [string[]]@($Copia.dati | ForEach-Object { [string]$_ }) }
        'Binary' { return , [byte[]][Convert]::FromBase64String([string]$Copia.dati) }
        default { throw (Get-CCTesto -Chiave 'registro.tipoNonAmmesso' -Valori @{ tipo = [string]$Copia.tipo }) }
    }
}

# Copia di una chiave con le sottochiavi: { chiavi = @('sotto\percorsi'), valori = @(copie) }.
function Get-CCRegCopiaChiave {
    param([Parameter(Mandatory)]$Chiave)
    $valori = New-Object System.Collections.ArrayList
    $chiavi = New-Object System.Collections.ArrayList
    $coda = New-Object System.Collections.Queue
    $coda.Enqueue(@('', $Chiave, 0))
    while ($coda.Count -gt 0) {
        $c = $coda.Dequeue()
        $sotto = $c[0]; $k = $c[1]; $livello = $c[2]
        foreach ($n in $k.GetValueNames()) {
            $null = $valori.Add((ConvertTo-CCRegCopiaValore -Chiave $k -Nome $n -Sotto $sotto))
            if ($valori.Count -gt $script:CCRegCopiaMaxValori) { throw (Get-CCTesto -Chiave 'registro.chiaveTroppoGrande') }
        }
        foreach ($s in $k.GetSubKeyNames()) {
            if ($livello + 1 -gt $script:CCRegCopiaMaxProfondita) { throw (Get-CCTesto -Chiave 'registro.chiaveTroppoProfonda') }
            $rel = if ($sotto) { $sotto + '\' + $s } else { $s }
            $null = $chiavi.Add($rel)
            $figlia = $k.OpenSubKey($s)
            if ($null -eq $figlia) { throw (Get-CCTesto -Chiave 'registro.sottochiaveNonLeggibile' -Valori @{ sottochiave = $rel }) }
            $coda.Enqueue(@($rel, $figlia, ($livello + 1)))
        }
        if ($livello -gt 0) { $k.Dispose() }
    }
    [pscustomobject][ordered]@{ chiavi = @($chiavi); valori = @($valori) }
}

function Restore-CCRegCopiaChiave {
    param([Parameter(Mandatory)]$Base, [Parameter(Mandatory)][string]$Percorso, [Parameter(Mandatory)]$Copia)
    $principale = $Base.CreateSubKey($Percorso, $true)
    try {
        foreach ($rel in @($Copia.chiavi)) {
            if ([string]$rel -match '(^\\|\\\\|\.\.)') { throw (Get-CCTesto -Chiave 'registro.sottochiaveNonValida' -Valori @{ sottochiave = [string]$rel }) }
            $null = $principale.CreateSubKey([string]$rel, $true)
        }
        foreach ($v in @($Copia.valori)) {
            $sotto = [string]$v.sotto
            if ($sotto -match '(^\\|\\\\|\.\.)') { throw (Get-CCTesto -Chiave 'registro.sottochiaveNonValida' -Valori @{ sottochiave = $sotto }) }
            $k = if ($sotto) { $principale.CreateSubKey($sotto, $true) } else { $principale }
            $k.SetValue([string]$v.nome, (ConvertFrom-CCRegCopiaDato -Copia $v), [Microsoft.Win32.RegistryValueKind]([string]$v.tipo))
        }
    }
    finally { $principale.Dispose() }
}

# --- Esecutore 'registro-elimina': parametri { radice, percorso, valore } (valore '' = tutta la chiave) ---

Register-CCExecutor -Tipo 'registro-elimina' -Reversibile $true `
    -GetState {
        param($Azione)
        $p = $Azione.parametri
        Assert-CCRegistroEliminabile -Parametri $p
        $base = Open-CCRegBase -Radice ([string]$p.radice)
        try {
            if ([string]$p.valore) {
                $k = $base.OpenSubKey([string]$p.percorso)
                if ($null -eq $k) { return $null }
                try {
                    if (@($k.GetValueNames()) -notcontains [string]$p.valore) { return $null }
                    return (ConvertTo-CCRegCopiaValore -Chiave $k -Nome ([string]$p.valore))
                }
                finally { $k.Dispose() }
            }
            $k = $base.OpenSubKey([string]$p.percorso)
            if ($null -eq $k) { return $null }
            try { return (Get-CCRegCopiaChiave -Chiave $k) } finally { $k.Dispose() }
        }
        finally { $base.Dispose() }
    } `
    -Apply {
        param($Azione)
        $p = $Azione.parametri
        Assert-CCRegistroEliminabile -Parametri $p
        $base = Open-CCRegBase -Radice ([string]$p.radice)
        try {
            if ([string]$p.valore) {
                $k = $base.OpenSubKey([string]$p.percorso, $true)
                if ($null -eq $k) { return }
                try { $k.DeleteValue([string]$p.valore, $false) } finally { $k.Dispose() }
                return
            }
            $base.DeleteSubKeyTree([string]$p.percorso, $false)
        }
        finally { $base.Dispose() }
    } `
    -Restore {
        param($Azione, $Stato)
        $p = $Azione.parametri
        Assert-CCRegistroEliminabile -Parametri $p
        if ($null -eq $Stato) { return }
        $base = Open-CCRegBase -Radice ([string]$p.radice)
        try {
            if ([string]$p.valore) {
                # La copia vale solo per il suo valore: un file di sessione modificato non scrive altrove.
                if ([string]$Stato.nome -ne [string]$p.valore -or [string]$Stato.sotto) { throw (Get-CCTesto -Chiave 'registro.copiaNonCorrisponde') }
                $k = $base.CreateSubKey([string]$p.percorso, $true)
                try {
                    if (@($k.GetValueNames()) -contains [string]$p.valore) { throw (Get-CCTesto -Chiave 'registro.valoreDiNuovo' -Valori @{ valore = [string]$p.valore }) }
                    $k.SetValue([string]$p.valore, (ConvertFrom-CCRegCopiaDato -Copia $Stato), [Microsoft.Win32.RegistryValueKind]([string]$Stato.tipo))
                }
                finally { $k.Dispose() }
                return
            }
            $esistente = $base.OpenSubKey([string]$p.percorso)
            if ($null -ne $esistente) { $esistente.Dispose(); throw (Get-CCTesto -Chiave 'registro.chiaveDiNuovo') }
            Restore-CCRegCopiaChiave -Base $base -Percorso ([string]$p.percorso) -Copia $Stato
        }
        finally { $base.Dispose() }
    } `
    -IsDone { param($Azione, $Stato) $null -eq $Stato }

# --- Segnalazioni ---

# Vero solo quando il file manca davvero: percorso completo su un disco fisso presente, fuori da Windows
# (le voci di sistema e quelle a 32 bit di System32 non si giudicano). Unita' staccate o di rete: non si sa.
function Test-CCFileMancante {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Percorso, [scriptblock]$Esiste = { param($p) Test-Path -LiteralPath $p }, [scriptblock]$DiscoFisso = $null)
    if ($Percorso -notmatch '^[A-Za-z]:\\') { return $false }
    $win = [System.Environment]::GetEnvironmentVariable('SystemRoot')
    if ($win -and ($Percorso -ieq $win -or $Percorso.StartsWith($win + '\', [System.StringComparison]::OrdinalIgnoreCase))) { return $false }
    if ($null -eq $DiscoFisso) {
        $DiscoFisso = {
            param($u)
            try { $d = New-Object System.IO.DriveInfo($u); $d.IsReady -and $d.DriveType -eq [System.IO.DriveType]::Fixed } catch { $false }
        }
    }
    if (-not [bool](& $DiscoFisso $Percorso.Substring(0, 2))) { return $false }
    -not [bool](& $Esiste $Percorso)
}

function Get-CCRegistroId {
    param([string]$Categoria, [string]$Radice, [string]$Percorso, [AllowEmptyString()][string]$Valore)
    $nome = if ($Valore) { $Valore } else { ($Percorso -split '\\')[-1] }
    $sha = [System.Security.Cryptography.SHA1]::Create()
    $h = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes(($Radice + '\' + $Percorso + '|' + $Valore).ToLowerInvariant()))
    $impronta = (($h | Select-Object -First 4) | ForEach-Object { $_.ToString('x2') }) -join ''
    $pulito = ConvertTo-CCIdAscii -Testo $nome
    if ($pulito.Length -gt 40) { $pulito = $pulito.Substring(0, 40).Trim('-') }
    'registro-' + $Categoria + '-' + $Radice.ToLowerInvariant() + '-' + $pulito + '-' + $impronta
}

# Le voci grezze delle zone (senza giudizio): una per valore di Run/RunOnce, una per sottochiave di Uninstall
# e App Paths, con i dati che servono a giudicarle.
function Get-CCRegistroVociGrezze {
    [CmdletBinding()]
    param()
    foreach ($radice in $script:CCRegRadiciValide) {
        $base = $null
        try { $base = Open-CCRegBase -Radice $radice } catch { continue }
        try {
            foreach ($z in $script:CCRegZone) {
                $k = $null
                try { $k = $base.OpenSubKey($z.Percorso) } catch { $k = $null }
                if ($null -eq $k) { continue }
                try {
                    if ($z.Tipo -eq 'valore') {
                        foreach ($n in $k.GetValueNames()) {
                            if (-not $n) { continue }
                            [pscustomobject]@{
                                categoria = $z.Categoria; radice = $radice; percorso = $z.Percorso; valore = $n; nome = $n
                                comando = [string]$k.GetValue($n); cartella = ''; disinstalla = ''
                            }
                        }
                        continue
                    }
                    foreach ($s in $k.GetSubKeyNames()) {
                        $sk = $null
                        try { $sk = $k.OpenSubKey($s) } catch { $sk = $null }
                        if ($null -eq $sk) { continue }
                        try {
                            $voce = [pscustomobject]@{
                                categoria = $z.Categoria; radice = $radice; percorso = ($z.Percorso + '\' + $s); valore = ''; nome = $s
                                comando = ''; cartella = ''; disinstalla = ''
                            }
                            if ($z.Categoria -eq 'disinstalla') {
                                $dn = [string]$sk.GetValue('DisplayName')
                                if ($dn) { $voce.nome = $dn }
                                $voce.cartella = [string]$sk.GetValue('InstallLocation')
                                $voce.disinstalla = [string]$sk.GetValue('UninstallString')
                            }
                            else { $voce.comando = [string]$sk.GetValue('') }
                            $voce
                        }
                        finally { $sk.Dispose() }
                    }
                }
                finally { $k.Dispose() }
            }
        }
        finally { $base.Dispose() }
    }
}

# Il giudizio sulle voci grezze: restituisce solo le voci orfane o sospette, con il motivo.
function Get-CCRegistroSegnalazioni {
    [CmdletBinding()]
    param([object[]]$Voci, [scriptblock]$FileMancante = $null)
    if (-not $PSBoundParameters.ContainsKey('Voci')) { $Voci = @(Get-CCRegistroVociGrezze) }
    if ($null -eq $FileMancante) { $FileMancante = { param($p) Test-CCFileMancante -Percorso $p } }
    $mancante = { param($p) [bool](& $FileMancante ([System.Environment]::ExpandEnvironmentVariables([string]$p).Trim().Trim('"').TrimEnd('\'))) }
    foreach ($v in @($Voci)) {
        if ($null -eq $v) { continue }
        $motivo = ''
        $sospetta = $false
        $dato = ''
        switch ([string]$v.categoria) {
            'avvio' {
                $dato = [string]$v.comando
                $file = Get-CCPercorsoDaComando -Comando $dato
                if ($file -and (& $mancante $file)) { $motivo = Get-CCTesto -Chiave 'registro.motivo.avvioMancante' -Valori @{ file = $file } }
                elseif ($dato -match $script:CCAvvioSospettaRx) { $motivo = Get-CCTesto -Chiave 'registro.motivo.avvioSospetto'; $sospetta = $true }
            }
            'disinstalla' {
                # Orfana solo se mancano sia la cartella sia il programma di disinstallazione (le MSI usano
                # msiexec, che c'e' sempre: non risultano mai orfane).
                $dato = [string]$v.cartella
                $dis = Get-CCPercorsoDaComando -Comando ([string]$v.disinstalla)
                if ($dato -and $dis -and (& $mancante $dato) -and (& $mancante $dis)) {
                    $motivo = Get-CCTesto -Chiave 'registro.motivo.disinstallaOrfana' -Valori @{ cartella = $dato }
                }
            }
            'percorsi-app' {
                $dato = [string]$v.comando
                if ($dato -and (& $mancante $dato)) { $motivo = Get-CCTesto -Chiave 'registro.motivo.percorsoMancante' -Valori @{ percorso = $dato } }
            }
        }
        if (-not $motivo) { continue }
        if (-not (Test-CCRegistroEliminabile -Radice ([string]$v.radice) -Percorso ([string]$v.percorso) -Valore ([string]$v.valore))) { continue }
        [pscustomobject][ordered]@{
            id        = Get-CCRegistroId -Categoria ([string]$v.categoria) -Radice ([string]$v.radice) -Percorso ([string]$v.percorso) -Valore ([string]$v.valore)
            categoria = [string]$v.categoria
            nome      = [string]$v.nome
            motivo    = $motivo
            sospetta  = $sospetta
            dove      = ([string]$v.radice + '\' + [string]$v.percorso)
            valore    = [string]$v.valore
            dato      = $dato
            radice    = [string]$v.radice
            percorso  = [string]$v.percorso
        }
    }
}

function New-CCRegistroAzioni {
    [CmdletBinding()]
    param([object[]]$Segnalazioni)
    if (-not $PSBoundParameters.ContainsKey('Segnalazioni')) { $Segnalazioni = @(Get-CCRegistroSegnalazioni) }
    foreach ($s in @($Segnalazioni)) {
        $titolo = if ($s.sospetta) { Get-CCTesto -Chiave 'registro.azione.titoloSospetta' -Valori @{ nome = [string]$s.nome } } else { Get-CCTesto -Chiave 'registro.azione.titoloOrfana' -Valori @{ nome = [string]$s.nome } }
        [pscustomobject]@{
            id = [string]$s.id; modulo = 'registro'; titolo = $titolo
            spiegazione = (Get-CCTesto -Chiave 'registro.azione.spiegazione' -Valori @{ motivo = [string]$s.motivo })
            livello = 'avanzata'; tipo = 'registro-elimina'
            parametri = [pscustomobject]@{ radice = [string]$s.radice; percorso = [string]$s.percorso; valore = [string]$s.valore }
            bloccata_da = @(); sintomi = @(); riavvio = $false
        }
    }
}

# Solo in Tecnico: il cliente non vede mai le voci di registro.
Register-CCPlanSource -Nome 'registro' -Source {
    param($Profilo, $Modalita)
    if ($Modalita -ne 'tecnico') { return }
    New-CCRegistroAzioni
}
