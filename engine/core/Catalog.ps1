$script:CCPlanSources = @{}
$script:CCServiziProtetti = @('WinDefend', 'wscsvc', 'mpssvc', 'BFE', 'wuauserv', 'UsoSvc', 'Audiosrv', 'AudioEndpointBuilder',
    'Dhcp', 'Dnscache', 'NlaSvc', 'nsi', 'LanmanWorkstation', 'Wcmsvc', 'WlanSvc', 'CryptSvc', 'EventLog', 'RpcSs', 'Schedule', 'Winmgmt')
$script:CCModuliValidi = @('servizi', 'avvio', 'programmi', 'pulizia', 'rete', 'impostazioni', 'registro', 'prestazioni', 'riparazione', 'ssd')
# Moduli le cui azioni avanzate sono ammesse anche in Casa. I programmi restano
# fuori: disinstallare un programma non predisposto e' una decisione da tecnico;
# in Casa la schermata Programmi e' di consultazione (le app predisposte sicure
# restano nel piano guidato come per Gratis).
$script:CCModuliCasa = @('prestazioni', 'riparazione', 'ssd', 'avvio')
$script:CCLivelliValidi = @('sicura', 'avanzata')
# Azioni non reversibili ammesse come 'sicura': si mostrano e si confermano prima (app dello Store, pulizia file).
$script:CCTipiSicuriConferma = @('appx', 'pulizia')
$script:CCVpnRx = 'TAP-|TUN|WireGuard|Wintun|Fortinet|FortiClient|AnyConnect|Cisco|Juniper|Pulse|Ivanti|GlobalProtect|PANGP|OpenVPN|NordLynx|Nord|ProtonVPN|ExpressVPN|Surfshark|Hamachi|ZeroTier|Tailscale|SonicWall|NetExtender|Check Point|Zscaler|WARP|Cloudflare|Hotspot Shield|Windscribe|PPP|WAN Miniport|SSTP|L2TP|IKEv2|Hyper-V Virtual Ethernet|VirtualBox|VMware|Npcap|Loopback'

function Read-CCJson {
    param([Parameter(Mandatory)][string]$Percorso)
    if (-not (Test-Path -LiteralPath $Percorso)) { throw (Get-CCTesto -Chiave 'catalogo.fileNonTrovato' -Valori @{ percorso = $Percorso }) }
    $testo = Get-Content -LiteralPath $Percorso -Encoding UTF8 -Raw
    if ([string]::IsNullOrWhiteSpace($testo)) { return }
    # ConvertFrom-Json -InputObject emette l'array come un unico oggetto: lo si scompone esplicitamente.
    $letto = ConvertFrom-Json -InputObject $testo
    $voci = New-Object System.Collections.ArrayList
    foreach ($x in @($letto)) {
        if ($x -is [System.Array]) { foreach ($y in $x) { $null = $voci.Add($y) } } else { $null = $voci.Add($x) }
    }
    foreach ($v in $voci) { $v }
}

function ConvertTo-CCList {
    param($Valore)
    if ($null -eq $Valore) { return @() }
    @($Valore | Where-Object { $null -ne $_ -and [string]$_ -ne '' } | ForEach-Object { [string]$_ })
}

