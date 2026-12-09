# Modulo Manutenzione: esecutori 'manutenzione' (DISM, SFC, pulizia componenti) e 'estendi-partizione'.

$script:CCOperazioniManutenzione = @('componenti', 'ripara-dism', 'ripara-sfc')

# Legge l'esito di SFC dal CBS.log: contano solo le righe [SR] con data >= $Dopo.
function Get-CCSfcEsito {
    [CmdletBinding()]
    param([string[]]$Righe, [Parameter(Mandatory)][datetime]$Dopo)
    $letto = $false
    $riparati = 0
    $non = 0
    # Il CBS.log ha i secondi interi: le righe scritte nello stesso secondo dell'avvio contano.
    $da = $Dopo.AddTicks(-($Dopo.Ticks % [timespan]::TicksPerSecond))
    foreach ($r in @($Righe)) {
        if ([string]::IsNullOrEmpty($r) -or $r.Length -lt 19) { continue }
        $quando = [datetime]::MinValue
        $ok = [datetime]::TryParseExact($r.Substring(0, 19), 'yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$quando)
        if (-not $ok -or $quando -lt $da) { continue }
        if ($r.IndexOf('[SR]') -lt 0) { continue }
        $letto = $true
        if ($r -match 'Repairing corrupted file' -or $r -match 'Repaired file') { $riparati++ }
        elseif ($r -match 'Cannot repair member file') { $non++ }
    }
    if (-not $letto) { $testo = Get-CCTesto -Chiave 'manutenzione.sfc.nonLetto' }
    elseif ($non -gt 0) {
        if ($riparati -gt 0) { $testo = Get-CCTesto -Chiave 'manutenzione.sfc.riparatiENonRiparabili' -Valori @{ riparati = $riparati; non = $non } }
        else { $testo = Get-CCTesto -Chiave 'manutenzione.sfc.nonRiparabili' -Valori @{ n = $non } }
    }
    elseif ($riparati -gt 0) { $testo = Get-CCTesto -Chiave 'manutenzione.sfc.riparati' -Valori @{ n = $riparati } }
    else { $testo = Get-CCTesto -Chiave 'manutenzione.sfc.nessuno' }
    [pscustomobject][ordered]@{ letto = $letto; riparati = $riparati; non_riparabili = $non; testo = $testo }
}

function Get-CCDismMessaggio {
    [CmdletBinding()]
    param([int]$Codice)
    switch ($Codice) {
        0 { return (Get-CCTesto -Chiave 'manutenzione.dism.sano') }
        # 0x800F0906, 0x800F0907, 0x800F0950, 0x800F081F: file sorgente non scaricati da Windows Update.
        { @(-2146498298, -2146498297, -2146498224, -2146498529) -contains $_ } { return (Get-CCTesto -Chiave 'manutenzione.dism.updateNonRaggiungibile') }
        740 { return (Get-CCTesto -Chiave 'manutenzione.dism.serveAdmin') }
        3010 { return (Get-CCTesto -Chiave 'manutenzione.dism.riparataRiavvia') }
    }
    $hex = '{0:x}' -f $Codice
    Get-CCTesto -Chiave 'manutenzione.dism.nonRiuscito' -Valori @{ codice = ('0x' + $hex) }
}

# Byte liberi subito dopo C: (fino alla partizione successiva o alla fine del disco).
function Get-CCSpazioDopoC {
    [CmdletBinding()]
    param([object[]]$Partizioni, [int64]$DimensioneDisco, [string]$LetteraC = 'C')
    $tutte = @($Partizioni)
    $c = @($tutte | Where-Object { [string]$_.DriveLetter -eq $LetteraC } | Select-Object -First 1)
    if ($c.Count -eq 0) { return [int64]0 }
    $fineC = [int64]$c[0].Offset + [int64]$c[0].Size
    $fine = $DimensioneDisco
    foreach ($p in $tutte) {
        $o = [int64]$p.Offset
        if ($o -ge $fineC -and $o -lt $fine) { $fine = $o }
    }
    $libero = $fine - $fineC
    if ($libero -lt 0) { return [int64]0 }
    [int64]$libero
}

function Get-CCSpazioDopoCSistema {
    try {
        $c = @(Get-Partition -DriveLetter C -ErrorAction Stop)[0]
        $disco = Get-Disk -Number ([int]$c.DiskNumber) -ErrorAction Stop
        $parti = @(Get-Partition -DiskNumber ([int]$c.DiskNumber) -ErrorAction Stop |
            ForEach-Object { [pscustomobject]@{ DriveLetter = [string]$_.DriveLetter; Offset = [int64]$_.Offset; Size = [int64]$_.Size } })
        Get-CCSpazioDopoC -Partizioni $parti -DimensioneDisco ([int64]$disco.Size) -LetteraC 'C'
    }
    catch { [int64]0 }
}

function Invoke-CCDism {
    param([Parameter(Mandatory)][string]$Argomento)
    $null = & dism.exe /Online /Cleanup-Image $Argomento 2>&1
    $codice = [int]$LASTEXITCODE
    if ($codice -ne 0 -and $codice -ne 3010) { throw (Get-CCDismMessaggio -Codice $codice) }
    Get-CCDismMessaggio -Codice $codice
}

# L'esito di SFC vale solo se il CBS.log ha righe [SR] nuove: senza, SFC non e'
# partito davvero (per esempio con un riavvio in attesa) e la voce deve fallire,
# non risultare fatta con un "esito non letto".
function Resolve-CCSfcEsito {
    [CmdletBinding()]
    param($Esito, [int]$Codice)
    if (-not $Esito.letto) {
        throw (Get-CCTesto -Chiave 'manutenzione.sfc.senzaEsito' -Valori @{ codice = $Codice })
    }
    [string]$Esito.testo
}

Register-CCExecutor -Tipo 'manutenzione' -Reversibile $false `
    -GetState {
        param($Azione)
        $null
    } `
    -Apply {
        param($Azione)
        $op = [string]$Azione.parametri.operazione
        switch ($op) {
            'componenti' { return (Invoke-CCDism -Argomento '/StartComponentCleanup') }
            'ripara-dism' { return (Invoke-CCDism -Argomento '/RestoreHealth') }
            'ripara-sfc' {
                $inizio = Get-Date
                $null = & sfc.exe /scannow 2>&1
                $codice = [int]$LASTEXITCODE
                try {
                    $righe = @(Get-Content -LiteralPath (Join-Path $env:windir 'Logs\CBS\CBS.log') -Tail 20000 -ErrorAction Stop)
                    $esito = Get-CCSfcEsito -Righe $righe -Dopo $inizio
                }
                catch { $esito = Get-CCSfcEsito -Righe @() -Dopo $inizio }
                return (Resolve-CCSfcEsito -Esito $esito -Codice $codice)
            }
            default { throw (Get-CCTesto -Chiave 'manutenzione.operazioneNonAmmessa') }
        }
    } `
    -Restore {
        param($Azione, $Stato)
    } `
    -Esiste {
        param($Azione)
        $script:CCOperazioniManutenzione -contains [string]$Azione.parametri.operazione
    } `
    -IsDone {
        param($Azione, $Stato)
        $false
    }

Register-CCExecutor -Tipo 'estendi-partizione' -Reversibile $false `
    -GetState {
        param($Azione)
        $null
    } `
    -Apply {
        param($Azione)
        # Ricontrollo al momento dell'applicazione: lo spazio dopo C: potrebbe
        # essere cambiato dopo la preparazione del piano.
        if ((Get-CCSpazioDopoCSistema) -lt 1GB) {
            throw (Get-CCTesto -Chiave 'manutenzione.estendi.senzaSpazio')
        }
        $partizione = @(Get-Partition -DriveLetter C -ErrorAction Stop)[0]
        $max = (Get-PartitionSupportedSize -DriveLetter C -ErrorAction Stop).SizeMax
        if ([int64]$max -le [int64]$partizione.Size) {
            throw (Get-CCTesto -Chiave 'manutenzione.estendi.nonAllargabile')
        }
        Resize-Partition -DriveLetter C -Size $max -ErrorAction Stop
        Get-CCTesto -Chiave 'manutenzione.estendi.fatto'
    } `
    -Restore {
        param($Azione, $Stato)
    } `
    -Esiste {
        param($Azione)
        (Get-CCSpazioDopoCSistema) -ge 1GB
    } `
    -IsDone {
        param($Azione, $Stato)
        $false
    }
