# Modulo Rete: diagnosi del percorso di rete, monitoraggio, esecutori 'rete' e 'rete-reset', azioni generate.
# Derivato da vm-netcheck-win.ps1 1.0.0 (copiato e rifattorizzato: niente Write-Host, niente stato condiviso:
# lo stato passa nell'oggetto contesto $Ctx creato da New-CCNetContext).

$script:CCNetVpnRx = 'TAP-|TUN|WireGuard|Wintun|Fortinet|FortiClient|AnyConnect|Cisco|Juniper|Pulse|Ivanti|GlobalProtect|PANGP|OpenVPN|NordLynx|Nord|ProtonVPN|ExpressVPN|Surfshark|Hamachi|ZeroTier|Tailscale|SonicWall|NetExtender|Check Point|Zscaler|WARP|Cloudflare|Hotspot Shield|Windscribe|PPP|WAN Miniport|SSTP|L2TP|IKEv2|Hyper-V Virtual Ethernet|VirtualBox|VMware|Npcap|Loopback'
$script:CCNetSospettaRx = '(?i)(powershell[^|]*(-enc|-e\s|hidden|bypass|downloadstring|iex|invoke-webrequest)|mshta|wscript|cscript|\.vbs\b|\.js\b|\.hta\b|rundll32[^|]*(http|javascript)|regsvr32[^|]*/i:|netsh[^|]*(proxy|winsock|interface)|route\s+(add|-p)|\\AppData\\Local\\Temp\\|\\Users\\Public\\|bitsadmin|certutil[^|]*-urlcache)'
$script:CCNetServiziRx = '(?i)proxy|vpn|tunnel|filter|redirect|inspect|netfilter|windivert|wfp|ndis|adguard|webcompanion|safe ?search|browser ?protect|shield|surf'
$script:CCNetChiaveProxy = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$script:CCNetChiaveTcpip = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters'
$script:CCNetSitiPredefiniti = @('www.google.com', 'www.microsoft.com', 'it.wikipedia.org', 'www.amazon.it')

# ---------------------------------------------------------------- contesto e risultati ----------------------------

# File hosts e chiave Tcpip configurati: quelli di Windows, oppure quelli di prova indicati da VMCC_HOSTS e
# VMCC_TCPIP (stessa idea di VMCC_DATA). Il ripristino accetta solo questi.
function Get-CCNetHostsPredefinito {
    if ($env:VMCC_HOSTS) { return [string]$env:VMCC_HOSTS }
    $win = $env:SystemRoot
    if (-not $win) { $win = 'C:\Windows' }
    Join-Path $win 'System32\drivers\etc\hosts'
}

function Get-CCNetTcpipPredefinita {
    if ($env:VMCC_TCPIP) { return [string]$env:VMCC_TCPIP }
    $script:CCNetChiaveTcpip
}

function Test-CCNetStessoPercorso {
    param([AllowEmptyString()][string]$Uno, [AllowEmptyString()][string]$Due)
    if (-not $Uno -or -not $Due) { return $false }
    try {
        $a = [System.IO.Path]::GetFullPath($Uno).TrimEnd('\')
        $b = [System.IO.Path]::GetFullPath($Due).TrimEnd('\')
    }
    catch { return $false }
    [bool]($a -ieq $b)
}

# Difesa al ripristino: lo stato salvato nella sessione non decide dove si scrive.
function Assert-CCNetRipristinoAmmesso {
    param($Azione, $Stato)
    $op = [string](Get-CCNetParametro $Azione 'operazione')
    switch ($op) {
        'flush-dns' { return }
        'flush-arp' { return }
        'proxy-utente-off' {
            $k = [string](Get-CCNetParametro $Azione 'chiave' $script:CCNetChiaveProxy)
            if ($k -ine $script:CCNetChiaveProxy) { throw (Get-CCTesto -Chiave 'rete.ripristino.chiaveProxyNonAmmessa' -Valori @{ chiave = $k }) }
        }
        'hosts-pulisci' {
            $ammesso = Get-CCNetHostsPredefinito
            $p = [string](Get-CCNetParametro $Azione 'percorso')
            if (-not (Test-CCNetStessoPercorso $p $ammesso)) { throw (Get-CCTesto -Chiave 'rete.ripristino.hostsNonAmmesso' -Valori @{ percorso = $p }) }
            if ($null -ne $Stato -and -not (Test-CCNetStessoPercorso ([string]$Stato.percorso) $ammesso)) { throw (Get-CCTesto -Chiave 'rete.ripristino.hostsNonAmmesso' -Valori @{ percorso = [string]$Stato.percorso }) }
        }
        'hosts-percorso' {
            $ammessa = Get-CCNetTcpipPredefinita
            $k = [string](Get-CCNetParametro $Azione 'chiave' $script:CCNetChiaveTcpip)
            if ($k -ine $ammessa) { throw (Get-CCTesto -Chiave 'rete.ripristino.chiaveTcpipNonAmmessa' -Valori @{ chiave = $k }) }
            if ($null -ne $Stato -and [string]$Stato.chiave -ine $ammessa) { throw (Get-CCTesto -Chiave 'rete.ripristino.chiaveTcpipNonAmmessa' -Valori @{ chiave = [string]$Stato.chiave }) }
        }
        'dns-dhcp' {
            $rx = '^(globale|\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\})$'
            $guid = @(@(Get-CCNetParametro $Azione 'interfacce' @()) | ForEach-Object { [string]$_ })
            if ($null -ne $Stato) { $guid += @(@($Stato.interfacce) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_.guid }) }
            foreach ($g in $guid) { if ($g -notmatch $rx) { throw (Get-CCTesto -Chiave 'rete.ripristino.interfacciaNonValida' -Valori @{ interfaccia = $g }) } }
        }
        'reset-ip' {
            if ($null -ne $Stato -and $null -ne (Get-CCNetProprieta $Stato 'ip')) { Assert-CCNetFotografiaAmmessa -Fotografia (Get-CCNetProprieta $Stato 'ip') }
        }
        'reset-winsock' {
            if ($null -ne $Stato -and $null -ne (Get-CCNetProprieta $Stato 'ip')) { Assert-CCNetFotografiaAmmessa -Fotografia (Get-CCNetProprieta $Stato 'ip') }
        }
        'reset-winhttp' {
            $w = $null
            if ($null -ne $Stato) { $w = Get-CCNetProprieta $Stato 'winhttp' }
            if ($null -ne $w) {
                foreach ($nome in 'server', 'bypass') {
                    $v = [string](Get-CCNetProprieta $w $nome)
                    if ($v.Length -gt 1024 -or $v -match '["\x00-\x1f\x7f]') { throw (Get-CCTesto -Chiave 'rete.ripristino.proxyWinHttpNonValido' -Valori @{ nome = $nome }) }
                }
            }
        }
        default { throw (Get-CCTesto -Chiave 'rete.ripristino.operazioneNonAmmessa' -Valori @{ operazione = $op }) }
    }
}

function New-CCNetContext {
    [CmdletBinding()]
    param(
        [string[]]$Siti,
        [string]$HostsPath,
        [string]$TcpipKey,
        [switch]$Completa,
        [switch]$SoloFix,
        [string[]]$Traccia = @()
    )
    if (-not $Siti -or @($Siti).Count -eq 0) { $Siti = $script:CCNetSitiPredefiniti }
    $Siti = @($Siti | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if (-not $HostsPath) { $HostsPath = Get-CCNetHostsPredefinito }
    if (-not $TcpipKey) { $TcpipKey = Get-CCNetTcpipPredefinita }
    $dominio = $false
    $dominioNome = ''
    $avvio = $null
    if (-not $SoloFix) {
        try {
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
            $dominio = [bool]$cs.PartOfDomain
            $dominioNome = [string]$cs.Domain
        }
        catch { $dominio = $false }
        try { $avvio = (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime } catch { $avvio = $null }
    }
    @{
        Siti        = $Siti
        HostsPath   = $HostsPath
        TcpipKey    = $TcpipKey
        Completa    = [bool]$Completa
        SoloFix     = [bool]$SoloFix
        Traccia     = @($Traccia)
        Risultati   = (New-Object System.Collections.ArrayList)
        Dati        = [ordered]@{}
        Fix         = @{ Proxy = $false; ProxyMotivo = ''; WinHttp = $false; DbPath = $false; HostsRighe = @(); DnsIf = @(); Winsock = $false }
        Gateways    = (New-Object System.Collections.ArrayList)
        Dominio     = $dominio
        DominioNome = $dominioNome
        Avvio       = $avvio
        Icmp        = $false
    }
}

function Add-CCNetRisultato {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Ctx,
        [Parameter(Mandatory)][string]$Cat,
        [Parameter(Mandatory)][string]$Tit,
        [Parameter(Mandatory)][string]$Stato,
        [string]$Msg = '',
        [string]$Det = '',
        [string]$Act = ''
    )
    if ([string]::IsNullOrEmpty($Msg)) { $Msg = '-' }
    $null = $Ctx.Risultati.Add((New-CCResult -Categoria $Cat -Titolo $Tit -Stato $Stato -Messaggio $Msg -Dettagli $Det -Azione $Act))
}

function Invoke-CCNetSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Ctx,
        [Parameter(Mandatory)][string]$Nome,
        [Parameter(Mandatory)][string]$Funzione
    )
    try { $null = & $Funzione -Ctx $Ctx }
    catch { Add-CCNetRisultato -Ctx $Ctx -Cat $Nome -Tit (Get-CCTesto -Chiave 'rete.controlloNonCompletato.titolo') -Stato 'NA' -Msg ([string]$_.Exception.Message) }
}

# ---------------------------------------------------------------- utilita' ----------------------------------------

function Get-CCNetValoreReg {
    param([string]$Percorso, [string]$Nome)
    try { (Get-ItemProperty -LiteralPath $Percorso -Name $Nome -ErrorAction Stop).$Nome } catch { $null }
}

function Test-CCNetIpPrivato {
    param([string]$Ip)
    $addr = $null
    if (-not [System.Net.IPAddress]::TryParse($Ip, [ref]$addr)) { return $false }
    $b = $addr.GetAddressBytes()
    if ($addr.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
        if ($addr.IsIPv6LinkLocal -or $addr.IsIPv6SiteLocal -or $Ip -eq '::1' -or $Ip -eq '::') { return $true }
        return (($b[0] -band 0xFE) -eq 0xFC)
    }
    return ($b[0] -eq 10 -or $b[0] -eq 127 -or $b[0] -eq 0 -or
        ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or
        ($b[0] -eq 192 -and $b[1] -eq 168) -or
        ($b[0] -eq 169 -and $b[1] -eq 254) -or
        ($b[0] -eq 100 -and $b[1] -ge 64 -and $b[1] -le 127))
}

function Test-CCNetLoopback {
    param([string]$Ip)
    return ($Ip -match '^(127\.|0\.0\.0\.0$|::1$|::$)')
}

function Resolve-CCNetV4 {
    param([string]$Nome, [int]$TimeoutMs = 5000)
    $addr = $null
    if ([System.Net.IPAddress]::TryParse($Nome, [ref]$addr)) { return $addr }
    try {
        $task = [System.Net.Dns]::GetHostAddressesAsync($Nome)
        if (-not $task.Wait($TimeoutMs)) { return $null }
        return ($task.Result | Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | Select-Object -First 1)
    }
    catch { return $null }
}

function Invoke-CCNetPing {
    param([string]$Destinazione, [int]$Conteggio = 4, [int]$Timeout = 1000, [int]$Dimensione = 32, [switch]$NonFrammentare)
    $ping = New-Object System.Net.NetworkInformation.Ping
    $opt = New-Object System.Net.NetworkInformation.PingOptions(128, [bool]$NonFrammentare)
    $buf = New-Object byte[] $Dimensione
    $riusciti = 0
    $tempi = @()
    $ultimo = ''
    for ($i = 0; $i -lt $Conteggio; $i++) {
        try {
            $esito = $ping.Send($Destinazione, $Timeout, $buf, $opt)
            $ultimo = [string]$esito.Status
            if ($esito.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { $riusciti++; $tempi += [int]$esito.RoundtripTime }
        }
        catch { $ultimo = 'Errore' }
    }
    $ping.Dispose()
    $media = -1
    $massimo = -1
    if ($tempi.Count) { $media = [int][math]::Round(($tempi | Measure-Object -Average).Average); $massimo = [int]($tempi | Measure-Object -Maximum).Maximum }
    [pscustomobject]@{ Inviati = $Conteggio; Ricevuti = $riusciti; Perdita = [int][math]::Round(100 * ($Conteggio - $riusciti) / $Conteggio); Media = $media; Max = $massimo; Stato = $ultimo }
}

# Prova completa di un sito: DNS, connessione TCP, TLS (con emittente), risposta HTTP. Connessione diretta.
# Classifica il testo di SslPolicyErrors: 'None' o vuoto = OK; qualsiasi altro errore (nome diverso, catena non valida) = CRIT.
function Get-CCNetCertStato {
    param([AllowEmptyString()][string]$Errori)
    if ([string]::IsNullOrWhiteSpace($Errori) -or $Errori.Trim() -eq 'None') { return 'OK' }
    'CRIT'
}

function Test-CCNetSito {
    param([string]$Sito, [int]$Porta = 443, [int]$Timeout = 6000)
    $o = [ordered]@{ sito = $Sito; ip = ''; dns_ms = -1; tcp_ms = -1; tls_ms = -1; http_ms = -1; http = ''; emittente = ''; cert_errori = ''; errore = '' }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $addr = Resolve-CCNetV4 $Sito $Timeout
    if (-not $addr) {
        try { $task = [System.Net.Dns]::GetHostAddressesAsync($Sito); if ($task.Wait($Timeout)) { $addr = $task.Result | Select-Object -First 1 } } catch { $addr = $null }
    }
    $o.dns_ms = [int]$sw.ElapsedMilliseconds
    if (-not $addr) { $o.errore = Get-CCTesto -Chiave 'rete.sito.nomeNonRisolto'; return [pscustomobject]$o }
    $o.ip = $addr.ToString()
    $tcp = New-Object System.Net.Sockets.TcpClient($addr.AddressFamily)
    try {
        $sw.Restart()
        $conn = $tcp.ConnectAsync($addr, $Porta)
        $fatto = $false
        try { $fatto = $conn.Wait($Timeout) } catch { $fatto = $false }
        if (-not $fatto -or -not $tcp.Connected) { $o.errore = Get-CCTesto -Chiave 'rete.sito.tcpNonRiuscita'; return [pscustomobject]$o }
        $o.tcp_ms = [int]$sw.ElapsedMilliseconds
        $tcp.ReceiveTimeout = $Timeout
        $tcp.SendTimeout = $Timeout
        # Gli errori del certificato finiscono in un contenitore locale (niente $script:, niente closure): la stretta di mano e' sincrona.
        $esitoCert = @{ errori = '' }
        $cb = [System.Net.Security.RemoteCertificateValidationCallback] { param($mittente, $certificato, $catenaCert, $erroriCert) $esitoCert.errori = [string]$erroriCert; $true }
        $ssl = New-Object System.Net.Security.SslStream($tcp.GetStream(), $false, $cb)
        try {
            $sw.Restart()
            $ssl.AuthenticateAsClient($Sito, $null, [System.Security.Authentication.SslProtocols]::Tls12, $false)
            $o.tls_ms = [int]$sw.ElapsedMilliseconds
            if ($ssl.RemoteCertificate) {
                $o.emittente = $ssl.RemoteCertificate.Issuer
                if ($esitoCert.errori -and $esitoCert.errori -ne 'None') { $o.cert_errori = $esitoCert.errori }
            }
            $sw.Restart()
            $req = [Text.Encoding]::ASCII.GetBytes("HEAD / HTTP/1.1`r`nHost: $Sito`r`nUser-Agent: vm-clearcheck/0.1`r`nAccept: */*`r`nConnection: close`r`n`r`n")
            $ssl.Write($req, 0, $req.Length)
            $ssl.Flush()
            $lettore = New-Object System.IO.StreamReader($ssl)
            $riga = $lettore.ReadLine()
            $o.http_ms = [int]$sw.ElapsedMilliseconds
            $o.http = [string]$riga
        }
        catch {
            if ($o.tls_ms -lt 0) { $o.errore = Get-CCTesto -Chiave 'rete.sito.tlsNonRiuscito' -Valori @{ errore = [string]$_.Exception.GetBaseException().Message } }
            else { $o.errore = Get-CCTesto -Chiave 'rete.sito.httpAssente' -Valori @{ errore = [string]$_.Exception.GetBaseException().Message } }
        }
        finally { $ssl.Dispose() }
    }
    finally { $tcp.Close() }
    return [pscustomobject]$o
}

# Traceroute veloce (tutti i TTL in parallelo) + perdita e latenza per ogni salto (pinga ogni router, come pathping).
function Invoke-CCNetTraccia {
    param([string]$Destinazione, [int]$MaxSalti = 30, [int]$Prove = 6)
    $dst = Resolve-CCNetV4 $Destinazione
    if (-not $dst) { return $null }
    $ipSalto = @{}
    for ($giro = 0; $giro -lt 2; $giro++) {
        $pings = @()
        $compiti = @()
        for ($ttl = 1; $ttl -le $MaxSalti; $ttl++) {
            $png = New-Object System.Net.NetworkInformation.Ping
            $pings += $png
            $compiti += $png.SendPingAsync($dst, 2000, (New-Object byte[] 32), (New-Object System.Net.NetworkInformation.PingOptions($ttl, $true)))
        }
        try { [void][System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]$compiti, 4000) } catch { Write-Verbose 'attesa ping interrotta' }
        for ($ttl = 1; $ttl -le $MaxSalti; $ttl++) {
            $comp = $compiti[$ttl - 1]
            if ($comp.Status -ne 'RanToCompletion') { continue }
            $rep = $comp.Result
            if (($rep.Status -eq 'TtlExpired' -or $rep.Status -eq 'Success') -and $rep.Address -and -not $ipSalto.ContainsKey($ttl)) {
                $ipSalto[$ttl] = [pscustomobject]@{ ip = $rep.Address.ToString(); arrivo = ($rep.Status -eq 'Success') }
            }
        }
        $pings | ForEach-Object { $_.Dispose() }
    }
    $ultimo = $MaxSalti
    foreach ($k in ($ipSalto.Keys | Sort-Object)) { if ($ipSalto[$k].arrivo) { $ultimo = $k; break } }
    $raggiunta = $ipSalto.ContainsKey($ultimo) -and $ipSalto[$ultimo].arrivo
    if (-not $raggiunta) { $ultimo = (@($ipSalto.Keys) + 0 | Measure-Object -Maximum).Maximum; if ($ultimo -lt 1) { $ultimo = 1 } }

    $ips = @()
    for ($i = 1; $i -le $ultimo; $i++) { if ($ipSalto.ContainsKey($i)) { $ips += $ipSalto[$i].ip } }
    $ips = @($ips | Select-Object -Unique)
    $stat = @{}
    foreach ($indirizzo in $ips) { $stat[$indirizzo] = New-Object System.Collections.Generic.List[int] }
    for ($n = 0; $n -lt $Prove; $n++) {
        $pings = @()
        $compiti = @()
        foreach ($indirizzo in $ips) { $png = New-Object System.Net.NetworkInformation.Ping; $pings += $png; $compiti += $png.SendPingAsync($indirizzo, 1000) }
        if ($compiti.Count) { try { [void][System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]$compiti, 2500) } catch { Write-Verbose 'attesa ping interrotta' } }
        for ($j = 0; $j -lt $ips.Count; $j++) {
            $comp = $compiti[$j]
            if ($comp.Status -eq 'RanToCompletion' -and $comp.Result.Status -eq 'Success') { $stat[$ips[$j]].Add([int]$comp.Result.RoundtripTime) } else { $stat[$ips[$j]].Add(-1) }
        }
        $pings | ForEach-Object { $_.Dispose() }
    }
    $nomi = @{}
    $risolti = @{}
    foreach ($indirizzo in $ips) { try { $risolti[$indirizzo] = [System.Net.Dns]::GetHostEntryAsync($indirizzo) } catch { Write-Verbose "rDNS $indirizzo" } }
    if ($risolti.Count) { try { [void][System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]@($risolti.Values), 2500) } catch { Write-Verbose 'rDNS parziale' } }
    foreach ($indirizzo in @($risolti.Keys)) { if ($risolti[$indirizzo].Status -eq 'RanToCompletion' -and $risolti[$indirizzo].Result.HostName -ne $indirizzo) { $nomi[$indirizzo] = $risolti[$indirizzo].Result.HostName } }

    $salti = @()
    for ($i = 1; $i -le $ultimo; $i++) {
        if (-not $ipSalto.ContainsKey($i)) { $salti += [pscustomobject]@{ salto = $i; ip = '*'; nome = ''; perdita = -1; media = -1; privato = $false }; continue }
        $indirizzo = $ipSalto[$i].ip
        $valori = @($stat[$indirizzo])
        $buoni = @($valori | Where-Object { $_ -ge 0 })
        $media = -1
        if ($buoni.Count) { $media = [int][math]::Round(($buoni | Measure-Object -Average).Average) }
        $salti += [pscustomobject]@{ salto = $i; ip = $indirizzo; nome = [string]$nomi[$indirizzo]; perdita = [int][math]::Round(100 * ($valori.Count - $buoni.Count) / [math]::Max(1, $valori.Count)); media = $media; privato = (Test-CCNetIpPrivato $indirizzo) }
    }
    [pscustomobject]@{ destinazione = $Destinazione; ip = $dst.ToString(); raggiunta = $raggiunta; salti = $salti }
}

function Get-CCNetProxyRiassunto {
    $k = $script:CCNetChiaveProxy
    $abilitato = Get-CCNetValoreReg $k 'ProxyEnable'
    $server = Get-CCNetValoreReg $k 'ProxyServer'
    $pac = Get-CCNetValoreReg $k 'AutoConfigURL'
    $testo = Get-CCTesto -Chiave 'rete.proxy.diretto'
    if ($abilitato -eq 1 -and $server) { $testo = Get-CCTesto -Chiave 'rete.proxy.conServer' -Valori @{ server = [string]$server } }
    if ($pac) { $testo = Get-CCTesto -Chiave 'rete.proxy.conPac' -Valori @{ testo = $testo; pac = [string]$pac } }
    $testo
}