function Assert-CCAzione {
    param([Parameter(Mandatory)]$Azione)
    $id = [string]$Azione.id
    if ([string]::IsNullOrWhiteSpace($id)) { throw (Get-CCTesto -Chiave 'catalogo.azioneSenzaId') }
    if ($script:CCLivelliValidi -notcontains [string]$Azione.livello) { throw (Get-CCTesto -Chiave 'catalogo.livelloNonValido' -Valori @{ id = $id; livello = [string]$Azione.livello }) }
    if ($script:CCModuliValidi -notcontains [string]$Azione.modulo) { throw (Get-CCTesto -Chiave 'catalogo.moduloNonValido' -Valori @{ id = $id; modulo = [string]$Azione.modulo }) }
    if ($Azione.PSObject.Properties['lunga'] -and $Azione.lunga -isnot [bool]) { throw (Get-CCTesto -Chiave 'catalogo.lungaNonBooleano' -Valori @{ id = $id }) }
    # I testi (titolo e spiegazione) devono esserci: per il catalogo li fonde Get-CCCatalog dai file
    # testi.<lingua>.json (lingua attiva, ripiego italiano); le azioni generate li portano con se'.
    if ([string]::IsNullOrWhiteSpace([string]$Azione.titolo)) { throw (Get-CCTesto -Chiave 'catalogo.senzaTitolo' -Valori @{ id = $id }) }
    if ([string]::IsNullOrWhiteSpace([string]$Azione.spiegazione)) { throw (Get-CCTesto -Chiave 'catalogo.senzaSpiegazione' -Valori @{ id = $id }) }
    $par = $Azione.parametri
    if ([string]$Azione.tipo -eq 'servizio' -and $null -ne $par -and $par.PSObject.Properties['nome']) {
        if ($script:CCServiziProtetti -contains [string]$par.nome) { throw (Get-CCTesto -Chiave 'catalogo.servizioProtetto' -Valori @{ id = $id; nome = [string]$par.nome }) }
    }
    $ex = Get-CCExecutor -Tipo ([string]$Azione.tipo)
    if ($null -eq $ex) { throw (Get-CCTesto -Chiave 'catalogo.tipoNonRegistrato' -Valori @{ id = $id; tipo = [string]$Azione.tipo }) }
    if ([string]$Azione.livello -eq 'sicura' -and -not $ex.Reversibile -and $script:CCTipiSicuriConferma -notcontains [string]$Azione.tipo) { throw (Get-CCTesto -Chiave 'catalogo.sicuraNonReversibile' -Valori @{ id = $id }) }
}

function Test-CCCatalogoAzioni {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Azioni)
    $visti = @{}
    foreach ($a in $Azioni) {
        Assert-CCAzione -Azione $a
        $k = ([string]$a.id).ToLowerInvariant()
        if ($visti.ContainsKey($k)) { throw (Get-CCTesto -Chiave 'catalogo.idDuplicato' -Valori @{ id = [string]$a.id }) }
        $visti[$k] = $true
    }
}

# I testi del catalogo (titoli, spiegazioni, domande, note di avvio) stanno in catalog/testi.<lingua>.json,
# separati dai dati: azioni.json, domande.json e avvio-noti.json non li contengono piu'. I loader li
# fondono negli oggetti con ripiego lingua attiva -> italiano, cosi' il codice a valle non cambia.
$script:CCTestiCatalogoCache = @{}

function Get-CCTestiCatalogo {
    param([string]$Cartella, [string]$Codice)
    $file = Join-Path $Cartella ('testi.' + $Codice + '.json')
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        $file = Join-Path $script:CCRoot ('catalog\testi.' + $Codice + '.json')
    }
    if ($script:CCTestiCatalogoCache.ContainsKey($file)) { return $script:CCTestiCatalogoCache[$file] }
    $testi = $null
    if (Test-Path -LiteralPath $file -PathType Leaf) {
        try { $testi = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($file, (New-Object System.Text.UTF8Encoding($false, $true)))) } catch { $testi = $null }
    }
    $script:CCTestiCatalogoCache[$file] = $testi
    $testi
}

# Il testo di catalogo di un id (sezione azioni/domande/avvio): lingua attiva, poi italiano, poi $null.
function Get-CCTestoCatalogo {
    param([string]$Cartella, [string]$Sezione, [string]$Id, [string]$Campo)
    foreach ($codice in @((Get-CCLingua), 'it')) {
        $testi = Get-CCTestiCatalogo -Cartella $Cartella -Codice $codice
        if ($null -eq $testi) { continue }
        $sez = $testi.PSObject.Properties[$Sezione]
        if ($null -eq $sez -or $null -eq $sez.Value) { continue }
        $voce = $sez.Value.PSObject.Properties[$Id]
        if ($null -eq $voce -or $null -eq $voce.Value) { continue }
        $campoVoce = $voce.Value.PSObject.Properties[$Campo]
        if ($null -ne $campoVoce -and $null -ne $campoVoce.Value) { return [string]$campoVoce.Value }
    }
    $null
}

# Il testo di un'opzione di domanda (domande.<id>.opzioni.<opzione>): stessa catena di ripiego.
function Get-CCTestoCatalogoOpzione {
    param([string]$Cartella, [string]$Id, [string]$Opzione)
    foreach ($codice in @((Get-CCLingua), 'it')) {
        $testi = Get-CCTestiCatalogo -Cartella $Cartella -Codice $codice
        if ($null -eq $testi) { continue }
        $sez = $testi.PSObject.Properties['domande']
        if ($null -eq $sez -or $null -eq $sez.Value) { continue }
        $voce = $sez.Value.PSObject.Properties[$Id]
        if ($null -eq $voce -or $null -eq $voce.Value) { continue }
        $opzioni = $voce.Value.PSObject.Properties['opzioni']
        if ($null -eq $opzioni -or $null -eq $opzioni.Value) { continue }
        $testo = $opzioni.Value.PSObject.Properties[$Opzione]
        if ($null -ne $testo -and $null -ne $testo.Value) { return [string]$testo.Value }
    }
    $null
}

