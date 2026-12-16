# Modulo Prestazioni: esecutori 'piano-energia', 'ibernazione' e 'trim'.

$script:CCGuidPrestazioni = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
# Il piano Prestazioni elevate, se manca, si duplica sempre con questo GUID: cosi' si riconosce e si riusa.
$script:CCGuidPrestazioniCopia = '6c3f2b4a-7d1e-4c9b-9a0f-5e8d2c1b7a30'
$script:CCGuidBilanciato = '381b4222-f694-41f0-9685-ff5bb260df2e'
$script:CCReGuid = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'

# Il testo di powercfg e' localizzato: si leggono solo i GUID.
function ConvertFrom-CCPowercfgAttivo {
    [CmdletBinding()]
    param([string]$Testo)
    if ([string]::IsNullOrWhiteSpace($Testo)) { return $null }
    $m = [regex]::Match($Testo, $script:CCReGuid)
    if (-not $m.Success) { return $null }
    $m.Value.ToLowerInvariant()
}

function ConvertFrom-CCPowercfgElenco {
    [CmdletBinding()]
    param([string]$Testo)
    if ([string]::IsNullOrWhiteSpace($Testo)) { return @() }
    $guid = New-Object System.Collections.ArrayList
    foreach ($m in [regex]::Matches($Testo, $script:CCReGuid)) { $null = $guid.Add($m.Value.ToLowerInvariant()) }
    [string[]]$guid.ToArray()
}

# $true = TRIM attivo (DisableDeleteNotification = 0), $false = disattivato (1), $null = non si capisce.
function ConvertFrom-CCTrimRegistro {
    [CmdletBinding()]
    param($Valore)
    if ($null -eq $Valore) { return $null }
    $n = 0
    if (-not [int]::TryParse([string]$Valore, [ref]$n)) { return $null }
    if ($n -eq 0) { return $true }
    if ($n -eq 1) { return $false }
    $null
}

function Test-CCPianoPrestazioni {
    [CmdletBinding()]
    param([string]$Guid)
    if ([string]::IsNullOrWhiteSpace($Guid)) { return $false }
    @($script:CCGuidPrestazioni, $script:CCGuidPrestazioniCopia) -contains $Guid.ToLowerInvariant()
}

function Test-CCPortatile {
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue).Count -gt 0
}

function Test-CCDiscoSistemaSsd {
    [CmdletBinding()]
    param()
    try {
        $lettera = ([string]$env:SystemDrive).TrimEnd(':')[0]
        $part = Get-Partition -DriveLetter $lettera -ErrorAction Stop
        $numero = [int]@($part)[0].DiskNumber
        $disco = @(Get-PhysicalDisk -ErrorAction Stop | Where-Object { [string]$_.DeviceId -eq [string]$numero })
        if ($disco.Count -eq 0) { return $false }
        ([string]$disco[0].MediaType -eq 'SSD') -or ([string]$disco[0].BusType -eq 'NVMe')
    }
    catch { $false }
}

function Get-CCPowercfgTesto {
    param([Parameter(Mandatory)][string[]]$Argomenti, [switch]$Tollera)
    $testo = (& powercfg.exe @Argomenti 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0 -and -not $Tollera) { throw (Get-CCTesto -Chiave 'prestazioni.powercfgNonRiuscito' -Valori @{ argomenti = ($Argomenti -join ' '); codice = $LASTEXITCODE }) }
    $testo
}

function Get-CCPianoAttivo {
    ConvertFrom-CCPowercfgAttivo (Get-CCPowercfgTesto -Argomenti @('/getactivescheme'))
}

function Set-CCPianoAttivo {
    param([Parameter(Mandatory)][string]$Guid)
    $null = Get-CCPowercfgTesto -Argomenti @('/setactive', $Guid)
}