function Get-CCNetWinHttpProxy {
    foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\Connections', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Internet Settings\Connections') {
        $b = Get-CCNetValoreReg $k 'WinHttpSettings'
        if ($b -and $b.Length -ge 16) {
            $len = [BitConverter]::ToInt32($b, 12)
            if ($len -gt 0 -and (16 + $len) -le $b.Length) { return [Text.Encoding]::ASCII.GetString($b, 16, $len) }
        }
    }
    return ''
}

function Get-CCNetRotteDefault {
    $rotte = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Where-Object { $_.NextHop -and $_.NextHop -ne '0.0.0.0' })
    if (-not $rotte.Count) { $rotte = @(Get-NetRoute -ErrorAction SilentlyContinue | Where-Object { $_.DestinationPrefix -eq '0.0.0.0/0' -and $_.NextHop -ne '0.0.0.0' }) }
    if (-not $rotte.Count) {
        # Ripiego WMI: su alcune macchine Get-NetRoute non restituisce nulla.
        $rotte = @(Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True' -ErrorAction SilentlyContinue | Where-Object { $_.DefaultIPGateway } | ForEach-Object {
                $indice = $_.InterfaceIndex
                $alias = (Get-NetAdapter -InterfaceIndex $indice -ErrorAction SilentlyContinue).Name
                foreach ($gw in $_.DefaultIPGateway) { if ($gw -match '^\d+\.') { [pscustomobject]@{ NextHop = $gw; InterfaceAlias = $alias; InterfaceIndex = $indice; RouteMetric = 0 } } } })
    }
    @($rotte | Sort-Object NextHop, InterfaceIndex -Unique | Sort-Object RouteMetric)
}

# ---------------------------------------------------------------- sezioni di diagnosi -----------------------------

function Test-CCNetSistema {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.sistema'
    if (Test-CCAdmin) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.sistema.permessi.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.sistema.permessi.admin') }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.sistema.permessi.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.sistema.permessi.nonAdmin') -Act (Get-CCTesto -Chiave 'rete.sistema.permessi.nonAdminAzione') }
    if ($Ctx.Avvio) {
        $su = (Get-Date) - $Ctx.Avvio
        $Ctx.Dati.avvio = $Ctx.Avvio.ToString('yyyy-MM-dd HH:mm:ss')
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.sistema.ultimoAvvio.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.sistema.ultimoAvvio.messaggio' -Valori @{ data = $Ctx.Avvio.ToString('dd/MM/yyyy HH:mm'); giorni = $su.Days; ore = $su.Hours; minuti = $su.Minutes })
    }
    $fs = Get-CCNetValoreReg 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled'
    if ($fs -eq 1) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.sistema.avvioRapido.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.sistema.avvioRapido.messaggio') -Act (Get-CCTesto -Chiave 'rete.sistema.avvioRapido.azione') }
    if ($Ctx.Dominio) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.sistema.dominio.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.sistema.dominio.messaggio' -Valori @{ dominio = [string]$Ctx.DominioNome }) }
}