function Get-CCCatalog {
    [CmdletBinding()]
    param([string]$Percorso)
    if (-not $Percorso) { $Percorso = Join-Path $script:CCRoot 'catalog\azioni.json' }
    $azioni = @(Read-CCJson -Percorso $Percorso)
    $cartella = Split-Path -Parent $Percorso
    foreach ($a in $azioni) {
        $titolo = Get-CCTestoCatalogo -Cartella $cartella -Sezione 'azioni' -Id ([string]$a.id) -Campo 'titolo'
        if ($null -ne $titolo) { $a | Add-Member -NotePropertyName titolo -NotePropertyValue $titolo -Force }
        $spiegazione = Get-CCTestoCatalogo -Cartella $cartella -Sezione 'azioni' -Id ([string]$a.id) -Campo 'spiegazione'
        if ($null -ne $spiegazione) { $a | Add-Member -NotePropertyName spiegazione -NotePropertyValue $spiegazione -Force }
    }
    Test-CCCatalogoAzioni -Azioni $azioni
    $azioni
}

function Register-CCPlanSource {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Nome,
        [Parameter(Mandatory)][scriptblock]$Source
    )
    $script:CCPlanSources[$Nome] = $Source
}

function Unregister-CCPlanSource {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Nome)
    $script:CCPlanSources.Remove($Nome)
}

# Stato attuale dell'azione e se va proposta. Errore valorizzato se il controllo stesso non e' riuscito.
function Get-CCVerificaAzione {
    param([Parameter(Mandatory)]$Azione)
    $esito = [pscustomobject]@{ Applicabile = $false; Stato = $null; Errore = $null }
    $ex = Get-CCExecutor -Tipo ([string]$Azione.tipo)
    if ($null -eq $ex) { $esito.Errore = Get-CCTesto -Chiave 'catalogo.tipoNonRegistratoBreve' -Valori @{ tipo = [string]$Azione.tipo }; return $esito }
    try {
        $stato = & $ex.GetState $Azione
        $esito.Stato = $stato
        if ($ex.Esiste) { $esiste = [bool](& $ex.Esiste $Azione) } else { $esiste = ($null -ne $stato) }
        if (-not $esiste) { return $esito }
        if ($ex.IsDone -and [bool](& $ex.IsDone $Azione $stato)) { return $esito }
        $esito.Applicabile = $true
    }
    catch { $esito.Errore = [string]$_.Exception.Message }
    $esito
}

function Test-CCAzioneApplicabile {
    param([Parameter(Mandatory)]$Azione)
    [bool](Get-CCVerificaAzione -Azione $Azione).Applicabile
}

