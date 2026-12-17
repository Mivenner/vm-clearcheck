# Modulo Misure: misure del PC, punteggio, confronto, consigli per PC vecchi, misura dopo il riavvio.

$script:CCTaskPathDopo = '\VM ClearCheck\'
$script:CCTaskNameDopo = 'MisuraDopo'

function Get-CCNumero {
    param($Oggetto, [string]$Nome)
    if ($null -eq $Oggetto) { return $null }
    $p = $Oggetto.PSObject.Properties[$Nome]
    if ($null -eq $p -or $null -eq $p.Value) { return $null }
    $v = $p.Value
    if ($v -is [ValueType] -and $v -isnot [bool]) { return [double]$v }
    $d = 0.0
    if ([double]::TryParse([string]$v, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }
    $null
}

function Get-CCArrotonda {
    param([double]$Valore)
    [math]::Round($Valore, 0, [MidpointRounding]::AwayFromZero)
}

function Get-CCAvvioTempi {
    $esito = [ordered]@{ avvio_s = $null; avvio_principale_s = $null }
    try {
        $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 1 -ErrorAction Stop)[0]
        if ($null -eq $ev) { return $esito }
        # Solo l'evento dell'avvio in corso: all'accesso puo' esserci ancora quello del precedente.
        $avvioSistema = (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime
        if ($null -ne $avvioSistema -and $ev.TimeCreated -lt $avvioSistema) { return $esito }
        $xml = [xml]$ev.ToXml()
        foreach ($d in @($xml.Event.EventData.Data)) {
            if ($d.Name -eq 'BootTime') { $esito.avvio_s = [math]::Round(([double]$d.'#text') / 1000, 1) }
            if ($d.Name -eq 'MainPathBootTime') { $esito.avvio_principale_s = [math]::Round(([double]$d.'#text') / 1000, 1) }
        }
    }
    catch { $null = $_ }
    $esito
}

# Segnale di progresso della misura per l'interfaccia: chiamato ai confini
# reali di ogni area (sistema, dischi, avvio, rete) con stato 'attiva' o
# 'fatta' e i valori veri gia' misurati. Senza callback non succede niente;
# un errore della callback non ferma la misura e il suo eventuale output
# non entra nel risultato.
function Invoke-CCProgressoMisura {
    param([scriptblock]$Progresso, [string]$Area, [string]$Stato, $Valori)
    if ($null -eq $Progresso) { return }
    try { $null = & $Progresso $Area $Stato $Valori } catch { $null = $_ }
}

function Get-CCMeasure {
    [CmdletBinding()]
    param([int]$Secondi = 30, [scriptblock]$Progresso = $null)

    # Aree rapide per prime e sistema per ultimo: il campionamento della RAM
    # e' la parte lunga, cosi' dischi, avvio e rete si chiudono subito e
    # l'interfaccia le segna fatte con i loro valori veri invece di aspettare
    # la fine di tutto. Campi e valori finali della misura non cambiano.
    Invoke-CCProgressoMisura -Progresso $Progresso -Area 'dischi' -Stato 'attiva' -Valori ([ordered]@{})
    $liberoGb = $null
    $liberoPct = $null
    try {
        $sd = $env:SystemDrive
        if (-not $sd) { $sd = 'C:' }
        $di = New-Object System.IO.DriveInfo($sd)
        if ($di.TotalSize -gt 0) {
            $liberoGb = [math]::Round($di.AvailableFreeSpace / 1GB, 1)
            $liberoPct = [math]::Round($di.AvailableFreeSpace / $di.TotalSize * 100, 1)
        }
    }
    catch { $null = $_ }
    Invoke-CCProgressoMisura -Progresso $Progresso -Area 'dischi' -Stato 'fatta' -Valori ([ordered]@{ spazio_libero_gb = $liberoGb })

    Invoke-CCProgressoMisura -Progresso $Progresso -Area 'avvio' -Stato 'attiva' -Valori ([ordered]@{})
    $avvioAttivi = $null
    try { $avvioAttivi = @(Get-CCStartupItems | Where-Object { $_.attiva -eq $true }).Count } catch { $avvioAttivi = $null }
    Invoke-CCProgressoMisura -Progresso $Progresso -Area 'avvio' -Stato 'fatta' -Valori ([ordered]@{ avvio_attivi = $avvioAttivi })

    Invoke-CCProgressoMisura -Progresso $Progresso -Area 'rete' -Stato 'attiva' -Valori ([ordered]@{})
    $rete = $null
    if (Get-Command Invoke-CCNetQuick -ErrorAction SilentlyContinue) {
        try {
            $q = Invoke-CCNetQuick
            if ($null -ne $q) {
                $dettagliRete = @()
                $pd = $q.PSObject.Properties['dettagli']
                if ($null -ne $pd -and $null -ne $pd.Value) { $dettagliRete = @($pd.Value | ForEach-Object { [string]$_ }) }
                $rete = [pscustomobject][ordered]@{ critici = [int](Get-CCNumero -Oggetto $q -Nome 'critici'); avvisi = [int](Get-CCNumero -Oggetto $q -Nome 'avvisi'); dettagli = $dettagliRete }
            }
        }
        catch { $rete = $null }
    }
    $criticiRete = $null
    $avvisiRete = $null
    if ($null -ne $rete) { $criticiRete = $rete.critici; $avvisiRete = $rete.avvisi }
    Invoke-CCProgressoMisura -Progresso $Progresso -Area 'rete' -Stato 'fatta' -Valori ([ordered]@{ critici = $criticiRete; avvisi = $avvisiRete })

    Invoke-CCProgressoMisura -Progresso $Progresso -Area 'sistema' -Stato 'attiva' -Valori ([ordered]@{})
    $campioni = [math]::Max(1, [int][math]::Floor($Secondi / 5))
    $ramPct = @()
    $proc = @()
    $totaleGb = $null
    for ($i = 0; $i -lt $campioni; $i++) {
        try {
            $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
            $tot = [double]$os.TotalVisibleMemorySize
            $lib = [double]$os.FreePhysicalMemory
            if ($tot -gt 0) {
                $ramPct += (($tot - $lib) / $tot * 100)
                $totaleGb = [math]::Round($tot / 1MB, 1)
            }
        }
        catch { $null = $_ }
        try { $proc += @(Get-Process -ErrorAction Stop).Count } catch { $null = $_ }
        if ($i -lt ($campioni - 1)) { Start-Sleep -Seconds 5 }
    }
    $ramMedia = $null
    if ($ramPct.Count -gt 0) { $ramMedia = [math]::Round((($ramPct | Measure-Object -Average).Average), 1) }
    $procMedia = $null
    if ($proc.Count -gt 0) { $procMedia = [int](Get-CCArrotonda -Valore ([double](($proc | Measure-Object -Average).Average))) }

    $tempi = Get-CCAvvioTempi

    $servizi = $null
    try { $servizi = @(Get-CimInstance -ClassName Win32_Service -Filter "StartMode='Auto' AND State='Running'" -ErrorAction Stop).Count } catch { $servizi = $null }
    Invoke-CCProgressoMisura -Progresso $Progresso -Area 'sistema' -Stato 'fatta' -Valori ([ordered]@{ ram_usata_pct = $ramMedia })

    $adesso = Get-Date
    $misura = [pscustomobject][ordered]@{
        data                      = $adesso.ToString('yyyy-MM-ddTHH:mm:ss')
        avvio_s                   = $tempi.avvio_s
        avvio_principale_s        = $tempi.avvio_principale_s
        ram_usata_pct             = $ramMedia
        ram_totale_gb             = $totaleGb
        processi                  = $procMedia
        avvio_attivi              = $avvioAttivi
        servizi_automatici_attivi = $servizi
        spazio_libero_gb          = $liberoGb
        spazio_libero_pct         = $liberoPct
        rete                      = $rete
        salvata                   = $false
    }
    # Si salva solo da amministratore: senza diritti la cartella dati non si tocca (vedi Get-CCDataDir) e la misura
    # resta solo nella risposta, senza avvisi. L'app la ripassa ad applica con -MisuraPrima.
    if (Test-CCAdmin) {
        try {
            $dir = Get-CCDataDir -Sub 'misure'
            Write-CCJsonFile -Path (Join-Path $dir ($adesso.ToString('yyyyMMdd-HHmmss') + '.json')) -Oggetto $misura
            $misura.salvata = $true
        }
        catch {
            $misura.salvata = $false
            Write-CCAvviso (Get-CCTesto -Chiave 'misura.nonSalvata' -Valori @{ errore = [string]$_.Exception.Message })
        }
    }
    $misura
}

# Campi numerici di una misura (Get-CCMeasure) con il massimo ammesso; quelli in CCCampiMisuraInteri sono conteggi.
$script:CCCampiMisura = [ordered]@{
    avvio_s                   = 86400
    avvio_principale_s        = 86400
    ram_usata_pct             = 100
    ram_totale_gb             = 1048576
    processi                  = 1000000
    avvio_attivi              = 1000000
    servizi_automatici_attivi = 1000000
    spazio_libero_gb          = 1073741824
    spazio_libero_pct         = 100
}
$script:CCCampiMisuraInteri = @('processi', 'avvio_attivi', 'servizi_automatici_attivi')
$script:CCMisuraPrimaMaxByte = 65536

# Un numero letto da ConvertFrom-Json (Int32, Int64, Double o Decimal: dipende dalla versione di PowerShell),
# finito, tra 0 e Massimo; con -Intero senza decimali. Mai testo, booleani o altro: altrimenti throw.
function ConvertTo-CCNumeroMisura {
    param([string]$Nome, $Valore, [double]$Massimo, [switch]$Intero)
    $numerico = ($Valore -is [int]) -or ($Valore -is [long]) -or ($Valore -is [double]) -or ($Valore -is [decimal])
    if (-not $numerico) { throw (Get-CCTesto -Chiave 'misura.campoNonNumero' -Valori @{ campo = $Nome }) }
    $d = [double]$Valore
    if ([double]::IsNaN($d) -or [double]::IsInfinity($d) -or $d -lt 0 -or $d -gt $Massimo) { throw (Get-CCTesto -Chiave 'misura.campoFuoriLimiti' -Valori @{ campo = $Nome }) }
    if ($Intero) {
        if ($d -ne [math]::Floor($d)) { throw (Get-CCTesto -Chiave 'misura.campoNonIntero' -Valori @{ campo = $Nome }) }
        return [int]$d
    }
    $d
}

# La misura "prima" che l'app ha mostrato al cliente (applica -MisuraPrima). Il file e' scritto dall'app non elevata:
# per il motore elevato sono dati non fidati. Si accetta solo un oggetto con la forma di Get-CCMeasure (data
# 'yyyy-MM-ddTHH:mm:ss', campi numerici null o numeri entro i limiti, rete null o { critici, avvisi } interi
# con dettagli facoltativi) e se ne
# ricostruisce una misura nuova con quei soli campi. Una misura di oltre 2 ore fa (o nel futuro) non vale: $null,
# e applica misura di nuovo. Qualunque altra cosa: throw con il motivo. Il file si legge e basta: mai scritto.
function Read-CCMisuraPrima {
    [CmdletBinding()]
    param([string]$Percorso, [int]$Ore = 2)
    if ($Percorso -notmatch '^[A-Za-z]:\\') { throw (Get-CCTesto -Chiave 'comune.file.percorsoCompleto') }
    if (-not (Test-Path -LiteralPath $Percorso -PathType Leaf)) { throw (Get-CCTesto -Chiave 'comune.file.nonTrovato' -Valori @{ percorso = $Percorso }) }
    if (Test-CCReparsePoint -Path $Percorso) { throw (Get-CCTesto -Chiave 'comune.file.collegamento' -Valori @{ percorso = $Percorso }) }
    $massimo = $script:CCMisuraPrimaMaxByte
    $byte = New-Object byte[] ($massimo + 1)
    $letti = 0
    $flusso = [System.IO.File]::Open($Percorso, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
    try {
        while ($letti -lt $byte.Length) {
            $n = $flusso.Read($byte, $letti, $byte.Length - $letti)
            if ($n -le 0) { break }
            $letti += $n
        }
    }
    finally { $flusso.Dispose() }
    if ($letti -gt $massimo) { throw (Get-CCTesto -Chiave 'comune.file.troppoGrande' -Valori @{ massimo = $massimo }) }
    try {
        $testo = (New-Object System.Text.UTF8Encoding($false, $true)).GetString($byte, 0, $letti).TrimStart([char]0xFEFF)
        $m = ConvertFrom-Json -InputObject $testo
    }
    catch { throw (Get-CCTesto -Chiave 'comune.file.nonJson') }
    # Solo un oggetto: PowerShell 7 scompone un array di un elemento nell'elemento stesso.
    if (-not $testo.TrimStart().StartsWith('{')) { throw (Get-CCTesto -Chiave 'misura.nonOggetto') }
    ConvertFrom-CCMisuraPrima -Misura $m -Ore $Ore
}

function ConvertFrom-CCMisuraPrima {
    [CmdletBinding()]
    param($Misura, [int]$Ore = 2)
    if ($null -eq $Misura -or $Misura -isnot [System.Management.Automation.PSCustomObject]) { throw (Get-CCTesto -Chiave 'misura.nonOggetto') }
    $pd = $Misura.PSObject.Properties['data']
    if ($null -eq $pd) { throw (Get-CCTesto -Chiave 'misura.senzaData') }
    $quando = [datetime]::MinValue
    # PowerShell 7 trasforma da solo il testo della data in DateTime; la 5.1 lo lascia testo.
    if ($pd.Value -is [datetime]) { $quando = [datetime]$pd.Value }
    elseif ($pd.Value -is [string]) {
        if (-not [datetime]::TryParseExact([string]$pd.Value, 'yyyy-MM-ddTHH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$quando)) { throw (Get-CCTesto -Chiave 'misura.dataNonValida') }
    }
    else { throw (Get-CCTesto -Chiave 'misura.dataNonValida') }
    $adesso = Get-Date
    if ($quando -lt $adesso.AddHours(-$Ore) -or $quando -gt $adesso.AddMinutes(5)) { return $null }
    $pulita = [ordered]@{ data = $quando.ToString('yyyy-MM-ddTHH:mm:ss') }
    foreach ($nome in $script:CCCampiMisura.Keys) {
        $p = $Misura.PSObject.Properties[$nome]
        if ($null -eq $p -or $null -eq $p.Value) { $pulita[$nome] = $null; continue }
        $pulita[$nome] = ConvertTo-CCNumeroMisura -Nome $nome -Valore $p.Value -Massimo $script:CCCampiMisura[$nome] -Intero:($script:CCCampiMisuraInteri -contains $nome)
    }
    $rete = $null
    $pr = $Misura.PSObject.Properties['rete']
    if ($null -ne $pr -and $null -ne $pr.Value) {
        if ($pr.Value -isnot [System.Management.Automation.PSCustomObject]) { throw (Get-CCTesto -Chiave 'misura.reteNonOggetto') }
        $valori = [ordered]@{}
        foreach ($c in 'critici', 'avvisi') {
            $pc = $pr.Value.PSObject.Properties[$c]
            if ($null -eq $pc) { throw (Get-CCTesto -Chiave 'misura.reteMancaCampo' -Valori @{ campo = $c }) }
            $valori[$c] = ConvertTo-CCNumeroMisura -Nome "rete.$c" -Valore $pc.Value -Massimo 1000 -Intero
        }
        # Dettaglio dei controlli di rete falliti: facoltativo (misure vecchie
        # senza), ma se c'e' deve essere un elenco breve di testi puliti. Il tetto
        # segue quello della prova rapida (60 righe + la riga delle omesse).
        $dettagli = @()
        $pd = $pr.Value.PSObject.Properties['dettagli']
        if ($null -ne $pd -and $null -ne $pd.Value) {
            $voci = @($pd.Value)
            if ($voci.Count -gt 100) { throw (Get-CCTesto -Chiave 'misura.reteDettagliTroppi') }
            foreach ($v in $voci) {
                if ($v -isnot [string]) { throw (Get-CCTesto -Chiave 'misura.reteDettagliNonTesti') }
                if ($v.Length -gt 300 -or $v -match '[\x00-\x1f\x7f]') { throw (Get-CCTesto -Chiave 'misura.reteDettagliNonValido') }
                $dettagli += $v
            }
        }
        $valori['dettagli'] = $dettagli
        $rete = [pscustomobject]$valori
    }
    $pulita['rete'] = $rete
    $pulita['salvata'] = $false
    [pscustomobject]$pulita
}

function Get-CCScore {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Misura)
    $pen = @()
    $avvio = Get-CCNumero -Oggetto $Misura -Nome 'avvio_s'
    if ($null -ne $avvio -and $avvio -gt 30) {
        $pt = [math]::Min(25, (Get-CCArrotonda -Valore (($avvio - 30) / 3)))
        $pen += [pscustomobject][ordered]@{ voce = 'avvio_s'; punti = [int]$pt; motivo = (Get-CCTesto -Chiave 'misura.penalita.avvio' -Valori @{ secondi = [string]$avvio }) }
    }
    $ram = Get-CCNumero -Oggetto $Misura -Nome 'ram_usata_pct'
    if ($null -ne $ram -and $ram -gt 50) {
        $pt = [math]::Min(20, (Get-CCArrotonda -Valore (($ram - 50) / 2)))
        $pen += [pscustomobject][ordered]@{ voce = 'ram_usata_pct'; punti = [int]$pt; motivo = (Get-CCTesto -Chiave 'misura.penalita.memoria' -Valori @{ pct = [string]$ram }) }
    }
    $att = Get-CCNumero -Oggetto $Misura -Nome 'avvio_attivi'
    if ($null -ne $att -and $att -gt 8) {
        $pt = [math]::Min(15, 2 * ($att - 8))
        $pen += [pscustomobject][ordered]@{ voce = 'avvio_attivi'; punti = [int]$pt; motivo = (Get-CCTesto -Chiave 'misura.penalita.avvioAttivi' -N ([int]$att)) }
    }
    $sp = Get-CCNumero -Oggetto $Misura -Nome 'spazio_libero_pct'
    if ($null -ne $sp) {
        if ($sp -lt 15) {
            $pen += [pscustomobject][ordered]@{ voce = 'spazio_libero_pct'; punti = 20; motivo = (Get-CCTesto -Chiave 'misura.penalita.spazioCritico' -Valori @{ pct = [string]$sp }) }
        }
        elseif ($sp -lt 25) {
            $pen += [pscustomobject][ordered]@{ voce = 'spazio_libero_pct'; punti = 10; motivo = (Get-CCTesto -Chiave 'misura.penalita.spazioBasso' -Valori @{ pct = [string]$sp }) }
        }
    }
    $rete = $null
    $pr = $Misura.PSObject.Properties['rete']
    if ($null -ne $pr) { $rete = $pr.Value }
    if ($null -ne $rete) {
        $cr = Get-CCNumero -Oggetto $rete -Nome 'critici'
        $av = Get-CCNumero -Oggetto $rete -Nome 'avvisi'
        if ($null -eq $cr) { $cr = 0 }
        if ($null -eq $av) { $av = 0 }
        $pt = [math]::Min(20, 10 * $cr) + [math]::Min(10, 3 * $av)
        if ($pt -gt 0) {
            $pen += [pscustomobject][ordered]@{ voce = 'rete'; punti = [int]$pt; motivo = (Get-CCTesto -Chiave 'misura.penalita.rete' -Valori @{ critici = [int]$cr; avvisi = [int]$av }) }
        }
    }
    $somma = 0
    foreach ($p in $pen) { $somma += $p.punti }
    [pscustomobject][ordered]@{
        punteggio = [int][math]::Max(0, 100 - $somma)
        penalita  = @($pen)
    }
}

function Compare-CCMeasure {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Prima, [Parameter(Mandatory)]$Dopo)
    # basso = meglio ($true), alto = meglio ($false)
    $voci = @(
        @{ n = 'avvio_s'; basso = $true }
        @{ n = 'avvio_principale_s'; basso = $true }
        @{ n = 'ram_usata_pct'; basso = $true }
        @{ n = 'processi'; basso = $true }
        @{ n = 'avvio_attivi'; basso = $true }
        @{ n = 'servizi_automatici_attivi'; basso = $true }
        @{ n = 'spazio_libero_gb'; basso = $false }
        @{ n = 'spazio_libero_pct'; basso = $false }
    )
    $righe = @()
    foreach ($v in $voci) {
        $a = Get-CCNumero -Oggetto $Prima -Nome $v.n
        $b = Get-CCNumero -Oggetto $Dopo -Nome $v.n
        if ($null -eq $a -or $null -eq $b) { continue }
        $righe += (New-CCConfrontoRiga -Voce $v.n -A $a -B $b -Basso $v.basso)
    }
    foreach ($c in @('critici', 'avvisi')) {
        $ra = $null; $rb = $null
        $pa = $Prima.PSObject.Properties['rete']; if ($null -ne $pa) { $ra = $pa.Value }
        $pb = $Dopo.PSObject.Properties['rete']; if ($null -ne $pb) { $rb = $pb.Value }
        $a = Get-CCNumero -Oggetto $ra -Nome $c
        $b = Get-CCNumero -Oggetto $rb -Nome $c
        if ($null -eq $a -or $null -eq $b) { continue }
        $righe += (New-CCConfrontoRiga -Voce ('rete_' + $c) -A $a -B $b -Basso $true)
    }
    @($righe)
}

function New-CCConfrontoRiga {
    param([string]$Voce, [double]$A, [double]$B, [bool]$Basso)
    $diff = [math]::Round($B - $A, 2)
    if ($Basso) { $meglio = ($B -lt $A) } else { $meglio = ($B -gt $A) }
    [pscustomobject][ordered]@{ voce = $Voce; prima = $A; dopo = $B; differenza = $diff; migliorato = [bool]$meglio }
}

function Get-CCOldPcAdvice {
    [CmdletBinding()]
    param()
    $cat = Get-CCTesto -Chiave 'misura.categoriaPcVecchio'
    $ris = @()

    try {
        # consigli gira senza diritti di amministratore: si usa solo HealthStatus (i contatori di affidabilita' li richiedono).
        $fisico = Get-CCDiscoFisicoSistema
        if ($null -ne $fisico -and [string]$fisico.HealthStatus -eq 'Unhealthy') {
            $ris += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'misura.discoPericolo.titolo') -Stato 'CRIT' -Messaggio (Get-CCTesto -Chiave 'misura.discoPericolo.messaggio') -Dettagli (Get-CCTesto -Chiave 'misura.discoPericolo.dettagli')
        }
        if ($null -ne $fisico -and [string]$fisico.MediaType -eq 'HDD') {
            $ris += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'misura.discoLento.titolo') -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'misura.discoLento.messaggio') -Dettagli (Get-CCTesto -Chiave 'misura.discoLento.dettagli')
        }
    }
    catch { $null = $_ }

    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $gb = [double]$cs.TotalPhysicalMemory / 1GB
        if ($gb -lt 8) {
            $ris += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'misura.pocaMemoria.titolo') -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'misura.pocaMemoria.messaggio' -Valori @{ gb = [math]::Round($gb, 1) }) -Dettagli (Get-CCTesto -Chiave 'misura.pocaMemoria.dettagli')
        }
    }
    catch { $null = $_ }

    try {
        $sd = $env:SystemDrive
        if (-not $sd) { $sd = 'C:' }
        $di = New-Object System.IO.DriveInfo($sd)
        if ($di.TotalSize -gt 0) {
            $pct = $di.AvailableFreeSpace / $di.TotalSize * 100
            if ($pct -lt 15) {
                $ris += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'misura.discoPieno.titolo') -Stato 'WARN' -Messaggio (Get-CCTesto -Chiave 'misura.discoPieno.messaggio' -Valori @{ pct = [math]::Round($pct, 1) }) -Dettagli (Get-CCTesto -Chiave 'misura.discoPieno.dettagli') -Codice 'disco_quasi_pieno'
            }
        }
    }
    catch { $null = $_ }

    try {
        $cpu = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)[0]
        $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop
        $data = $bios.ReleaseDate
        if ($null -ne $cpu -and $data -is [datetime]) {
            $anni = ((Get-Date) - $data).TotalDays / 365.25
            if ($anni -gt 8) {
                $ris += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'misura.processoreDatato.titolo') -Stato 'INFO' -Messaggio (Get-CCTesto -Chiave 'misura.processoreDatato.messaggio' -Valori @{ anni = [int][math]::Floor($anni); nome = [string]$cpu.Name }) -Dettagli (Get-CCTesto -Chiave 'misura.processoreDatato.dettagli')
            }
        }
    }
    catch { $null = $_ }

    try {
        $piena = @(Get-CimInstance -Namespace 'root\wmi' -ClassName BatteryFullChargedCapacity -ErrorAction Stop)[0]
        $stat = @(Get-CimInstance -Namespace 'root\wmi' -ClassName BatteryStaticData -ErrorAction Stop)[0]
        if ($null -ne $piena -and $null -ne $stat -and [double]$stat.DesignedCapacity -gt 0) {
            $perc = [double]$piena.FullChargedCapacity / [double]$stat.DesignedCapacity * 100
            if ($perc -lt 60) {
                $ris += New-CCResult -Categoria $cat -Titolo (Get-CCTesto -Chiave 'misura.batteria.titolo') -Stato 'INFO' -Messaggio (Get-CCTesto -Chiave 'misura.batteria.messaggio' -Valori @{ pct = [int][math]::Round($perc, 0) }) -Dettagli (Get-CCTesto -Chiave 'misura.batteria.dettagli')
            }
        }
    }
    catch { $null = $_ }

    @($ris)
}

