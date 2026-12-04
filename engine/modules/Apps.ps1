# Modulo Programmi installati: inventario, esecutori 'appx' e 'disinstalla', azioni generate.

$script:CCUninstallChiavi = @(
    @{ Percorso = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'; Prefisso = 'hklm' },
    @{ Percorso = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'; Prefisso = 'hklm32' },
    @{ Percorso = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'; Prefisso = 'hkcu' }
)

function Get-CCBloatware {
    [CmdletBinding()]
    param([string]$Percorso)
    if (-not $Percorso) { $Percorso = Join-Path $script:CCRoot 'catalog\bloatware.json' }
    $b = @(Read-CCJson -Percorso $Percorso)[0]
    [pscustomobject]@{
        store       = @(ConvertTo-CCList $b.store)
        da_evitare  = @(ConvertTo-CCList $b.da_evitare)
        abbandonati = @(ConvertTo-CCList $b.abbandonati)
    }
}

# Nomi con il punto (nome completo del pacchetto): uguaglianza esatta. Senza punto: il nome contiene la parola.
function Test-CCNomeBloatware {
    param([AllowEmptyString()][string]$Nome, [string[]]$Store)
    if (-not $Nome) { return $false }
    foreach ($s in @($Store)) {
        if (-not $s) { continue }
        if ($s.Contains('.')) {
            if ($Nome -ieq $s) { return $true }
        }
        elseif ($Nome.IndexOf($s, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
    }
    $false
}

# InstallDate dei programmi e' yyyyMMdd; qualsiasi altra cosa non e' una data utilizzabile.
function ConvertTo-CCDataInstallazione {
    param([AllowEmptyString()][AllowNull()][string]$Testo)
    if (-not $Testo) { return $null }
    $d = [datetime]::MinValue
    $ok = [datetime]::TryParseExact($Testo.Trim(), 'yyyyMMdd', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$d)
    if ($ok) { return $d }
    $null
}

function Test-CCRegolaCorrisponde {
    param([string]$Testo, [string[]]$Regole)
    foreach ($r in @($Regole)) {
        if (-not $r) { continue }
        try { if ($Testo -match $r) { return $true } } catch { $null = $_ }
    }
    $false
}

# Prodotti antivirus (displayName, productState): nomi di terzi da segnalare se piu' di un prodotto e' attivo.
function Get-CCNomiAntivirusDoppi {
    param([object[]]$Prodotti)
    $attivi = @()
    foreach ($p in @($Prodotti)) {
        if ($null -eq $p) { continue }
        try {
            $stato = [int64]$p.productState
            if ((($stato -shr 12) -band 0xF) -eq 1) { $attivi += $p }
        }
        catch { $null = $_ }
    }
    if ($attivi.Count -lt 2) { return @() }
    @($attivi | ForEach-Object { [string]$_.displayName } | Where-Object { $_ -and $_ -notmatch '(?i)defender' })
}

function Get-CCNomiAntivirus {
    try {
        $prodotti = @(Get-CimInstance -Namespace 'root\SecurityCenter2' -ClassName AntiVirusProduct -ErrorAction Stop)
        return @(Get-CCNomiAntivirusDoppi -Prodotti $prodotti)
    }
    catch { return @() }   # Windows Server non ha questo spazio dei nomi: nessun segnale.
}

function Get-CCSegnaliDesktop {
    param(
        [string]$Nome, [AllowEmptyString()][string]$Editore, $InstallatoIl, $Regole, [string[]]$NomiAntivirus = @()
    )
    $segnali = New-Object System.Collections.ArrayList
    if (Test-CCRegolaCorrisponde -Testo $Nome -Regole $Regole.da_evitare) { $null = $segnali.Add('da-evitare') }
    if (Test-CCRegolaCorrisponde -Testo $Nome -Regole $Regole.abbandonati) { $null = $segnali.Add('abbandonato') }
    if ($null -ne $InstallatoIl -and $Editore -notmatch 'Microsoft') {
        if ([datetime]$InstallatoIl -lt (Get-Date).AddYears(-5)) { $null = $segnali.Add('vecchio') }
    }
    foreach ($av in @($NomiAntivirus)) {
        if (-not $av -or $av.Length -lt 4) { continue }
        if ($Nome.IndexOf($av, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -or $av.IndexOf($Nome, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
            $null = $segnali.Add('antivirus-doppio')
            break
        }
    }
    , @($segnali)
}

function ConvertTo-CCMegabyte {
    param($Kb)
    if ($null -eq $Kb) { return $null }
    try {
        $n = [double]$Kb
        if ($n -le 0) { return $null }
        [math]::Round($n / 1024, 1)
    }
    catch { $null = $_; $null }
}

function Get-CCValoreRegistro {
    param($Voce, [string]$Nome)
    $p = $Voce.PSObject.Properties[$Nome]
    if ($null -eq $p) { return $null }
    $p.Value
}

function Get-CCInstalledApps {
    [CmdletBinding()]
    param([switch]$SoloDesktop)
    $regole = Get-CCBloatware
    $nomiAv = @(Get-CCNomiAntivirus)
    $risultato = New-Object System.Collections.ArrayList

    foreach ($sorgente in $script:CCUninstallChiavi) {
        try {
            if (-not (Test-Path -LiteralPath $sorgente.Percorso)) { continue }
            foreach ($chiave in @(Get-ChildItem -LiteralPath $sorgente.Percorso -ErrorAction SilentlyContinue)) {
                try {
                    $v = Get-ItemProperty -LiteralPath $chiave.PSPath -ErrorAction Stop
                    $nome = [string](Get-CCValoreRegistro $v 'DisplayName')
                    if ([string]::IsNullOrWhiteSpace($nome)) { continue }
                    if ([int](Get-CCValoreRegistro $v 'SystemComponent') -eq 1) { continue }
                    $editore = [string](Get-CCValoreRegistro $v 'Publisher')
                    $data = ConvertTo-CCDataInstallazione -Testo ([string](Get-CCValoreRegistro $v 'InstallDate'))
                    $dataTesto = $null
                    if ($null -ne $data) { $dataTesto = $data.ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture) }
                    $silenziosa = [string](Get-CCValoreRegistro $v 'QuietUninstallString')
                    $normale = [string](Get-CCValoreRegistro $v 'UninstallString')
                    $null = $risultato.Add([pscustomobject][ordered]@{
                            id                     = 'app-desktop-' + $sorgente.Prefisso + '-' + (ConvertTo-CCIdAscii -Testo ([string]$chiave.PSChildName))
                            nome                   = $nome
                            versione               = [string](Get-CCValoreRegistro $v 'DisplayVersion')
                            editore                = $editore
                            installato_il          = $dataTesto
                            dimensione_mb          = ConvertTo-CCMegabyte (Get-CCValoreRegistro $v 'EstimatedSize')
                            tipo                   = 'desktop'
                            pacchetto              = $null
                            disinstalla            = $(if ($normale) { $normale } else { $null })
                            disinstalla_silenziosa = $(if ($silenziosa) { $silenziosa } else { $null })
                            segnali                = @(Get-CCSegnaliDesktop -Nome $nome -Editore $editore -InstallatoIl $data -Regole $regole -NomiAntivirus $nomiAv)
                        })
                }
                catch { Write-Verbose "Voce non letta: $($_.Exception.Message)" }
            }
        }
        catch { Write-Verbose "Chiave non letta: $($_.Exception.Message)" }
    }

    if (-not $SoloDesktop) {
        try {
            foreach ($p in @(Get-AppxPackage -ErrorAction Stop)) {
                if ($null -eq $p -or -not $p.Name) { continue }
                if ($p.IsFramework -or $p.NonRemovable -or [string]$p.SignatureKind -eq 'System') { continue }
                $segnali = @()
                if (Test-CCNomeBloatware -Nome ([string]$p.Name) -Store $regole.store) { $segnali = @('bloatware') }
                $null = $risultato.Add([pscustomobject][ordered]@{
                        id                     = 'app-store-' + (ConvertTo-CCIdAscii -Testo ([string]$p.Name))
                        nome                   = [string]$p.Name
                        versione               = [string]$p.Version
                        editore                = [string]$p.Publisher
                        installato_il          = $null
                        dimensione_mb          = $null
                        tipo                   = 'store'
                        pacchetto              = [string]$p.Name
                        disinstalla            = $null
                        disinstalla_silenziosa = $null
                        segnali                = $segnali
                    })
            }
        }
        catch { Write-Verbose "Pacchetti dello Store non letti: $($_.Exception.Message)" }
    }
    foreach ($x in $risultato) { $x }
}

# --- Esecutore 'appx': rimuove il pacchetto per l'utente corrente (mai -AllUsers, mai il pacchetto di base) ---

Register-CCExecutor -Tipo 'appx' -Reversibile $false `
    -GetState {
        param($Azione)
        $p = @(Get-AppxPackage -Name ([string]$Azione.parametri.pacchetto) -ErrorAction SilentlyContinue)[0]
        if ($null -eq $p) { return $null }
        [string]$p.PackageFullName
    } `
    -Apply {
        param($Azione)
        $trovati = @(Get-AppxPackage -Name ([string]$Azione.parametri.pacchetto) -ErrorAction Stop)
        if ($trovati.Count -eq 0) { throw "Pacchetto non installato: $($Azione.parametri.pacchetto)" }
        foreach ($t in $trovati) { Remove-AppxPackage -Package ([string]$t.PackageFullName) -ErrorAction Stop }
    } `
    -Restore {
        param($Azione, $Stato)
        # Non reversibile: si reinstalla dallo Store (lo Storico lo spiega).
        $null = $Stato
    } `
    -Esiste {
        param($Azione)
        $null -ne @(Get-AppxPackage -Name ([string]$Azione.parametri.pacchetto) -ErrorAction SilentlyContinue)[0]
    }

# --- Esecutore 'disinstalla': lancia il programma di rimozione del programma ---

# Separa file e argomenti da una stringa di disinstallazione; MsiExec /I{GUID} diventa /X{GUID}.
function ConvertTo-CCComandoDisinstalla {
    param([AllowEmptyString()][AllowNull()][string]$Stringa)
    if ([string]::IsNullOrWhiteSpace($Stringa)) { return $null }
    $c = [System.Environment]::ExpandEnvironmentVariables($Stringa.Trim())
    $m = [regex]::Match($c, '(?i)^"?(?:[^"]*\\)?msiexec(?:\.exe)?"?\s+.*?/[IX]\s*(\{[0-9A-Fa-f-]+\})')
    if ($m.Success) {
        return [pscustomobject]@{ File = 'msiexec.exe'; Argomenti = ('/X' + $m.Groups[1].Value) }
    }
    $m = [regex]::Match($c, '^"([^"]+)"\s*(.*)$')
    if ($m.Success) { return [pscustomobject]@{ File = $m.Groups[1].Value; Argomenti = $m.Groups[2].Value.Trim() } }
    $m = [regex]::Match($c, '(?i)^(.+?\.(exe|bat|cmd|com|msc))(?:\s+(.*))?$')
    if ($m.Success) { return [pscustomobject]@{ File = $m.Groups[1].Value; Argomenti = $m.Groups[3].Value.Trim() } }
    $parti = $c -split '\s+', 2
    $resto = ''
    if ($parti.Count -gt 1) { $resto = $parti[1] }
    [pscustomobject]@{ File = $parti[0]; Argomenti = $resto.Trim() }
}

function Find-CCAppPerId {
    param([string]$Id)
    @(Get-CCInstalledApps -SoloDesktop | Where-Object { $_.id -eq $Id })[0]
}

Register-CCExecutor -Tipo 'disinstalla' -Reversibile $false `
    -GetState {
        param($Azione)
        $a = Find-CCAppPerId -Id ([string]$Azione.parametri.id)
        if ($null -eq $a) { return $null }
        [string]$a.versione
    } `
    -Apply {
        param($Azione)
        $a = Find-CCAppPerId -Id ([string]$Azione.parametri.id)
        if ($null -eq $a) { throw "Programma non trovato: $($Azione.parametri.id)" }
        $stringa = $a.disinstalla_silenziosa
        if (-not $stringa) { $stringa = $a.disinstalla }
        $cmd = ConvertTo-CCComandoDisinstalla -Stringa ([string]$stringa)
        if ($null -eq $cmd -or -not $cmd.File) { throw "Il programma $($a.nome) non ha un programma di rimozione." }
        if ($cmd.Argomenti) { $proc = Start-Process -FilePath $cmd.File -ArgumentList $cmd.Argomenti -Wait -PassThru -ErrorAction Stop }
        else { $proc = Start-Process -FilePath $cmd.File -Wait -PassThru -ErrorAction Stop }
        if ($null -ne $proc -and $null -ne $proc.ExitCode -and @(0, 3010, 1641) -notcontains [int]$proc.ExitCode) {
            throw "La rimozione e' terminata con codice $($proc.ExitCode)."
        }
    } `
    -Restore {
        param($Azione, $Stato)
        # Non reversibile: il programma va reinstallato a mano.
        $null = $Stato
    } `
    -Esiste {
        param($Azione)
        $null -ne (Find-CCAppPerId -Id ([string]$Azione.parametri.id))
    }

# --- Azioni generate dall'inventario (fonte registrata in Get-CCPlan) ---

function New-CCAppsAzioni {
    [CmdletBinding()]
    param(
        [ValidateSet('cliente', 'tecnico')][string]$Modalita = 'cliente',
        [object[]]$Apps
    )
    if (-not $PSBoundParameters.ContainsKey('Apps')) { $Apps = @(Get-CCInstalledApps) }
    $visti = @{}
    foreach ($app in @($Apps)) {
        if ($null -eq $app) { continue }
        $segnali = @($app.segnali)
        $azione = $null
        $nome = [string]$app.nome
        if ([string]$app.tipo -eq 'store') {
            if ($segnali -notcontains 'bloatware' -or -not $app.pacchetto) { continue }
            $azione = [pscustomobject]@{
                id = 'app-appx-' + (ConvertTo-CCIdAscii -Testo ([string]$app.pacchetto)); modulo = 'programmi'
                titolo = "Rimuovi l'app $nome"
                spiegazione = "Questa app e' stata installata insieme a Windows (pubblicita', giochi o programmi non piu' aggiornati) e di solito non serve. Viene tolta solo per il tuo utente; se la rivuoi, si reinstalla gratis dallo Store di Microsoft."
                livello = 'sicura'; tipo = 'appx'
                parametri = [pscustomobject]@{ pacchetto = [string]$app.pacchetto }
                bloccata_da = @(); sintomi = @(); riavvio = $false
            }
        }
        elseif ([string]$app.tipo -eq 'desktop') {
            if ($Modalita -eq 'cliente') { continue }
            if (-not ($app.disinstalla -or $app.disinstalla_silenziosa)) { continue }
            $motivi = @()
            if ($segnali -contains 'da-evitare') { $motivi += "e' un programma di quelli che promettono di velocizzare il computer ma di solito lo rallentano o lo danneggiano" }
            if ($segnali -contains 'abbandonato') { $motivi += "non e' piu' supportato dal produttore e non riceve correzioni di sicurezza" }
            if ($segnali -contains 'antivirus-doppio') { $motivi += "e' un secondo antivirus attivo insieme a un altro: due antivirus insieme si ostacolano e rallentano il computer" }
            if ($motivi.Count -eq 0) { continue }
            $azione = [pscustomobject]@{
                id = [string]$app.id; modulo = 'programmi'
                titolo = "Disinstalla $nome"
                spiegazione = 'Consigliato per la rimozione perche'' ' + ($motivi -join '; ') + '. Non si puo'' annullare dallo Storico: per riaverlo va reinstallato.'
                livello = 'avanzata'; tipo = 'disinstalla'
                parametri = [pscustomobject]@{ id = [string]$app.id }
                bloccata_da = @(); sintomi = @(); riavvio = $false
            }
        }
        if ($null -eq $azione) { continue }
        try { Assert-CCAzione -Azione $azione } catch { continue }
        $k = ([string]$azione.id).ToLowerInvariant()
        if ($visti.ContainsKey($k)) { continue }
        $visti[$k] = $true
        $azione
    }
}

Register-CCPlanSource -Nome 'apps' -Source { param($Profilo, $Modalita) New-CCAppsAzioni -Modalita $Modalita }