function Get-CCPlan {
    [CmdletBinding()]
    param(
        $Profilo,
        [ValidateSet('cliente', 'casa', 'tecnico')][string]$Modalita = 'cliente',
        [string]$Percorso,
        # Aggiunge a ogni voce l'azione completa (tipo, parametri): serve ad applica, non alla vista del cliente.
        [switch]$ConAzione,
        # Riceve un avviso per ogni fonte che fallisce, ogni azione generata non valida e ogni controllo non riuscito.
        [System.Collections.IList]$Avvisi = $null,
        # Riceve id/titolo delle azioni note ma escluse (gia' a posto, bloccate, fuori livello/percorso):
        # serve ad applica per distinguere "nota ma non applicabile" da "sconosciuta".
        [System.Collections.IList]$Escluse = $null
    )
    $etichette = @(ConvertTo-CCList $(if ($null -ne $Profilo) { $Profilo.etichette }))
    $sintomi = @(ConvertTo-CCList $(if ($null -ne $Profilo) { $Profilo.sintomi }))
    # Percorso "ottimizzazione generica": nessun sintomo dichiarato, quindi
    # niente reset di rete, riparazioni lunghe o svuotamento cache DNS/ARP.
    # Restano nel piano solo con un problema dichiarato (percorso problema).
    $generico = ($null -ne $Profilo -and $Profilo.PSObject.Properties['percorso'] -and [string]$Profilo.percorso -eq 'generica')
    $segnalati = New-Object System.Collections.ArrayList

    # Il catalogo statico deve essere valido: se non lo e', il piano non si fa.
    $tutte = New-Object System.Collections.ArrayList
    $visti = @{}
    foreach ($a in @(Get-CCCatalog -Percorso $Percorso)) {
        $null = $tutte.Add($a)
        $visti[([string]$a.id).ToLowerInvariant()] = $true
    }
    # Le fonti (inventario del PC): una fonte che fallisce o un'azione non valida si segnalano e si saltano.
    foreach ($nome in @($script:CCPlanSources.Keys | Sort-Object)) {
        $extra = @()
        try { $extra = @(& $script:CCPlanSources[$nome] $Profilo $Modalita) }
        catch {
            $null = $segnalati.Add((Get-CCTesto -Chiave 'catalogo.fonteNonDisponibile' -Valori @{ nome = $nome; errore = [string]$_.Exception.Message }))
            $extra = @()
        }
        foreach ($a in $extra) {
            if ($null -eq $a) { continue }
            try { Assert-CCAzione -Azione $a }
            catch {
                $null = $segnalati.Add((Get-CCTesto -Chiave 'catalogo.azioneScartata' -Valori @{ nome = $nome; errore = [string]$_.Exception.Message }))
                continue
            }
            $k = ([string]$a.id).ToLowerInvariant()
            if ($visti.ContainsKey($k)) {
                $null = $segnalati.Add((Get-CCTesto -Chiave 'catalogo.azioneScartataDuplicato' -Valori @{ nome = $nome; id = [string]$a.id }))
                continue
            }
            $visti[$k] = $true
            $null = $tutte.Add($a)
        }
    }

    $voci = New-Object System.Collections.ArrayList
    $indice = 0
    foreach ($a in $tutte) {
        $indice++
        $escludi = {
            if ($null -ne $Escluse) { $null = $Escluse.Add([pscustomobject]@{ id = [string]$a.id; titolo = [string]$a.titolo }) }
        }
        if ($Modalita -eq 'cliente' -and [string]$a.livello -ne 'sicura') { & $escludi; continue }
        # Casa: le sicure e le avanzate dei soli moduli di Casa.
        if ($Modalita -eq 'casa' -and [string]$a.livello -ne 'sicura' -and $script:CCModuliCasa -notcontains [string]$a.modulo) { & $escludi; continue }
        $bloccata = @(ConvertTo-CCList $a.bloccata_da | Where-Object { $etichette -contains $_ })
        if ($bloccata.Count -gt 0) { & $escludi; continue }
        if ($generico) {
            $lungaAzione = ($a.PSObject.Properties['lunga'] -and [bool]$a.lunga)
            if ([string]$a.tipo -eq 'rete-reset' -or $lungaAzione -or @('rete-flush-dns', 'rete-flush-arp') -contains [string]$a.id) { & $escludi; continue }
        }
        $verifica = Get-CCVerificaAzione -Azione $a
        if ($verifica.Errore) {
            $null = $segnalati.Add((Get-CCTesto -Chiave 'catalogo.azioneNonControllata' -Valori @{ id = [string]$a.id; errore = [string]$verifica.Errore }))
            & $escludi; continue
        }
        if (-not $verifica.Applicabile) { & $escludi; continue }
        $evidenza = (@(ConvertTo-CCList $a.sintomi | Where-Object { $sintomi -contains $_ }).Count -gt 0)
        $riavvio = $false
        if ($a.PSObject.Properties['riavvio']) { $riavvio = [bool]$a.riavvio }
        $lunga = $false
        if ($a.PSObject.Properties['lunga']) { $lunga = [bool]$a.lunga }
        $null = $voci.Add([pscustomobject]@{
                id          = [string]$a.id
                modulo      = [string]$a.modulo
                titolo      = [string]$a.titolo
                spiegazione = [string]$a.spiegazione
                livello     = [string]$a.livello
                riavvio     = $riavvio
                lunga       = $lunga
                in_evidenza = $evidenza
                tipo        = [string]$a.tipo
                hkcu        = [bool](Test-CCAzioneHkcu -Azione $a)
                # I reset di rete restano "non annullabili" nel piano (seconda
                # conferma): il reset in se' non si annulla, da Storico si
                # riapplica solo la configurazione salvata (IP manuali, proxy).
                annullabile = ([bool](Get-CCExecutor -Tipo ([string]$a.tipo)).Reversibile -and [string]$a.tipo -ne 'rete-reset')
                stato       = $verifica.Stato
                preselezionata = (-not ($a.PSObject.Properties['preselezionata'] -and $a.preselezionata -eq $false))
                avviso      = $(if ($a.PSObject.Properties['avviso'] -and [string]$a.avviso) { [string]$a.avviso } elseif (($etichette -contains 'remoto') -and @('rete-reset', 'scheda-energia', 'piano-energia', 'ibernazione') -contains [string]$a.tipo) { Get-CCTesto -Chiave 'avvio.avvisoWake' } else { '' })
                azione      = $a
                ordine      = $indice
            })
    }
    if ($null -ne $Avvisi) { foreach ($t in $segnalati) { $null = $Avvisi.Add([string]$t) } }
    $ordinate = @($voci | Sort-Object @{ Expression = { if ($_.in_evidenza) { 0 } else { 1 } } }, ordine)
    foreach ($v in $ordinate) {
        $voce = [pscustomobject][ordered]@{
            id = $v.id; modulo = $v.modulo; titolo = $v.titolo; spiegazione = $v.spiegazione
            livello = $v.livello; riavvio = $v.riavvio; lunga = $v.lunga; in_evidenza = $v.in_evidenza
            tipo = $v.tipo; hkcu = $v.hkcu; annullabile = $v.annullabile; preselezionata = $v.preselezionata; avviso = $v.avviso
        }
        # "Mostrato prima, confermato": per la pulizia il piano dice quanti file e quanto spazio.
        if ($v.tipo -eq 'pulizia' -and $null -ne $v.stato) {
            $voce | Add-Member -NotePropertyName file -NotePropertyValue ([int]$v.stato.file)
            $voce | Add-Member -NotePropertyName byte -NotePropertyValue ([long]$v.stato.byte)
        }
        if ($ConAzione) { $voce | Add-Member -NotePropertyName azione -NotePropertyValue $v.azione }
        $voce
    }
}

