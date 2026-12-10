# Modulo Servizi: esecutori 'servizio' e 'scheda-energia'.

$script:CCLivelloAvvio = @{ Auto = 3; Manual = 2; Disabled = 1 }

function Get-CCServizioStato {
    param([Parameter(Mandatory)][string]$Nome)
    $chiave = 'HKLM:\SYSTEM\CurrentControlSet\Services\' + $Nome
    if (-not (Test-Path -LiteralPath $chiave)) { return $null }
    $voce = Get-ItemProperty -LiteralPath $chiave -ErrorAction SilentlyContinue
    if ($null -eq $voce) { return $null }
    $prop = $voce.PSObject.Properties['Start']
    if ($null -eq $prop) { return $null }
    $avvio = switch ([int]$prop.Value) { 2 { 'Auto' } 3 { 'Manual' } 4 { 'Disabled' } default { 'Auto' } }
    $ritardato = $false
    $d = $voce.PSObject.Properties['DelayedAutostart']
    if ($avvio -eq 'Auto' -and $null -ne $d -and [int]$d.Value -eq 1) { $ritardato = $true }
    [pscustomobject][ordered]@{ avvio = $avvio; ritardato = $ritardato }
}

function Set-CCServizioAvvio {
    param([Parameter(Mandatory)][string]$Nome, [Parameter(Mandatory)][string]$Modo)
    $null = & sc.exe config $Nome start= $Modo
    if ($LASTEXITCODE -ne 0) { throw (Get-CCTesto -Chiave 'servizi.configNonRiuscito' -Valori @{ nome = $Nome; modo = $Modo; codice = $LASTEXITCODE }) }
}

Register-CCExecutor -Tipo 'servizio' -Reversibile $true `
    -GetState {
        param($Azione)
        Get-CCServizioStato -Nome ([string]$Azione.parametri.nome)
    } `
    -Apply {
        param($Azione)
        $nome = [string]$Azione.parametri.nome
        switch ([string]$Azione.parametri.avvio) {
            'Disabled' {
                Set-CCServizioAvvio -Nome $nome -Modo 'disabled'
                try { Stop-Service -Name $nome -Force -ErrorAction Stop } catch { Write-Verbose "Servizio $nome non fermato: $($_.Exception.Message)" }
            }
            'Manual' { Set-CCServizioAvvio -Nome $nome -Modo 'demand' }
            default { throw (Get-CCTesto -Chiave 'servizi.avvioNonValido' -Valori @{ nome = $nome; avvio = [string]$Azione.parametri.avvio }) }
        }
    } `
    -Restore {
        param($Azione, $Stato)
        if ($null -eq $Stato) { return }
        $nome = [string]$Azione.parametri.nome
        $modo = switch ([string]$Stato.avvio) {
            'Auto' { if ($Stato.ritardato) { 'delayed-auto' } else { 'auto' } }
            'Manual' { 'demand' }
            'Disabled' { 'disabled' }
            default { throw (Get-CCTesto -Chiave 'servizi.statoSconosciuto' -Valori @{ nome = $nome; stato = [string]$Stato.avvio }) }
        }
        Set-CCServizioAvvio -Nome $nome -Modo $modo
    } `
    -IsDone {
        param($Azione, $Stato)
        if ($null -eq $Stato) { return $false }
        $attuale = $script:CCLivelloAvvio[[string]$Stato.avvio]
        $obiettivo = $script:CCLivelloAvvio[[string]$Azione.parametri.avvio]
        if ($null -eq $attuale -or $null -eq $obiettivo) { return $false }
        $attuale -le $obiettivo
    }

# --- Risparmio energia delle schede di rete (root\wmi MSPower_DeviceEnable) ---

# Trasformazione pura: una voce per istanza WMI, con pnp sempre stringa
# scalare. Prima l'elenco tornava come array annidato (operatore virgola):
# nel ciclo di Apply diventava un unico elemento-array, $s.pnp arrivava come
# array e Set-CCSchedaEnergia esplodeva sulla conversione a System.String.
function ConvertTo-CCSchedeEnergia {
    param($Schede, $Istanze)
    $elenco = New-Object System.Collections.ArrayList
    $visti = @{}
    foreach ($ad in @($Schede)) {
        if ($null -eq $ad) { continue }
        $pnpId = [string]$ad.PnPDeviceID
        if ([string]::IsNullOrWhiteSpace($pnpId)) { continue }
        foreach ($ist in @($Istanze | Where-Object { $null -ne $_ -and [string]$_.InstanceName -like ($pnpId + '*') })) {
            $nomeIstanza = [string]$ist.InstanceName
            if ($visti.ContainsKey($nomeIstanza)) { continue }
            $visti[$nomeIstanza] = $true
            $null = $elenco.Add([pscustomobject][ordered]@{ nome = [string]$ad.Name; pnp = $nomeIstanza; abilitato = [bool]$ist.Enable })
        }
    }
    @($elenco)
}

function Get-CCSchedeEnergia {
    param($Azione)
    $p = $Azione.parametri
    $tutte = $false
    if ($null -ne $p -and $p.PSObject.Properties['tutte_fisiche']) { $tutte = [bool]$p.tutte_fisiche }
    $schede = @()
    if ($tutte) {
        $schede = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue)
    }
    elseif ($null -ne $p -and $p.PSObject.Properties['scheda']) {
        $schede = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq [string]$p.scheda })
    }
    if ($schede.Count -eq 0) { return }
    $istanze = @(Get-CimInstance -Namespace 'root\wmi' -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue)
    ConvertTo-CCSchedeEnergia -Schede $schede -Istanze $istanze
}

function Set-CCSchedaEnergia {
    param([Parameter(Mandatory)][string]$Pnp, [Parameter(Mandatory)][bool]$Abilitato)
    $w = @(Get-CimInstance -Namespace 'root\wmi' -ClassName MSPower_DeviceEnable -ErrorAction Stop | Where-Object { $_.InstanceName -like ($Pnp + '*') })
    if ($w.Count -eq 0) { throw (Get-CCTesto -Chiave 'servizi.schedaEnergiaNonDisponibile') }
    $w | Set-CimInstance -Property @{ Enable = $Abilitato } -ErrorAction Stop
}

Register-CCExecutor -Tipo 'scheda-energia' -Reversibile $true `
    -GetState {
        param($Azione)
        $l = @(Get-CCSchedeEnergia -Azione $Azione)
        if ($l.Count -eq 0) { return $null }
        , $l
    } `
    -Apply {
        param($Azione)
        foreach ($s in @(Get-CCSchedeEnergia -Azione $Azione)) {
            if ($s.abilitato) { Set-CCSchedaEnergia -Pnp ([string]$s.pnp) -Abilitato $false }
        }
    } `
    -Restore {
        param($Azione, $Stato)
        if ($null -eq $Stato) { return }
        foreach ($s in @($Stato)) { Set-CCSchedaEnergia -Pnp ([string]$s.pnp) -Abilitato ([bool]$s.abilitato) }
    } `
    -Esiste {
        param($Azione)
        @(Get-CCSchedeEnergia -Azione $Azione).Count -gt 0
    } `
    -IsDone {
        param($Azione, $Stato)
        if ($null -eq $Stato) { return $false }
        @(@($Stato) | Where-Object { $_.abilitato }).Count -eq 0
    }
