# Modulo Dischi: salute dei dischi (comando 'salute') e assistente per il passaggio a SSD ('migrazione').
# Le letture di sistema stanno in funzioni sottili dentro try/catch; i giudizi in funzioni pure, testabili.

# Le categorie dei risultati sono testi visibili: si prendono dalla lingua attiva (chiavi dischi.categoria
# e migrazione.categoria) al momento dell'uso, non da variabili fissate al caricamento.

function Get-CCCampoDisco {
    param($Oggetto, [string]$Nome)
    if ($null -eq $Oggetto) { return $null }
    if ($Oggetto -is [System.Collections.IDictionary]) { return $Oggetto[$Nome] }
    $p = $Oggetto.PSObject.Properties[$Nome]
    if ($null -eq $p) { return $null }
    $p.Value
}

function ConvertTo-CCGb {
    param($Byte)
    if ($null -eq $Byte) { return $null }
    [math]::Round([double]$Byte / 1GB, 1)
}

# HDD|SSD|NVMe|sconosciuto da MediaType e BusType di Get-PhysicalDisk.
function ConvertTo-CCDiscoTipo {
    [CmdletBinding()]
    param([string]$MediaType, [string]$BusType)
    if ($BusType -eq 'NVMe' -or $BusType -eq '17') { return 'NVMe' }
    if ($MediaType -eq 'SSD' -or $MediaType -eq '4') { return 'SSD' }
    if ($MediaType -eq 'HDD' -or $MediaType -eq '3') { return 'HDD' }
    'sconosciuto'
}

# Regole della salute di un disco (spec 5.5). Mai un OK finto: senza contatori si dice che non si sa.
function Get-CCDiscoGiudizio {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Disco)
    $cat = Get-CCTesto -Chiave 'dischi.categoria'
    $modello = [string](Get-CCCampoDisco $Disco 'modello')
    $tit = Get-CCTesto -Chiave 'dischi.salute.titolo'
    if ($modello) { $tit = Get-CCTesto -Chiave 'dischi.salute.titoloConModello' -Valori @{ modello = $modello } }
    $tipo = [string](Get-CCCampoDisco $Disco 'tipo')
    $stato = [string](Get-CCCampoDisco $Disco 'stato_windows')
    $usura = Get-CCCampoDisco $Disco 'usura_pct'
    $temp = Get-CCCampoDisco $Disco 'temperatura_c'
    $errori = Get-CCCampoDisco $Disco 'errori_lettura'
    $ore = Get-CCCampoDisco $Disco 'ore_accensione'
    $ris = @()

    if ($stato -eq 'Unhealthy') {
        $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'CRIT' -Messaggio (Get-CCTesto -Chiave 'dischi.salute.guasto.messaggio') -Dettagli (Get-CCTesto -Chiave 'dischi.salute.guasto.dettagli') -Azione (Get-CCTesto -Chiave 'dischi.salute.guasto.azione')
    }
    elseif ($stato -eq 'Warning') {
        $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'dischi.salute.problema.messaggio') -Dettagli (Get-CCTesto -Chiave 'dischi.salute.problema.dettagli')
    }
    if ($null -ne $usura) {
        $u = [double]$usura
        if ($u -ge 95) {
            $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'CRIT' -Messaggio (Get-CCTesto -Chiave 'dischi.salute.usuraCritica.messaggio' -Valori @{ pct = [int]$u }) -Azione (Get-CCTesto -Chiave 'dischi.salute.usuraCritica.azione')
        }
        elseif ($u -ge 80) {
            $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'dischi.salute.usuraAlta.messaggio' -Valori @{ pct = [int]$u })
        }
    }
    if ($null -ne $errori -and [double]$errori -gt 0) {
        $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'dischi.salute.errori.messaggio' -Valori @{ n = [int64]$errori }) -Dettagli (Get-CCTesto -Chiave 'dischi.salute.errori.dettagli')
    }
    if ($null -ne $temp) {
        $limite = 70
        if ($tipo -eq 'HDD') { $limite = 60 }
        if ([double]$temp -gt $limite) {
            $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'dischi.salute.caldo.messaggio' -Valori @{ gradi = [int]$temp }) -Dettagli (Get-CCTesto -Chiave 'dischi.salute.caldo.dettagli')
        }
    }
    # Molti controller (USB, RAID) restituiscono tutti zeri invece di niente: anche quello vale "non comunicato".
    $vuoto = { param($v) ($null -eq $v) -or ([double]$v -eq 0) }
    if ((& $vuoto $usura) -and (& $vuoto $temp) -and (& $vuoto $errori) -and (& $vuoto $ore)) {
        $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'INFO' -Messaggio (Get-CCTesto -Chiave 'dischi.salute.nonComunica.messaggio') -Dettagli (Get-CCTesto -Chiave 'dischi.salute.nonComunica.dettagli')
    }
    elseif ($ris.Count -eq 0) {
        $det = @()
        if ($null -ne $usura) { $det += (Get-CCTesto -Chiave 'dischi.salute.detUsura' -Valori @{ pct = [int]$usura }) }
        if ($null -ne $temp) { $det += (Get-CCTesto -Chiave 'dischi.salute.detTemperatura' -Valori @{ gradi = [int]$temp }) }
        if ($null -ne $ore) { $det += (Get-CCTesto -Chiave 'dischi.salute.detOre' -Valori @{ n = [int64]$ore }) }
        $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'OK' -Messaggio (Get-CCTesto -Chiave 'dischi.salute.ok.messaggio') -Dettagli ($det -join ', ')
    }
    @($ris)
}