function Register-CCAfterReboot {
    [CmdletBinding()]
    param(
        # Facoltativo: l'attivita' e' una sola e misura tutte le sessioni in attesa (misura_dopo_attesa).
        [string]$Sessione = '',
        [string]$TaskPath = $script:CCTaskPathDopo,
        [string]$TaskName = $script:CCTaskNameDopo
    )
    if ($Sessione -and $Sessione -notmatch '^\d{8}-\d{6}-[A-Za-z0-9]{4}$') { throw (Get-CCTesto -Chiave 'comune.idSessioneNonValido' -Valori @{ id = $Sessione }) }
    # L'attivita' gira con privilegi massimi a ogni accesso: il motore che esegue deve stare solo nella cartella
    # dati predefinita (ProgramData), protetta e controllata, mai in una scelta con VMCC_DATA.
    $radice = Get-CCDataDirPredefinita
    if ($env:VMCC_DATA -and -not ([string]$env:VMCC_DATA -ieq $radice)) {
        throw (Get-CCTesto -Chiave 'misura.dopoSoloPredefinita' -Valori @{ percorso = [string]$env:VMCC_DATA })
    }
    Assert-CCDataDirProtetta
    if (-not (Test-CCAdmin)) { throw (Get-CCTesto -Chiave 'misura.dopoServeAdmin') }
    $dest = Join-Path $radice 'motore'
    $sorgente = $script:CCRoot
    $stessa = ([System.IO.Path]::GetFullPath($sorgente).TrimEnd('\', '/') -eq [System.IO.Path]::GetFullPath($dest).TrimEnd('\', '/'))
    if (-not $stessa) {
        if (Test-Path -LiteralPath $dest) {
            # Un collegamento (junction o link) al posto di motore si toglie da solo, senza mai entrarci:
            # Remove-Item -Recurse di PowerShell 5.1 seguirebbe la junction e cancellerebbe la destinazione.
            if (Test-CCReparsePoint -Path $dest) { [System.IO.Directory]::Delete($dest, $false) }
            else {
                $dentro = @(Find-CCReparsePoint -Path $dest)
                if ($dentro.Count -gt 0) { throw (Get-CCTesto -Chiave 'misura.motoreCollegamenti' -Valori @{ elenco = ($dentro -join ', ') }) }
                Remove-Item -LiteralPath $dest -Recurse -Force
            }
        }
        $null = New-Item -ItemType Directory -Path $dest -Force
        # Il task parte con privilegi massimi: la cartella deve essere scrivibile solo dagli amministratori.
        Protect-CCPath -Path $dest
        foreach ($el in @(Get-ChildItem -LiteralPath $sorgente -Force)) {
            Copy-Item -LiteralPath $el.FullName -Destination $dest -Recurse -Force
        }
    }
    $script1 = Join-Path $dest 'clearcheck.ps1'
    # Nessun id nell'attivita': registrarla di nuovo non fa perdere le sessioni gia' in attesa.
    $argomenti = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $script1 + '" -Comando misura-dopo'
    $utente = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    $azione = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argomenti
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $utente
    $principal = New-ScheduledTaskPrincipal -UserId $utente -LogonType Interactive -RunLevel Highest
    $null = Register-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -Action $azione -Trigger $trigger -Principal $principal -Force
}

function Unregister-CCAfterReboot {
    [CmdletBinding()]
    param(
        [string]$TaskPath = $script:CCTaskPathDopo,
        [string]$TaskName = $script:CCTaskNameDopo
    )
    try { Unregister-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue } catch { $null = $_ }
}

function Test-CCMisuraDopoInAttesa {
    param($Sessione)
    if ($null -eq $Sessione) { return $false }
    $p = $Sessione.PSObject.Properties['misura_dopo_attesa']
    if ($null -eq $p -or -not [bool]$p.Value) { return $false }
    $d = $Sessione.PSObject.Properties['misura_dopo']
    ($null -eq $d -or $null -eq $d.Value)
}

function Set-CCMisuraDopo {
    param([Parameter(Mandatory)]$Sessione, [Parameter(Mandatory)]$Misura)
    $Sessione | Add-Member -NotePropertyName misura_dopo -NotePropertyValue $Misura -Force
    $Sessione | Add-Member -NotePropertyName misura_dopo_attesa -NotePropertyValue $false -Force
    Save-CCSession -Sessione $Sessione
}

# Fotografia da ricontrollare dopo il riavvio: la fusione delle fotografie
# di tutte le azioni di reset di rete applicate (riuscite o finite in errore:
# anche in quel caso il ripristino immediato potrebbe non sopravvivere al
# riavvio) e non annullate, se contengono schede manuali. La fusione evita
# che la fotografia degradata di un reset successivo (indirizzo gia' tolto
# da una riapplicazione fallita) faccia perdere l'indirizzo fotografato dal
# reset precedente (difetto del 2026-12-10).
function Get-CCFotografiaVerificaIp {
    param($Sessione)
    if ($null -eq $Sessione) { return $null }
    $fotografie = @()
    foreach ($v in @($Sessione.voci)) {
        if ($null -eq $v) { continue }
        if ([string]$v.tipo -ne 'rete-reset') { continue }
        if ([string]$v.esito -notin 'fatto', 'errore') { continue }
        if ([bool](Get-CCProprieta $v 'ripristinata')) { continue }
        $stato = Get-CCProprieta $v 'stato_prima'
        if ($null -eq $stato) { continue }
        $ip = Get-CCProprieta $stato 'ip'
        if ($null -eq $ip) { continue }
        if (@(Get-CCNetSchedeManuali -Fotografia $ip).Count -gt 0) { $fotografie += $ip }
    }
    if ($fotografie.Count -eq 0) { return $null }
    Merge-CCNetFotografieIp -Fotografie $fotografie
}

# La verifica post-riavvio e' in attesa finche' la sessione non ha un esito
# registrato in verifica_ip: la fotografia resta nella sessione finche' la
# verifica non e' chiusa.
function Test-CCVerificaIpInAttesa {
    param($Sessione)
    if ($null -eq $Sessione) { return $false }
    $p = $Sessione.PSObject.Properties['verifica_ip']
    if ($null -ne $p -and $null -ne $p.Value) { return $false }
    $null -ne (Get-CCFotografiaVerificaIp -Sessione $Sessione)
}

# Esegue la verifica post-riavvio di una sessione e ne registra l'esito.
# Non lancia mai: anche un errore imprevisto diventa un esito onesto.
function Invoke-CCVerificaIpSessione {
    param([Parameter(Mandatory)]$Sessione)
    $foto = Get-CCFotografiaVerificaIp -Sessione $Sessione
    if ($null -eq $foto) { return $null }
    try {
        $r = Invoke-CCVerificaIpPostRiavvio -Fotografia $foto
    }
    catch {
        $r = [pscustomobject][ordered]@{
            esito     = 'errore'
            messaggio = (Get-CCTesto -Chiave 'misura.verificaIpNonRiuscita' -Valori @{ errore = [string]$_.Exception.Message })
        }
    }
    $verifica = [pscustomobject][ordered]@{
        esito     = [string]$r.esito
        messaggio = [string]$r.messaggio
        data      = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss')
    }
    $Sessione | Add-Member -NotePropertyName verifica_ip -NotePropertyValue $verifica -Force
    Save-CCSession -Sessione $Sessione
    $verifica
}

# Lanciata dall'attivita' all'accesso: una misura sola per tutte le sessioni in attesa (piu' quella indicata).
function Invoke-CCAfterRebootMeasure {
    [CmdletBinding()]
    param(
        [string]$Sessione = '',
        [int]$Secondi = 30,
        [int]$AttesaSecondi = 600,
        [int]$IntervalloSecondi = 30,
        [string]$TaskPath = $script:CCTaskPathDopo,
        [string]$TaskName = $script:CCTaskNameDopo
    )
    try {
        if ($Sessione -and $Sessione -notmatch '^\d{8}-\d{6}-[A-Za-z0-9]{4}$') { throw (Get-CCTesto -Chiave 'comune.idSessioneNonValido' -Valori @{ id = $Sessione }) }
        # Le sessioni si caricano una volta sola: verifica IP e misura dopo
        # salvano la stessa sessione e non devono sovrascriversi a vicenda.
        $tutte = @(Get-CCSessions)
        $indicata = $null
        if ($Sessione) {
            $indicata = @($tutte | Where-Object { [string]$_.id -eq $Sessione })[0]
            if ($null -eq $indicata) { throw (Get-CCTesto -Chiave 'comune.sessioneNonTrovata' -Valori @{ id = $Sessione }) }
        }
        $inAttesa = @($tutte | Where-Object { (Test-CCMisuraDopoInAttesa -Sessione $_) -and [string]$_.id -ne $Sessione })
        # Sessioni con la verifica dell'indirizzo manuale ancora da fare dopo
        # il riavvio (reset di rete con fotografia manuale).
        $daVerificare = @($tutte | Where-Object { Test-CCVerificaIpInAttesa -Sessione $_ })
        if ($null -eq $indicata -and $inAttesa.Count -eq 0 -and $daVerificare.Count -eq 0) { return $null }
        # Prima la verifica dell'indirizzo: se e' andato perso, il PC torna in
        # rete subito, senza aspettare la misura.
        foreach ($s in @($daVerificare)) {
            try { $null = Invoke-CCVerificaIpSessione -Sessione $s } catch { $null = $_ }
        }
        if ($null -eq $indicata -and $inAttesa.Count -eq 0) { return $null }
        # Attende l'evento di avvio dell'avvio in corso (Windows lo scrive qualche minuto dopo l'accesso).
        $inizio = Get-Date
        while ($true) {
            $t = Get-CCAvvioTempi
            if ($null -ne $t.avvio_s) { break }
            if (((Get-Date) - $inizio).TotalSeconds + $IntervalloSecondi -gt $AttesaSecondi) { break }
            Start-Sleep -Seconds $IntervalloSecondi
        }
        $misura = Get-CCMeasure -Secondi $Secondi
        if ($null -ne $indicata) { Set-CCMisuraDopo -Sessione $indicata -Misura $misura }
        foreach ($s in $inAttesa) { Set-CCMisuraDopo -Sessione $s -Misura $misura }
        $misura
    }
    finally {
        Unregister-CCAfterReboot -TaskPath $TaskPath -TaskName $TaskName
    }
}

# Dopo applica: se serve la misura dopo il riavvio si programma l'attivita' (la sessione resta in attesa),
# altrimenti si prende subito una misura breve. Restituisce gli avvisi da mettere nella busta.
function Complete-CCMisuraDopo {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Sessione, [int]$Secondi = 5)
    $avvisi = New-Object System.Collections.ArrayList
    $programmata = $false
    if (Test-CCRichiedeMisuraDopo -Sessione $Sessione) {
        try {
            Register-CCAfterReboot -Sessione ([string]$Sessione.id)
            $programmata = $true
        }
        catch { $null = $avvisi.Add((Get-CCTesto -Chiave 'misura.dopoNonProgrammata' -Valori @{ errore = [string]$_.Exception.Message })) }
    }
    $Sessione | Add-Member -NotePropertyName misura_dopo_programmata -NotePropertyValue $programmata -Force
    $Sessione | Add-Member -NotePropertyName misura_dopo_attesa -NotePropertyValue $programmata -Force
    if (-not $programmata) {
        try {
            $misura = Get-CCMeasure -Secondi $Secondi
            $Sessione | Add-Member -NotePropertyName misura_dopo -NotePropertyValue $misura -Force
        }
        catch { $null = $avvisi.Add((Get-CCTesto -Chiave 'misura.dopoNonRiuscita' -Valori @{ errore = [string]$_.Exception.Message })) }
        # Senza attivita' all'accesso la verifica dell'indirizzo dopo il
        # riavvio non partira': l'utente deve saperlo.
        if (Test-CCVerificaIpInAttesa -Sessione $Sessione) {
            $null = $avvisi.Add((Get-CCTesto -Chiave 'misura.verificaIpNonProgrammata'))
        }
    }
    Save-CCSession -Sessione $Sessione
    @($avvisi | ForEach-Object { [string]$_ })
}

# Ultima misura salvata negli ultimi N ore (o $null): serve ad applica per non rifare la misura "prima".
function Get-CCMisuraRecente {
    [CmdletBinding()]
    param([int]$Ore = 2)
    $dir = Get-CCDataDir -Sub 'misure'
    $limite = (Get-Date).AddHours(-$Ore)
    $migliore = $null
    $dataMigliore = [datetime]::MinValue
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        try {
            $m = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($f.FullName))
            if ($null -eq $m) { continue }
            $d = [datetime]::MinValue
            if ($m.data -is [datetime]) { $d = $m.data }
            elseif (-not [datetime]::TryParse([string]$m.data, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { continue }
            if ($d -ge $limite -and $d -gt $dataMigliore) { $migliore = $m; $dataMigliore = $d }
        }
        catch { $null = $_ }
    }
    $migliore
}

# Serve la misura dopo il riavvio se un'azione fatta lo richiede o ha cambiato un servizio o l'avvio.
function Test-CCRichiedeMisuraDopo {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Sessione)
    foreach ($v in @($Sessione.voci)) {
        if ([string]$v.esito -ne 'fatto') { continue }
        if ($v.PSObject.Properties['riavvio'] -and [bool]$v.riavvio) { return $true }
        $modulo = ''
        if ($v.PSObject.Properties['azione'] -and $null -ne $v.azione -and $v.azione.PSObject.Properties['modulo']) { $modulo = [string]$v.azione.modulo }
        if (@('servizi', 'avvio') -contains $modulo) { return $true }
        if (@('servizio', 'avvio-run', 'attivita') -contains [string]$v.tipo) { return $true }
    }
    $false
}
