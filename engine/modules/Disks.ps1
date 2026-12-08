# Modulo Dischi: salute dei dischi (comando 'salute') e assistente per il passaggio a SSD ('migrazione').
# Le letture di sistema stanno in funzioni sottili dentro try/catch; i giudizi in funzioni pure, testabili.

$script:CCCatDischi = 'Dischi'
$script:CCCatMigrazione = 'Passaggio a SSD'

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
    $cat = $script:CCCatDischi
    $modello = [string](Get-CCCampoDisco $Disco 'modello')
    $tit = 'Salute del disco'
    if ($modello) { $tit = 'Salute del disco: ' + $modello }
    $tipo = [string](Get-CCCampoDisco $Disco 'tipo')
    $stato = [string](Get-CCCampoDisco $Disco 'stato_windows')
    $usura = Get-CCCampoDisco $Disco 'usura_pct'
    $temp = Get-CCCampoDisco $Disco 'temperatura_c'
    $errori = Get-CCCampoDisco $Disco 'errori_lettura'
    $ore = Get-CCCampoDisco $Disco 'ore_accensione'
    $ris = @()

    if ($stato -eq 'Unhealthy') {
        $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'CRIT' -Messaggio 'Il disco si sta guastando: copia subito i dati' -Dettagli 'Windows segnala che il disco e'' guasto o sta per guastarsi.' -Azione 'Copia foto e documenti su un disco esterno e sostituisci il disco'
    }
    elseif ($stato -eq 'Warning') {
        $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'WARN' -Messaggio 'Windows segnala un problema su questo disco' -Dettagli 'Conviene copiare i dati importanti e tenere d''occhio il disco.'
    }
    if ($null -ne $usura) {
        $u = [double]$usura
        if ($u -ge 95) {
            $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'CRIT' -Messaggio ("Il disco e' consumato al {0}%: va sostituito presto" -f [int]$u) -Azione 'Copia i dati importanti e sostituisci il disco'
        }
        elseif ($u -ge 80) {
            $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'WARN' -Messaggio ("Il disco e' consumato al {0}%: conviene pensare a sostituirlo" -f [int]$u)
        }
    }
    if ($null -ne $errori -and [double]$errori -gt 0) {
        $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'WARN' -Messaggio ("Il disco ha avuto {0} errori di lettura non corretti" -f [int64]$errori) -Dettagli 'Alcuni dati potrebbero non essere piu'' leggibili: copia i file importanti.'
    }
    if ($null -ne $temp) {
        $limite = 70
        if ($tipo -eq 'HDD') { $limite = 60 }
        if ([double]$temp -gt $limite) {
            $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'WARN' -Messaggio ("Il disco e' molto caldo ({0} gradi)" -f [int]$temp) -Dettagli 'Controlla che le ventole girino e che il PC non sia pieno di polvere.'
        }
    }
    # Molti controller (USB, RAID) restituiscono tutti zeri invece di niente: anche quello vale "non comunicato".
    $vuoto = { param($v) ($null -eq $v) -or ([double]$v -eq 0) }
    if ((& $vuoto $usura) -and (& $vuoto $temp) -and (& $vuoto $errori) -and (& $vuoto $ore)) {
        $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'INFO' -Messaggio 'Il disco non comunica il suo stato di salute' -Dettagli 'Succede con i dischi collegati via USB o in RAID: lo stato non si puo'' leggere da qui.'
    }
    elseif ($ris.Count -eq 0) {
        $det = @()
        if ($null -ne $usura) { $det += ('usura {0}%' -f [int]$usura) }
        if ($null -ne $temp) { $det += ('temperatura {0} gradi' -f [int]$temp) }
        if ($null -ne $ore) { $det += ('{0} ore di accensione' -f [int64]$ore) }
        $ris += New-CCResult -Categoria $cat -Titolo $tit -Stato 'OK' -Messaggio "Il disco e' in buona salute" -Dettagli ($det -join ', ')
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
    if ($p.Contains('asus')) { return 'F8 o Esc' }
    if ($p.Contains('acer')) { return 'F12' }
    if ($p.Contains('msi') -or $p.Contains('micro-star')) { return 'F11' }
    'F12, F11, F8 o Esc (dipende dal PC)'
}