function Test-CCNetAdattatori {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.adattatori'
    # Niente Get-NetIPConfiguration: su alcune macchine (schede multiple o
    # virtuali, es. runner windows-2025) la sua proprieta' NetAdapter arriva
    # come array e la costruzione dell'oggetto lancia "Exception setting
    # NetAdapter", facendo fallire l'intera sezione. Si usano i cmdlet
    # granulari incrociati per InterfaceIndex: Get-NetAdapter,
    # Get-NetIPAddress, Get-NetRoute, Get-DnsClientServerAddress.
    $attive = @{}
    foreach ($a in @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })) { $attive[[int]$a.InterfaceIndex] = $a }
    if (-not $attive.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.adattatori.schede.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.adattatori.schede.assenti') -Act (Get-CCTesto -Chiave 'rete.adattatori.schede.assentiAzione'); return }
    $indirizzi = @{}
    foreach ($i in @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue)) {
        $k = [int]$i.InterfaceIndex
        if (-not $indirizzi.ContainsKey($k)) { $indirizzi[$k] = [System.Collections.ArrayList]@() }
        $null = $indirizzi[$k].Add("$($i.IPAddress)/$($i.PrefixLength)")
    }
    $gateway = @{}
    foreach ($r in @(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)) {
        $k = [int]$r.InterfaceIndex
        if (-not $gateway.ContainsKey($k)) { $gateway[$k] = [System.Collections.ArrayList]@() }
        if ($r.NextHop -and $r.NextHop -ne '0.0.0.0') { $null = $gateway[$k].Add([string]$r.NextHop) }
    }
    $dnsPerScheda = @{}
    foreach ($d in @(Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue)) {
        $k = [int]$d.InterfaceIndex
        if (-not $dnsPerScheda.ContainsKey($k)) { $dnsPerScheda[$k] = [System.Collections.ArrayList]@() }
        foreach ($srv in @($d.ServerAddresses)) { if ($srv) { $null = $dnsPerScheda[$k].Add([string]$srv) } }
    }
    foreach ($k in @($attive.Keys | Sort-Object)) {
        $ad = $attive[$k]
        $alias = [string]$ad.Name
        $ip4 = if ($indirizzi.ContainsKey($k)) { (@($indirizzi[$k]) -join ', ') } else { '' }
        $gw = if ($gateway.ContainsKey($k)) { (@($gateway[$k] | Select-Object -Unique) -join ', ') } else { '' }
        $dns = if ($dnsPerScheda.ContainsKey($k)) { (@($dnsPerScheda[$k] | Select-Object -Unique) -join ', ') } else { '' }
        $det = Get-CCTesto -Chiave 'rete.adattatori.dettagli' -Valori @{ descrizione = [string]$ad.InterfaceDescription; ipv4 = $ip4; gateway = $gw; dns = $dns; velocita = [string]$ad.LinkSpeed; mac = [string]$ad.MacAddress }
        $isVpn = ($ad.InterfaceDescription -match $script:CCNetVpnRx -or $alias -match $script:CCNetVpnRx)
        $stato = 'OK'
        $msg = "$ip4"
        $act = ''
        if ($ip4 -match '169\.254\.') { $stato = 'CRIT'; $msg = Get-CCTesto -Chiave 'rete.adattatori.apipa' -Valori @{ ipv4 = $ip4 }; $act = Get-CCTesto -Chiave 'rete.adattatori.apipaAzione' }
        elseif (-not $ip4) { $stato = 'INFO'; $msg = Get-CCTesto -Chiave 'rete.adattatori.senzaIpv4' }
        if ($isVpn) { $msg = Get-CCTesto -Chiave 'rete.adattatori.vpnAttiva' -Valori @{ messaggio = $msg }; if ($stato -eq 'OK') { $stato = 'INFO' } }
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit $alias -Stato $stato -Msg $msg -Det $det -Act $act
        if ($gateway.ContainsKey($k)) {
            foreach ($g in @($gateway[$k] | Select-Object -Unique)) { $null = $Ctx.Gateways.Add([pscustomobject]@{ ip = $g; ifindex = $k; alias = $alias; vpn = $isVpn }) }
        }
    }
    $rotte = @(Get-CCNetRotteDefault)
    if ($rotte.Count -gt 1) {
        $det = ($rotte | ForEach-Object { Get-CCTesto -Chiave 'rete.adattatori.rottaDettaglio' -Valori @{ gateway = [string]$_.NextHop; scheda = [string]$_.InterfaceAlias; metrica = [string]$_.RouteMetric } }) -join "`n"
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.adattatori.uscite.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.adattatori.uscite.molte' -Valori @{ n = $rotte.Count }) -Det $det -Act (Get-CCTesto -Chiave 'rete.adattatori.uscite.molteAzione')
    }
    elseif ($rotte.Count -eq 1) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.adattatori.uscita.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.adattatori.uscita.via' -Valori @{ gateway = [string]$rotte[0].NextHop; scheda = [string]$rotte[0].InterfaceAlias }) }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.adattatori.uscita.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.adattatori.uscita.assente') -Act (Get-CCTesto -Chiave 'rete.adattatori.uscita.assenteAzione') }
    $divise = @(Get-NetRoute -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.DestinationPrefix -in '0.0.0.0/1', '128.0.0.0/1' })
    if ($divise.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.adattatori.routeVpn.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.adattatori.routeVpn.messaggio' -Valori @{ scheda = [string]$divise[0].InterfaceAlias }) -Det (($divise | ForEach-Object { "$($_.DestinationPrefix) -> $($_.NextHop) $($_.InterfaceAlias)" }) -join "`n") }

    # gateway: MAC e possibili duplicati (ARP spoofing)
    $gw0 = @($Ctx.Gateways | Where-Object { -not $_.vpn })[0]
    if ($gw0) {
        $null = Invoke-CCNetPing $gw0.ip 1 500
        $vicino = Get-NetNeighbor -IPAddress $gw0.ip -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($vicino -and $vicino.LinkLayerAddress -and $vicino.LinkLayerAddress -notmatch '^(00-){5}00$') {
            $dup = @(Get-NetNeighbor -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.LinkLayerAddress -eq $vicino.LinkLayerAddress -and $_.IPAddress -ne $gw0.ip -and $_.InterfaceIndex -eq $vicino.InterfaceIndex })
            if ($dup.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.adattatori.macGateway.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.adattatori.macGateway.duplicato' -Valori @{ mac = [string]$vicino.LinkLayerAddress }) -Det (($dup | ForEach-Object { $_.IPAddress }) -join ', ') -Act (Get-CCTesto -Chiave 'rete.adattatori.macGateway.duplicatoAzione') }
            else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.adattatori.macGateway.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.adattatori.macGateway.ok' -Valori @{ gateway = [string]$gw0.ip; mac = [string]$vicino.LinkLayerAddress }) }
        }
    }
    # risparmio energetico sulle schede: classico "dopo qualche minuto non va"
    $pm = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' } | ForEach-Object { Get-NetAdapterPowerManagement -Name $_.Name -ErrorAction SilentlyContinue } | Where-Object { $_ -and [string]$_.AllowComputerToTurnOffDevice -eq 'Enabled' })
    if ($pm.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.adattatori.risparmio.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.adattatori.risparmio.messaggio' -Valori @{ schede = (($pm | ForEach-Object { $_.Name }) -join ', ') }) -Act (Get-CCTesto -Chiave 'rete.adattatori.risparmio.azione') }
    try {
        $lease = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True AND DHCPEnabled=True' -ErrorAction Stop | Where-Object { $_.DHCPLeaseExpires -and $_.DHCPLeaseObtained }
        foreach ($voce in $lease) {
            $durata = ($voce.DHCPLeaseExpires - $voce.DHCPLeaseObtained).TotalMinutes
            if ($durata -gt 0 -and $durata -lt 60) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.adattatori.lease.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.adattatori.lease.messaggio' -Valori @{ scheda = [string]$voce.Description; minuti = [int]$durata }) -Act (Get-CCTesto -Chiave 'rete.adattatori.lease.azione') }
        }
    }
    catch { Write-Verbose 'lease non disponibili' }
}

function Test-CCNetProxy {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.proxy'
    $k = $script:CCNetChiaveProxy
    $abilitato = Get-CCNetValoreReg $k 'ProxyEnable'
    $server = Get-CCNetValoreReg $k 'ProxyServer'
    $eccezioni = Get-CCNetValoreReg $k 'ProxyOverride'
    $pac = Get-CCNetValoreReg $k 'AutoConfigURL'
    $conn = Get-CCNetValoreReg "$k\Connections" 'DefaultConnectionSettings'
    $autodetect = ($conn -and $conn.Length -gt 8 -and ($conn[8] -band 8))
    $Ctx.Fix.Proxy = $false
    if ($abilitato -eq 1 -and $server) {
        if ($server -match '(^|=)(127\.|localhost|\[?::1)') {
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.utente.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.proxy.utente.locale' -Valori @{ server = [string]$server }) -Det (Get-CCTesto -Chiave 'rete.proxy.eccezioni' -Valori @{ eccezioni = [string]$eccezioni }) -Act (Get-CCTesto -Chiave 'rete.proxy.utente.localeAzione')
            $Ctx.Fix.Proxy = $true
            $Ctx.Fix.ProxyMotivo = Get-CCTesto -Chiave 'rete.fix.proxyLocale' -Valori @{ server = [string]$server }
        }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.utente.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.proxy.utente.attivo' -Valori @{ server = [string]$server }) -Det (Get-CCTesto -Chiave 'rete.proxy.eccezioni' -Valori @{ eccezioni = [string]$eccezioni }) -Act (Get-CCTesto -Chiave 'rete.proxy.utente.attivoAzione') }
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.utente.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.proxy.utente.nessuno') }
    if ($pac) {
        $pacTxt = ''
        try {
            if ($pac -match '^https?://') { $pacTxt = (Invoke-WebRequest -Uri $pac -UseBasicParsing -TimeoutSec 4 -ErrorAction Stop).Content }
            elseif ($pac -match '^file://') { $pacTxt = Get-Content -LiteralPath (([uri]$pac).LocalPath) -Raw -ErrorAction Stop }
        }
        catch { $pacTxt = Get-CCTesto -Chiave 'rete.proxy.pacNonScaricabile' -Valori @{ errore = [string]$_.Exception.Message } }
        $sospetto = ($pac -match '^file://' -or $pac -match '(127\.|localhost)' -or $pacTxt -match 'PROXY\s+(127\.|localhost)')
        if ($sospetto) { $Ctx.Fix.Proxy = $true; $Ctx.Fix.ProxyMotivo = Get-CCTesto -Chiave 'rete.fix.pacSospetto' -Valori @{ pac = [string]$pac } }
        $stato = 'WARN'
        if ($sospetto) { $stato = 'CRIT' }
        $anteprima = (($pacTxt -split "`n") | Select-Object -First 15) -join "`n"
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.pac.titolo') -Stato $stato -Msg (Get-CCTesto -Chiave 'rete.proxy.pac.messaggio' -Valori @{ pac = [string]$pac }) -Det $anteprima -Act (Get-CCTesto -Chiave 'rete.proxy.pac.azione')
    }
    if ($autodetect -and -not $Ctx.SoloFix) {
        $wpad = Resolve-CCNetV4 'wpad' 2000
        if ($wpad) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.wpad.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.proxy.wpad.risponde' -Valori @{ ip = [string]$wpad }) -Act (Get-CCTesto -Chiave 'rete.proxy.wpad.rispondeAzione') }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.wpad.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.proxy.wpad.nessuno') }
    }
    if ($Ctx.SoloFix) { return }
    foreach ($chiave in 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\Internet Settings', 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\Internet Settings') {
        if (Test-Path -LiteralPath $chiave) {
            $voce = Get-ItemProperty -LiteralPath $chiave -ErrorAction SilentlyContinue
            $valori = ($voce.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' } | ForEach-Object { "$($_.Name) = $($_.Value)" }) -join "`n"
            if ($valori) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.criteri.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.proxy.criteri.messaggio' -Valori @{ chiave = $chiave }) -Det $valori }
        }
    }
    $wh = Get-CCNetWinHttpProxy
    $Ctx.Fix.WinHttp = $false
    if ($wh) {
        if ($wh -match '(127\.|localhost)') { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.winhttp.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.proxy.winhttp.locale' -Valori @{ proxy = $wh }) -Act (Get-CCTesto -Chiave 'rete.proxy.winhttp.localeAzione'); $Ctx.Fix.WinHttp = $true }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.winhttp.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.proxy.winhttp.impostato' -Valori @{ proxy = $wh }) -Act (Get-CCTesto -Chiave 'rete.proxy.winhttp.impostatoAzione') }
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.winhttp.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.proxy.winhttp.diretto') }
    $envp = @()
    foreach ($ambito in 'User', 'Machine') { foreach ($nome in 'HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY') { $val = [Environment]::GetEnvironmentVariable($nome, $ambito); if ($val) { $envp += "$ambito $nome=$val" } } }
    if ($envp.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.variabili.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.proxy.variabili.messaggio') -Det ($envp -join "`n") -Act (Get-CCTesto -Chiave 'rete.proxy.variabili.azione') }
    # criteri dei browser: proxy, DNS, estensioni imposte (tipico dei dirottatori)
    $bp = @()
    foreach ($browser in @(
            @{ n = 'Chrome'; k = 'SOFTWARE\Policies\Google\Chrome' }, @{ n = 'Edge'; k = 'SOFTWARE\Policies\Microsoft\Edge' },
            @{ n = 'Brave'; k = 'SOFTWARE\Policies\BraveSoftware\Brave' })) {
        foreach ($alveare in 'HKLM:', 'HKCU:') {
            $kk = "$alveare\$($browser.k)"
            if (-not (Test-Path -LiteralPath $kk)) { continue }
            $voce = Get-ItemProperty -LiteralPath $kk -ErrorAction SilentlyContinue
            foreach ($nome in 'ProxyMode', 'ProxyServer', 'ProxyPacUrl', 'ProxySettings', 'DnsOverHttpsMode', 'DnsOverHttpsTemplates', 'HomepageLocation', 'DefaultSearchProviderSearchURL', 'NewTabPageLocation') {
                if ($null -ne $voce.$nome) { $bp += "$($browser.n) $alveare $nome = $($voce.$nome)" }
            }
            $forza = "$kk\ExtensionInstallForcelist"
            if (Test-Path -LiteralPath $forza) {
                foreach ($prop in @((Get-ItemProperty -LiteralPath $forza).PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' })) { $bp += (Get-CCTesto -Chiave 'rete.proxy.estensioneImposta' -Valori @{ browser = $browser.n; alveare = $alveare; estensione = [string]$prop.Value }) }
            }
        }
    }
    $ffp = Join-Path $env:ProgramFiles 'Mozilla Firefox\distribution\policies.json'
    if (Test-Path -LiteralPath $ffp) { $bp += (Get-CCTesto -Chiave 'rete.proxy.firefoxPolicies' -Valori @{ percorso = $ffp }) }
    if ($bp.Count) {
        $stato = 'WARN'
        if ($Ctx.Dominio) { $stato = 'INFO' }
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.browser.titolo') -Stato $stato -Msg (Get-CCTesto -Chiave 'rete.proxy.browser.messaggio') -Det ($bp -join "`n") -Act (Get-CCTesto -Chiave 'rete.proxy.browser.azione')
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.proxy.browser.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.proxy.browser.nessuno') }
}

function Test-CCNetHosts {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.registro'
    $dbp = [string](Get-CCNetValoreReg $Ctx.TcpipKey 'DataBasePath')
    $Ctx.Fix.DbPath = $false
    if ($dbp -and ([Environment]::ExpandEnvironmentVariables($dbp).TrimEnd('\') -ne (Join-Path $env:SystemRoot 'System32\drivers\etc'))) {
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.hosts.percorso.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.hosts.percorso.nonStandard' -Valori @{ percorso = $dbp }) -Act (Get-CCTesto -Chiave 'rete.hosts.percorso.azione')
        $Ctx.Fix.DbPath = $true
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.hosts.percorso.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.hosts.percorso.standard') }

    $Ctx.Fix.HostsRighe = @()
    if (Test-Path -LiteralPath $Ctx.HostsPath) {
        $righe = @(Get-Content -LiteralPath $Ctx.HostsPath -ErrorAction SilentlyContinue)
        $voci = @()
        $crit = @()
        $warn = @()
        $info = @()
        $righeCrit = @()
        $grandi = 'google|gstatic|youtube|microsoft|windowsupdate|live\.com|office|outlook|bing|msn|facebook|instagram|whatsapp|amazon|apple|icloud|paypal|bank|banca|intesa|unicredit|poste|fineco|bper|bnl|mediolanum|ing\.|avast|avg|kaspersky|eset|norton|symantec|mcafee|bitdefender|malwarebytes|sophos|trendmicro|virustotal|wikipedia|cloudflare|akamai|github|adobe'
        foreach ($riga in $righe) {
            $t = ([string]$riga -replace '#.*$', '').Trim()
            if (-not $t) { continue }
            $campi = $t -split '\s+'
            if ($campi.Count -lt 2) { continue }
            $ip = $campi[0]
            foreach ($dominio in $campi[1..($campi.Count - 1)]) {
                if ($dominio -match '^(localhost|localhost\.localdomain|ip6-localhost|ip6-loopback)$') { continue }
                $voci += "$ip $dominio"
                if (Test-CCNetLoopback $ip) { if ($dominio -match $grandi) { $warn += (Get-CCTesto -Chiave 'rete.hosts.rigaBloccata' -Valori @{ ip = $ip; dominio = $dominio }) } }
                elseif (Test-CCNetIpPrivato $ip) { $info += "$ip $dominio" }
                elseif ($dominio -match $grandi) { $crit += (Get-CCTesto -Chiave 'rete.hosts.rigaDirottata' -Valori @{ ip = $ip; dominio = $dominio }); if ($righeCrit -notcontains [string]$riga) { $righeCrit += [string]$riga } }
                else { $warn += (Get-CCTesto -Chiave 'rete.hosts.rigaPubblica' -Valori @{ ip = $ip; dominio = $dominio }) }
            }
        }
        $Ctx.Fix.HostsRighe = @($righeCrit)
        if ($crit.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.hosts.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.hosts.dirottati' -Valori @{ n = $crit.Count }) -Det ($crit -join "`n") -Act (Get-CCTesto -Chiave 'rete.hosts.dirottatiAzione') }
        elseif ($warn.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.hosts.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.hosts.daVerificare' -Valori @{ voci = $voci.Count; n = $warn.Count }) -Det ($warn -join "`n") -Act (Get-CCTesto -Chiave 'rete.hosts.daVerificareAzione') }
        elseif ($voci.Count -gt 500) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.hosts.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.hosts.listaBlocco' -Valori @{ n = $voci.Count }) }
        elseif ($voci.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.hosts.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.hosts.vociLocali' -Valori @{ n = $voci.Count }) -Det ($info -join "`n") }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.hosts.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.hosts.pulito') }
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.hosts.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.hosts.assente') }
}

function Test-CCNetDnsStatici {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.registro'
    $noti = '^(1\.1\.1\.[13]|1\.0\.0\.[13]|8\.8\.8\.8|8\.8\.4\.4|9\.9\.9\.(9|10|11)|149\.112\.112\.(112|10|11)|208\.67\.22[02]\.(220|222|123)|94\.140\.1[45]\.(14|15|140|141)|76\.76\.(2|10)\.\d+|185\.228\.16[89]\.\d+|156\.154\.7[01]\.\d+|64\.6\.6[45]\.6|84\.200\.(69|70)\.80|8\.26\.56\.26|8\.20\.247\.20|45\.90\.(28|30)\.\d+|194\.242\.2\.\d+)$'
    $statici = @()
    $Ctx.Fix.DnsIf = @()
    foreach ($chiave in @(Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces' -ErrorAction SilentlyContinue)) {
        $ns = [string](Get-CCNetValoreReg $chiave.PSPath 'NameServer')
        if ($ns) { foreach ($srv in ($ns -split '[ ,]+' | Where-Object { $_ })) { $statici += [pscustomobject]@{ guid = $chiave.PSChildName; dns = $srv } } }
    }
    $gns = [string](Get-CCNetValoreReg $script:CCNetChiaveTcpip 'NameServer')
    if ($gns) { foreach ($srv in ($gns -split '[ ,]+' | Where-Object { $_ })) { $statici += [pscustomobject]@{ guid = 'globale'; dns = $srv } } }
    if ($statici.Count) {
        $ignoti = @($statici | Where-Object { -not (Test-CCNetIpPrivato $_.dns) -and $_.dns -notmatch $noti })
        $det = ($statici | ForEach-Object { "$($_.dns)  ($($_.guid))" }) -join "`n"
        if ($ignoti.Count) {
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dnsStatici.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.dnsStatici.sconosciuti' -Valori @{ server = (($ignoti | ForEach-Object { $_.dns } | Select-Object -Unique) -join ', ') }) -Det $det -Act (Get-CCTesto -Chiave 'rete.dnsStatici.sconosciutiAzione')
            $Ctx.Fix.DnsIf = @($ignoti | ForEach-Object { $_.guid } | Select-Object -Unique)
        }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dnsStatici.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.dnsStatici.noti') -Det $det }
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dnsStatici.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.dnsStatici.nessuno') }
}

# Lo stesso componente puo' essere registrato nei cataloghi 32 e 64 bit
# (es. Bonjour): a schermo e' una voce sola, non un doppione.
function Select-CCNetWinsockUnici {
    param([AllowEmptyCollection()][string[]]$Voci = @())
    $visti = @{}
    foreach ($voce in @($Voci)) {
        $testo = ([string]$voce) -replace '^(LSP|NSP):\s*', ''
        $parti = $testo -split '\s{2,}', 2
        $nomeFile = [IO.Path]::GetFileName(([string]$parti[0]).Trim()).ToLowerInvariant()
        $nome = if ($parti.Count -gt 1) { ([string]$parti[1]).Trim().ToLowerInvariant() } else { '' }
        $chiave = "$nomeFile|$nome"
        if (-not $visti.ContainsKey($chiave)) { $visti[$chiave] = $true; $voce }
    }
}

function Test-CCNetWinsock {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.registro'
    $cattivi = @()
    foreach ($ck in 'Catalog_Entries', 'Catalog_Entries64') {
        $base = "HKLM:\SYSTEM\CurrentControlSet\Services\WinSock2\Parameters\Protocol_Catalog9\$ck"
        foreach ($voce in @(Get-ChildItem -LiteralPath $base -ErrorAction SilentlyContinue)) {
            $b = Get-CCNetValoreReg $voce.PSPath 'PackedCatalogItem'
            if ($b) {
                $n = [Array]::IndexOf($b, [byte]0)
                if ($n -lt 0) { $n = [math]::Min(260, $b.Length) }
                $percorso = [Text.Encoding]::Default.GetString($b, 0, $n)
                $espanso = [Environment]::ExpandEnvironmentVariables($percorso)
                if ($espanso -notmatch '(?i)\\(system32|syswow64)\\[^\\]+\.dll$') { $cattivi += "LSP: $percorso" }
            }
        }
        $nsb = "HKLM:\SYSTEM\CurrentControlSet\Services\WinSock2\Parameters\NameSpace_Catalog5\$ck"
        foreach ($voce in @(Get-ChildItem -LiteralPath $nsb -ErrorAction SilentlyContinue)) {
            $percorso = [string](Get-CCNetValoreReg $voce.PSPath 'LibraryPath')
            $nome = [string](Get-CCNetValoreReg $voce.PSPath 'DisplayString')
            if ($percorso -and [Environment]::ExpandEnvironmentVariables($percorso) -notmatch '(?i)\\(system32|syswow64)\\[^\\]+\.dll$') { $cattivi += "NSP: $percorso  $nome" }
        }
    }
    $cattivi = @(Select-CCNetWinsockUnici -Voci $cattivi)
    $Ctx.Fix.Winsock = ($cattivi.Count -gt 0)
    if ($cattivi.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.winsock.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.winsock.terzi' -Valori @{ n = $cattivi.Count }) -Det ($cattivi -join "`n") -Act (Get-CCTesto -Chiave 'rete.winsock.terziAzione') }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.winsock.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.winsock.pulito') }

    $pr = Get-Item -LiteralPath "$($Ctx.TcpipKey)\PersistentRoutes" -ErrorAction SilentlyContinue
    if ($pr -and $pr.ValueCount) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.route.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.route.messaggio' -Valori @{ n = $pr.ValueCount }) -Det (($pr.GetValueNames()) -join "`n") -Act (Get-CCTesto -Chiave 'rete.route.azione') }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.route.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.route.nessuna') }

    try {
        $nrpt = @(Get-DnsClientNrptPolicy -ErrorAction Stop)
        if ($nrpt.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.nrpt.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.nrpt.messaggio' -Valori @{ n = $nrpt.Count }) -Det (($nrpt | ForEach-Object { "$($_.Namespace) -> $($_.NameServers -join ',')" }) -join "`n") }
    }
    catch { Write-Verbose 'NRPT non disponibile' }
}

function Test-CCNetOperazionePropria {
    # True solo per l'operazione MisuraDopo di VM ClearCheck stessa: percorso e
    # nome esatti, comando misura-dopo E script -File uguale al clearcheck.ps1
    # di questo motore OPPURE alla copia canonica in ProgramData (Register-
    # CCAfterReboot copia sempre il motore li', anche quando l'app gira dalla
    # cartella di installazione: senza il percorso canonico l'app segnalava
    # come sospetta la propria operazione, report 0.6.1 del 2026-12-14).
    # Un'imitazione con lo stesso nome ma script diverso resta segnalata.
    param(
        [string]$TaskPath,
        [string]$TaskName,
        [string]$Arguments,
        [string]$PercorsoMotore,
        [string]$PercorsoCanonico = ''
    )
    if ($TaskPath -ne '\VM ClearCheck\' -or $TaskName -ne 'MisuraDopo') { return $false }
    if (-not $Arguments -or -not $PercorsoMotore) { return $false }
    if ($Arguments -notmatch '(?i)-Comando\s+misura-dopo(\s|$)') { return $false }
    $m = [regex]::Match($Arguments, '(?i)-File\s+"([^"]+)"|-File\s+(\S+)')
    if (-not $m.Success) { return $false }
    $script = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }
    $norm = {
        param([string]$p)
        ([Environment]::ExpandEnvironmentVariables($p.Trim().Trim('"')) -replace '/', '\').ToLowerInvariant()
    }
    $scriptNorm = & $norm $script
    if ($scriptNorm -eq (& $norm $PercorsoMotore)) { return $true }
    if (-not $PercorsoCanonico -and (Get-Command Get-CCDataDirPredefinita -ErrorAction SilentlyContinue)) {
        $PercorsoCanonico = Join-Path (Join-Path (Get-CCDataDirPredefinita) 'motore') 'clearcheck.ps1'
    }
    [bool]($PercorsoCanonico -and $scriptNorm -eq (& $norm $PercorsoCanonico))
}

function Test-CCNetAvvioSospetto {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.registro'
    $wl = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    $shell = [string](Get-CCNetValoreReg $wl 'Shell')
    $userinit = [string](Get-CCNetValoreReg $wl 'Userinit')
    $wlBad = @()
    if ($shell -and $shell.Trim() -notmatch '^(explorer\.exe)$') { $wlBad += "Shell = $shell" }
    if ($userinit -and $userinit.Trim().TrimEnd(',') -notmatch '(?i)^[a-z]:\\windows\\system32\\userinit\.exe$') { $wlBad += "Userinit = $userinit" }
    $ai = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows'
    if ((Get-CCNetValoreReg $ai 'LoadAppInit_DLLs') -eq 1 -and [string](Get-CCNetValoreReg $ai 'AppInit_DLLs')) { $wlBad += "AppInit_DLLs = $(Get-CCNetValoreReg $ai 'AppInit_DLLs')" }
    if ($wlBad.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.winlogon.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.winlogon.agganciati') -Det ($wlBad -join "`n") -Act (Get-CCTesto -Chiave 'rete.winlogon.azione') }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.winlogon.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.winlogon.standard') }

    $rx = $script:CCNetSospettaRx
    $esecuzioni = @()
    $sospetti = @()
    foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce') {
        if (-not (Test-Path -LiteralPath $k)) { continue }
        foreach ($prop in @((Get-ItemProperty -LiteralPath $k).PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' })) {
            $voce = "$($prop.Name): $($prop.Value)"
            $esecuzioni += $voce
            if ([string]$prop.Value -match $rx) { $sospetti += $voce }
        }
    }
    foreach ($cartella in ([Environment]::GetFolderPath('Startup')), ([Environment]::GetFolderPath('CommonStartup'))) {
        if ($cartella -and (Test-Path -LiteralPath $cartella)) {
            foreach ($file in @(Get-ChildItem -LiteralPath $cartella -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' })) {
                $voce = Get-CCTesto -Chiave 'rete.avvioAutomatico.riga' -Valori @{ percorso = $file.FullName }
                $esecuzioni += $voce
                if ($file.Extension -match '(?i)\.(vbs|js|hta|bat|cmd|ps1)$') { $sospetti += $voce }
            }
        }
    }
    $Ctx.Dati.avvio_automatico = $esecuzioni
    if ($sospetti.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.avvio.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.avvio.sospetti' -Valori @{ n = $sospetti.Count }) -Det ($sospetti -join "`n") -Act (Get-CCTesto -Chiave 'rete.avvio.sospettiAzione') }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.avvio.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.avvio.info' -Valori @{ n = $esecuzioni.Count }) -Det ($esecuzioni -join "`n") }

    try {
        $attivita = @(Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and $_.State -ne 'Disabled' })
        $percorsoMotore = Join-Path (Split-Path $PSScriptRoot -Parent) 'clearcheck.ps1'
        $tsos = @()
        $ttutte = @()
        foreach ($task in $attivita) {
            foreach ($az in @($task.Actions)) {
                if (-not $az.Execute) { continue }
                # Il riconoscimento gira sulla riga intera; quella mostrata tronca gli
                # argomenti (possono essere comandi codificati lunghissimi): percorso,
                # nome ed eseguibile restano leggibili nel rapporto.
                $argomenti = [string]$az.Arguments
                $rigaIntera = "$($task.TaskPath)$($task.TaskName): $($az.Execute) $argomenti"
                if ($argomenti.Length -gt 120) { $argomenti = $argomenti.Substring(0, 117) + '...' }
                $linea = "$($task.TaskPath)$($task.TaskName): $($az.Execute) $argomenti"
                $ttutte += $linea
                if (Test-CCNetOperazionePropria -TaskPath ([string]$task.TaskPath) -TaskName ([string]$task.TaskName) -Arguments ([string]$az.Arguments) -PercorsoMotore $percorsoMotore) { continue }
                if ($rigaIntera -match $rx) { $tsos += $linea }
            }
        }
        if ($tsos.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.attivita.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.attivita.sospette' -Valori @{ n = $tsos.Count }) -Det ($tsos -join "`n") -Act (Get-CCTesto -Chiave 'rete.attivita.sospetteAzione') }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.attivita.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.attivita.info' -Valori @{ n = $ttutte.Count }) -Det ($ttutte -join "`n") }
    }
    catch { Write-Verbose 'operazioni pianificate non leggibili' }
}

function Test-CCNetCertificati {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.registro'
    $mitm = @()
    foreach ($store in 'Cert:\LocalMachine\Root', 'Cert:\CurrentUser\Root') {
        foreach ($cert in @(Get-ChildItem -Path $store -ErrorAction SilentlyContinue)) {
            $testo = "$($cert.Subject) $($cert.Issuer)"
            if ($testo -match '(?i)Superfish|eDellRoot|Komodia|PrivDog|DSDTestProvider') { $mitm += "CRIT|$store $($cert.Subject)" }
            elseif ($testo -match '(?i)Fiddler|Charles Proxy|mitmproxy|PortSwigger|Burp|HTTP Toolkit|Proxyman') { $mitm += "WARN|$store $($cert.Subject)" }
            elseif ($testo -match '(?i)Avast|AVG|Kaspersky|ESET|Bitdefender|Norton|Sophos|Fortinet|FortiGate|Zscaler|Netskope|Umbrella|Palo Alto|Forcepoint|Check Point|WatchGuard|SonicWall|Cyberoam|Barracuda') { $mitm += "INFO|$store $($cert.Subject)" }
        }
    }
    $elenco = (($mitm | ForEach-Object { $_.Substring(5) }) -join "`n")
    if ($mitm | Where-Object { $_ -like 'CRIT|*' }) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.certificati.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.certificati.adware') -Det $elenco -Act (Get-CCTesto -Chiave 'rete.certificati.adwareAzione') }
    elseif ($mitm | Where-Object { $_ -like 'WARN|*' }) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.certificati.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.certificati.analisi') -Det $elenco -Act (Get-CCTesto -Chiave 'rete.certificati.analisiAzione') }
    elseif ($mitm.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.certificati.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.certificati.ispezione') -Det $elenco }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.certificati.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.certificati.nessuno') }

    try {
        $fw = @(Get-NetFirewallProfile -ErrorAction Stop | Where-Object { -not $_.Enabled })
        if ($fw.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.firewall.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.firewall.spento' -Valori @{ profili = (($fw | ForEach-Object { $_.Name }) -join ', ') }) -Act (Get-CCTesto -Chiave 'rete.firewall.spentoAzione') }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.firewall.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.firewall.attivo') }
    }
    catch { Write-Verbose 'firewall non leggibile' }
}

function Test-CCNetRegistro {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.registro'
    foreach ($funzione in 'Test-CCNetHosts', 'Test-CCNetDnsStatici', 'Test-CCNetWinsock', 'Test-CCNetAvvioSospetto', 'Test-CCNetCertificati') {
        Invoke-CCNetSection -Ctx $Ctx -Nome $cat -Funzione $funzione
    }
}

function Test-CCNetServizi {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.servizi'
    $svc = @(Get-CimInstance Win32_Service -ErrorAction Stop)
    $perNome = @{}
    foreach ($servizio in $svc) { $perNome[$servizio.Name] = $servizio }
    $hasWifi = [bool](Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.PhysicalMediaType -match '802\.11' -or $_.InterfaceDescription -match '(?i)wi-?fi|wireless|802\.11' })
    $essenziali = [ordered]@{
        'Dhcp' = (Get-CCTesto -Chiave 'rete.servizi.nome.dhcp'); 'Dnscache' = (Get-CCTesto -Chiave 'rete.servizi.nome.dnscache'); 'NlaSvc' = (Get-CCTesto -Chiave 'rete.servizi.nome.nlasvc'); 'nsi' = (Get-CCTesto -Chiave 'rete.servizi.nome.nsi')
        'LanmanWorkstation' = (Get-CCTesto -Chiave 'rete.servizi.nome.lanman'); 'BFE' = (Get-CCTesto -Chiave 'rete.servizi.nome.bfe'); 'mpssvc' = (Get-CCTesto -Chiave 'rete.servizi.nome.mpssvc'); 'Wcmsvc' = (Get-CCTesto -Chiave 'rete.servizi.nome.wcmsvc')
        'netprofm' = (Get-CCTesto -Chiave 'rete.servizi.nome.netprofm'); 'WinHttpAutoProxySvc' = (Get-CCTesto -Chiave 'rete.servizi.nome.winhttpProxy')
    }
    if ($hasWifi) { $essenziali['WlanSvc'] = (Get-CCTesto -Chiave 'rete.servizi.nome.wlansvc') }
    $problemi = @()
    $attivi = 0
    foreach ($nome in $essenziali.Keys) {
        $servizio = $perNome[$nome]
        if (-not $servizio) { continue }
        if ($servizio.StartMode -eq 'Disabled') { $problemi += 'CRIT|' + (Get-CCTesto -Chiave 'rete.servizi.disattivato' -Valori @{ nome = [string]$essenziali[$nome]; id = $nome }) }
        elseif ($servizio.State -ne 'Running' -and $nome -notin 'WinHttpAutoProxySvc', 'netprofm') { $problemi += 'WARN|' + (Get-CCTesto -Chiave 'rete.servizi.fermo' -Valori @{ nome = [string]$essenziali[$nome]; id = $nome; avvio = [string]$servizio.StartMode }) }
        else { $attivi++ }
    }
    $elenco = (($problemi | ForEach-Object { $_.Substring(5) }) -join "`n")
    if ($problemi | Where-Object { $_ -like 'CRIT|*' }) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.servizi.essenziali.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.servizi.essenziali.disattivati') -Det $elenco -Act (Get-CCTesto -Chiave 'rete.servizi.essenziali.disattivatiAzione') }
    elseif ($problemi.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.servizi.essenziali.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.servizi.essenziali.fermi') -Det $elenco -Act (Get-CCTesto -Chiave 'rete.servizi.essenziali.fermiAzione') }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.servizi.essenziali.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.servizi.essenziali.attivi' -Valori @{ n = $attivi }) }

    # servizi di terzi in esecuzione: firma e nomi legati a proxy/VPN/filtri
    $terzi = @()
    $senzaFirma = @()
    $direte = @()
    foreach ($servizio in @($svc | Where-Object { $_.State -eq 'Running' -and $_.PathName })) {
        $pn = [string]$servizio.PathName
        if ($pn -match '^"([^"]+)"') { $exe = $Matches[1] } elseif ($pn -match '^(.+?\.exe)') { $exe = $Matches[1] } else { $exe = $pn }
        $exe = [Environment]::ExpandEnvironmentVariables($exe)
        if ($exe -match '(?i)^([a-z]:\\windows\\|\\systemroot\\|system32\\)') { continue }
        $azienda = ''
        try { $azienda = (Get-Item -LiteralPath $exe -ErrorAction Stop).VersionInfo.CompanyName } catch { $azienda = '' }
        if ($azienda -match '^Microsoft') { continue }
        $firma = 'n/d'
        try { $firma = [string](Get-AuthenticodeSignature -LiteralPath $exe -ErrorAction Stop).Status } catch { $firma = 'n/d' }
        $linea = "$($servizio.Name) [$($servizio.StartMode)] $azienda - $exe"
        $terzi += $linea
        if ($firma -ne 'Valid' -and $firma -ne 'n/d') { $senzaFirma += (Get-CCTesto -Chiave 'rete.servizi.firma' -Valori @{ riga = $linea; firma = $firma }) }
        if ("$($servizio.Name) $($servizio.DisplayName) $exe" -match $script:CCNetServiziRx) { $direte += $linea }
    }
    $Ctx.Dati.servizi_terzi = $terzi
    if ($senzaFirma.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.servizi.senzaFirma.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.servizi.senzaFirma.messaggio' -Valori @{ n = $senzaFirma.Count }) -Det ($senzaFirma -join "`n") -Act (Get-CCTesto -Chiave 'rete.servizi.senzaFirma.azione') }
    if ($direte.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.servizi.diRete.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.servizi.diRete.messaggio') -Det ($direte -join "`n") -Act (Get-CCTesto -Chiave 'rete.servizi.diRete.azione') }
    Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.servizi.terzi.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.servizi.terzi.messaggio' -Valori @{ n = $terzi.Count }) -Det ($terzi -join "`n")

    $driver = @(Get-CimInstance Win32_SystemDriver -Filter "State='Running'" -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)^(netfilter\d*|nfwfp|windivert\d*|ndisrd|adgnetworkwfpdrv|adgnetworktdidrv)$' -or $_.DisplayName -match '(?i)NetFilter|WinDivert' })
    if ($driver.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.servizi.driver.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.servizi.driver.messaggio') -Det (($driver | ForEach-Object { "$($_.Name) - $($_.DisplayName) - $($_.PathName)" }) -join "`n") -Act (Get-CCTesto -Chiave 'rete.servizi.driver.azione') }
    try {
        $legami = @(Get-NetAdapterBinding -ErrorAction Stop | Where-Object { $_.Enabled -and $_.ComponentID -notmatch '^(ms_|vms_pp|netvsc_)' -and $_.DisplayName -notmatch '^Microsoft' })
        if ($legami.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.servizi.legami.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.servizi.legami.messaggio') -Det (($legami | ForEach-Object { "$($_.Name): $($_.DisplayName) ($($_.ComponentID))" } | Select-Object -Unique) -join "`n") -Act (Get-CCTesto -Chiave 'rete.servizi.legami.azione') }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.servizi.legami.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.servizi.legami.nessuno') }
    }
    catch { Write-Verbose 'binding non leggibili' }
}

function Test-CCNetDns {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.dns'
    if (-not (Get-Command Resolve-DnsName -ErrorAction SilentlyContinue)) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dns.risoluzione.titolo') -Stato 'NA' -Msg (Get-CCTesto -Chiave 'rete.dns.risoluzione.nonDisponibile'); return }
    $righe = @()
    $pubOk = $true
    foreach ($sito in $Ctx.Siti) {
        $sys = @()
        $pub = @()
        $msSys = -1
        $msPub = -1
        $err = ''
        try { $sw = [Diagnostics.Stopwatch]::StartNew(); $sys = @(Resolve-DnsName -Name $sito -Type A -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction Stop | Where-Object { $_.IP4Address } | ForEach-Object { $_.IP4Address }); $msSys = [int]$sw.ElapsedMilliseconds } catch { $err = $_.Exception.Message }
        if ($pubOk) {
            try { $sw = [Diagnostics.Stopwatch]::StartNew(); $pub = @(Resolve-DnsName -Name $sito -Type A -DnsOnly -NoHostsFile -QuickTimeout -Server 1.1.1.1 -ErrorAction Stop | Where-Object { $_.IP4Address } | ForEach-Object { $_.IP4Address }); $msPub = [int]$sw.ElapsedMilliseconds } catch { $pubOk = $false }
        }
        $righe += [pscustomobject]@{ sito = $sito; sistema = ($sys -join ' '); ms = $msSys; pubblico = ($pub -join ' '); ms_pub = $msPub; errore = $err }
        if (-not $sys.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dns.sito.titolo' -Valori @{ sito = $sito }) -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.dns.sito.nonRisolve' -Valori @{ errore = $err }) -Act (Get-CCTesto -Chiave 'rete.dns.sito.nonRisolveAzione'); continue }
        $privati = @($sys | Where-Object { Test-CCNetIpPrivato $_ })
        if ($privati.Count -and $pub.Count -and -not @($pub | Where-Object { Test-CCNetIpPrivato $_ }).Count) {
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dns.sito.titolo' -Valori @{ sito = $sito }) -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.dns.sito.locale' -Valori @{ locali = ($privati -join ', '); pubblici = ($pub -join ', ') }) -Act (Get-CCTesto -Chiave 'rete.dns.sito.localeAzione')
        }
        elseif ($msSys -gt 800) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dns.sito.titolo' -Valori @{ sito = $sito }) -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.dns.sito.lenta' -Valori @{ ms = $msSys; indirizzi = ($sys -join ', ') }) -Act (Get-CCTesto -Chiave 'rete.dns.sito.lentaAzione') }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dns.sito.titolo' -Valori @{ sito = $sito }) -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.dns.sito.ok' -Valori @{ ms = $msSys; indirizzi = ($sys -join ', ') }) }
    }
    $Ctx.Dati.dns = $righe
    if (-not $pubOk) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dns.pubblico.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.dns.pubblico.nonRaggiungibile') }
    # NXDOMAIN: un nome inesistente non deve avere un indirizzo
    $finto = 'vmnc-' + [guid]::NewGuid().ToString('N').Substring(0, 12) + '.com'
    try {
        $risp = @(Resolve-DnsName -Name $finto -Type A -DnsOnly -QuickTimeout -ErrorAction Stop | Where-Object { $_.IP4Address })
        if ($risp.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dns.nxdomain.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.dns.nxdomain.risponde' -Valori @{ nome = $finto; ip = [string]$risp[0].IP4Address }) -Act (Get-CCTesto -Chiave 'rete.dns.nxdomain.azione') }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dns.nxdomain.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.dns.nxdomain.ok') }
    }
    catch { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dns.nxdomain.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.dns.nxdomain.okNx') }
    try {
        $doh = @(Get-DnsClientDohServerAddress -ErrorAction Stop)
        if ($doh.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dns.doh.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.dns.doh.messaggio' -Valori @{ n = $doh.Count }) }
    }
    catch { Write-Verbose 'DoH non disponibile' }
    $cache = @(Get-DnsClientCache -ErrorAction SilentlyContinue)
    $cattivi = @($cache | Where-Object { $_.Entry -match '(google|microsoft|bing|facebook|amazon|wikipedia|paypal|apple)\.' -and $_.Data -and (Test-CCNetLoopback $_.Data) })
    if ($cattivi.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.dns.cache.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.dns.cache.messaggio') -Det (($cattivi | ForEach-Object { "$($_.Entry) -> $($_.Data)" } | Select-Object -Unique -First 20) -join "`n") -Act (Get-CCTesto -Chiave 'rete.dns.cache.azione') }
}

function Test-CCNetConnettivita {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.connettivita'
    $veloce = -not $Ctx.Completa
    $timeoutSito = 6000
    if ($veloce) { $timeoutSito = 4000 }
    $gw0 = @($Ctx.Gateways | Where-Object { -not $_.vpn })[0]
    if (-not $gw0) { $gw0 = @($Ctx.Gateways)[0] }
    if ($gw0) {
        $n = 10
        if ($veloce) { $n = 4 }
        $ping = Invoke-CCNetPing $gw0.ip $n 1000
        if ($ping.Ricevuti -eq 0) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.gateway.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.connettivita.gateway.nonRisponde' -Valori @{ gateway = [string]$gw0.ip }) }
        elseif ($ping.Perdita -gt 0) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.gateway.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.connettivita.gateway.perdita' -Valori @{ gateway = [string]$gw0.ip; perdita = $ping.Perdita; media = $ping.Media }) -Act (Get-CCTesto -Chiave 'rete.connettivita.gateway.perditaAzione') }
        elseif ($ping.Media -gt 30) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.gateway.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.connettivita.gateway.lento' -Valori @{ gateway = [string]$gw0.ip; media = $ping.Media; max = $ping.Max }) -Act (Get-CCTesto -Chiave 'rete.connettivita.gateway.lentoAzione') }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.gateway.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.connettivita.gateway.ok' -Valori @{ gateway = [string]$gw0.ip; media = $ping.Media }) }
    }
    $icmp = $false
    foreach ($bersaglio in '1.1.1.1', '8.8.8.8') {
        $n = 6
        if ($veloce) { $n = 3 }
        $ping = Invoke-CCNetPing $bersaglio $n 1500
        if ($ping.Ricevuti -gt 0) { $icmp = $true }
        if ($ping.Ricevuti -eq 0) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.ping.titolo' -Valori @{ bersaglio = $bersaglio }) -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.connettivita.ping.nessunaRisposta') }
        elseif ($ping.Perdita -ge 20) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.ping.titolo' -Valori @{ bersaglio = $bersaglio }) -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.connettivita.ping.perdita' -Valori @{ perdita = $ping.Perdita; media = $ping.Media }) }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.ping.titolo' -Valori @{ bersaglio = $bersaglio }) -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.connettivita.ping.ok' -Valori @{ perdita = $ping.Perdita; media = $ping.Media }) }
    }
    $Ctx.Icmp = $icmp

    # siti: DNS, TCP, TLS, HTTP (diretti) + emittente certificato
    $emittentiNoti = '(?i)O=(DigiCert|GlobalSign|Let''s Encrypt|Internet Security Research|Google Trust Services|Microsoft|Sectigo|COMODO|Amazon|Entrust|GeoTrust|Thawte|RapidSSL|Cloudflare|Certum|Unizeto|Buypass|Actalis|GoDaddy|Starfield|IdenTrust|QuoVadis|SSL Corporation|USERTrust|The USERTRUST|Gandi|HARICA|Hellenic|Deutsche Telekom|T-Systems|ZeroSSL|TrustAsia|Apple|VeriSign|Symantec|SwissSign|Network Solutions|Encryption Everywhere|Baltimore|Trustwave|Certainly|Telia|Izenpe|Firmaprofesional|Namirial|InfoCert|Aruba|Telecom Italia|Asseco|GEANT|TERENA|SECOM|Cybertrust|Verizon|WoSign|Wikimedia)'
    $prove = @()
    foreach ($sito in $Ctx.Siti) {
        $esito = Test-CCNetSito -Sito $sito -Timeout $timeoutSito
        $prove += $esito
        $tm = Get-CCTesto -Chiave 'rete.connettivita.tempi' -Valori @{ dns = $esito.dns_ms; tcp = $esito.tcp_ms; tls = $esito.tls_ms; http = $esito.http_ms }
        $det = Get-CCTesto -Chiave 'rete.connettivita.sito.dettagli' -Valori @{ ip = [string]$esito.ip; emittente = [string]$esito.emittente; risposta = [string]$esito.http }
        if ($esito.errore) {
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.sito.titolo' -Valori @{ sito = $sito }) -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.connettivita.sito.errore' -Valori @{ errore = [string]$esito.errore; tempi = $tm }) -Det $det -Act (Get-CCTesto -Chiave 'rete.connettivita.sito.erroreAzione')
        }
        elseif ((Get-CCNetCertStato -Errori ([string]$esito.cert_errori)) -eq 'CRIT') {
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.sito.titolo' -Valori @{ sito = $sito }) -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.connettivita.sito.certificato' -Valori @{ errori = [string]$esito.cert_errori }) -Det $det -Act (Get-CCTesto -Chiave 'rete.connettivita.sito.certificatoAzione')
        }
        elseif ($esito.emittente -and $esito.emittente -notmatch $emittentiNoti) {
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.sito.titolo' -Valori @{ sito = $sito }) -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.connettivita.sito.emittenteInsolito' -Valori @{ emittente = [string]$esito.emittente }) -Det $det -Act (Get-CCTesto -Chiave 'rete.connettivita.sito.emittenteInsolitoAzione')
        }
        elseif (($esito.tcp_ms + $esito.tls_ms + $esito.http_ms) -gt 3000) {
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.sito.titolo' -Valori @{ sito = $sito }) -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.connettivita.sito.lento' -Valori @{ tempi = $tm }) -Det $det
        }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.sito.titolo' -Valori @{ sito = $sito }) -Stato 'OK' -Msg $tm -Det $det }
    }
    $Ctx.Dati.siti = $prove

    # tramite il proxy di sistema (come fa il browser)
    $primo = [string]$Ctx.Siti[0]
    try {
        $req = [System.Net.WebRequest]::Create("https://$primo/")
        $req.Method = 'HEAD'
        $req.Timeout = $(if ($veloce) { 5000 } else { 10000 })
        $req.Proxy = [System.Net.WebRequest]::GetSystemWebProxy()
        $req.Proxy.Credentials = [System.Net.CredentialCache]::DefaultCredentials
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $resp = $req.GetResponse()
        $ms = $sw.ElapsedMilliseconds
        $resp.Close()
        $via = $req.Proxy.GetProxy([uri]"https://$primo/")
        $come = Get-CCTesto -Chiave 'rete.connettivita.browser.diretto'
        if ($via.Host -ne $primo) { $come = Get-CCTesto -Chiave 'rete.connettivita.browser.conProxy' -Valori @{ proxy = [string]$via.Authority } }
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.browser.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.connettivita.browser.ok' -Valori @{ sito = $primo; ms = $ms; come = $come })
    }
    catch {
        $diretto = @($prove | Where-Object { $_.sito -eq $primo -and -not $_.errore })
        if ($diretto.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.browser.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.connettivita.browser.soloDiretto' -Valori @{ errore = [string]$_.Exception.GetBaseException().Message }) -Act (Get-CCTesto -Chiave 'rete.connettivita.browser.soloDirettoAzione') }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.browser.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.connettivita.browser.nonRiuscito' -Valori @{ errore = [string]$_.Exception.GetBaseException().Message }) }
    }

    # IPv6: presente ma non funzionante = attese lunghe su molti siti
    $v6 = @(Get-NetIPAddress -AddressFamily IPv6 -ErrorAction SilentlyContinue | Where-Object { $_.PrefixOrigin -ne 'WellKnown' -and $_.IPAddress -notmatch '^(fe80|::1|fd|fc)' -and $_.AddressState -eq 'Preferred' })
    if ($v6.Count) {
        $ok6 = $false
        try {
            $tcp6 = New-Object System.Net.Sockets.TcpClient([System.Net.Sockets.AddressFamily]::InterNetworkV6)
            $conn6 = $tcp6.ConnectAsync([System.Net.IPAddress]::Parse('2606:4700:4700::1111'), 443)
            $ok6 = ($conn6.Wait($(if ($veloce) { 2000 } else { 4000 })) -and $tcp6.Connected)
            $tcp6.Close()
        }
        catch { $ok6 = $false }
        if ($ok6) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.ipv6.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.connettivita.ipv6.ok' -Valori @{ ip = [string]$v6[0].IPAddress }) }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.ipv6.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.connettivita.ipv6.rotto' -Valori @{ ip = [string]$v6[0].IPAddress }) -Act (Get-CCTesto -Chiave 'rete.connettivita.ipv6.rottoAzione') }
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.ipv6.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.connettivita.ipv6.assente') }

    if (-not $Ctx.Completa) { return }

    # MTU: pacchetti grandi con "non frammentare" (solo con -Completa)
    if ($icmp) {
        $mtu = 0
        foreach ($dim in 1472, 1464, 1452, 1440, 1420, 1400, 1372, 1300, 1200) {
            $ping = Invoke-CCNetPing '1.1.1.1' 2 1500 $dim -NonFrammentare
            if ($ping.Ricevuti -gt 0) { $mtu = $dim + 28; break }
        }
        if ($mtu -eq 0) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.mtu.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.connettivita.mtu.bloccata') -Act (Get-CCTesto -Chiave 'rete.connettivita.mtu.bloccataAzione') }
        elseif ($mtu -lt 1500) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.mtu.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.connettivita.mtu.ridotta' -Valori @{ mtu = $mtu }) }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.mtu.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.connettivita.mtu.ok') }
        $Ctx.Dati.mtu = $mtu
    }

    # IP pubblico (solo con -Completa: e' una connessione verso un servizio esterno)
    try {
        $ipi = Invoke-RestMethod -Uri 'https://ipinfo.io/json' -TimeoutSec 8 -ErrorAction Stop
        $Ctx.Dati.ip_pubblico = $ipi
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.uscita.titolo') -Stato 'INFO' -Msg (Get-CCTesto -Chiave 'rete.connettivita.uscita.messaggio' -Valori @{ ip = [string]$ipi.ip; provider = [string]$ipi.org; citta = [string]$ipi.city; paese = [string]$ipi.country }) -Act (Get-CCTesto -Chiave 'rete.connettivita.uscita.azione')
    }
    catch { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.connettivita.uscita.titolo') -Stato 'NA' -Msg (Get-CCTesto -Chiave 'rete.connettivita.uscita.nonRilevata') }
}

