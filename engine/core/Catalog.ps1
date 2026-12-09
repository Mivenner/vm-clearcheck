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
    if (-not (Test-Path -LiteralPath $Percorso)) { throw "File non trovato: $Percorso" }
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
    if ([string]::IsNullOrWhiteSpace($id)) { throw 'Azione senza id nel catalogo.' }
    if ($script:CCLivelliValidi -notcontains [string]$Azione.livello) { throw "Azione ${id}: livello non valido '$($Azione.livello)'." }
    if ($script:CCModuliValidi -notcontains [string]$Azione.modulo) { throw "Azione ${id}: modulo non valido '$($Azione.modulo)'." }
    if ($Azione.PSObject.Properties['lunga'] -and $Azione.lunga -isnot [bool]) { throw "Azione ${id}: 'lunga' deve essere vero o falso." }
    $par = $Azione.parametri
    if ([string]$Azione.tipo -eq 'servizio' -and $null -ne $par -and $par.PSObject.Properties['nome']) {
        if ($script:CCServiziProtetti -contains [string]$par.nome) { throw "Azione ${id}: il servizio '$($par.nome)' e' protetto e non si puo' toccare." }
    }
    $ex = Get-CCExecutor -Tipo ([string]$Azione.tipo)
    if ($null -eq $ex) { throw "Azione ${id}: tipo '$($Azione.tipo)' non registrato." }
    if ([string]$Azione.livello -eq 'sicura' -and -not $ex.Reversibile -and $script:CCTipiSicuriConferma -notcontains [string]$Azione.tipo) { throw "Azione ${id}: un'azione sicura richiede un esecutore reversibile." }
}

function Test-CCCatalogoAzioni {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Azioni)
    $visti = @{}
    foreach ($a in $Azioni) {
        Assert-CCAzione -Azione $a
        $k = ([string]$a.id).ToLowerInvariant()
        if ($visti.ContainsKey($k)) { throw "Id duplicato nel catalogo: $($a.id)" }
        $visti[$k] = $true
    }
}

function Get-CCCatalog {
    [CmdletBinding()]
    param([string]$Percorso)
    if (-not $Percorso) { $Percorso = Join-Path $script:CCRoot 'catalog\azioni.json' }
    $azioni = @(Read-CCJson -Percorso $Percorso)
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
    if ($null -eq $ex) { $esito.Errore = "tipo '$($Azione.tipo)' non registrato"; return $esito }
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
        [System.Collections.IList]$Avvisi = $null
    )
    $etichette = @(ConvertTo-CCList $(if ($null -ne $Profilo) { $Profilo.etichette }))
    $sintomi = @(ConvertTo-CCList $(if ($null -ne $Profilo) { $Profilo.sintomi }))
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
            $null = $segnalati.Add("Fonte del piano '$nome' non disponibile: $($_.Exception.Message)")
            $extra = @()
        }
        foreach ($a in $extra) {
            if ($null -eq $a) { continue }
            try { Assert-CCAzione -Azione $a }
            catch {
                $null = $segnalati.Add("Azione scartata (fonte '$nome'): $($_.Exception.Message)")
                continue
            }
            $k = ([string]$a.id).ToLowerInvariant()
            if ($visti.ContainsKey($k)) {
                $null = $segnalati.Add("Azione scartata (fonte '$nome'): id duplicato $($a.id)")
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
        if ($Modalita -eq 'cliente' -and [string]$a.livello -ne 'sicura') { continue }
        # Casa: le sicure e le avanzate dei soli moduli di Casa.
        if ($Modalita -eq 'casa' -and [string]$a.livello -ne 'sicura' -and $script:CCModuliCasa -notcontains [string]$a.modulo) { continue }
        $bloccata = @(ConvertTo-CCList $a.bloccata_da | Where-Object { $etichette -contains $_ })
        if ($bloccata.Count -gt 0) { continue }
        $verifica = Get-CCVerificaAzione -Azione $a
        if ($verifica.Errore) {
            $null = $segnalati.Add("Azione $($a.id) non controllata: $($verifica.Errore)")
            continue
        }
        if (-not $verifica.Applicabile) { continue }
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
            tipo = $v.tipo; hkcu = $v.hkcu; annullabile = $v.annullabile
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

function Test-CCRilevamento {
    param([Parameter(Mandatory)][scriptblock]$Rilevatore)
    try { [bool](& $Rilevatore) } catch { $false }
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
        @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' -and ("$($_.InterfaceDescription) $($_.Name)" -match $script:CCVpnRx) }).Count -gt 0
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
        $v = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -ErrorAction Stop
        [int]$v.fDenyTSConnections -eq 0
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
    foreach ($q in @(Read-CCJson -Percorso $Percorso)) {
        $sugg = $null
        $rileva = [string]$q.rileva
        if ($rileva -and $mappa.ContainsKey($rileva)) { $sugg = [bool]$auto.($mappa[$rileva]) }
        [pscustomobject][ordered]@{
            id = [string]$q.id; testo = [string]$q.testo; aiuto = [string]$q.aiuto; tipo = [string]$q.tipo
            etichetta_se_si = $q.etichetta_se_si; opzioni = @($q.opzioni); rileva = $q.rileva
            suggerimento = $sugg
        }
    }
}
