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
    # Ogni voce dello Store: { pacchetto, nome (leggibile), bloccata_da }. Le app Xbox sono sempre bloccate da 'gaming'.
    $voci = New-Object System.Collections.ArrayList
    foreach ($x in @($b.store)) {
        if ($null -eq $x) { continue }
        if ($x -is [string]) { $pacchetto = $x; $nome = $x; $bloccata = @() }
        else {
            $pacchetto = [string]$x.pacchetto
            $nome = [string]$x.nome
            $bloccata = @(ConvertTo-CCList $x.bloccata_da)
        }
        if (-not $pacchetto) { continue }
        if (-not $nome) { $nome = $pacchetto }
        if ($pacchetto -match '(?i)xbox' -and $bloccata -notcontains 'gaming') { $bloccata += 'gaming' }
        $null = $voci.Add([pscustomobject]@{ pacchetto = $pacchetto; nome = $nome; bloccata_da = @($bloccata) })
    }
    [pscustomobject]@{
        store       = @($voci | ForEach-Object { $_.pacchetto })
        store_voci  = @($voci)
        da_evitare  = @(ConvertTo-CCList $b.da_evitare)
        abbandonati = @(ConvertTo-CCList $b.abbandonati)
    }
}

# Nomi con il punto (nome completo del pacchetto): uguaglianza esatta. Senza punto: il nome contiene la parola.
# Restituisce la voce di bloatware.json corrispondente (oppure $null); Store accetta testi o voci { pacchetto }.
function Find-CCVoceBloatware {
    param([AllowEmptyString()][string]$Nome, [object[]]$Store)
    if (-not $Nome) { return $null }
    foreach ($voce in @($Store)) {
        if ($null -eq $voce) { continue }
        if ($voce -is [string]) { $s = $voce } else { $s = [string]$voce.pacchetto }
        if (-not $s) { continue }
        if ($s.Contains('.')) {
            if ($Nome -ieq $s) { return $voce }
        }
        elseif ($Nome.IndexOf($s, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { return $voce }
    }
    $null
}

function Test-CCNomeBloatware {
    param([AllowEmptyString()][string]$Nome, [object[]]$Store)
    $null -ne (Find-CCVoceBloatware -Nome $Nome -Store $Store)
}

# Pacchetti predisposti in Windows per ogni nuovo utente (installati insieme al sistema). Se non si riesce a
# saperlo (per esempio senza diritti di amministratore) l'elenco e' vuoto: le app diventano 'avanzata'.
function Get-CCPacchettiPredisposti {
    try { @(Get-AppxProvisionedPackage -Online -ErrorAction Stop | ForEach-Object { [string]$_.DisplayName } | Where-Object { $_ }) }
    catch { @() }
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
        # Al contrario (nome del programma dentro quello dell'antivirus) solo con nomi di almeno 4 lettere:
        # 'Go' o 'PC' sono dentro troppi nomi.
        $dentro = ($Nome.IndexOf($av, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
        if (-not $dentro -and $Nome.Length -ge 4) { $dentro = ($av.IndexOf($Nome, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) }
        if ($dentro) {
            $null = $segnali.Add('antivirus-doppio')
            break
        }
    }
    @($segnali)
}

function ConvertTo-CCMegabyte {
    param($Kb)
    if ($null -eq $Kb) { return $null }
    if ($Kb -is [System.Array]) { if ($Kb.Length -eq 0) { return $null } else { $Kb = $Kb[0] } }
    try {
        $n = [double]$Kb
        if ($n -le 0) { return $null }
        [math]::Round($n / 1024, 1)
    }
    catch { $null = $_; $null }
}

function Get-CCValoreRegistro {
    param($Voce, [string]$Nome)
    # Una chiave senza valori da' $null: non e' un errore, semplicemente non c'e' il valore.
    if ($null -eq $Voce) { return $null }
    $p = $Voce.PSObject.Properties[$Nome]
    if ($null -eq $p) { return $null }
    $p.Value
}

# Un numero dal registro anche quando il programma l'ha scritto in un formato insolito (elenco, testo, binario):
# si prende il primo elemento; se non e' un numero vale $Altrimenti. Un valore strano non deve far saltare la voce.
function ConvertTo-CCInteroRegistro {
    param($Valore, [int]$Altrimenti = 0)
    if ($null -eq $Valore) { return $Altrimenti }
    if ($Valore -is [System.Array]) {
        if ($Valore.Length -eq 0) { return $Altrimenti }
        $Valore = $Valore[0]
    }
    $n = 0
    if ([int]::TryParse(([string]$Valore).Trim(), [ref]$n)) { return $n }
    $Altrimenti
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
                    if ((ConvertTo-CCInteroRegistro (Get-CCValoreRegistro $v 'SystemComponent')) -eq 1) { continue }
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
                catch { Write-CCAvviso (Get-CCTesto -Chiave 'programmi.voceNonLetta' -Valori @{ errore = [string]$_.Exception.Message }) }
            }
        }
        catch { Write-CCAvviso (Get-CCTesto -Chiave 'programmi.chiaveNonLetta' -Valori @{ errore = [string]$_.Exception.Message }) }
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
        catch { Write-CCAvviso (Get-CCTesto -Chiave 'programmi.storeNonLetti' -Valori @{ errore = [string]$_.Exception.Message }) }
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
        if ($trovati.Count -eq 0) { throw (Get-CCTesto -Chiave 'programmi.pacchettoNonInstallato' -Valori @{ pacchetto = [string]$Azione.parametri.pacchetto }) }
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
        if ($null -eq $a) { throw (Get-CCTesto -Chiave 'programmi.nonTrovato' -Valori @{ id = [string]$Azione.parametri.id }) }
        $stringa = $a.disinstalla_silenziosa
        if (-not $stringa) { $stringa = $a.disinstalla }
        $cmd = ConvertTo-CCComandoDisinstalla -Stringa ([string]$stringa)
        if ($null -eq $cmd -or -not $cmd.File) { throw (Get-CCTesto -Chiave 'programmi.senzaRimozione' -Valori @{ nome = [string]$a.nome }) }
        if ($cmd.Argomenti) { $proc = Start-Process -FilePath $cmd.File -ArgumentList $cmd.Argomenti -WindowStyle Normal -Wait -PassThru -ErrorAction Stop }
        else { $proc = Start-Process -FilePath $cmd.File -WindowStyle Normal -Wait -PassThru -ErrorAction Stop }
        if ($null -ne $proc -and $null -ne $proc.ExitCode -and @(0, 3010, 1641) -notcontains [int]$proc.ExitCode) {
            throw (Get-CCTesto -Chiave 'programmi.rimozioneCodice' -Valori @{ codice = [int]$proc.ExitCode })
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
        [ValidateSet('cliente', 'casa', 'tecnico')][string]$Modalita = 'cliente',
        [object[]]$Apps,
        [AllowEmptyCollection()][string[]]$Predisposti
    )
    if (-not $PSBoundParameters.ContainsKey('Apps')) { $Apps = @(Get-CCInstalledApps) }
    $regole = Get-CCBloatware
    $elencoPredisposti = $null
    $visti = @{}
    foreach ($app in @($Apps)) {
        if ($null -eq $app) { continue }
        $segnali = @($app.segnali)
        $azione = $null
        $nome = [string]$app.nome
        if ([string]$app.tipo -eq 'store') {
            if ($segnali -notcontains 'bloatware' -or -not $app.pacchetto) { continue }
            if ($null -eq $elencoPredisposti) {
                if ($PSBoundParameters.ContainsKey('Predisposti')) { $elencoPredisposti = @($Predisposti) } else { $elencoPredisposti = @(Get-CCPacchettiPredisposti) }
            }
            $pacchetto = [string]$app.pacchetto
            $voceB = Find-CCVoceBloatware -Nome $pacchetto -Store $regole.store_voci
            $leggibile = $pacchetto
            $bloccata = @()
            if ($null -ne $voceB) { $leggibile = [string]$voceB.nome; $bloccata = @($voceB.bloccata_da) }
            if ($pacchetto -match '(?i)xbox' -and $bloccata -notcontains 'gaming') { $bloccata += 'gaming' }
            foreach ($c in @(Get-CCCategorieProtette -Voce ([pscustomobject]@{ nome = $leggibile; comando = $pacchetto; percorso_file = ''; editore = '' }) -Nota $null)) { if ($bloccata -notcontains $c) { $bloccata += $c } }
            # Sicura solo se l'app e' arrivata con Windows (predisposta per ogni utente); altrimenti puo' essere
            # stata installata apposta (Netflix, Spotify...) e la decide il tecnico.
            if ($elencoPredisposti -contains $pacchetto) {
                $livello = 'sicura'
                $spiegazione = Get-CCTesto -Chiave 'programmi.appx.spiegazionePredisposta'
            }
            else {
                $livello = 'avanzata'
                $spiegazione = Get-CCTesto -Chiave 'programmi.appx.spiegazioneNonPredisposta'
            }
            $azione = [pscustomobject]@{
                id = 'app-appx-' + (ConvertTo-CCIdAscii -Testo $pacchetto); modulo = 'programmi'
                titolo = (Get-CCTesto -Chiave 'programmi.appx.titolo' -Valori @{ nome = $leggibile })
                spiegazione = $spiegazione
                livello = $livello; tipo = 'appx'
                parametri = [pscustomobject]@{ pacchetto = $pacchetto }
                bloccata_da = @($bloccata); sintomi = @(); riavvio = $false
            }
        }
        elseif ([string]$app.tipo -eq 'desktop') {
            # Disinstallare un programma desktop e' una decisione da tecnico.
            if ($Modalita -ne 'tecnico') { continue }
            if (-not ($app.disinstalla -or $app.disinstalla_silenziosa)) { continue }
            $motivi = @()
            if ($segnali -contains 'da-evitare') { $motivi += (Get-CCTesto -Chiave 'programmi.motivo.daEvitare') }
            if ($segnali -contains 'abbandonato') { $motivi += (Get-CCTesto -Chiave 'programmi.motivo.abbandonato') }
            if ($segnali -contains 'antivirus-doppio') { $motivi += (Get-CCTesto -Chiave 'programmi.motivo.antivirusDoppio') }
            if ($motivi.Count -eq 0) { continue }
            $azione = [pscustomobject]@{
                id = [string]$app.id; modulo = 'programmi'
                titolo = (Get-CCTesto -Chiave 'programmi.disinstalla.titolo' -Valori @{ nome = $nome })
                spiegazione = (Get-CCTesto -Chiave 'programmi.disinstalla.spiegazione' -Valori @{ motivi = ($motivi -join '; ') })
                livello = 'avanzata'; tipo = 'disinstalla'
                # nome: l'avanzamento dell'applica lo passa all'app senza ricavarlo dal titolo tradotto.
                parametri = [pscustomobject]@{ id = [string]$app.id; nome = $nome }
                bloccata_da = @(Get-CCCategorieProtette -Voce ([pscustomobject]@{ nome = $nome; comando = [string]$app.disinstalla; percorso_file = ''; editore = [string]$app.editore }) -Nota $null); sintomi = @(); riavvio = $false
                preselezionata = $false
            }
        }
        if ($null -eq $azione) { continue }
        $k = ([string]$azione.id).ToLowerInvariant()
        if ($visti.ContainsKey($k)) { continue }
        $visti[$k] = $true
        $azione
    }
}

Register-CCPlanSource -Nome 'apps' -Source { param($Profilo, $Modalita) New-CCAppsAzioni -Modalita $Modalita }