function Test-CCNetPercorso {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.percorso'
    if (-not $Ctx.Icmp) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.percorso.traceroute.titolo') -Stato 'NA' -Msg (Get-CCTesto -Chiave 'rete.percorso.traceroute.icmpBloccato'); return }
    $bersagli = @($Ctx.Traccia)
    if (-not $bersagli.Count) { $bersagli = @('1.1.1.1', [string]$Ctx.Siti[0]) }
    $Ctx.Dati.percorsi = @()
    foreach ($meta in $bersagli) {
        $tr = Invoke-CCNetTraccia -Destinazione $meta
        if (-not $tr) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.percorso.verso.titolo' -Valori @{ meta = $meta }) -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.percorso.nomeNonRisolto'); continue }
        $Ctx.Dati.percorsi += $tr
        $salti = @($tr.salti)
        $problemi = @()
        $stato = 'OK'
        $primo = @($salti | Where-Object { $_.ip -ne '*' })[0]
        $gws = @($Ctx.Gateways | ForEach-Object { $_.ip })
        if ($primo -and $gws.Count -and $primo.salto -eq 1 -and $primo.ip -notin $gws) {
            $problemi += (Get-CCTesto -Chiave 'rete.percorso.primoSaltoDiverso' -Valori @{ ip = [string]$primo.ip; gateway = ($gws -join ', ') })
            $stato = 'WARN'
        }
        $vistoPubblico = $false
        $segnalatiPrivatiDopoPubblici = $false
        foreach ($salto in $salti) {
            if ($salto.ip -eq '*') { continue }
            if (-not $salto.privato) { $vistoPubblico = $true }
            elseif ($vistoPubblico -and $salto.ip -match '^192\.168\.') { $problemi += (Get-CCTesto -Chiave 'rete.percorso.domesticoDopoPubblico' -Valori @{ salto = $salto.salto; ip = [string]$salto.ip }); $stato = 'WARN' }
            elseif ($vistoPubblico -and $salto.ip -notmatch '^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.' -and -not $segnalatiPrivatiDopoPubblici) { $problemi += (Get-CCTesto -Chiave 'rete.percorso.privatiDopoPubblici' -Valori @{ ip = [string]$salto.ip }); $segnalatiPrivatiDopoPubblici = $true; if ($stato -eq 'OK') { $stato = 'INFO' } }
        }
        $privati0 = @($salti | Where-Object { $_.ip -ne '*' } | Select-Object -First 4 | Where-Object { $_.privato -and $_.ip -notmatch '^100\.' })
        if ($privati0.Count -ge 3) { $problemi += (Get-CCTesto -Chiave 'rete.percorso.doppioNat' -Valori @{ n = $privati0.Count }); if ($stato -eq 'OK') { $stato = 'INFO' } }
        if (-not $tr.raggiunta) { $problemi += (Get-CCTesto -Chiave 'rete.percorso.nonRaggiunta' -Valori @{ n = $salti.Count }); $stato = 'WARN' }
        $fine = @($salti | Where-Object { $_.ip -eq $tr.ip } | Select-Object -Last 1)[0]
        if ($fine -and $fine.perdita -gt 0) { $problemi += (Get-CCTesto -Chiave 'rete.percorso.perdita' -Valori @{ perdita = $fine.perdita }); if ($fine.perdita -ge 20) { $stato = 'CRIT' } elseif ($stato -ne 'CRIT') { $stato = 'WARN' } }
        # salto in cui la latenza aumenta e resta alta fino alla fine
        $lat = @($salti | Where-Object { $_.media -ge 0 })
        for ($i = 1; $i -lt $lat.Count; $i++) {
            $salto = $lat[$i].media - $lat[$i - 1].media
            $resto = @($lat[$i..($lat.Count - 1)] | Where-Object { $_.media -lt ($lat[$i - 1].media + $salto / 2) })
            if ($salto -ge 80 -and -not $resto.Count) { $problemi += (Get-CCTesto -Chiave 'rete.percorso.latenzaSale' -Valori @{ ms = $salto; salto = $lat[$i].salto; ip = [string]$lat[$i].ip }); if ($stato -eq 'OK') { $stato = 'WARN' }; break }
        }
        $tabella = ($salti | ForEach-Object {
                $pl = '  -'
                if ($_.perdita -ge 0) { $pl = "{0,3}%" -f $_.perdita }
                $mm = '   *'
                if ($_.media -ge 0) { $mm = "{0,4} ms" -f $_.media }
                "{0,2}  {1,-15} {2} {3}  {4}" -f $_.salto, $_.ip, $mm, $pl, $_.nome
            }) -join "`n"
        $msg = Get-CCTesto -Chiave 'rete.percorso.pulito' -Valori @{ n = $salti.Count }
        if ($problemi.Count) { $msg = $problemi -join '; ' }
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.percorso.verso.titolo' -Valori @{ meta = $meta }) -Stato $stato -Msg $msg -Det $tabella -Act (Get-CCTesto -Chiave 'rete.percorso.azione')
    }
}

function Test-CCNetPorte {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.porte'
    $conns = @(Get-NetTCPConnection -ErrorAction Stop)
    $inizio = 49152
    $numero = 16384
    try { $nums = [regex]::Matches((& netsh int ipv4 show dynamicport tcp | Out-String), '\d{3,}'); if ($nums.Count -ge 2) { $inizio = [int]$nums[0].Value; $numero = [int]$nums[1].Value } } catch { Write-Verbose 'dynamicport' }
    $effimere = @($conns | Where-Object { $_.LocalPort -ge $inizio -and $_.LocalPort -lt ($inizio + $numero) -and $_.State -ne 'Listen' })
    $tw = @($conns | Where-Object { $_.State -eq 'TimeWait' }).Count
    $pct = [math]::Round(100 * $effimere.Count / [math]::Max(1, $numero))
    $top = @($conns | Where-Object { $_.State -ne 'Listen' } | Group-Object OwningProcess | Sort-Object Count -Descending | Select-Object -First 6 | ForEach-Object {
            $nomeProc = "pid $($_.Name)"
            try { $nomeProc = (Get-Process -Id $_.Name -ErrorAction Stop).ProcessName } catch { $nomeProc = "pid $($_.Name)" }
            "{0,6}  {1}" -f $_.Count, $nomeProc
        })
    $det = Get-CCTesto -Chiave 'rete.porte.dettagli' -Valori @{ inizio = $inizio; fine = ($inizio + $numero - 1); numero = $numero; inuso = $effimere.Count; pct = $pct; timewait = $tw; processi = ($top -join "`n") }
    $Ctx.Dati.tcp = [ordered]@{ totali = $conns.Count; effimere = $effimere.Count; time_wait = $tw; porte = $numero }
    if ($pct -ge 60) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.porte.titolo') -Stato 'CRIT' -Msg (Get-CCTesto -Chiave 'rete.porte.esaurite' -Valori @{ pct = $pct }) -Det $det -Act (Get-CCTesto -Chiave 'rete.porte.esauriteAzione') }
    elseif ($pct -ge 25 -or $tw -gt 8000) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.porte.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.porte.molte' -Valori @{ n = $effimere.Count; pct = $pct; timewait = $tw }) -Det $det -Act (Get-CCTesto -Chiave 'rete.porte.molteAzione') }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.porte.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.porte.ok' -Valori @{ n = $conns.Count; pct = $pct }) -Det $det }
}