# Esito di DISM /CheckHealth. CheckHealth esce con 0 anche quando l'immagine e' "riparabile": conta il testo.
function ConvertFrom-CCDismCheckHealth {
    [CmdletBinding()]
    param($Codice, [string]$Testo = '')
    if ($null -eq $Codice -or [int]$Codice -eq 740) {
        return [ordered]@{ danneggiato = $null; messaggio = 'Il controllo di Windows non e'' riuscito' }
    }
    if ([int]$Codice -ne 0 -or $Testo -match '(?i)repairable|riparabil') {
        return [ordered]@{ danneggiato = $true; messaggio = 'Windows ha file di sistema danneggiati: usa Ripara Windows' }
    }
    [ordered]@{ danneggiato = $false; messaggio = 'Windows non risulta danneggiato' }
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
    $win = [ordered]@{ danneggiato = $null; messaggio = 'Controllo di Windows non eseguito' }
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
    $vecchio = 'il disco vecchio'
    if ($null -ne $Sistema) { $vecchio = ("il disco vecchio ({0}, {1} GB)" -f $Sistema.modello, $Sistema.dimensione_gb) }
    $p4 = "In Rescuezilla scegli 'Clone'. Origine: $vecchio. Destinazione: il nuovo SSD. Controlla bene prima di confermare: la destinazione viene cancellata."
    if ($DiscoInPericolo) {
        $p4 = "Il disco vecchio si sta guastando: in Rescuezilla scegli prima 'Backup' e salva un'immagine su un disco esterno. Poi scegli 'Clone'. Origine: $vecchio. Destinazione: il nuovo SSD."
    }
    @(
        [pscustomobject][ordered]@{ n = 1; testo = "Scarica Rescuezilla (gratuito). In alternativa va bene lo strumento gratuito del produttore dell'SSD."; link = 'rescuezilla' },
        [pscustomobject][ordered]@{ n = 2; testo = "Scrivi il file ISO di Rescuezilla su una chiavetta USB con Rufus o balenaEtcher. Tutto quello che c'e' sulla chiavetta viene cancellato."; link = 'rufus' },
        [pscustomobject][ordered]@{ n = 3; testo = "Collega il nuovo SSD, spegni il PC completamente (Maiusc + Arresta) e riaccendilo dalla chiavetta: appena si accende premi piu' volte $tasto per scegliere da dove avviare."; link = $null },
        [pscustomobject][ordered]@{ n = 4; testo = $p4; link = $null },
        [pscustomobject][ordered]@{ n = 5; testo = "Spegni, metti l'SSD al posto del disco vecchio (o sceglilo come disco di avvio), avvia Windows e riapri VM ClearCheck: Passaggio a SSD, Dopo il passaggio."; link = $null }
    )
}