# 'ok' = va bene; 'riduci' = va bene solo riducendo prima C:; 'piccolo' = troppo piccolo.
function Get-CCCandidatoGiudizio {
    [CmdletBinding()]
    param([int64]$DimensioneVecchio, [int64]$UsatoVecchio, [int64]$DimensioneNuovo)
    if ($DimensioneNuovo -ge $DimensioneVecchio) { return 'ok' }
    if ([double]$DimensioneNuovo -ge ([double]$UsatoVecchio * 1.1)) { return 'riduci' }
    'piccolo'
}

function Get-CCTastoAvvio {
    [CmdletBinding()]
    param([string]$Produttore)
    $p = ([string]$Produttore).ToLowerInvariant()
    if ($p.Contains('hp') -or $p.Contains('hewlett')) { return 'F9' }
    if ($p.Contains('dell')) { return 'F12' }
    if ($p.Contains('lenovo')) { return 'F12' }
    if ($p.Contains('asus')) { return (Get-CCTesto -Chiave 'dischi.tasto.asus') }
    if ($p.Contains('acer')) { return 'F12' }
    if ($p.Contains('msi') -or $p.Contains('micro-star')) { return 'F11' }
    Get-CCTesto -Chiave 'dischi.tasto.sconosciuto'
}

# Esito di DISM /CheckHealth. CheckHealth esce con 0 anche quando l'immagine e' "riparabile": conta il testo.
function ConvertFrom-CCDismCheckHealth {
    [CmdletBinding()]
    param($Codice, [string]$Testo = '')
    if ($null -eq $Codice -or [int]$Codice -eq 740) {
        return [ordered]@{ danneggiato = $null; messaggio = (Get-CCTesto -Chiave 'dischi.windows.nonRiuscito') }
    }
    if ([int]$Codice -ne 0 -or $Testo -match '(?i)repairable|riparabil') {
        return [ordered]@{ danneggiato = $true; messaggio = (Get-CCTesto -Chiave 'dischi.windows.danneggiato') }
    }
    [ordered]@{ danneggiato = $false; messaggio = (Get-CCTesto -Chiave 'dischi.windows.sano') }
}

function Get-CCWindowsIntegrita {
    try {
        $testo = (& dism.exe /Online /Cleanup-Image /CheckHealth 2>&1 | Out-String)
        ConvertFrom-CCDismCheckHealth -Codice ([int]$LASTEXITCODE) -Testo $testo
    }
    catch { ConvertFrom-CCDismCheckHealth -Codice $null }
}

function Get-CCNumeroDiscoSistema {
    try {
        $lettera = ([string]$env:SystemDrive).TrimEnd(':')
        if (-not $lettera) { $lettera = 'C' }
        [int]@(Get-Partition -DriveLetter $lettera[0] -ErrorAction Stop)[0].DiskNumber
    }
    catch { $null }
}