function Test-CCNetEventi {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = Get-CCTesto -Chiave 'rete.categoria.eventi'
    $da = (Get-Date).AddHours(-24)
    $domande = @(
        @{ n = (Get-CCTesto -Chiave 'rete.eventi.dnsTimeout.titolo'); f = @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-DNS-Client'; Id = 1014; StartTime = $da }; w = 20; a = (Get-CCTesto -Chiave 'rete.eventi.dnsTimeout.azione') },
        @{ n = (Get-CCTesto -Chiave 'rete.eventi.porteEsaurite.titolo'); f = @{ LogName = 'System'; ProviderName = 'Tcpip'; Id = 4227, 4231; StartTime = $da }; w = 1; a = (Get-CCTesto -Chiave 'rete.eventi.porteEsaurite.azione') },
        @{ n = (Get-CCTesto -Chiave 'rete.eventi.conflittoIp.titolo'); f = @{ LogName = 'System'; ProviderName = 'Tcpip'; Id = 4199; StartTime = $da }; w = 1; a = (Get-CCTesto -Chiave 'rete.eventi.conflittoIp.azione') },
        @{ n = (Get-CCTesto -Chiave 'rete.eventi.dhcp.titolo'); f = @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Dhcp-Client'; Level = 2, 3; StartTime = $da }; w = 3; a = (Get-CCTesto -Chiave 'rete.eventi.dhcp.azione') },
        @{ n = (Get-CCTesto -Chiave 'rete.eventi.wifi.titolo'); f = @{ LogName = 'Microsoft-Windows-WLAN-AutoConfig/Operational'; Id = 8003; StartTime = $da }; w = 5; a = (Get-CCTesto -Chiave 'rete.eventi.wifi.azione') },
        @{ n = (Get-CCTesto -Chiave 'rete.eventi.ncsi.titolo'); f = @{ LogName = 'Microsoft-Windows-NCSI/Operational'; Id = 4042; StartTime = $da }; w = 10; a = (Get-CCTesto -Chiave 'rete.eventi.ncsi.azione') }
    )
    $nessuno = $true
    foreach ($dom in $domande) {
        $eventi = @()
        try { $eventi = @(Get-WinEvent -FilterHashtable $dom.f -MaxEvents 500 -ErrorAction Stop) } catch { $eventi = @() }
        if (-not $eventi.Count) { continue }
        $nessuno = $false
        $det = Get-CCTesto -Chiave 'rete.eventi.ultimo' -Valori @{ data = $eventi[0].TimeCreated.ToString('dd/MM HH:mm:ss') }
        if ($Ctx.Avvio) {
            $dopo = @($eventi | Where-Object { $_.TimeCreated -ge $Ctx.Avvio })
            if ($dopo.Count) { $fm = [int](($dopo[-1].TimeCreated - $Ctx.Avvio).TotalMinutes); $det += "`n" + (Get-CCTesto -Chiave 'rete.eventi.dallAvvio' -Valori @{ n = $dopo.Count; minuti = $fm }) }
        }
        if ($dom.f.Id -eq 1014) {
            $nomi = @($eventi | ForEach-Object { try { [string]$_.Properties[0].Value } catch { '' } } | Where-Object { $_ } | Group-Object | Sort-Object Count -Descending | Select-Object -First 8 | ForEach-Object { "$($_.Count)x $($_.Name)" })
            $det += "`n" + (Get-CCTesto -Chiave 'rete.eventi.nomiColpiti' -Valori @{ nomi = ($nomi -join "`n") })
        }
        $stato = 'INFO'
        if ($eventi.Count -ge $dom.w) { $stato = 'WARN' }
        if ($dom.f.Id -contains 4199 -or $dom.f.Id -contains 4227) { $stato = 'CRIT' }
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit $dom.n -Stato $stato -Msg (Get-CCTesto -Chiave 'rete.eventi.messaggio' -Valori @{ n = $eventi.Count }) -Det $det -Act $dom.a
    }
    if ($nessuno) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.eventi.registro.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.eventi.registro.ok') }
}

# ---------------------------------------------------------------- diagnosi, rapida, suggerimenti ------------------

function Invoke-CCNetEsegui {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    if ($Ctx.Completa) { Invoke-CCNetSection -Ctx $Ctx -Nome (Get-CCTesto -Chiave 'rete.categoria.sistema') -Funzione 'Test-CCNetSistema' }
    Invoke-CCNetSection -Ctx $Ctx -Nome (Get-CCTesto -Chiave 'rete.categoria.adattatori') -Funzione 'Test-CCNetAdattatori'
    Invoke-CCNetSection -Ctx $Ctx -Nome (Get-CCTesto -Chiave 'rete.categoria.proxy') -Funzione 'Test-CCNetProxy'
    Invoke-CCNetSection -Ctx $Ctx -Nome (Get-CCTesto -Chiave 'rete.categoria.registro') -Funzione 'Test-CCNetRegistro'
    if ($Ctx.Completa) { Invoke-CCNetSection -Ctx $Ctx -Nome (Get-CCTesto -Chiave 'rete.categoria.servizi') -Funzione 'Test-CCNetServizi' }
    Invoke-CCNetSection -Ctx $Ctx -Nome (Get-CCTesto -Chiave 'rete.categoria.dns') -Funzione 'Test-CCNetDns'
    Invoke-CCNetSection -Ctx $Ctx -Nome (Get-CCTesto -Chiave 'rete.categoria.connettivita') -Funzione 'Test-CCNetConnettivita'
    if ($Ctx.Completa) {
        Invoke-CCNetSection -Ctx $Ctx -Nome (Get-CCTesto -Chiave 'rete.categoria.percorso') -Funzione 'Test-CCNetPercorso'
        Invoke-CCNetSection -Ctx $Ctx -Nome (Get-CCTesto -Chiave 'rete.categoria.porte') -Funzione 'Test-CCNetPorte'
        Invoke-CCNetSection -Ctx $Ctx -Nome (Get-CCTesto -Chiave 'rete.categoria.eventi') -Funzione 'Test-CCNetEventi'
    }
}

function ConvertTo-CCNetDiagnosi {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $risultati = @($Ctx.Risultati)
    $critici = @($risultati | Where-Object { $_.stato -eq 'CRIT' }).Count
    $avvisi = @($risultati | Where-Object { $_.stato -eq 'WARN' }).Count
    $ok = @($risultati | Where-Object { $_.stato -eq 'OK' }).Count
    $Ctx.Dati.riepilogo = [ordered]@{ critici = $critici; avvisi = $avvisi; ok = $ok }
    [pscustomobject][ordered]@{
        risultati     = $risultati
        dati          = [pscustomobject]$Ctx.Dati
        suggerimenti  = @(Get-CCNetFixes -Ctx $Ctx)
    }
}

function Invoke-CCNetDiagnosi {
    [CmdletBinding()]
    param(
        [switch]$Completa,
        [string[]]$Siti,
        [string[]]$Traccia = @(),
        [string]$HostsPath
    )
    $Ctx = New-CCNetContext -Siti $Siti -HostsPath $HostsPath -Completa:$Completa -Traccia $Traccia
    Invoke-CCNetEsegui -Ctx $Ctx
    ConvertTo-CCNetDiagnosi -Ctx $Ctx
}

# Righe di dettaglio della prova rapida per i controlli falliti (gravi e avvisi): il solo
# conteggio non basta a capire dal rapporto quale controllo e' fallito e su cosa. Ogni
# risultato porta la sua intestazione e le righe del suo Dettagli (per le operazioni
# pianificate: percorso, nome ed eseguibile), con tetti che tengono la misura leggera.
function ConvertTo-CCNetDettagliRapidi {
    [CmdletBinding()]
    param([AllowNull()]$Risultati)
    $prefisso = '  ' + [char]0x00B7 + ' '
    $righe = @()
    $omesse = 0
    foreach ($r in @($Risultati | Where-Object { $null -ne $_ -and $_.stato -in 'CRIT', 'WARN' })) {
        $livello = Get-CCTesto -Chiave 'rete.dettagli.avviso'
        if ($r.stato -eq 'CRIT') { $livello = Get-CCTesto -Chiave 'rete.dettagli.critico' }
        $intestazione = "$livello - $($r.titolo): $($r.messaggio)"
        if ($intestazione.Length -gt 200) { $intestazione = $intestazione.Substring(0, 197) + '...' }
        $voci = @($intestazione)
        $dettagli = @(([string]$r.dettagli -split "`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $mostrate = @($dettagli | Select-Object -First 10)
        foreach ($d in $mostrate) {
            $riga = $prefisso + $d
            if ($riga.Length -gt 300) { $riga = $riga.Substring(0, 297) + '...' }
            $voci += $riga
        }
        if ($dettagli.Count -gt $mostrate.Count) {
            $voci += $prefisso + (Get-CCTesto -Chiave 'rete.dettagli.altre' -Valori @{ n = ($dettagli.Count - $mostrate.Count) })
        }
        foreach ($v in $voci) {
            if ($righe.Count -lt 60) { $righe += $v } else { $omesse++ }
        }
    }
    if ($omesse -gt 0) { $righe += $prefisso + (Get-CCTesto -Chiave 'rete.dettagli.altre' -Valori @{ n = $omesse }) }
    $righe
}

function Invoke-CCNetQuick {
    [CmdletBinding()]
    param()
    $diag = Invoke-CCNetDiagnosi -Siti @($script:CCNetSitiPredefiniti[0], $script:CCNetSitiPredefiniti[1])
    [pscustomobject][ordered]@{
        critici  = @($diag.risultati | Where-Object { $_.stato -eq 'CRIT' }).Count
        avvisi   = @($diag.risultati | Where-Object { $_.stato -eq 'WARN' }).Count
        dettagli = @(ConvertTo-CCNetDettagliRapidi -Risultati $diag.risultati)
    }
}

# Suggerimenti di riparazione: [ { operazione, parametri, motivo } ]. Senza contesto rilegge solo proxy, hosts e DNS statici
# (nessuna prova di rete, tranne l'eventuale scarico di uno script PAC web).
function Get-CCNetFixes {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    if ($null -eq $Ctx) {
        $Ctx = New-CCNetContext -SoloFix
        foreach ($funzione in 'Test-CCNetProxy', 'Test-CCNetHosts', 'Test-CCNetDnsStatici') {
            Invoke-CCNetSection -Ctx $Ctx -Nome (Get-CCTesto -Chiave 'rete.categoria.rete') -Funzione $funzione
        }
    }
    $fix = $Ctx.Fix
    if ($fix.Proxy) {
        [pscustomobject]@{ operazione = 'proxy-utente-off'; parametri = [pscustomobject]@{}; motivo = [string]$fix.ProxyMotivo }
    }
    if (@($fix.HostsRighe).Count -gt 0) {
        [pscustomobject]@{ operazione = 'hosts-pulisci'; parametri = [pscustomobject]@{ percorso = [string]$Ctx.HostsPath; righe = @($fix.HostsRighe) }; motivo = (Get-CCTesto -Chiave 'rete.fix.hostsRighe' -Valori @{ n = @($fix.HostsRighe).Count }) }
    }
    if ($fix.DbPath) {
        [pscustomobject]@{ operazione = 'hosts-percorso'; parametri = [pscustomobject]@{}; motivo = (Get-CCTesto -Chiave 'rete.fix.hostsPercorso') }
    }
    if (@($fix.DnsIf).Count -gt 0) {
        [pscustomobject]@{ operazione = 'dns-dhcp'; parametri = [pscustomobject]@{ interfacce = @($fix.DnsIf) }; motivo = (Get-CCTesto -Chiave 'rete.fix.dnsSconosciuti') }
    }
}

# Testi e livelli delle azioni di rete (usati sia dal catalogo statico sia dalle azioni generate).
function New-CCNetAzione {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('flush-dns', 'flush-arp', 'reset-winhttp', 'reset-winsock', 'reset-ip', 'proxy-utente-off', 'hosts-pulisci', 'hosts-percorso', 'dns-dhcp')][string]$Operazione,
        $Parametri,
        [string]$Motivo = ''
    )
    # Titoli e spiegazioni stanno nella tabella della lingua attiva (chiavi rete.azione.*): le stesse
    # frasi del catalogo statico in catalog/testi.<lingua>.json per le azioni rete-* predefinite.
    $info = switch ($Operazione) {
        'flush-dns'        { @{ t = (Get-CCTesto -Chiave 'rete.azione.flushDns.titolo'); s = (Get-CCTesto -Chiave 'rete.azione.flushDns.spiegazione'); l = 'sicura'; r = $false } }
        'flush-arp'        { @{ t = (Get-CCTesto -Chiave 'rete.azione.flushArp.titolo'); s = (Get-CCTesto -Chiave 'rete.azione.flushArp.spiegazione'); l = 'sicura'; r = $false } }
        'reset-winhttp'    { @{ t = (Get-CCTesto -Chiave 'rete.azione.resetWinhttp.titolo'); s = (Get-CCTesto -Chiave 'rete.azione.resetWinhttp.spiegazione'); l = 'avanzata'; r = $false } }
        'reset-winsock'    { @{ t = (Get-CCTesto -Chiave 'rete.azione.resetWinsock.titolo'); s = (Get-CCTesto -Chiave 'rete.azione.resetWinsock.spiegazione'); l = 'avanzata'; r = $true } }
        'reset-ip'         { @{ t = (Get-CCTesto -Chiave 'rete.azione.resetIp.titolo'); s = (Get-CCTesto -Chiave 'rete.azione.resetIp.spiegazione'); l = 'avanzata'; r = $true } }
        'proxy-utente-off' { @{ t = (Get-CCTesto -Chiave 'rete.azione.proxyUtenteOff.titolo'); s = (Get-CCTesto -Chiave 'rete.azione.proxyUtenteOff.spiegazione'); l = 'avanzata'; r = $false } }
        'hosts-pulisci'    { @{ t = (Get-CCTesto -Chiave 'rete.azione.hostsPulisci.titolo'); s = (Get-CCTesto -Chiave 'rete.azione.hostsPulisci.spiegazione'); l = 'avanzata'; r = $false } }
        'hosts-percorso'   { @{ t = (Get-CCTesto -Chiave 'rete.azione.hostsPercorso.titolo'); s = (Get-CCTesto -Chiave 'rete.azione.hostsPercorso.spiegazione'); l = 'avanzata'; r = $false } }
        'dns-dhcp'         { @{ t = (Get-CCTesto -Chiave 'rete.azione.dnsDhcp.titolo'); s = (Get-CCTesto -Chiave 'rete.azione.dnsDhcp.spiegazione'); l = 'avanzata'; r = $false } }
    }
    $tipo = 'rete'
    if ($Operazione -like 'reset-*') { $tipo = 'rete-reset' }
    $par = [ordered]@{ operazione = $Operazione }
    if ($null -ne $Parametri) { foreach ($prop in @($Parametri.PSObject.Properties)) { $par[$prop.Name] = $prop.Value } }
    $spiegazione = $info.s
    if ($Motivo) { $spiegazione = Get-CCTesto -Chiave 'rete.azione.spiegazioneConMotivo' -Valori @{ motivo = $Motivo; spiegazione = $spiegazione } }
    if ($Operazione -in 'reset-ip', 'reset-winsock') {
        # Nel piano si dichiara l'indirizzo manuale di questo PC, se c'e':
        # verra' salvato prima del reset e ripristinato subito dopo.
        try {
            $manuali = @(Get-CCNetSchedeManuali -Fotografia (Get-CCNetFotografiaIp))
            if ($manuali.Count) {
                $elenco = ($manuali | ForEach-Object { Format-CCNetValoriManuali $_ }) -join '; '
                $spiegazione += ' ' + (Get-CCTesto -Chiave 'rete.piano.configurazioneManuale' -Valori @{ valori = $elenco })
            }
        }
        catch { Write-Verbose (Get-CCTesto -Chiave 'rete.piano.indirizziNonRilevati' -Valori @{ errore = [string]$_.Exception.Message }) }
    }
    $sintomi = @()
    if ($Operazione -in 'flush-dns', 'flush-arp') { $sintomi = @('internet') }
    [pscustomobject]@{
        id = "rete-$Operazione"; modulo = 'rete'; titolo = $info.t; spiegazione = $spiegazione
        livello = $info.l; tipo = $tipo; parametri = [pscustomobject]$par
        bloccata_da = @(); sintomi = $sintomi; riavvio = [bool]$info.r
    }
}

function New-CCNetAzioni {
    [CmdletBinding()]
    param([ValidateSet('cliente', 'casa', 'tecnico')][string]$Modalita = 'cliente')
    if ($Modalita -ne 'tecnico') { return }
    foreach ($fix in @(Get-CCNetFixes)) {
        $azione = New-CCNetAzione -Operazione ([string]$fix.operazione) -Parametri $fix.parametri -Motivo ([string]$fix.motivo)
        $azione
    }
}

# ---------------------------------------------------------------- monitoraggio ------------------------------------

function Get-CCNetSnapshot {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $s = [ordered]@{}
    # Le chiavi dello snapshot si mostrano nei cambiamenti: sono testi visibili, ma restano coerenti
    # tra uno snapshot e l'altro perche' la lingua attiva non cambia durante il monitoraggio.
    $s[(Get-CCTesto -Chiave 'rete.monitoraggio.chiaveProxyUtente')] = Get-CCNetProxyRiassunto
    $s[(Get-CCTesto -Chiave 'rete.monitoraggio.chiaveProxyWinhttp')] = Get-CCNetWinHttpProxy
    $s[(Get-CCTesto -Chiave 'rete.monitoraggio.chiaveHosts')] = Get-CCTesto -Chiave 'rete.monitoraggio.hostsAssente'
    if (Test-Path -LiteralPath $Ctx.HostsPath) { $s[(Get-CCTesto -Chiave 'rete.monitoraggio.chiaveHosts')] = (Get-FileHash -LiteralPath $Ctx.HostsPath -Algorithm SHA256).Hash.Substring(0, 16) }
    $s[(Get-CCTesto -Chiave 'rete.monitoraggio.chiaveDns')] = (@(Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.ServerAddresses } | ForEach-Object { "$($_.InterfaceAlias)=$($_.ServerAddresses -join ',')" }) -join '; ')
    $rotte = @(Get-CCNetRotteDefault)
    $s[(Get-CCTesto -Chiave 'rete.monitoraggio.chiaveGateway')] = (@($rotte | ForEach-Object { Get-CCTesto -Chiave 'rete.adattatori.uscita.via' -Valori @{ gateway = [string]$_.NextHop; scheda = [string]$_.InterfaceAlias } }) -join '; ')
    $s[(Get-CCTesto -Chiave 'rete.monitoraggio.chiaveSchede')] = (@(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' } | ForEach-Object { $_.Name }) -join ', ')
    $s[(Get-CCTesto -Chiave 'rete.monitoraggio.chiaveMacGateway')] = ''
    if ($rotte.Count) { $s[(Get-CCTesto -Chiave 'rete.monitoraggio.chiaveMacGateway')] = [string](Get-NetNeighbor -IPAddress $rotte[0].NextHop -ErrorAction SilentlyContinue | Select-Object -First 1).LinkLayerAddress }
    $s
}

# Dove va il CSV del monitoraggio: da amministratore report\ nella cartella dati; senza diritti la cartella dati non
# si tocca (Get-CCDataDir) e il CSV va nella cartella locale dell'utente (%LOCALAPPDATA%\VM ClearCheck\monitor).
function Get-CCCartellaMonitor {
    [CmdletBinding()]
    param()
    if (Test-CCAdmin) { return (Get-CCDataDir -Sub 'report') }
    $locale = [System.Environment]::GetFolderPath('LocalApplicationData')
    if (-not $locale) { $locale = [System.IO.Path]::GetTempPath() }
    $dir = Join-Path (Join-Path $locale 'VM ClearCheck') 'monitor'
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { $null = New-Item -ItemType Directory -Path $dir -Force }
    $dir
}

# Osserva il PC per -Minuti minuti: un campione ogni -Intervallo secondi (minimo 10). Prima esegue la diagnosi rapida.
# Il CSV dei campioni va nella cartella di Get-CCCartellaMonitor (oppure in -Cartella).
function Invoke-CCNetMonitor {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateRange(1, 720)][int]$Minuti,
        [int]$Intervallo = 30,
        [string[]]$Siti,
        [string]$HostsPath,
        [string]$Cartella
    )
    if ($Intervallo -lt 10) { $Intervallo = 10 }
    $Ctx = New-CCNetContext -Siti $Siti -HostsPath $HostsPath
    Invoke-CCNetEsegui -Ctx $Ctx
    $cat = Get-CCTesto -Chiave 'rete.categoria.monitoraggio'
    if (-not $Cartella) { $Cartella = Get-CCCartellaMonitor }
    $nomePc = [string]$env:COMPUTERNAME
    $csv = Join-Path $Cartella ("monitor_{0}_{1}.csv" -f $nomePc, (Get-Date).ToString('yyyyMMdd-HHmmss'))
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [IO.File]::WriteAllText($csv, "ora;minuti_da_avvio;gateway_ms;internet_ms;dns_ms;tcp_ms;tls_ms;http_ms;connessioni;time_wait;esito;cambiamenti`r`n", $utf8)
    $rumore = '^(conhost|svchost|RuntimeBroker|backgroundTaskHost|dllhost|SearchProtocolHost|SearchFilterHost|WmiPrvSE|smartscreen|taskhostw|audiodg|WMIC|ping|netsh|sc|powershell|pwsh|cmd|consent|SearchApp|SearchHost|StartMenuExperienceHost|TextInputHost|ShellExperienceHost|MoUsoCoreWorker|TiWorker|TrustedInstaller|sppsvc|WUDFHost|CompPkgSrv|msiexec|rundll32|SgrmBroker|MpCmdRun|MsMpEng|NisSrv|ctfmon|Widgets|WidgetService|ApplicationFrameHost|SystemSettings|UserOOBEBroker|LockApp|smss|wermgr|WerFault|git|gpg-agent)$'
    $prima = Get-CCNetSnapshot -Ctx $Ctx
    $procPrima = @{}
    foreach ($proc in @(Get-Process -ErrorAction SilentlyContinue)) { $procPrima[$proc.ProcessName] = 1 }
    $campioni = New-Object System.Collections.ArrayList
    $eventi = New-Object System.Collections.ArrayList
    $fine = (Get-Date).AddMinutes($Minuti)
    $gwIp = [string]@($Ctx.Gateways | Where-Object { -not $_.vpn })[0].ip
    $primoSito = [string]$Ctx.Siti[0]
    while ((Get-Date) -lt $fine) {
        $t0 = Get-Date
        $snap = Get-CCNetSnapshot -Ctx $Ctx
        $cambi = @()
        foreach ($chiave in $snap.Keys) { if ([string]$snap[$chiave] -ne [string]$prima[$chiave]) { $cambi += (Get-CCTesto -Chiave 'rete.monitoraggio.cambiamento' -Valori @{ chiave = [string]$chiave; prima = [string]$prima[$chiave]; dopo = [string]$snap[$chiave] }) } }
        $procOra = @{}
        $nuovi = @()
        foreach ($proc in @(Get-Process -ErrorAction SilentlyContinue)) {
            $procOra[$proc.ProcessName] = 1
            if (-not $procPrima.ContainsKey($proc.ProcessName) -and $proc.ProcessName -notmatch $rumore) { $nuovi += $proc.ProcessName }
        }
        $nuovi = @($nuovi | Select-Object -Unique)
        if ($nuovi.Count) { $cambi += (Get-CCTesto -Chiave 'rete.monitoraggio.programmiAvviati' -Valori @{ programmi = ($nuovi -join ', ') }) }
        $procPrima = $procOra
        $prima = $snap
        $gms = -1
        if ($gwIp) { $gms = (Invoke-CCNetPing $gwIp 1 1000).Media }
        $ims = (Invoke-CCNetPing '1.1.1.1' 1 1500).Media
        $dms = -1
        try { $sw = [Diagnostics.Stopwatch]::StartNew(); $null = Resolve-DnsName -Name $primoSito -Type A -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction Stop; $dms = [int]$sw.ElapsedMilliseconds } catch { $dms = -1 }
        $sito = Test-CCNetSito -Sito ([string]$Ctx.Siti[$campioni.Count % @($Ctx.Siti).Count]) -Porta 443 -Timeout 8000
        $conn = @(Get-NetTCPConnection -ErrorAction SilentlyContinue)
        $twn = @($conn | Where-Object { $_.State -eq 'TimeWait' }).Count
        $esito = 'ok'
        if ($dms -lt 0) { $esito = Get-CCTesto -Chiave 'rete.monitoraggio.dnsFallito' }
        elseif ($sito.errore) { $esito = Get-CCTesto -Chiave 'rete.monitoraggio.sitoErrore' -Valori @{ sito = [string]$sito.sito; errore = [string]$sito.errore } }
        elseif (($sito.tcp_ms + $sito.tls_ms + $sito.http_ms) -gt 3000 -or $dms -gt 1000) { $esito = Get-CCTesto -Chiave 'rete.monitoraggio.lento' }
        $mb = -1
        if ($Ctx.Avvio) { $mb = [int](($t0 - $Ctx.Avvio).TotalMinutes) }
        $campione = [pscustomobject][ordered]@{ ora = $t0.ToString('HH:mm:ss'); minuti_da_avvio = $mb; gateway_ms = $gms; internet_ms = $ims; dns_ms = $dms; tcp_ms = $sito.tcp_ms; tls_ms = $sito.tls_ms; http_ms = $sito.http_ms; connessioni = $conn.Count; time_wait = $twn; esito = $esito; cambiamenti = ($cambi -join ' | ') }
        $null = $campioni.Add($campione)
        foreach ($cambio in $cambi) { $null = $eventi.Add([pscustomobject]@{ ora = $campione.ora; cosa = $cambio }) }
        [IO.File]::AppendAllText($csv, ((@($campione.PSObject.Properties | ForEach-Object { ([string]$_.Value) -replace ';', ',' }) -join ';') + "`r`n"), $utf8)
        $attesa = $Intervallo - ((Get-Date) - $t0).TotalSeconds
        if ($attesa -gt 0 -and (Get-Date).AddSeconds($attesa) -lt $fine) { Start-Sleep -Seconds ([int][math]::Ceiling($attesa)) }
        elseif ($attesa -gt 0) { break }
    }
    $Ctx.Dati.monitoraggio = [ordered]@{ campioni = @($campioni); cambiamenti = @($eventi); csv = $csv }
    $cattivi = @($campioni | Where-Object { $_.esito -ne 'ok' })
    if (-not $cattivi.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.monitoraggio.andamento.titolo') -Stato 'OK' -Msg (Get-CCTesto -Chiave 'rete.monitoraggio.andamento.ok' -Valori @{ n = $campioni.Count; minuti = $Minuti }) }
    else {
        $primoCattivo = $cattivi[0]
        $indice = $campioni.IndexOf($primoCattivo)
        $da = $campioni[[math]::Max(0, $indice - 2)].ora
        $prima2 = @($eventi | Where-Object { $_.ora -le $primoCattivo.ora -and $_.ora -ge $da })
        $det = Get-CCTesto -Chiave 'rete.monitoraggio.primoProblema' -Valori @{ ora = [string]$primoCattivo.ora }
        if ($primoCattivo.minuti_da_avvio -ge 0) { $det += (Get-CCTesto -Chiave 'rete.monitoraggio.primoProblemaDopoAvvio' -Valori @{ minuti = $primoCattivo.minuti_da_avvio }) }
        $det += (Get-CCTesto -Chiave 'rete.monitoraggio.primoProblemaEsito' -Valori @{ esito = [string]$primoCattivo.esito })
        if ($prima2.Count) { $det += "`n" + (Get-CCTesto -Chiave 'rete.monitoraggio.cambiatoPrima' -Valori @{ cambiamenti = (($prima2 | ForEach-Object { "$($_.ora)  $($_.cosa)" }) -join "`n") }) }
        else { $det += "`n" + (Get-CCTesto -Chiave 'rete.monitoraggio.nessunCambiamento') }
        $stato = 'WARN'
        if ($cattivi.Count -ge [math]::Max(2, $campioni.Count / 4)) { $stato = 'CRIT' }
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.monitoraggio.andamento.titolo') -Stato $stato -Msg (Get-CCTesto -Chiave 'rete.monitoraggio.andamento.problemi' -Valori @{ n = $cattivi.Count; totale = $campioni.Count }) -Det $det -Act (Get-CCTesto -Chiave 'rete.monitoraggio.andamento.azione')
    }
    if ($eventi.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.monitoraggio.cambiamenti.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.monitoraggio.cambiamenti.messaggio' -Valori @{ n = $eventi.Count }) -Det (($eventi | ForEach-Object { "$($_.ora)  $($_.cosa)" }) -join "`n") }
    $cn0 = $campioni[0].connessioni
    $cn1 = $campioni[$campioni.Count - 1].connessioni
    if ($campioni.Count -ge 4 -and $cn1 -gt (2 * [math]::Max(200, $cn0))) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit (Get-CCTesto -Chiave 'rete.monitoraggio.crescita.titolo') -Stato 'WARN' -Msg (Get-CCTesto -Chiave 'rete.monitoraggio.crescita.messaggio' -Valori @{ prima = $cn0; dopo = $cn1 }) -Act (Get-CCTesto -Chiave 'rete.monitoraggio.crescita.azione') }
    ConvertTo-CCNetDiagnosi -Ctx $Ctx
}

# ---------------------------------------------------------------- esecutori ---------------------------------------

function Get-CCNetProprieta {
    param($Oggetto, [string]$Nome)
    if ($null -eq $Oggetto) { return $null }
    $p = $Oggetto.PSObject.Properties[$Nome]
    if ($null -eq $p) { return $null }
    $p.Value
}

function Get-CCNetParametro {
    param($Azione, [string]$Nome, $Predefinito = $null)
    $par = $Azione.parametri
    if ($null -ne $par -and $par.PSObject.Properties[$Nome]) { return $par.$Nome }
    $Predefinito
}

function Invoke-CCNetComando {
    param([Parameter(Mandatory)][string]$Exe, [string[]]$Argomenti = @())
    $null = & $Exe @Argomenti
    if ($LASTEXITCODE -ne 0) { throw (Get-CCTesto -Chiave 'rete.comandoCodice' -Valori @{ exe = $Exe; codice = $LASTEXITCODE }) }
}

function Get-CCNetNameServer {
    param([string]$Guid, [switch]$Ipv6)
    $base = $script:CCNetChiaveTcpip
    if ($Ipv6) { $base = $base -replace 'Tcpip\\Parameters$', 'Tcpip6\Parameters' }
    if ($Guid -eq 'globale') { return [string](Get-CCNetValoreReg $base 'NameServer') }
    [string](Get-CCNetValoreReg "$base\Interfaces\$Guid" 'NameServer')
}

function Set-CCNetNameServerReg {
    param([string]$Guid, [string]$Valore, [switch]$Ipv6)
    $k = $script:CCNetChiaveTcpip
    if ($Ipv6) { $k = $k -replace 'Tcpip\\Parameters$', 'Tcpip6\Parameters' }
    if ($Guid -ne 'globale') { $k = "$k\Interfaces\$Guid" }
    if (-not (Test-Path -LiteralPath $k)) { return }
    if ($Valore) { $null = Set-ItemProperty -LiteralPath $k -Name 'NameServer' -Value $Valore -ErrorAction Stop }
    else { Remove-ItemProperty -LiteralPath $k -Name 'NameServer' -ErrorAction SilentlyContinue }
}

# --- Fotografia e ripristino degli indirizzi manuali (reset TCP/IP e Winsock) ---
# netsh int ip reset riscrive le chiavi TCP/IP: le schede con indirizzo manuale
# tornano in DHCP e il PC perde il suo indirizzo (successo sul PC di prova:
# netsh aveva restituito codice 1, ma il reset parziale era bastato). Prima del
# reset si fotografa la configurazione manuale di ogni scheda e subito dopo la
# si riapplica sempre, con verifica (il reset ha effetto solo dal riavvio: lo
# stato in funzione pre-riavvio non prova nulla). Al primo accesso dopo il
# riavvio la fotografia viene ricontrollata (Invoke-CCVerificaIpPostRiavvio).
# La fotografia sta anche nello stato di sessione: da Storico, "Annulla" la
# riapplica (il reset in se' non si annulla).

# Unico punto che chiama i cmdlet Net*: il resto e' trasformazione pura, cosi'
# fotografia, operazioni di ripristino e verifica si provano con dati finti.
# Niente Get-NetIPConfiguration (vedi Test-CCNetAdattatori): cmdlet granulari
# incrociati per InterfaceIndex.
function Get-CCNetDatiIpGrezzi {
    # Ogni raccolta e' protetta: un cmdlet assente o in errore da' un elenco
    # vuoto, mai un'eccezione (altrimenti l'azione sparisce dal piano).
    $raccogli = {
        param([scriptblock]$Chiamata)
        try { @(& $Chiamata) } catch { @() }
    }
    $schede = & $raccogli { Get-NetAdapter -ErrorAction Stop }
    $dnsRegistro = @{}
    foreach ($ad in $schede) {
        $guid = '{' + ([string]$ad.InterfaceGuid).Trim('{}') + '}'
        $dnsRegistro[$guid] = [pscustomobject][ordered]@{
            server4 = [string](Get-CCNetNameServer -Guid $guid)
            server6 = [string](Get-CCNetNameServer -Guid $guid -Ipv6)
        }
    }
    [pscustomobject][ordered]@{
        schede      = $schede
        interfacce4 = & $raccogli { Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop }
        interfacce6 = & $raccogli { Get-NetIPInterface -AddressFamily IPv6 -ErrorAction Stop }
        indirizzi4  = & $raccogli { Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop }
        indirizzi6  = & $raccogli { Get-NetIPAddress -AddressFamily IPv6 -ErrorAction Stop }
        rotte4      = & $raccogli { Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop }
        rotte6      = & $raccogli { Get-NetRoute -AddressFamily IPv6 -DestinationPrefix '::/0' -ErrorAction Stop }
        dns4        = & $raccogli { Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction Stop }
        dns6        = & $raccogli { Get-DnsClientServerAddress -AddressFamily IPv6 -ErrorAction Stop }
        dns_registro = $dnsRegistro
    }
}

# Trasformazione pura: dai dati grezzi alla fotografia da salvare in sessione.
# Entrano le schede attive e, per prudenza, anche quelle con configurazione
# manuale ma non collegate (il reset riscrive le chiavi di tutte).
function ConvertTo-CCNetFotografiaIp {
    param([Parameter(Mandatory)]$Dati)
    $schede = @()
    foreach ($ad in @($Dati.schede)) {
        if ($null -eq $ad) { continue }
        $indice = [int]$ad.InterfaceIndex
        $guid = '{' + ([string]$ad.InterfaceGuid).Trim('{}') + '}'
        $attiva = ([string]$ad.Status -eq 'Up')
        $dhcp4 = $true
        $if4 = @($Dati.interfacce4 | Where-Object { [int]$_.InterfaceIndex -eq $indice })[0]
        if ($if4) { $dhcp4 = ([string]$if4.Dhcp -eq 'Enabled') }
        $dhcp6 = $true
        $if6 = @($Dati.interfacce6 | Where-Object { [int]$_.InterfaceIndex -eq $indice })[0]
        if ($if6) { $dhcp6 = ([string]$if6.Dhcp -eq 'Enabled') }
        $ind4 = @($Dati.indirizzi4 | Where-Object { [int]$_.InterfaceIndex -eq $indice -and [string]$_.PrefixOrigin -eq 'Manual' } |
            ForEach-Object { [pscustomobject][ordered]@{ ip = [string]$_.IPAddress; prefisso = [int]$_.PrefixLength } })
        $ind6 = @($Dati.indirizzi6 | Where-Object { [int]$_.InterfaceIndex -eq $indice -and [string]$_.PrefixOrigin -eq 'Manual' } |
            ForEach-Object { [pscustomobject][ordered]@{ ip = [string]$_.IPAddress; prefisso = [int]$_.PrefixLength } })
        $gw4 = @($Dati.rotte4 | Where-Object { [int]$_.InterfaceIndex -eq $indice -and $_.NextHop -and [string]$_.NextHop -ne '0.0.0.0' } |
            ForEach-Object { [string]$_.NextHop } | Select-Object -Unique)
        $gw6 = @($Dati.rotte6 | Where-Object { [int]$_.InterfaceIndex -eq $indice -and $_.NextHop -and [string]$_.NextHop -ne '::' } |
            ForEach-Object { [string]$_.NextHop } | Select-Object -Unique)
        $dns4 = @()
        $d4 = @($Dati.dns4 | Where-Object { [int]$_.InterfaceIndex -eq $indice })[0]
        if ($d4) { $dns4 = @($d4.ServerAddresses | Where-Object { $_ } | ForEach-Object { [string]$_ }) }
        $dns6 = @()
        $d6 = @($Dati.dns6 | Where-Object { [int]$_.InterfaceIndex -eq $indice })[0]
        if ($d6) { $dns6 = @($d6.ServerAddresses | Where-Object { $_ } | ForEach-Object { [string]$_ }) }
        # DNS manuale = NameServer nel registro: Get-DnsClientServerAddress
        # restituisce anche quelli ricevuti dal DHCP.
        $dnsManuale4 = $false
        $dnsManuale6 = $false
        if ($Dati.dns_registro -and $Dati.dns_registro.ContainsKey($guid)) {
            $dnsManuale4 = -not [string]::IsNullOrWhiteSpace([string]$Dati.dns_registro[$guid].server4)
            $dnsManuale6 = -not [string]::IsNullOrWhiteSpace([string]$Dati.dns_registro[$guid].server6)
        }
        # Manuale = valori da proteggere: indirizzi con origine Manual o DNS
        # nel registro. Il solo DHCP disattivato non basta: su molte schede
        # (Wi-Fi, Bluetooth) l'IPv6 ha il DHCP disattivato di serie senza
        # nessun valore manuale, e nominarle nei messaggi produceva righe
        # vuote ("verificato: .").
        $manuale = $ind4.Count -gt 0 -or $ind6.Count -gt 0 -or $dnsManuale4 -or $dnsManuale6
        if (-not $attiva -and -not $manuale) { continue }
        $schede += [pscustomobject][ordered]@{
            nome = [string]$ad.Name; indice = $indice; guid = $guid; attiva = $attiva
            dhcp4 = $dhcp4; dhcp6 = $dhcp6
            indirizzi4 = $ind4; indirizzi6 = $ind6
            gateway4 = $gw4; gateway6 = $gw6
            dns4 = $dns4; dns6 = $dns6
            dns_manuale4 = $dnsManuale4; dns_manuale6 = $dnsManuale6
            manuale = $manuale
        }
    }
    [pscustomobject][ordered]@{ schede = @($schede) }
}

function Get-CCNetFotografiaIp {
    ConvertTo-CCNetFotografiaIp -Dati (Get-CCNetDatiIpGrezzi)
}

function Get-CCNetSchedeManuali {
    param($Fotografia)
    if ($null -eq $Fotografia) { return @() }
    @(@($Fotografia.schede) | Where-Object { $null -ne $_ -and [bool]$_.manuale })
}

# Fusione pura di piu' fotografie della stessa sessione: quando due reset si
# susseguono (Winsock poi TCP/IP), la fotografia del secondo puo' essere
# degradata se la riapplicazione del primo e' fallita (indirizzo gia' tolto,
# restano gateway e DNS). La verifica post-riavvio deve usare l'unione dei
# valori fotografati, mai l'ultima fotografia da sola: un indirizzo presente
# in una fotografia precedente non deve andare perso (difetto del
# 2026-12-10). Per scheda (indice): unione di indirizzi, gateway e DNS;
# DHCP considerato disattivato se una fotografia lo dichiara tale con valori
# manuali da proteggere.
function Merge-CCNetFotografieIp {
    param([Parameter(Mandatory)][AllowEmptyCollection()]$Fotografie)
    $perIndice = [ordered]@{}
    foreach ($foto in @($Fotografie)) {
        if ($null -eq $foto) { continue }
        foreach ($s in @($foto.schede)) {
            if ($null -eq $s) { continue }
            $indice = [int]$s.indice
            # Chiave stringa: con chiave intera l'OrderedDictionary
            # indicizza per posizione, non per chiave.
            $chiave = [string]$indice
            if (-not $perIndice.Contains($chiave)) {
                $perIndice[$chiave] = [ordered]@{
                    nome = [string]$s.nome; indice = $indice; guid = [string]$s.guid; attiva = [bool]$s.attiva
                    dhcp4 = $true; dhcp6 = $true
                    indirizzi4 = @(); indirizzi6 = @()
                    gateway4 = @(); gateway6 = @()
                    dns4 = @(); dns6 = @()
                    dns_manuale4 = $false; dns_manuale6 = $false
                    manuale = $false
                }
            }
            $m = $perIndice[$chiave]
            $m.nome = [string]$s.nome
            $m.guid = [string]$s.guid
            $m.attiva = [bool]$s.attiva
            foreach ($ind in @($s.indirizzi4)) {
                if (@($m.indirizzi4 | Where-Object { [string]$_.ip -eq [string]$ind.ip -and [int]$_.prefisso -eq [int]$ind.prefisso }).Count -eq 0) {
                    $m.indirizzi4 += [pscustomobject][ordered]@{ ip = [string]$ind.ip; prefisso = [int]$ind.prefisso }
                }
            }
            foreach ($ind in @($s.indirizzi6)) {
                if (@($m.indirizzi6 | Where-Object { [string]$_.ip -eq [string]$ind.ip -and [int]$_.prefisso -eq [int]$ind.prefisso }).Count -eq 0) {
                    $m.indirizzi6 += [pscustomobject][ordered]@{ ip = [string]$ind.ip; prefisso = [int]$ind.prefisso }
                }
            }
            foreach ($g in @($s.gateway4)) { if ($m.gateway4 -notcontains [string]$g) { $m.gateway4 += [string]$g } }
            foreach ($g in @($s.gateway6)) { if ($m.gateway6 -notcontains [string]$g) { $m.gateway6 += [string]$g } }
            foreach ($d in @($s.dns4)) { if ($m.dns4 -notcontains [string]$d) { $m.dns4 += [string]$d } }
            foreach ($d in @($s.dns6)) { if ($m.dns6 -notcontains [string]$d) { $m.dns6 += [string]$d } }
            if ([bool]$s.dns_manuale4) { $m.dns_manuale4 = $true }
            if ([bool]$s.dns_manuale6) { $m.dns_manuale6 = $true }
            if (-not [bool]$s.dhcp4 -and (@($s.indirizzi4).Count -or @($s.gateway4).Count -or [bool]$s.dns_manuale4)) { $m.dhcp4 = $false }
            if (-not [bool]$s.dhcp6 -and (@($s.indirizzi6).Count -or @($s.gateway6).Count -or [bool]$s.dns_manuale6)) { $m.dhcp6 = $false }
        }
    }
    $schede = @()
    foreach ($chiave in @($perIndice.Keys)) {
        $m = $perIndice[$chiave]
        $m.manuale = ($m.indirizzi4.Count -gt 0 -or $m.indirizzi6.Count -gt 0 -or $m.dns_manuale4 -or $m.dns_manuale6)
        $schede += [pscustomobject]$m
    }
    [pscustomobject][ordered]@{ schede = @($schede) }
}

# I valori manuali di una scheda in una riga, per messaggi ed errori onesti.
function Format-CCNetValoriManuali {
    param([Parameter(Mandatory)]$Scheda)
    $parti = @()
    $ind4 = @($Scheda.indirizzi4 | ForEach-Object { "$($_.ip)/$($_.prefisso)" })
    if ($ind4.Count) { $parti += 'IP ' + ($ind4 -join ', ') }
    $ind6 = @($Scheda.indirizzi6 | ForEach-Object { "$($_.ip)/$($_.prefisso)" })
    if ($ind6.Count) { $parti += 'IPv6 ' + ($ind6 -join ', ') }
    if (@($Scheda.gateway4).Count) { $parti += 'gateway ' + (@($Scheda.gateway4) -join ', ') }
    if (@($Scheda.gateway6).Count) { $parti += 'gateway IPv6 ' + (@($Scheda.gateway6) -join ', ') }
    $dns = @()
    if ([bool]$Scheda.dns_manuale4) { $dns += @($Scheda.dns4) }
    if ([bool]$Scheda.dns_manuale6) { $dns += @($Scheda.dns6) }
    if ($dns.Count) { $parti += 'DNS ' + ($dns -join ', ') }
    if ($parti.Count -eq 0) { return (Get-CCTesto -Chiave 'rete.scheda' -Valori @{ nome = [string]$Scheda.nome }) }
    Get-CCTesto -Chiave 'rete.schedaValori' -Valori @{ nome = [string]$Scheda.nome; valori = ($parti -join '; ') }
}

# Operazioni per riapplicare la fotografia, in ordine. Pura: chi le esegue e'
# Invoke-CCNetRipristinoSingolo, cosi' i test registrano le operazioni senza
# toccare la rete vera.
function Get-CCNetOperazioniRipristinoIp {
    param([Parameter(Mandatory)]$Fotografia)
    $ops = @()
    foreach ($s in @(Get-CCNetSchedeManuali -Fotografia $Fotografia)) {
        $indice = [int]$s.indice
        if (-not [bool]$s.dhcp4) {
            $ops += [pscustomobject][ordered]@{ tipo = 'dhcp-off'; indice = $indice; famiglia = 'IPv4' }
            $ops += [pscustomobject][ordered]@{ tipo = 'rimuovi-indirizzi'; indice = $indice; famiglia = 'IPv4' }
            $gw = @($s.gateway4)
            # Prima di riscrivere indirizzo+gateway vanno tolte le rotte
            # predefinite gia' presenti sulla scheda: New-NetIPAddress
            # -DefaultGateway fallisce con "Instance DefaultGateway already
            # exists" se la rotta in funzione esiste ancora (difetto trovato
            # sul campo il 2026-12-10: riapplicazione dopo il reset Winsock
            # fallita, indirizzo perso).
            if ($gw.Count -and @($s.indirizzi4).Count) {
                $ops += [pscustomobject][ordered]@{ tipo = 'rimuovi-rotte'; indice = $indice; famiglia = 'IPv4'; destinazione = '0.0.0.0/0' }
            }
            $primo = $true
            foreach ($ind in @($s.indirizzi4)) {
                $op = [ordered]@{ tipo = 'indirizzo'; indice = $indice; famiglia = 'IPv4'; ip = [string]$ind.ip; prefisso = [int]$ind.prefisso; gateway = '' }
                if ($primo -and $gw.Count) { $op.gateway = [string]$gw[0] }
                $ops += [pscustomobject]$op
                $primo = $false
            }
            foreach ($g in @($gw | Select-Object -Skip 1)) {
                $ops += [pscustomobject][ordered]@{ tipo = 'rotta'; indice = $indice; famiglia = 'IPv4'; destinazione = '0.0.0.0/0'; gateway = [string]$g }
            }
        }
        if (-not [bool]$s.dhcp6) {
            $ops += [pscustomobject][ordered]@{ tipo = 'dhcp-off'; indice = $indice; famiglia = 'IPv6' }
            $ops += [pscustomobject][ordered]@{ tipo = 'rimuovi-indirizzi'; indice = $indice; famiglia = 'IPv6' }
            $gw = @($s.gateway6)
            if ($gw.Count -and @($s.indirizzi6).Count) {
                $ops += [pscustomobject][ordered]@{ tipo = 'rimuovi-rotte'; indice = $indice; famiglia = 'IPv6'; destinazione = '::/0' }
            }
            $primo = $true
            foreach ($ind in @($s.indirizzi6)) {
                $op = [ordered]@{ tipo = 'indirizzo'; indice = $indice; famiglia = 'IPv6'; ip = [string]$ind.ip; prefisso = [int]$ind.prefisso; gateway = '' }
                if ($primo -and $gw.Count) { $op.gateway = [string]$gw[0] }
                $ops += [pscustomobject]$op
                $primo = $false
            }
            foreach ($g in @($gw | Select-Object -Skip 1)) {
                $ops += [pscustomobject][ordered]@{ tipo = 'rotta'; indice = $indice; famiglia = 'IPv6'; destinazione = '::/0'; gateway = [string]$g }
            }
        }
        $dns = @()
        if ([bool]$s.dns_manuale4) { $dns += @($s.dns4) }
        if ([bool]$s.dns_manuale6) { $dns += @($s.dns6) }
        if ($dns.Count) {
            $ops += [pscustomobject][ordered]@{ tipo = 'dns'; indice = $indice; server = @($dns | ForEach-Object { [string]$_ }) }
        }
    }
    @($ops)
}

# Verifica pura: cosa della fotografia manca nei dati di adesso.
function Test-CCNetFotografiaRipristinata {
    param([Parameter(Mandatory)]$Fotografia, [Parameter(Mandatory)]$Dati)
    $mancanti = @()
    foreach ($s in @(Get-CCNetSchedeManuali -Fotografia $Fotografia)) {
        $indice = [int]$s.indice
        if (-not [bool]$s.dhcp4) {
            $if4 = @($Dati.interfacce4 | Where-Object { [int]$_.InterfaceIndex -eq $indice })[0]
            if ($if4 -and [string]$if4.Dhcp -eq 'Enabled') { $mancanti += (Get-CCTesto -Chiave 'rete.verifica.dhcp4Attivo' -Valori @{ nome = [string]$s.nome }) }
            foreach ($ind in @($s.indirizzi4)) {
                $trovato = @($Dati.indirizzi4 | Where-Object { [int]$_.InterfaceIndex -eq $indice -and [string]$_.IPAddress -eq [string]$ind.ip -and [int]$_.PrefixLength -eq [int]$ind.prefisso }).Count -gt 0
                if (-not $trovato) { $mancanti += (Get-CCTesto -Chiave 'rete.verifica.indirizzoAssente' -Valori @{ nome = [string]$s.nome; indirizzo = "$($ind.ip)/$($ind.prefisso)" }) }
            }
            foreach ($g in @($s.gateway4)) {
                $trovato = @($Dati.rotte4 | Where-Object { [int]$_.InterfaceIndex -eq $indice -and [string]$_.NextHop -eq [string]$g }).Count -gt 0
                if (-not $trovato) { $mancanti += (Get-CCTesto -Chiave 'rete.verifica.gatewayAssente' -Valori @{ nome = [string]$s.nome; gateway = [string]$g }) }
            }
            # Gateway atteso ma nessun indirizzo nella fotografia: la
            # fotografia e' stata presa dopo che un reset precedente aveva
            # gia' tolto l'indirizzo (difetto del 2026-12-10: verifica
            # superata con soli gateway e DNS, indirizzo perso in silenzio).
            # Un gateway senza indirizzo non e' una configurazione
            # ripristinata: serve almeno un IPv4 valido sulla scheda.
            if (@($s.gateway4).Count -and @($s.indirizzi4).Count -eq 0) {
                $validi = @($Dati.indirizzi4 | Where-Object {
                    [int]$_.InterfaceIndex -eq $indice -and
                    [string]$_.IPAddress -notlike '169.254.*' -and
                    [string]$_.IPAddress -ne '0.0.0.0' -and
                    [string]$_.IPAddress
                })
                if ($validi.Count -eq 0) { $mancanti += (Get-CCTesto -Chiave 'rete.verifica.indirizzo4SenzaGateway' -Valori @{ nome = [string]$s.nome }) }
            }
        }
        if (-not [bool]$s.dhcp6) {
            $if6 = @($Dati.interfacce6 | Where-Object { [int]$_.InterfaceIndex -eq $indice })[0]
            if ($if6 -and [string]$if6.Dhcp -eq 'Enabled') { $mancanti += (Get-CCTesto -Chiave 'rete.verifica.dhcp6Attivo' -Valori @{ nome = [string]$s.nome }) }
            foreach ($ind in @($s.indirizzi6)) {
                $trovato = @($Dati.indirizzi6 | Where-Object { [int]$_.InterfaceIndex -eq $indice -and [string]$_.IPAddress -eq [string]$ind.ip -and [int]$_.PrefixLength -eq [int]$ind.prefisso }).Count -gt 0
                if (-not $trovato) { $mancanti += (Get-CCTesto -Chiave 'rete.verifica.indirizzoAssente' -Valori @{ nome = [string]$s.nome; indirizzo = "$($ind.ip)/$($ind.prefisso)" }) }
            }
            foreach ($g in @($s.gateway6)) {
                $trovato = @($Dati.rotte6 | Where-Object { [int]$_.InterfaceIndex -eq $indice -and [string]$_.NextHop -eq [string]$g }).Count -gt 0
                if (-not $trovato) { $mancanti += (Get-CCTesto -Chiave 'rete.verifica.gatewayAssente' -Valori @{ nome = [string]$s.nome; gateway = [string]$g }) }
            }
            if (@($s.gateway6).Count -and @($s.indirizzi6).Count -eq 0) {
                $globali = @($Dati.indirizzi6 | Where-Object {
                    [int]$_.InterfaceIndex -eq $indice -and
                    [string]$_.IPAddress -notlike 'fe80:*' -and
                    [string]$_.IPAddress -ne '::1' -and
                    [string]$_.IPAddress
                })
                if ($globali.Count -eq 0) { $mancanti += (Get-CCTesto -Chiave 'rete.verifica.indirizzo6SenzaGateway' -Valori @{ nome = [string]$s.nome }) }
            }
        }
        $dnsAttesi = @()
        if ([bool]$s.dns_manuale4) { $dnsAttesi += @($s.dns4 | ForEach-Object { [string]$_ }) }
        if ([bool]$s.dns_manuale6) { $dnsAttesi += @($s.dns6 | ForEach-Object { [string]$_ }) }
        if ($dnsAttesi.Count) {
            $dnsOra = @()
            foreach ($d in @($Dati.dns4) + @($Dati.dns6)) {
                if ([int]$d.InterfaceIndex -eq $indice) { $dnsOra += @($d.ServerAddresses | ForEach-Object { [string]$_ }) }
            }
            foreach ($srv in $dnsAttesi) {
                if ($dnsOra -notcontains $srv) { $mancanti += (Get-CCTesto -Chiave 'rete.verifica.dnsAssente' -Valori @{ nome = [string]$s.nome; server = [string]$srv }) }
            }
        }
    }
    @($mancanti)
}

# Esegue una singola operazione di ripristino con i cmdlet Net* (Windows).
function Invoke-CCNetRipristinoSingolo {
    param([Parameter(Mandatory)]$Operazione)
    $indice = [int]$Operazione.indice
    switch ([string]$Operazione.tipo) {
        'dhcp-off' {
            Set-NetIPInterface -InterfaceIndex $indice -AddressFamily ([string]$Operazione.famiglia) -Dhcp Disabled -ErrorAction Stop
        }
        'rimuovi-indirizzi' {
            $famiglia = [string]$Operazione.famiglia
            # Via gli indirizzi manuali e DHCP e anche gli APIPA (169.254.x.x,
            # l'indirizzo di emergenza quando la scheda resta senza IP): la
            # riapplicazione deve partire da una scheda pulita.
            $esistenti = @(Get-NetIPAddress -InterfaceIndex $indice -AddressFamily $famiglia -ErrorAction SilentlyContinue |
                Where-Object { [string]$_.PrefixOrigin -in 'Manual', 'Dhcp' -or [string]$_.IPAddress -like '169.254.*' })
            foreach ($e in $esistenti) {
                Remove-NetIPAddress -InterfaceIndex $indice -IPAddress ([string]$e.IPAddress) -Confirm:$false -ErrorAction Stop
            }
        }
        'indirizzo' {
            # Riscrittura vera, mai "gia' presente": dopo un reset netsh lo
            # stato in funzione mostra ancora il vecchio indirizzo fino al
            # riavvio, ma la configurazione persistente e' gia' azzerata.
            # Se l'indirizzo risulta presente si toglie e si reinserisce, cosi'
            # New-NetIPAddress lo scrive nella configurazione persistente.
            $presente = @(Get-NetIPAddress -InterfaceIndex $indice -AddressFamily ([string]$Operazione.famiglia) -ErrorAction SilentlyContinue |
                Where-Object { [string]$_.IPAddress -eq [string]$Operazione.ip })
            foreach ($p in $presente) {
                Remove-NetIPAddress -InterfaceIndex $indice -IPAddress ([string]$p.IPAddress) -Confirm:$false -ErrorAction Stop
            }
            $arg = @{ InterfaceIndex = $indice; IPAddress = [string]$Operazione.ip; PrefixLength = [int]$Operazione.prefisso; ErrorAction = 'Stop' }
            if ([string]$Operazione.gateway) { $arg.DefaultGateway = [string]$Operazione.gateway }
            $null = New-NetIPAddress @arg
        }
        'rimuovi-rotte' {
            # Fa spazio alla riscrittura di indirizzo+gateway: toglie le
            # rotte predefinite esistenti sulla scheda. L'assenza e' normale
            # (dopo un riavvio non ce ne sono) e un'eventuale rimozione
            # fallita non blocca qui: decide la verifica finale.
            $esistenti = @(Get-NetRoute -InterfaceIndex $indice -DestinationPrefix ([string]$Operazione.destinazione) -ErrorAction SilentlyContinue)
            foreach ($r in $esistenti) {
                Remove-NetRoute -InterfaceIndex $indice -DestinationPrefix ([string]$Operazione.destinazione) -NextHop ([string]$r.NextHop) -Confirm:$false -ErrorAction SilentlyContinue
            }
        }
        'rotta' {
            # Come per l'indirizzo: riscrittura vera, mai "gia' presente".
            $presente = @(Get-NetRoute -InterfaceIndex $indice -DestinationPrefix ([string]$Operazione.destinazione) -ErrorAction SilentlyContinue |
                Where-Object { [string]$_.NextHop -eq [string]$Operazione.gateway })
            foreach ($p in $presente) {
                Remove-NetRoute -InterfaceIndex $indice -DestinationPrefix ([string]$Operazione.destinazione) -NextHop ([string]$p.NextHop) -Confirm:$false -ErrorAction Stop
            }
            $null = New-NetRoute -InterfaceIndex $indice -DestinationPrefix ([string]$Operazione.destinazione) -NextHop ([string]$Operazione.gateway) -ErrorAction Stop
        }
        'dns' {
            Set-DnsClientServerAddress -InterfaceIndex $indice -ServerAddresses @($Operazione.server) -ErrorAction Stop
        }
        default { throw (Get-CCTesto -Chiave 'rete.ripristinoIp.operazioneSconosciuta' -Valori @{ operazione = [string]$Operazione.tipo }) }
    }
}

# Riapplica la fotografia e verifica. Con -Forza (dopo un reset netsh) la
# riapplicazione avviene SEMPRE: il reset ha effetto solo dal riavvio, quindi
# lo stato in funzione mostra ancora il vecchio indirizzo e una verifica
# "gia' presente" non prova nulla sulla configurazione persistente (difetto
# trovato sul campo il 2026-12-09: verifica superata a vuoto, dopo il riavvio
# scheda senza indirizzo). Senza -Forza (annullamento da Storico) se la
# configurazione e' gia' tutta presente non si tocca nulla. Se la verifica
# dopo la riapplicazione fallisce si ripete l'intera riapplicazione una
# seconda volta; poi errore onesto con i valori da reimpostare a mano.
function Restore-CCNetFotografiaIp {
    param(
        [Parameter(Mandatory)]$Fotografia,
        [switch]$Forza,
        [int]$TentativiVerifica = 3,
        [int]$PausaVerifica = 2,
        [int]$TentativiRiapplicazione = 2
    )
    Assert-CCNetFotografiaAmmessa -Fotografia $Fotografia
    $manuali = @(Get-CCNetSchedeManuali -Fotografia $Fotografia)
    if ($manuali.Count -eq 0) { return [pscustomobject][ordered]@{ messaggio = ''; schede = @() } }
    if (-not $Forza) {
        $mancanti = @(Test-CCNetFotografiaRipristinata -Fotografia $Fotografia -Dati (Get-CCNetDatiIpGrezzi))
        if ($mancanti.Count -eq 0) {
            $msg = ($manuali | ForEach-Object { Get-CCTesto -Chiave 'rete.ripristinoIp.giaPresente' -Valori @{ valori = (Format-CCNetValoriManuali $_) } }) -join ' '
            return [pscustomobject][ordered]@{ messaggio = $msg; schede = @($manuali | ForEach-Object { [string]$_.nome }) }
        }
    }
    $errori = @()
    $mancanti = @('da verificare')
    for ($tentativo = 1; $tentativo -le $TentativiRiapplicazione; $tentativo++) {
        $errori = @()
        foreach ($op in @(Get-CCNetOperazioniRipristinoIp -Fotografia $Fotografia)) {
            try { Invoke-CCNetRipristinoSingolo -Operazione $op }
            catch { $errori += (Get-CCTesto -Chiave 'rete.ripristinoIp.erroreOperazione' -Valori @{ operazione = [string]$op.tipo; indice = [string]$op.indice; errore = [string]$_.Exception.Message }) }
        }
        for ($t = 1; $t -le $TentativiVerifica; $t++) {
            $mancanti = @(Test-CCNetFotografiaRipristinata -Fotografia $Fotografia -Dati (Get-CCNetDatiIpGrezzi))
            if ($mancanti.Count -eq 0) { break }
            if ($t -lt $TentativiVerifica -and $PausaVerifica -gt 0) { Start-Sleep -Seconds $PausaVerifica }
        }
        if ($mancanti.Count -eq 0) { break }
        if ($tentativo -lt $TentativiRiapplicazione -and $PausaVerifica -gt 0) { Start-Sleep -Seconds $PausaVerifica }
    }
    if ($mancanti.Count -gt 0) {
        $valori = ($manuali | ForEach-Object { Format-CCNetValoriManuali $_ }) -join '; '
        $det = ($mancanti -join '; ')
        if ($errori.Count) { $det += (Get-CCTesto -Chiave 'rete.ripristinoIp.erroriDettaglio' -Valori @{ errori = ($errori -join '; ') }) }
        throw (Get-CCTesto -Chiave 'rete.ripristinoIp.nonRiuscito' -Valori @{ valori = $valori; dettaglio = $det })
    }
    $msg = ($manuali | ForEach-Object {
        $ind = @($_.indirizzi4 | ForEach-Object { [string]$_.ip }) + @($_.indirizzi6 | ForEach-Object { [string]$_.ip })
        if ($ind.Count) { Get-CCTesto -Chiave 'rete.ripristinoIp.riapplicato' -Valori @{ indirizzi = ($ind -join ', '); valori = (Format-CCNetValoriManuali $_) } }
        else { Get-CCTesto -Chiave 'rete.ripristinoIp.configurazioneRiapplicata' -Valori @{ valori = (Format-CCNetValoriManuali $_) } }
    }) -join ' '
    [pscustomobject][ordered]@{ messaggio = $msg; schede = @($manuali | ForEach-Object { [string]$_.nome }) }
}

# --- Verifica dell'indirizzo manuale dopo il riavvio -------------------------
# Il reset netsh ha effetto solo dal riavvio: la verifica immediata dopo la
# riapplicazione non puo' vedere l'esito finale. Al primo accesso successivo
# (attivita' della misura dopo) la fotografia salvata in sessione viene
# ricontrollata scheda per scheda:
# - valori fotografati presenti: nessuna azione;
# - scheda in DHCP con un indirizzo valido: la configurazione e' cambiata
#   (volontariamente o per scelta dell'utente): si segnala soltanto, non si
#   forza mai il manuale sopra una configurazione funzionante;
# - scheda senza indirizzo valido (APIPA o nessun IPv4) o in manuale senza
#   l'indirizzo fotografato: l'indirizzo e' andato perso, si riapplica la
#   fotografia e si avvisa in chiaro.
# Le discrepanze sui soli DNS (indirizzo a posto) si segnalano soltanto:
# cambiare i DNS e' una scelta frequente e legittima.

# Indirizzi IPv4 "veri" di una scheda nei dati grezzi: esclusi APIPA
# (169.254.0.0/16, l'indirizzo di emergenza) e 0.0.0.0.
function Get-CCNetIp4Validi {
    param([Parameter(Mandatory)]$Dati, [Parameter(Mandatory)][int]$Indice)
    @($Dati.indirizzi4 | Where-Object {
        [int]$_.InterfaceIndex -eq $Indice -and
        [string]$_.IPAddress -notlike '169.254.*' -and
        [string]$_.IPAddress -ne '0.0.0.0' -and
        [string]$_.IPAddress
    } | ForEach-Object { [string]$_.IPAddress })
}

# Decisione pura per una scheda fotografata: ok, segnala o riapplica.
function Get-CCNetDecisionePostRiavvio {
    param([Parameter(Mandatory)]$Scheda, [Parameter(Mandatory)]$Dati)
    $indice = [int]$Scheda.indice
    $trovata = @($Dati.schede | Where-Object { $null -ne $_ -and [int]$_.InterfaceIndex -eq $indice }).Count -gt 0
    if (-not $trovata) {
        return [pscustomobject][ordered]@{ decisione = 'segnala'; motivo = (Get-CCTesto -Chiave 'rete.verificaRiavvio.schedaNonTrovata' -Valori @{ nome = [string]$Scheda.nome }) }
    }
    $fotoSingola = [pscustomobject][ordered]@{ schede = @($Scheda) }
    $mancanti = @(Test-CCNetFotografiaRipristinata -Fotografia $fotoSingola -Dati $Dati)
    if ($mancanti.Count -eq 0) {
        return [pscustomobject][ordered]@{ decisione = 'ok'; motivo = '' }
    }
    $ind4Foto = @($Scheda.indirizzi4)
    $ind6Foto = @($Scheda.indirizzi6)
    if ($ind4Foto.Count -gt 0) {
        $if4 = @($Dati.interfacce4 | Where-Object { [int]$_.InterfaceIndex -eq $indice })[0]
        $dhcpOra = ($if4 -and [string]$if4.Dhcp -eq 'Enabled')
        $validi = @(Get-CCNetIp4Validi -Dati $Dati -Indice $indice)
        if ($dhcpOra -and $validi.Count -gt 0) {
            return [pscustomobject][ordered]@{ decisione = 'segnala'; motivo = (Get-CCTesto -Chiave 'rete.verificaRiavvio.dhcpValido' -Valori @{ nome = [string]$Scheda.nome; indirizzi = ($validi -join ', ') }) }
        }
        return [pscustomobject][ordered]@{ decisione = 'riapplica'; motivo = ($mancanti -join '; ') }
    }
    if ($ind6Foto.Count -gt 0) {
        $globali = @($Dati.indirizzi6 | Where-Object {
            [int]$_.InterfaceIndex -eq $indice -and [string]$_.IPAddress -notlike 'fe80:*' -and [string]$_.IPAddress -ne '::1'
        })
        if ($globali.Count -gt 0) {
            return [pscustomobject][ordered]@{ decisione = 'segnala'; motivo = (Get-CCTesto -Chiave 'rete.verificaRiavvio.ipv6Diverso' -Valori @{ nome = [string]$Scheda.nome }) }
        }
        return [pscustomobject][ordered]@{ decisione = 'riapplica'; motivo = ($mancanti -join '; ') }
    }
    # Solo DNS manuali fotografati e indirizzo a posto: si segnala soltanto.
    [pscustomobject][ordered]@{ decisione = 'segnala'; motivo = ($mancanti -join '; ') }
}

# Verifica post-riavvio di una fotografia intera. Restituisce esito
# (ok | ripristinato | segnalato | errore) e messaggio per l'utente.
function Invoke-CCVerificaIpPostRiavvio {
    param([Parameter(Mandatory)]$Fotografia)
    Assert-CCNetFotografiaAmmessa -Fotografia $Fotografia
    $manuali = @(Get-CCNetSchedeManuali -Fotografia $Fotografia)
    if ($manuali.Count -eq 0) {
        return [pscustomobject][ordered]@{ esito = 'ok'; messaggio = '' }
    }
    $dati = Get-CCNetDatiIpGrezzi
    $daRiapplicare = @()
    $segnalazioni = @()
    foreach ($s in $manuali) {
        $decisione = Get-CCNetDecisionePostRiavvio -Scheda $s -Dati $dati
        switch ([string]$decisione.decisione) {
            'riapplica' { $daRiapplicare += $s }
            'segnala' { $segnalazioni += [pscustomobject][ordered]@{ scheda = $s; motivo = [string]$decisione.motivo } }
        }
    }
    $messaggi = @()
    $esito = 'ok'
    if ($daRiapplicare.Count -gt 0) {
        $valori = ($daRiapplicare | ForEach-Object { Format-CCNetValoriManuali $_ }) -join '; '
        try {
            $null = Restore-CCNetFotografiaIp -Fotografia ([pscustomobject][ordered]@{ schede = @($daRiapplicare) }) -Forza
            $esito = 'ripristinato'
            $messaggi += (Get-CCTesto -Chiave 'rete.verificaRiavvio.ripristinato' -Valori @{ valori = $valori })
        }
        catch {
            $esito = 'errore'
            $messaggi += (Get-CCTesto -Chiave 'rete.verificaRiavvio.nonRipristinato' -Valori @{ valori = $valori; dettaglio = [string]$_.Exception.Message })
        }
    }
    foreach ($seg in $segnalazioni) {
        if ($esito -eq 'ok') { $esito = 'segnalato' }
        $messaggi += (Get-CCTesto -Chiave 'rete.verificaRiavvio.segnalato' -Valori @{ motivo = [string]$seg.motivo; valori = (Format-CCNetValoriManuali $seg.scheda) })
    }
    if ($esito -eq 'ok') {
        $valori = ($manuali | ForEach-Object { Format-CCNetValoriManuali $_ }) -join '; '
        $messaggi += (Get-CCTesto -Chiave 'rete.verificaRiavvio.presente' -Valori @{ valori = $valori })
    }
    [pscustomobject][ordered]@{ esito = $esito; messaggio = ($messaggi -join ' ') }
}

# Difesa al ripristino: la fotografia arriva dal file di sessione, che da
# amministratore non decide valori arbitrari. Indirizzi, gateway e DNS devono
# essere IP validi della famiglia giusta, con conteggi limitati.
function Assert-CCNetFotografiaAmmessa {
    param($Fotografia)
    if ($null -eq $Fotografia) { throw (Get-CCTesto -Chiave 'rete.fotografia.mancante') }
    $schede = @($Fotografia.schede)
    if ($schede.Count -gt 64) { throw (Get-CCTesto -Chiave 'rete.fotografia.troppeSchede') }
    $rxGuid = '^\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}$'
    foreach ($s in $schede) {
        if ($null -eq $s) { throw (Get-CCTesto -Chiave 'rete.fotografia.schedaVuota') }
        $indice = 0
        if (-not [int]::TryParse([string]$s.indice, [ref]$indice) -or $indice -le 0) { throw (Get-CCTesto -Chiave 'rete.fotografia.indiceNonValido' -Valori @{ indice = [string]$s.indice }) }
        if ([string]$s.guid -notmatch $rxGuid) { throw (Get-CCTesto -Chiave 'rete.fotografia.guidNonValido' -Valori @{ guid = [string]$s.guid }) }
        if ([string]$s.nome -match '[\x00-\x1f\x7f]' -or ([string]$s.nome).Length -gt 256) { throw (Get-CCTesto -Chiave 'rete.fotografia.nomeNonValido') }
        foreach ($famiglia in @(@{ ind = 'indirizzi4'; gw = 'gateway4'; dns = 'dns4'; max = 32; inet = [System.Net.Sockets.AddressFamily]::InterNetwork },
                @{ ind = 'indirizzi6'; gw = 'gateway6'; dns = 'dns6'; max = 128; inet = [System.Net.Sockets.AddressFamily]::InterNetworkV6 })) {
            $ind = @($s.($famiglia.ind))
            if ($ind.Count -gt 32) { throw (Get-CCTesto -Chiave 'rete.fotografia.troppiIndirizzi') }
            foreach ($i in $ind) {
                $ip = $null
                if (-not [System.Net.IPAddress]::TryParse([string]$i.ip, [ref]$ip) -or $ip.AddressFamily -ne $famiglia.inet) { throw (Get-CCTesto -Chiave 'rete.fotografia.ipNonValido' -Valori @{ ip = [string]$i.ip }) }
                $pref = 0
                if (-not [int]::TryParse([string]$i.prefisso, [ref]$pref) -or $pref -lt 0 -or $pref -gt $famiglia.max) { throw (Get-CCTesto -Chiave 'rete.fotografia.prefissoNonValido' -Valori @{ prefisso = [string]$i.prefisso }) }
            }
            foreach ($g in @($s.($famiglia.gw))) {
                $ip = $null
                if (-not [System.Net.IPAddress]::TryParse([string]$g, [ref]$ip) -or $ip.AddressFamily -ne $famiglia.inet) { throw (Get-CCTesto -Chiave 'rete.fotografia.gatewayNonValido' -Valori @{ gateway = [string]$g }) }
            }
            $dns = @($s.($famiglia.dns))
            if ($dns.Count -gt 16) { throw (Get-CCTesto -Chiave 'rete.fotografia.troppiDns') }
            foreach ($d in $dns) {
                $ip = $null
                if (-not [System.Net.IPAddress]::TryParse([string]$d, [ref]$ip) -or $ip.AddressFamily -ne $famiglia.inet) { throw (Get-CCTesto -Chiave 'rete.fotografia.dnsNonValido' -Valori @{ dns = [string]$d }) }
            }
        }
    }
}

# Proxy WinHTTP fotografato per intero (server + eccezioni) dal blob di
# registro, per poterlo ripristinare dopo l'azzeramento.
function Get-CCNetWinHttpProxyDettaglio {
    foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\Connections', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Internet Settings\Connections') {
        $b = Get-CCNetValoreReg $k 'WinHttpSettings'
        if ($b -and $b.Length -ge 16) {
            $len = [BitConverter]::ToInt32($b, 12)
            if ($len -gt 0 -and (16 + $len) -le $b.Length) {
                $server = [Text.Encoding]::ASCII.GetString($b, 16, $len)
                $bypass = ''
                $pos = 16 + $len
                if (($pos + 4) -le $b.Length) {
                    $lenB = [BitConverter]::ToInt32($b, $pos)
                    if ($lenB -gt 0 -and ($pos + 4 + $lenB) -le $b.Length) { $bypass = [Text.Encoding]::ASCII.GetString($b, $pos + 4, $lenB) }
                }
                return [pscustomobject][ordered]@{ server = $server; bypass = $bypass }
            }
        }
    }
    [pscustomobject][ordered]@{ server = ''; bypass = '' }
}

# Come Invoke-CCNetComando ma restituisce il codice invece di lanciare: serve
# per netsh int ip reset, che restituisce spesso 1 pur avendo resettato.
function Invoke-CCNetComandoCodice {
    param([Parameter(Mandatory)][string]$Exe, [string[]]$Argomenti = @())
    $null = & $Exe @Argomenti
    [int]$LASTEXITCODE
}

# Reset con fotografia: fotografa, resetta, riapplica SEMPRE (con -Forza:
# dopo netsh lo stato in funzione non prova nulla, vedi
# Restore-CCNetFotografiaIp) e verifica gli indirizzi manuali. Senza
# indirizzi manuali il comportamento e' quello di prima (un codice diverso
# da 0 e' un errore). Con indirizzi manuali riapplicati e verificati, un
# codice diverso da 0 diventa un avviso onesto, non un errore.
function Invoke-CCNetResetConFotografia {
    param([Parameter(Mandatory)][string[]]$Argomenti)
    $foto = Get-CCNetFotografiaIp
    $wake = @(Get-CCWakeFotografia)
    # Senza fotografia non si resetta: non si puo' sapere se un indirizzo
    # manuale andrebbe perso.
    if (@($foto.schede).Count -eq 0) {
        throw (Get-CCTesto -Chiave 'rete.reset.fotografiaNonRiuscita')
    }
    $codice = Invoke-CCNetComandoCodice -Exe 'netsh.exe' -Argomenti $Argomenti
    Restore-CCWakeFotografia -Fotografia $wake
    $manuali = @(Get-CCNetSchedeManuali -Fotografia $foto)
    if ($manuali.Count -eq 0) {
        if ($codice -ne 0) { throw (Get-CCTesto -Chiave 'rete.reset.netshCodice' -Valori @{ codice = [string]$codice }) }
        return $null
    }
    $dettaglio = Restore-CCNetFotografiaIp -Fotografia $foto -Forza
    Restore-CCWakeFotografia -Fotografia $wake
    if ($codice -ne 0) {
        $dettaglio | Add-Member -NotePropertyName 'avviso' -NotePropertyValue (Get-CCTesto -Chiave 'rete.reset.netshAvviso' -Valori @{ codice = [string]$codice })
    }
    $dettaglio
}

function Get-CCNetStatoOperazione {
    param($Azione)
    $op = [string](Get-CCNetParametro $Azione 'operazione')
    switch ($op) {
        'reset-ip' {
            return [pscustomobject][ordered]@{ operazione = $op; ip = (Get-CCNetFotografiaIp); wake = @(Get-CCWakeFotografia) }
        }
        'reset-winsock' {
            return [pscustomobject][ordered]@{ operazione = $op; ip = (Get-CCNetFotografiaIp); wake = @(Get-CCWakeFotografia) }
        }
        'reset-winhttp' {
            return [pscustomobject][ordered]@{ operazione = $op; winhttp = (Get-CCNetWinHttpProxyDettaglio) }
        }
        'proxy-utente-off' {
            $k = [string](Get-CCNetParametro $Azione 'chiave' $script:CCNetChiaveProxy)
            $abilitato = Get-CCNetValoreReg $k 'ProxyEnable'
            if ($null -ne $abilitato) { $abilitato = [int]$abilitato }
            $server = Get-CCNetValoreReg $k 'ProxyServer'
            if ($null -ne $server) { $server = [string]$server }
            $pac = Get-CCNetValoreReg $k 'AutoConfigURL'
            if ($null -ne $pac) { $pac = [string]$pac }
            return [pscustomobject][ordered]@{ operazione = $op; abilitato = $abilitato; server = $server; pac = $pac }
        }
        'hosts-pulisci' {
            $p = [string](Get-CCNetParametro $Azione 'percorso')
            if (Test-Path -LiteralPath $p) {
                return [pscustomobject][ordered]@{ operazione = $op; percorso = $p; esiste = $true; base64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($p)) }
            }
            return [pscustomobject][ordered]@{ operazione = $op; percorso = $p; esiste = $false; base64 = '' }
        }
        'hosts-percorso' {
            $k = [string](Get-CCNetParametro $Azione 'chiave' $script:CCNetChiaveTcpip)
            $esiste = $false
            $valore = $null
            $tipo = ''
            try {
                $chiave = Get-Item -LiteralPath $k -ErrorAction Stop
                if ($chiave.GetValueNames() -contains 'DataBasePath') {
                    $esiste = $true
                    $valore = [string]$chiave.GetValue('DataBasePath', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    $tipo = [string]$chiave.GetValueKind('DataBasePath')
                }
            }
            catch { $esiste = $false }
            return [pscustomobject][ordered]@{ operazione = $op; chiave = $k; esiste = $esiste; valore = $valore; tipo = $tipo }
        }
        'dns-dhcp' {
            $voci = @()
            foreach ($guid in @(Get-CCNetParametro $Azione 'interfacce' @())) {
                $voci += [pscustomobject][ordered]@{ guid = [string]$guid; server = @((Get-CCNetNameServer -Guid ([string]$guid)) -split '[ ,]+' | Where-Object { $_ }); server6 = @((Get-CCNetNameServer -Guid ([string]$guid) -Ipv6) -split '[ ,]+' | Where-Object { $_ }) }
            }
            return [pscustomobject][ordered]@{ operazione = $op; interfacce = $voci }
        }
        default { return [pscustomobject][ordered]@{ operazione = $op } }
    }
}

function Invoke-CCNetApplica {
    param($Azione)
    $op = [string](Get-CCNetParametro $Azione 'operazione')
    switch ($op) {
        'flush-dns' { Invoke-CCNetComando -Exe 'ipconfig.exe' -Argomenti @('/flushdns') }
        'flush-arp' { Invoke-CCNetComando -Exe 'netsh.exe' -Argomenti @('interface', 'ip', 'delete', 'arpcache') }
        'reset-winhttp' { Invoke-CCNetComando -Exe 'netsh.exe' -Argomenti @('winhttp', 'reset', 'proxy') }
        'reset-winsock' { Invoke-CCNetResetConFotografia -Argomenti @('winsock', 'reset') }
        'reset-ip' { Invoke-CCNetResetConFotografia -Argomenti @('int', 'ip', 'reset') }
        'proxy-utente-off' {
            $k = [string](Get-CCNetParametro $Azione 'chiave' $script:CCNetChiaveProxy)
            if (-not (Test-Path -LiteralPath $k)) { $null = New-Item -Path $k -Force -ErrorAction Stop }
            $null = Set-ItemProperty -LiteralPath $k -Name 'ProxyEnable' -Value 0 -Type DWord -ErrorAction Stop
            Remove-ItemProperty -LiteralPath $k -Name 'ProxyServer' -ErrorAction SilentlyContinue
            Remove-ItemProperty -LiteralPath $k -Name 'AutoConfigURL' -ErrorAction SilentlyContinue
        }
        'hosts-pulisci' {
            $p = [string](Get-CCNetParametro $Azione 'percorso')
            $righe = @(Get-CCNetParametro $Azione 'righe' @() | ForEach-Object { [string]$_ })
            $tieni = @(Get-Content -LiteralPath $p -ErrorAction Stop | Where-Object { $righe -notcontains [string]$_ })
            [IO.File]::WriteAllLines($p, [string[]]$tieni, (New-Object System.Text.ASCIIEncoding))
        }
        'hosts-percorso' {
            $k = [string](Get-CCNetParametro $Azione 'chiave' $script:CCNetChiaveTcpip)
            if (-not (Test-Path -LiteralPath $k)) { $null = New-Item -Path $k -Force -ErrorAction Stop }
            $null = Set-ItemProperty -LiteralPath $k -Name 'DataBasePath' -Value '%SystemRoot%\System32\drivers\etc' -Type ExpandString -ErrorAction Stop
        }
        'dns-dhcp' {
            foreach ($guid in @(Get-CCNetParametro $Azione 'interfacce' @())) {
                $g = [string]$guid
                if ($g -eq 'globale') { Set-CCNetNameServerReg -Guid 'globale' -Valore ''; Set-CCNetNameServerReg -Guid 'globale' -Valore '' -Ipv6; continue }
                $scheda = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceGuid -eq $g })[0]
                if ($scheda) { Set-DnsClientServerAddress -InterfaceIndex $scheda.ifIndex -ResetServerAddresses -ErrorAction Stop }
                else { Set-CCNetNameServerReg -Guid $g -Valore ''; Set-CCNetNameServerReg -Guid $g -Valore '' -Ipv6 }
            }
        }
        default { throw (Get-CCTesto -Chiave 'rete.operazioneSconosciuta' -Valori @{ operazione = $op }) }
    }
}