# Costruisce candidati, controlli e passi da un oggetto dati (da Get-CCMigrazioneDati o iniettato nei test).
function New-CCMigrazione {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('prima', 'dopo')][string]$Fase, [Parameter(Mandatory)]$Dati)
    $cat = $script:CCCatMigrazione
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
            $controlli += New-CCResult -Categoria $cat -Titolo 'Disco di sistema' -Stato 'WARN' -Messaggio 'Non sono riuscito a leggere il disco di sistema'
        }
        else {
            $msg = "{0} ({1}), {2} GB" -f $sistema.modello, $sistema.tipo, $sistema.dimensione_gb
            if ($null -ne $usato) { $msg += (", di cui {0} GB usati" -f (ConvertTo-CCGb $usato)) }
            $controlli += New-CCResult -Categoria $cat -Titolo 'Disco di sistema' -Stato 'INFO' -Messaggio $msg -Dettagli 'Lo spazio usato comprende tutte le partizioni del disco.'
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
            $tit = "Disco nuovo: {0} ({1} GB)" -f $d.modello, $d.dimensione_gb
            switch ($giud) {
                'ok' { $controlli += New-CCResult -Categoria $cat -Titolo $tit -Stato 'OK' -Messaggio 'Va bene: e'' grande almeno quanto il disco vecchio' }
                'riduci' { $controlli += New-CCResult -Categoria $cat -Titolo $tit -Stato 'WARN' -Messaggio 'Va bene solo riducendo prima la partizione C:' -Dettagli 'Il disco nuovo e'' piu'' piccolo del vecchio ma contiene i dati usati: prima della copia va ridotta C:.' }
                default { $controlli += New-CCResult -Categoria $cat -Titolo $tit -Stato 'WARN' -Messaggio 'Troppo piccolo: non ci stanno i dati del disco vecchio' }
            }
        }
        if ($null -eq $sistema -and $candidati.Count -gt 0) {
            $controlli += New-CCResult -Categoria $cat -Titolo 'Disco nuovo' -Stato 'INFO' -Messaggio 'Non posso confrontare i dischi: disco di sistema non letto'
        }
        if ($candidati.Count -eq 0) {
            $controlli += New-CCResult -Categoria $cat -Titolo 'Disco nuovo' -Stato 'WARN' -Messaggio 'Collega il nuovo SSD (anche con un adattatore USB)' -Dettagli 'Poi rifai il controllo.'
        }
        # 3. Salute del disco vecchio
        $inPericolo = $false
        if ($null -ne $sistema) {
            $salute = @(Get-CCDiscoGiudizio -Disco $sistema)
            foreach ($x in $salute) { $x.categoria = $cat }
            $controlli += $salute
            if (@($salute | Where-Object { $_.stato -eq 'CRIT' }).Count -gt 0) {
                $inPericolo = $true
                $controlli += New-CCResult -Categoria $cat -Titolo 'Prima salva un''immagine' -Stato 'CRIT' -Messaggio 'Prima salva un''immagine su un disco esterno, poi clona' -Dettagli 'Il disco vecchio potrebbe smettere di funzionare durante la copia.'
            }
        }
        # 4. BitLocker (la chiave non si mostra mai)
        $bl = Get-CCCampoDisco $Dati 'bitlocker'
        if ($bl -eq $true) {
            $controlli += New-CCResult -Categoria $cat -Titolo 'BitLocker' -Stato 'WARN' -Messaggio 'Tieni a portata di mano la chiave di ripristino: dopo la copia Windows potrebbe chiederla' -Dettagli 'La chiave si trova nell''account Microsoft del cliente (aka.ms/myrecoverykey), su un foglio stampato o in un file salvato quando BitLocker e'' stato attivato.'
        }
        elseif ($bl -eq $false) {
            $controlli += New-CCResult -Categoria $cat -Titolo 'BitLocker' -Stato 'OK' -Messaggio 'Il disco non e'' cifrato con BitLocker'
        }
        else {
            $controlli += New-CCResult -Categoria $cat -Titolo 'BitLocker' -Stato 'INFO' -Messaggio 'Non ho potuto controllare BitLocker' -Dettagli 'Se il disco e'' cifrato, tieni pronta la chiave di ripristino.'
        }
        # 5. Ibernazione o avvio rapido
        if ((Get-CCCampoDisco $Dati 'ibernazione') -eq $true) {
            $controlli += New-CCResult -Categoria $cat -Titolo 'Ibernazione o avvio rapido' -Stato 'WARN' -Messaggio 'Prima della copia spegni il PC completamente (Maiusc + Arresta)' -Dettagli 'Con l''avvio rapido Windows non si spegne del tutto e Rescuezilla trova il disco "in uso".'
        }
        else {
            $controlli += New-CCResult -Categoria $cat -Titolo 'Ibernazione o avvio rapido' -Stato 'OK' -Messaggio 'Spenti: il disco si puo'' copiare'
        }
        # 6. Stile di partizione e avvio
        $txtStile = 'Stile di partizione non letto'
        if ($stile -eq 'GPT') { $txtStile = 'GPT con avvio UEFI' }
        elseif ($stile -eq 'MBR') { $txtStile = 'MBR con avvio BIOS' }
        $controlli += New-CCResult -Categoria $cat -Titolo 'Partizioni e avvio' -Stato 'INFO' -Messaggio $txtStile -Dettagli 'Rescuezilla copia il disco cosi'' com''e'': non serve cambiare niente.'

        $passi = @(Get-CCMigrazionePassi -Sistema $sistema -Produttore ([string](Get-CCCampoDisco $Dati 'produttore')) -DiscoInPericolo $inPericolo)
    }
    else {
        # Visto come SSD
        if ($null -ne $sistema -and @('SSD', 'NVMe') -contains [string]$sistema.tipo) {
            $controlli += New-CCResult -Categoria $cat -Titolo 'Disco di sistema' -Stato 'OK' -Messaggio ("Windows vede il disco di sistema come {0}" -f $sistema.tipo)
        }
        else {
            $controlli += New-CCResult -Categoria $cat -Titolo 'Disco di sistema' -Stato 'INFO' -Messaggio 'Windows non lo ha ancora riconosciuto come SSD' -Dettagli 'Riavvia il PC e rifai il controllo.'
        }
        # TRIM
        $trim = Get-CCCampoDisco $Dati 'trim'
        if ($trim -eq $true) { $controlli += New-CCResult -Categoria $cat -Titolo 'TRIM' -Stato 'OK' -Messaggio 'TRIM e'' attivo' }
        elseif ($trim -eq $false) {
            $controlli += New-CCResult -Categoria $cat -Titolo 'TRIM' -Stato 'WARN' -Messaggio 'TRIM non e'' attivo: l''SSD rallenta con il tempo' -Azione 'Attiva TRIM con la correzione qui sotto'
            if ($null -ne $sistema -and @('SSD', 'NVMe') -contains [string]$sistema.tipo) {
                $correzioni += [pscustomobject][ordered]@{ id = 'ssd-trim'; titolo = 'Attiva TRIM sull''SSD' }
            }
        }
        else { $controlli += New-CCResult -Categoria $cat -Titolo 'TRIM' -Stato 'INFO' -Messaggio 'Non ho potuto leggere lo stato di TRIM' }
        # Ottimizzazione unita'
        $ott = Get-CCCampoDisco $Dati 'ottimizzazione'
        if ($ott -eq $false) {
            $controlli += New-CCResult -Categoria $cat -Titolo 'Ottimizzazione unita''' -Stato 'WARN' -Messaggio 'L''ottimizzazione automatica delle unita'' e'' spenta' -Dettagli 'Sugli SSD non deframmenta: fa il TRIM e li mantiene veloci. Va lasciata accesa.' -Azione 'Riaccendila da Ottimizza unita'' (Modifica impostazioni)'
        }
        elseif ($ott -eq $true) {
            $controlli += New-CCResult -Categoria $cat -Titolo 'Ottimizzazione unita''' -Stato 'OK' -Messaggio 'L''ottimizzazione automatica e'' accesa: lasciala cosi''' -Dettagli 'Sugli SSD non deframmenta: fa il TRIM.'
        }
        else {
            $controlli += New-CCResult -Categoria $cat -Titolo 'Ottimizzazione unita''' -Stato 'INFO' -Messaggio 'Non ho potuto leggere se l''ottimizzazione automatica e'' accesa' -Dettagli 'Sugli SSD va lasciata accesa: fa il TRIM.'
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
                $controlli += New-CCResult -Categoria $cat -Titolo 'Spazio non usato' -Stato 'WARN' -Messaggio 'C: non usa tutto l''SSD' -Dettagli ("Ci sono {0} GB liberi subito dopo C:." -f (ConvertTo-CCGb $dopoC)) -Azione 'Allarga C: con la correzione qui sotto'
                $correzioni += [pscustomobject][ordered]@{ id = 'ssd-estendi-c'; titolo = 'Estendi C: allo spazio libero del disco' }
            }
            if ($altrove -ge 1GB) {
                $controlli += New-CCResult -Categoria $cat -Titolo 'Spazio non usato' -Stato 'INFO' -Messaggio ("Ci sono {0} GB non usati dopo un'altra partizione" -f (ConvertTo-CCGb $altrove)) -Dettagli 'Lo spazio e'' dopo una partizione come quella di ripristino: C: non si puo'' allargare da qui. Non e'' un problema per Windows.'
            }
            if ($dopoC -lt 1GB -and $altrove -lt 1GB) {
                $controlli += New-CCResult -Categoria $cat -Titolo 'Spazio non usato' -Stato 'OK' -Messaggio 'C: usa tutto il disco'
            }
            $storte = @($parti | Where-Object { ([int64]$_.Offset % 4096) -ne 0 })
            if ($storte.Count -gt 0) {
                $msgAll = "{0} partizioni non sono allineate: l'SSD puo' essere piu' lento" -f $storte.Count
                if ($storte.Count -eq 1) { $msgAll = "Una partizione non e' allineata: l'SSD puo' essere piu' lento" }
                $controlli += New-CCResult -Categoria $cat -Titolo 'Allineamento delle partizioni' -Stato 'WARN' -Messaggio $msgAll -Dettagli 'Succede con copie fatte da programmi vecchi. Si sistema solo rifacendo la copia con Rescuezilla.'
            }
            else {
                $controlli += New-CCResult -Categoria $cat -Titolo 'Allineamento delle partizioni' -Stato 'OK' -Messaggio 'Le partizioni sono allineate'
            }
        }
        else {
            $controlli += New-CCResult -Categoria $cat -Titolo 'Partizioni' -Stato 'INFO' -Messaggio 'Non ho potuto leggere le partizioni del disco di sistema'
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
    if (@('', 'prima', 'dopo') -notcontains $f) { throw "Fase non valida: '$Fase' (usare prima o dopo)." }
    if ($f -eq '') {
        if (Test-CCDiscoSistemaSsd) { $f = 'dopo' } else { $f = 'prima' }
    }
    New-CCMigrazione -Fase $f -Dati (Get-CCMigrazioneDati -Fase $f)
}