$script:CCLimiteRilevamentoMs = 8000
function Test-CCRilevamento {
    param([Parameter(Mandatory)][scriptblock]$Rilevatore, [int]$Millisecondi = $script:CCLimiteRilevamentoMs)
    # Ogni rilevamento ha un tetto: oltre, "non rilevato" e la domanda resta
    # manuale, invece di tenere ferma la schermata domande senza limite.
    $ps = $null
    try {
        $ps = [powershell]::Create()
        $null = $ps.AddScript($Rilevatore.ToString())
        $handle = $ps.BeginInvoke()
        if (-not $handle.AsyncWaitHandle.WaitOne($Millisecondi)) {
            try { $ps.Stop() } catch { $null = $_ }
            return $false
        }
        $esiti = @($ps.EndInvoke($handle))
        if ($ps.HadErrors -or $esiti.Count -eq 0) { return $false }
        [bool]$esiti[0]
    }
    catch { $false }
    finally { if ($null -ne $ps) { try { $ps.Dispose() } catch { $null = $_ } } }
}

function Get-CCAutoProfile {
    [CmdletBinding()]
    param()
    $stampa = Test-CCRilevamento {
        $escl = 'Microsoft|PDF|XPS|OneNote|Fax|Send To|Print to|Stampa su'
        $porteVirtuali = '^(PORTPROMPT:|nul:|SHRFAX:|FILE:|XPSPort:|portprompt:)'
        @(Get-CimInstance -ClassName Win32_Printer -ErrorAction Stop | Where-Object {
                $_.Name -notmatch $escl -and [string]$_.PortName -notmatch $porteVirtuali
            }).Count -gt 0
    }
    $bluetooth = Test-CCRilevamento {
        @(Get-CimInstance -ClassName Win32_PnPEntity -Filter "PNPClass='Bluetooth'" -ErrorAction Stop | Where-Object {
                $_.Name -notmatch 'Enumerator|RFCOMM|Protocol|Service|Device$'
            }).Count -gt 0
    }
    $dominio = Test-CCRilevamento { [bool](Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).PartOfDomain }
    $vpn = Test-CCRilevamento {
        $rx = 'TAP-|TUN|WireGuard|Wintun|Fortinet|FortiClient|AnyConnect|Cisco|Juniper|Pulse|Ivanti|GlobalProtect|PANGP|OpenVPN|NordLynx|Nord|ProtonVPN|ExpressVPN|Surfshark|Hamachi|ZeroTier|Tailscale|SonicWall|NetExtender|Check Point|Zscaler|WARP|Cloudflare|Hotspot Shield|Windscribe|PPP|WAN Miniport|SSTP|L2TP|IKEv2|Hyper-V Virtual Ethernet|VirtualBox|VMware|Npcap|Loopback'
        @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' -and ("$($_.InterfaceDescription) $($_.Name)" -match $rx) }).Count -gt 0
    }
    $touch = Test-CCRilevamento {
        @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction Stop | Where-Object {
                $_.Name -like '*touch screen*' -and $_.Status -eq 'OK'
            }).Count -gt 0
    }
    $condivisione = Test-CCRilevamento {
        @(Get-SmbShare -ErrorAction Stop | Where-Object {
                -not $_.Special -and $_.Name -notmatch '^([A-Za-z]\$|ADMIN\$|IPC\$|print\$)$'
            }).Count -gt 0
    }
    $remoto = Test-CCRilevamento {
        $v = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -ErrorAction SilentlyContinue
        if ($null -ne $v -and [int]$v.fDenyTSConnections -eq 0) { return $true }
        $rx = '(?i)anydesk|rustdesk|teamviewer|splashtop|logmein|gotomypc|remoting_host|chromoting|parsec|screenconnect|connectwise|dwagent|meshcentral|ultraviewer|supremo|ammyy|aeroadmin|getscreen'
        $servizi = @(Get-CimInstance -ClassName Win32_Service -ErrorAction SilentlyContinue | Where-Object { ([string]$_.Name + ' ' + [string]$_.DisplayName + ' ' + [string]$_.PathName) -match $rx })
        if ($servizi.Count -gt 0) { return $true }
        @(Get-Process -ErrorAction SilentlyContinue | Where-Object { [string]$_.ProcessName -match $rx }).Count -gt 0
    }
    [pscustomobject][ordered]@{
        stampa = $stampa; bluetooth = $bluetooth; dominio = $dominio; vpn = $vpn
        touch = $touch; condivisione = $condivisione; remoto = $remoto
    }
}