function Restore-CCNetOperazione {
    param($Azione, $Stato)
    $op = [string](Get-CCNetParametro $Azione 'operazione')
    if ($null -eq $Stato) { return }
    if ($Stato.PSObject.Properties['wake']) { Restore-CCWakeFotografia -Fotografia @($Stato.wake) }
    switch ($op) {
        'proxy-utente-off' {
            $k = [string](Get-CCNetParametro $Azione 'chiave' $script:CCNetChiaveProxy)
            if (-not (Test-Path -LiteralPath $k)) { $null = New-Item -Path $k -Force -ErrorAction Stop }
            if ($null -eq $Stato.abilitato) { Remove-ItemProperty -LiteralPath $k -Name 'ProxyEnable' -ErrorAction SilentlyContinue }
            else { $null = Set-ItemProperty -LiteralPath $k -Name 'ProxyEnable' -Value ([int]$Stato.abilitato) -Type DWord -ErrorAction Stop }
            if ($null -eq $Stato.server) { Remove-ItemProperty -LiteralPath $k -Name 'ProxyServer' -ErrorAction SilentlyContinue }
            else { $null = Set-ItemProperty -LiteralPath $k -Name 'ProxyServer' -Value ([string]$Stato.server) -Type String -ErrorAction Stop }
            if ($null -eq $Stato.pac) { Remove-ItemProperty -LiteralPath $k -Name 'AutoConfigURL' -ErrorAction SilentlyContinue }
            else { $null = Set-ItemProperty -LiteralPath $k -Name 'AutoConfigURL' -Value ([string]$Stato.pac) -Type String -ErrorAction Stop }
        }
        'hosts-pulisci' {
            $p = [string]$Stato.percorso
            if ($Stato.esiste) { [IO.File]::WriteAllBytes($p, [Convert]::FromBase64String([string]$Stato.base64)) }
            elseif (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force -ErrorAction Stop }
        }
        'hosts-percorso' {
            $k = [string]$Stato.chiave
            if (-not $Stato.esiste) {
                if (Test-Path -LiteralPath $k) { Remove-ItemProperty -LiteralPath $k -Name 'DataBasePath' -ErrorAction SilentlyContinue }
                return
            }
            if (-not (Test-Path -LiteralPath $k)) { $null = New-Item -Path $k -Force -ErrorAction Stop }
            $tipo = 'String'
            if ([string]$Stato.tipo -eq 'ExpandString') { $tipo = 'ExpandString' }
            $null = Set-ItemProperty -LiteralPath $k -Name 'DataBasePath' -Value ([string]$Stato.valore) -Type $tipo -ErrorAction Stop
        }
        'dns-dhcp' {
            foreach ($voce in @($Stato.interfacce)) {
                $server4 = @($voce.server | Where-Object { $_ } | ForEach-Object { [string]$_ })
                $server6 = @()
                if ($voce.PSObject.Properties['server6']) { $server6 = @($voce.server6 | Where-Object { $_ } | ForEach-Object { [string]$_ }) }
                $server = @($server4) + @($server6)
                if ($server.Count -eq 0) { continue }
                $g = [string]$voce.guid
                if ($g -eq 'globale') {
                    if ($server4.Count) { Set-CCNetNameServerReg -Guid 'globale' -Valore ($server4 -join ',') }
                    if ($server6.Count) { Set-CCNetNameServerReg -Guid 'globale' -Valore ($server6 -join ',') -Ipv6 }
                    continue
                }
                $scheda = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceGuid -eq $g })[0]
                if ($scheda) { Set-DnsClientServerAddress -InterfaceIndex $scheda.ifIndex -ServerAddresses $server -ErrorAction Stop }
                else {
                    if ($server4.Count) { Set-CCNetNameServerReg -Guid $g -Valore ($server4 -join ',') }
                    if ($server6.Count) { Set-CCNetNameServerReg -Guid $g -Valore ($server6 -join ',') -Ipv6 }
                }
            }
        }
        'reset-ip' {
            $foto = Get-CCNetProprieta $Stato 'ip'
            if ($null -eq $foto) { throw (Get-CCTesto -Chiave 'rete.reset.fotografiaMancante' -Valori @{ reset = 'TCP/IP' }) }
            # Solo schede in DHCP: la configurazione fotografata e' gia' quella
            # attuale, non c'e' nulla da riapplicare (il reset in se' resta).
            if (@(Get-CCNetSchedeManuali -Fotografia $foto).Count -eq 0) { return }
            $null = Restore-CCNetFotografiaIp -Fotografia $foto
        }
        'reset-winsock' {
            $foto = Get-CCNetProprieta $Stato 'ip'
            if ($null -eq $foto) { throw (Get-CCTesto -Chiave 'rete.reset.fotografiaMancante' -Valori @{ reset = 'Winsock' }) }
            if (@(Get-CCNetSchedeManuali -Fotografia $foto).Count -eq 0) { return }
            $null = Restore-CCNetFotografiaIp -Fotografia $foto
        }
        'reset-winhttp' {
            $w = Get-CCNetProprieta $Stato 'winhttp'
            $server = ''
            $bypass = ''
            if ($null -ne $w) { $server = [string](Get-CCNetProprieta $w 'server'); $bypass = [string](Get-CCNetProprieta $w 'bypass') }
            if (-not $server) { throw (Get-CCTesto -Chiave 'rete.reset.proxyMancante') }
            $arg = @('winhttp', 'set', 'proxy', "proxy-server=`"$server`"")
            if ($bypass) { $arg += "bypass-list=`"$bypass`"" }
            $codice = Invoke-CCNetComandoCodice -Exe 'netsh.exe' -Argomenti $arg
            if ($codice -ne 0) { throw (Get-CCTesto -Chiave 'rete.reset.netshProxyCodice' -Valori @{ codice = [string]$codice; server = [string]$server }) }
        }
        default { return }
    }
}