Register-CCExecutor -Tipo 'piano-energia' -Reversibile $true `
    -GetState {
        param($Azione)
        Get-CCPianoAttivo
    } `
    -Apply {
        param($Azione)
        $elenco = @(ConvertFrom-CCPowercfgElenco (Get-CCPowercfgTesto -Argomenti @('/list')))
        $guid = $script:CCGuidPrestazioni
        if ($elenco -notcontains $guid) {
            # Copia con GUID fisso: una seconda applicazione la riusa invece di crearne un'altra.
            $guid = $script:CCGuidPrestazioniCopia
            if ($elenco -notcontains $guid) {
                $null = Get-CCPowercfgTesto -Argomenti @('/duplicatescheme', $script:CCGuidPrestazioni, $guid)
                $elenco = @(ConvertFrom-CCPowercfgElenco (Get-CCPowercfgTesto -Argomenti @('/list')))
                if ($elenco -notcontains $guid) { throw (Get-CCTesto -Chiave 'prestazioni.pianoNonCreato') }
            }
        }
        $wake = @(Get-CCWakeFotografia)
        Set-CCPianoAttivo -Guid $guid
        Restore-CCWakeFotografia -Fotografia $wake
        Get-CCTesto -Chiave 'prestazioni.pianoImpostato'
    } `
    -Restore {
        param($Azione, $Stato)
        $elenco = @(ConvertFrom-CCPowercfgElenco (Get-CCPowercfgTesto -Argomenti @('/list')))
        $guid = $script:CCGuidBilanciato
        $precedente = $Stato
        if ($null -ne $Stato -and $Stato.PSObject.Properties['guid']) { $precedente = $Stato.guid }
        if ($precedente -and ($elenco -contains ([string]$precedente).ToLowerInvariant())) { $guid = ([string]$precedente).ToLowerInvariant() }
        Set-CCPianoAttivo -Guid $guid
        if ($null -ne $Stato -and $Stato.PSObject.Properties['wake']) { Restore-CCWakeFotografia -Fotografia @($Stato.wake) }
    } `
    -Esiste {
        param($Azione)
        if (Test-CCPortatile) { return $false }
        $null = & powercfg.exe /list 2>&1
        $LASTEXITCODE -eq 0
    } `
    -IsDone {
        param($Azione, $Stato)
        $guid = $Stato
        if ($null -ne $Stato -and $Stato.PSObject.Properties['guid']) { $guid = $Stato.guid }
        Test-CCPianoPrestazioni -Guid ([string]$guid)
    }

function Get-CCIbernazioneStato {
    $f = Get-Item -LiteralPath (Join-Path ([string]$env:SystemDrive + '\') 'hiberfil.sys') -Force -ErrorAction SilentlyContinue
    if ($null -eq $f) { return [pscustomobject][ordered]@{ attiva = $false; mb = 0; wake = @(Get-CCWakeFotografia) } }
    [pscustomobject][ordered]@{ attiva = $true; mb = [int][math]::Round($f.Length / 1MB); wake = @(Get-CCWakeFotografia) }
}

Register-CCExecutor -Tipo 'ibernazione' -Reversibile $true `
    -GetState {
        param($Azione)
        Get-CCIbernazioneStato
    } `
    -Apply {
        param($Azione)
        $wake = @(Get-CCWakeFotografia)
        $null = Get-CCPowercfgTesto -Argomenti @('/hibernate', 'off')
        Restore-CCWakeFotografia -Fotografia $wake
        Get-CCTesto -Chiave 'prestazioni.ibernazioneDisattivata'
    } `
    -Restore {
        param($Azione, $Stato)
        if ($null -ne $Stato -and $Stato.attiva) { $null = Get-CCPowercfgTesto -Argomenti @('/hibernate', 'on') }
        if ($null -ne $Stato -and $Stato.PSObject.Properties['wake']) { Restore-CCWakeFotografia -Fotografia @($Stato.wake) }
    } `
    -Esiste {
        param($Azione)
        $s = Get-CCIbernazioneStato
        $s.attiva -and ($s.mb -gt 1024) -and -not (Test-CCPortatile)
    } `
    -IsDone {
        param($Azione, $Stato)
        if ($null -eq $Stato) { return $false }
        -not $Stato.attiva
    }

# Si legge dal registro: non servono i diritti di amministratore (fsutil behavior query li chiede).
function Get-CCTrimStato {
    $v = $null
    try {
        $v = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'DisableDeleteNotification' -ErrorAction Stop).DisableDeleteNotification
    }
    catch { $v = $null }
    ConvertFrom-CCTrimRegistro $v
}

Register-CCExecutor -Tipo 'trim' -Reversibile $true `
    -GetState {
        param($Azione)
        Get-CCTrimStato
    } `
    -Apply {
        param($Azione)
        $null = & fsutil.exe behavior set DisableDeleteNotify 0 2>&1
        if ($LASTEXITCODE -ne 0) { throw (Get-CCTesto -Chiave 'prestazioni.fsutilNonRiuscito' -Valori @{ codice = $LASTEXITCODE }) }
        Get-CCTesto -Chiave 'prestazioni.trimAttivato'
    } `
    -Restore {
        param($Azione, $Stato)
        if ($Stato -eq $false) {
            $null = & fsutil.exe behavior set DisableDeleteNotify 1 2>&1
            if ($LASTEXITCODE -ne 0) { throw (Get-CCTesto -Chiave 'prestazioni.fsutilNonRiuscito' -Valori @{ codice = $LASTEXITCODE }) }
        }
    } `
    -Esiste {
        param($Azione)
        (Test-CCDiscoSistemaSsd) -and ($null -ne (Get-CCTrimStato))
    } `
    -IsDone {
        param($Azione, $Stato)
        $Stato -eq $true
    }