# Disco fisico (oggetto Get-PhysicalDisk) che ospita il disco di sistema, o $null.
# Wrapper: i test mockano questo, mai i cmdlet Storage (CDXML, non mockabili su PS 5.1).
function Get-CCDiscoFisicoSistema {
    try {
        $num = Get-CCNumeroDiscoSistema
        if ($null -eq $num) { return $null }
        @(Get-PhysicalDisk -ErrorAction Stop | Where-Object { [string]$_.DeviceId -eq [string]$num })[0]
    }
    catch { $null }
}

# Dischi fisici con i contatori di affidabilita' (ognuno $null se il controller non lo fornisce).
function Get-CCDischiFisici {
    $sistema = Get-CCNumeroDiscoSistema
    $out = @()
    $fisici = @()
    try { $fisici = @(Get-PhysicalDisk -ErrorAction Stop) } catch { return @() }
    foreach ($d in $fisici) {
        $usura = $null; $temp = $null; $err = $null; $ore = $null
        try {
            $c = $d | Get-StorageReliabilityCounter -ErrorAction Stop
            if ($null -ne $c) {
                if ($null -ne $c.Wear) { $usura = [int]$c.Wear }
                if ($null -ne $c.Temperature -and [int]$c.Temperature -gt 0) { $temp = [int]$c.Temperature }
                if ($null -ne $c.ReadErrorsUncorrected) { $err = [int64]$c.ReadErrorsUncorrected }
                if ($null -ne $c.PowerOnHours) { $ore = [int64]$c.PowerOnHours }
            }
        }
        catch { $null = $_ }
        $numero = $null
        $n = 0
        if ([int]::TryParse([string]$d.DeviceId, [ref]$n)) { $numero = $n }
        $out += [pscustomobject][ordered]@{
            numero          = $numero
            modello         = ([string]$d.FriendlyName).Trim()
            tipo            = (ConvertTo-CCDiscoTipo -MediaType ([string]$d.MediaType) -BusType ([string]$d.BusType))
            bus             = [string]$d.BusType
            dimensione_gb   = (ConvertTo-CCGb $d.Size)
            dimensione_byte = [int64]$d.Size
            sistema         = ($null -ne $numero -and $null -ne $sistema -and $numero -eq $sistema)
            stato_windows   = [string]$d.HealthStatus
            usura_pct       = $usura
            temperatura_c   = $temp
            errori_lettura  = $err
            ore_accensione  = $ore
        }
    }
    @($out | Sort-Object { if ($null -eq $_.numero) { 999 } else { $_.numero } })
}

function Get-CCSaluteDischi {
    [CmdletBinding()]
    param([switch]$SoloDischi)
    $dischi = @()
    foreach ($d in @(Get-CCDischiFisici)) {
        $voce = [ordered]@{}
        foreach ($p in $d.PSObject.Properties) { if ($p.Name -ne 'dimensione_byte') { $voce[$p.Name] = $p.Value } }
        $voce['risultati'] = @(Get-CCDiscoGiudizio -Disco $d)
        $dischi += [pscustomobject]$voce
    }
    $win = [ordered]@{ danneggiato = $null; messaggio = (Get-CCTesto -Chiave 'dischi.windows.nonEseguito') }
    if (-not $SoloDischi) { $win = Get-CCWindowsIntegrita }
    [ordered]@{ dischi = @($dischi); windows = $win }
}

# --- Assistente passaggio a SSD ---