# 'rete': reversibile. flush-dns e flush-arp non hanno nulla da ripristinare (le memorie si riempiono da sole).
Register-CCExecutor -Tipo 'rete' -Reversibile $true `
    -GetState { param($Azione) Get-CCNetStatoOperazione -Azione $Azione } `
    -Apply { param($Azione) Invoke-CCNetApplica -Azione $Azione } `
    -Restore { param($Azione, $Stato) Restore-CCNetOperazione -Azione $Azione -Stato $Stato } `
    -Esiste { param($Azione) $true } `
    -IsDone { param($Azione, $Stato) $false }

# 'rete-reset': il reset in se' non si annulla, ma l'annullamento riapplica la
# fotografia salvata in sessione (indirizzi manuali per TCP/IP e Winsock,
# proxy per WinHTTP); senza fotografia il ripristino lo dice con un errore
# onesto invece di fingere. Sempre livello avanzata.
Register-CCExecutor -Tipo 'rete-reset' -Reversibile $true `
    -GetState { param($Azione) Get-CCNetStatoOperazione -Azione $Azione } `
    -Apply { param($Azione) Invoke-CCNetApplica -Azione $Azione } `
    -Restore { param($Azione, $Stato) Restore-CCNetOperazione -Azione $Azione -Stato $Stato } `
    -Esiste { param($Azione) $true } `
    -IsDone { param($Azione, $Stato) $false }

Register-CCPlanSource -Nome 'rete' -Source { param($Profilo, $Modalita) New-CCNetAzioni -Modalita $Modalita }