function Get-CCQuestions {
    [CmdletBinding()]
    param([string]$Percorso)
    if (-not $Percorso) { $Percorso = Join-Path $script:CCRoot 'catalog\domande.json' }
    $auto = Get-CCAutoProfile
    $mappa = @{ stampanti = 'stampa'; bluetooth = 'bluetooth'; dominio = 'dominio'; vpn = 'vpn'
        touch = 'touch'; condivisione = 'condivisione'; remoto = 'remoto' }
    $cartella = Split-Path -Parent $Percorso
    foreach ($q in @(Read-CCJson -Percorso $Percorso)) {
        $sugg = $null
        $rileva = [string]$q.rileva
        if ($rileva -and $mappa.ContainsKey($rileva)) { $sugg = [bool]$auto.($mappa[$rileva]) }
        $testo = Get-CCTestoCatalogo -Cartella $cartella -Sezione 'domande' -Id ([string]$q.id) -Campo 'testo'
        if ($null -eq $testo) { $testo = [string]$q.testo }
        if (-not $testo) { $testo = [string]$q.id }
        $aiuto = Get-CCTestoCatalogo -Cartella $cartella -Sezione 'domande' -Id ([string]$q.id) -Campo 'aiuto'
        if ($null -eq $aiuto) { $aiuto = [string]$q.aiuto }
        $opzioni = @($q.opzioni | ForEach-Object {
            $testoOpzione = Get-CCTestoCatalogoOpzione -Cartella $cartella -Id ([string]$q.id) -Opzione ([string]$_.id)
            if ($null -eq $testoOpzione) { $testoOpzione = [string]$_.testo }
            if (-not $testoOpzione) { $testoOpzione = [string]$_.id }
            [pscustomobject][ordered]@{ id = [string]$_.id; testo = $testoOpzione; sintomo = $_.sintomo }
        })
        [pscustomobject][ordered]@{
            id = [string]$q.id; testo = $testo; aiuto = $aiuto; tipo = [string]$q.tipo
            etichetta_se_si = $q.etichetta_se_si; opzioni = $opzioni; rileva = $q.rileva
            suggerimento = $sugg
        }
    }
}