# Legge dal sistema solo cio' che serve alla fase; ogni lettura fallita resta $null.
function Get-CCMigrazioneDati {
    param([Parameter(Mandatory)][string]$Fase)
    $dati = [ordered]@{
        dischi = @(Get-CCDischiFisici); partizioni = @(); usato_byte = $null; stile = ''
        bitlocker = $null; ibernazione = $null; produttore = ''; trim = $null; ottimizzazione = $null
    }
    $num = Get-CCNumeroDiscoSistema
    if ($null -ne $num) {
        try { $dati.stile = [string](Get-Disk -Number $num -ErrorAction Stop).PartitionStyle } catch { $null = $_ }
        try {
            $usato = [int64]0
            $parti = @()
            foreach ($p in @(Get-Partition -DiskNumber $num -ErrorAction Stop)) {
                $parti += [pscustomobject]@{ DriveLetter = [string]$p.DriveLetter; Offset = [int64]$p.Offset; Size = [int64]$p.Size }
                $u = [int64]$p.Size
                if ([string]$p.DriveLetter -match '^[A-Za-z]$') {
                    try {
                        $v = Get-Volume -DriveLetter ([string]$p.DriveLetter)[0] -ErrorAction Stop
                        $u = [int64]$v.Size - [int64]$v.SizeRemaining
                    }
                    catch { $null = $_ }
                }
                $usato += $u
            }
            $dati.partizioni = $parti
            $dati.usato_byte = $usato
        }
        catch { $null = $_ }
    }
    if ($Fase -eq 'prima') {
        try {
            $sd = [string]$env:SystemDrive
            if (-not $sd) { $sd = 'C:' }
            $bl = Get-BitLockerVolume -MountPoint $sd -ErrorAction Stop
            $dati.bitlocker = ([string]$bl.VolumeStatus -ne 'FullyDecrypted') -or ([string]$bl.ProtectionStatus -eq 'On')
        }
        catch { $null = $_ }
        $hb = $false
        try {
            $hb = [int](Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name HiberbootEnabled -ErrorAction Stop).HiberbootEnabled -eq 1
        }
        catch { $hb = $false }
        $file = Get-Item -LiteralPath (Join-Path ([string]$env:SystemDrive + '\') 'hiberfil.sys') -Force -ErrorAction SilentlyContinue
        $dati.ibernazione = $hb -or ($null -ne $file)
        try { $dati.produttore = [string](Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).Manufacturer } catch { $dati.produttore = '' }
    }
    else {
        $dati.trim = Get-CCTrimStato
        try {
            $t = Get-ScheduledTask -TaskPath '\Microsoft\Windows\Defrag\' -TaskName 'ScheduledDefrag' -ErrorAction Stop
            $dati.ottimizzazione = ([string]$t.State -ne 'Disabled')
        }
        catch { $dati.ottimizzazione = $null }
    }
    [pscustomobject]$dati
}

function Get-CCMigrazionePassi {
    param($Sistema, [string]$Produttore, [bool]$DiscoInPericolo)
    $tasto = Get-CCTastoAvvio $Produttore
    $vecchio = Get-CCTesto -Chiave 'migrazione.passi.discoVecchio'
    if ($null -ne $Sistema) { $vecchio = Get-CCTesto -Chiave 'migrazione.passi.discoVecchioConModello' -Valori @{ modello = $Sistema.modello; gb = $Sistema.dimensione_gb } }
    $p4 = Get-CCTesto -Chiave 'migrazione.passi.clona' -Valori @{ disco = $vecchio }
    if ($DiscoInPericolo) {
        $p4 = Get-CCTesto -Chiave 'migrazione.passi.clonaConBackup' -Valori @{ disco = $vecchio }
    }
    @(
        [pscustomobject][ordered]@{ n = 1; testo = (Get-CCTesto -Chiave 'migrazione.passi.1'); link = 'rescuezilla' },
        [pscustomobject][ordered]@{ n = 2; testo = (Get-CCTesto -Chiave 'migrazione.passi.2'); link = 'rufus' },
        [pscustomobject][ordered]@{ n = 3; testo = (Get-CCTesto -Chiave 'migrazione.passi.3' -Valori @{ tasto = $tasto }); link = $null },
        [pscustomobject][ordered]@{ n = 4; testo = $p4; link = $null },
        [pscustomobject][ordered]@{ n = 5; testo = (Get-CCTesto -Chiave 'migrazione.passi.5'); link = $null }
    )
}

# Costruisce candidati, controlli e passi da un oggetto dati (da Get-CCMigrazioneDati o iniettato nei test).
function New-CCMigrazione {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('prima', 'dopo')][string]$Fase, [Parameter(Mandatory)]$Dati)
    $cat = Get-CCTesto -Chiave 'migrazione.categoria'
    $dischi = @(Get-CCCampoDisco $Dati 'dischi' | Where-Object { $null -ne $_ })
    $sist = @($dischi | Where-Object { $_.sistema } | Select-Object -First 1)
    $sistema = $null
    if ($sist.Count -gt 0) { $sistema = $sist[0] }
    $usato = Get-CCCampoDisco $Dati 'usato_byte'
    $stile = [string](Get-CCCampoDisco $Dati 'stile')
    $parti = @(Get-CCCampoDisco $Dati 'partizioni' | Where-Object { $null -ne $_ })
    $controlli = @()
    $candidati = @()
    $passi = @()
    # Correzioni che i controlli di questa fase (letti con i diritti di amministratore) consigliano.
    $correzioni = @()

    $discoSistema = $null
    if ($null -ne $sistema) {
        $discoSistema = [ordered]@{
            numero = $sistema.numero; modello = $sistema.modello; tipo = $sistema.tipo
            dimensione_gb = $sistema.dimensione_gb; usato_gb = (ConvertTo-CCGb $usato); stile = $stile
        }
    }

    if ($Fase -eq 'prima') {
        # 1. Disco di sistema
        if ($null -eq $sistema) {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.discoSistema.titolo') -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'migrazione.discoSistema.nonLetto')
        }
        else {
            if ($null -ne $usato) { $msg = Get-CCTesto -Chiave 'migrazione.discoSistema.infoConUsato' -Valori @{ modello = $sistema.modello; tipo = $sistema.tipo; gb = $sistema.dimensione_gb; usato = (ConvertTo-CCGb $usato) } }
            else { $msg = Get-CCTesto -Chiave 'migrazione.discoSistema.info' -Valori @{ modello = $sistema.modello; tipo = $sistema.tipo; gb = $sistema.dimensione_gb } }
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.discoSistema.titolo') -Stato 'INFO' -Messaggio $msg -Dettagli (Get-CCTesto -Chiave 'migrazione.discoSistema.dettagliUsato')
        }
        # 2. Dischi candidati
        $vecchio = [int64]0
        if ($null -ne $sistema) { $vecchio = [int64](Get-CCCampoDisco $sistema 'dimensione_byte') }
        $usatoNum = [int64]$vecchio
        if ($null -ne $usato -and [int64]$usato -gt 0) { $usatoNum = [int64]$usato }
        foreach ($d in @($dischi | Where-Object { -not $_.sistema })) {
            # Senza il disco di sistema non c'e' termine di confronto: nessun giudizio (sotto, un solo INFO).
            if ($null -eq $sistema) {
                $candidati += [pscustomobject][ordered]@{ numero = $d.numero; modello = $d.modello; dimensione_gb = $d.dimensione_gb; giudizio = $null }
                continue
            }
            $giud = Get-CCCandidatoGiudizio -DimensioneVecchio $vecchio -UsatoVecchio $usatoNum -DimensioneNuovo ([int64](Get-CCCampoDisco $d 'dimensione_byte'))
            $candidati += [pscustomobject][ordered]@{ numero = $d.numero; modello = $d.modello; dimensione_gb = $d.dimensione_gb; giudizio = $giud }
            $tit = Get-CCTesto -Chiave 'migrazione.candidato.titolo' -Valori @{ modello = $d.modello; gb = $d.dimensione_gb }
            switch ($giud) {
                'ok' { $controlli += New-CCResult -Categoria $cat -Titolo $tit -Stato 'OK' -Messaggio (Get-CCTesto -Chiave 'migrazione.candidato.ok') }
                'riduci' { $controlli += New-CCResult -Categoria $cat -Titolo $tit -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'migrazione.candidato.riduci') -Dettagli (Get-CCTesto -Chiave 'migrazione.candidato.riduciDettagli') }
                default { $controlli += New-CCResult -Categoria $cat -Titolo $tit -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'migrazione.candidato.piccolo') }
            }
        }
        if ($null -eq $sistema -and $candidati.Count -gt 0) {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.discoNuovo.titolo') -Stato 'INFO' -Messaggio (Get-CCTesto -Chiave 'migrazione.discoNuovo.nonConfrontabile')
        }
        if ($candidati.Count -eq 0) {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.discoNuovo.titolo') -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'migrazione.discoNuovo.collega') -Dettagli (Get-CCTesto -Chiave 'migrazione.discoNuovo.collegaDettagli')
        }
        # 3. Salute del disco vecchio
        $inPericolo = $false
        if ($null -ne $sistema) {
            $salute = @(Get-CCDiscoGiudizio -Disco $sistema)
            foreach ($x in $salute) { $x.categoria = $cat }
            $controlli += $salute
            if (@($salute | Where-Object { $_.stato -eq 'CRIT' }).Count -gt 0) {
                $inPericolo = $true
                $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.salvaImmagine.titolo') -Stato 'CRIT' -Messaggio (Get-CCTesto -Chiave 'migrazione.salvaImmagine.messaggio') -Dettagli (Get-CCTesto -Chiave 'migrazione.salvaImmagine.dettagli')
            }
        }
        # 4. BitLocker (la chiave non si mostra mai)
        $bl = Get-CCCampoDisco $Dati 'bitlocker'
        if ($bl -eq $true) {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.bitlocker.titolo') -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'migrazione.bitlocker.chiave') -Dettagli (Get-CCTesto -Chiave 'migrazione.bitlocker.chiaveDettagli')
        }
        elseif ($bl -eq $false) {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.bitlocker.titolo') -Stato 'OK' -Messaggio (Get-CCTesto -Chiave 'migrazione.bitlocker.nonCifrato')
        }
        else {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.bitlocker.titolo') -Stato 'INFO' -Messaggio (Get-CCTesto -Chiave 'migrazione.bitlocker.nonControllato') -Dettagli (Get-CCTesto -Chiave 'migrazione.bitlocker.nonControllatoDettagli')
        }
        # 5. Ibernazione o avvio rapido
        if ((Get-CCCampoDisco $Dati 'ibernazione') -eq $true) {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.ibernazione.titolo') -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'migrazione.ibernazione.accesa') -Dettagli (Get-CCTesto -Chiave 'migrazione.ibernazione.accesaDettagli')
        }
        else {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.ibernazione.titolo') -Stato 'OK' -Messaggio (Get-CCTesto -Chiave 'migrazione.ibernazione.spenta')
        }
        # 6. Stile di partizione e avvio
        $txtStile = Get-CCTesto -Chiave 'migrazione.stile.nonLetto'
        if ($stile -eq 'GPT') { $txtStile = Get-CCTesto -Chiave 'migrazione.stile.gpt' }
        elseif ($stile -eq 'MBR') { $txtStile = Get-CCTesto -Chiave 'migrazione.stile.mbr' }
        $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.partizioni.titolo') -Stato 'INFO' -Messaggio $txtStile -Dettagli (Get-CCTesto -Chiave 'migrazione.partizioni.dettagli')

        $passi = @(Get-CCMigrazionePassi -Sistema $sistema -Produttore ([string](Get-CCCampoDisco $Dati 'produttore')) -DiscoInPericolo $inPericolo)
    }
    else {
        # Visto come SSD
        if ($null -ne $sistema -and @('SSD', 'NVMe') -contains [string]$sistema.tipo) {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.discoSistema.titolo') -Stato 'OK' -Messaggio (Get-CCTesto -Chiave 'migrazione.vistoSsd' -Valori @{ tipo = $sistema.tipo })
        }
        else {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.discoSistema.titolo') -Stato 'INFO' -Messaggio (Get-CCTesto -Chiave 'migrazione.nonRiconosciuto') -Dettagli (Get-CCTesto -Chiave 'migrazione.nonRiconosciutoDettagli')
        }
        # TRIM
        $trim = Get-CCCampoDisco $Dati 'trim'
        if ($trim -eq $true) { $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.trim.titolo') -Stato 'OK' -Messaggio (Get-CCTesto -Chiave 'migrazione.trim.attivo') }
        elseif ($trim -eq $false) {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.trim.titolo') -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'migrazione.trim.nonAttivo') -Azione (Get-CCTesto -Chiave 'migrazione.trim.azione')
            if ($null -ne $sistema -and @('SSD', 'NVMe') -contains [string]$sistema.tipo) {
                $correzioni += [pscustomobject][ordered]@{ id = 'ssd-trim'; titolo = (Get-CCTesto -Chiave 'migrazione.correzione.trim') }
            }
        }
        else { $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.trim.titolo') -Stato 'INFO' -Messaggio (Get-CCTesto -Chiave 'migrazione.trim.nonLetto') }
        # Ottimizzazione unita'
        $ott = Get-CCCampoDisco $Dati 'ottimizzazione'
        if ($ott -eq $false) {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.ottimizzazione.titolo') -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'migrazione.ottimizzazione.spenta') -Dettagli (Get-CCTesto -Chiave 'migrazione.ottimizzazione.spentaDettagli') -Azione (Get-CCTesto -Chiave 'migrazione.ottimizzazione.spentaAzione')
        }
        elseif ($ott -eq $true) {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.ottimizzazione.titolo') -Stato 'OK' -Messaggio (Get-CCTesto -Chiave 'migrazione.ottimizzazione.accesa') -Dettagli (Get-CCTesto -Chiave 'migrazione.ottimizzazione.accesaDettagli')
        }
        else {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.ottimizzazione.titolo') -Stato 'INFO' -Messaggio (Get-CCTesto -Chiave 'migrazione.ottimizzazione.nonLetta') -Dettagli (Get-CCTesto -Chiave 'migrazione.ottimizzazione.nonLettaDettagli')
        }
        # Spazio non allocato e allineamento
        $dim = [int64]0
        if ($null -ne $sistema) { $dim = [int64](Get-CCCampoDisco $sistema 'dimensione_byte') }
        if ($dim -gt 0 -and $parti.Count -gt 0) {
            $dopoC = [int64](Get-CCSpazioDopoC -Partizioni $parti -DimensioneDisco $dim -LetteraC 'C')
            $somma = [int64]0
            foreach ($p in $parti) { $somma += [int64]$p.Size }
            $altrove = ($dim - $somma) - $dopoC
            if ($dopoC -ge 1GB) {
                $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.spazio.titolo') -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'migrazione.spazio.cNonUsaTutto') -Dettagli (Get-CCTesto -Chiave 'migrazione.spazio.dopoC' -Valori @{ gb = (ConvertTo-CCGb $dopoC) }) -Azione (Get-CCTesto -Chiave 'migrazione.spazio.azione')
                $correzioni += [pscustomobject][ordered]@{ id = 'ssd-estendi-c'; titolo = (Get-CCTesto -Chiave 'migrazione.correzione.estendiC') }
            }
            if ($altrove -ge 1GB) {
                $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.spazio.titolo') -Stato 'INFO' -Messaggio (Get-CCTesto -Chiave 'migrazione.spazio.altrove' -Valori @{ gb = (ConvertTo-CCGb $altrove) }) -Dettagli (Get-CCTesto -Chiave 'migrazione.spazio.altroveDettagli')
            }
            if ($dopoC -lt 1GB -and $altrove -lt 1GB) {
                $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.spazio.titolo') -Stato 'OK' -Messaggio (Get-CCTesto -Chiave 'migrazione.spazio.usaTutto')
            }
            $storte = @($parti | Where-Object { ([int64]$_.Offset % 4096) -ne 0 })
            if ($storte.Count -gt 0) {
                $msgAll = Get-CCTesto -Chiave 'migrazione.allineamento.messaggio' -N $storte.Count
                $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.allineamento.titolo') -Stato 'WARN' -Messaggio $msgAll -Dettagli (Get-CCTesto -Chiave 'migrazione.allineamento.dettagli')
            }
            else {
                $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.allineamento.titolo') -Stato 'OK' -Messaggio (Get-CCTesto -Chiave 'migrazione.allineamento.ok')
            }
        }
        else {
            $controlli += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'migrazione.partizioniNonLette.titolo') -Stato 'INFO' -Messaggio (Get-CCTesto -Chiave 'migrazione.partizioniNonLette.messaggio')
        }
    }

    [ordered]@{
        fase          = $Fase
        disco_sistema = $discoSistema
        candidati     = @($candidati)
        controlli     = @($controlli)
        passi         = @($passi)
        correzioni    = @($correzioni)
    }
}

function Get-CCMigrazione {
    [CmdletBinding()]
    param([string]$Fase = '')
    $f = ([string]$Fase).ToLowerInvariant()
    if (@('', 'prima', 'dopo') -notcontains $f) { throw (Get-CCTesto -Chiave 'migrazione.faseNonValida' -Valori @{ fase = $Fase }) }
    if ($f -eq '') {
        if (Test-CCDiscoSistemaSsd) { $f = 'dopo' } else { $f = 'prima' }
    }
    New-CCMigrazione -Fase $f -Dati (Get-CCMigrazioneDati -Fase $f)
}
