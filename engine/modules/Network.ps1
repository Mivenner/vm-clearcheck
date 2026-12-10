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
            if ($k -ine $script:CCNetChiaveProxy) { throw "chiave del proxy non ammessa: $k" }
        }
        'hosts-pulisci' {
            $ammesso = Get-CCNetHostsPredefinito
            $p = [string](Get-CCNetParametro $Azione 'percorso')
            if (-not (Test-CCNetStessoPercorso $p $ammesso)) { throw "file hosts non ammesso: $p" }
            if ($null -ne $Stato -and -not (Test-CCNetStessoPercorso ([string]$Stato.percorso) $ammesso)) { throw "file hosts non ammesso: $($Stato.percorso)" }
        }
        'hosts-percorso' {
            $ammessa = Get-CCNetTcpipPredefinita
            $k = [string](Get-CCNetParametro $Azione 'chiave' $script:CCNetChiaveTcpip)
            if ($k -ine $ammessa) { throw "chiave Tcpip non ammessa: $k" }
            if ($null -ne $Stato -and [string]$Stato.chiave -ine $ammessa) { throw "chiave Tcpip non ammessa: $($Stato.chiave)" }
        }
        'dns-dhcp' {
            $rx = '^(globale|\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\})$'
            $guid = @(@(Get-CCNetParametro $Azione 'interfacce' @()) | ForEach-Object { [string]$_ })
            if ($null -ne $Stato) { $guid += @(@($Stato.interfacce) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_.guid }) }
            foreach ($g in $guid) { if ($g -notmatch $rx) { throw "interfaccia di rete non valida: $g" } }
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
                    if ($v.Length -gt 1024 -or $v -match '["\x00-\x1f\x7f]') { throw "proxy WinHTTP non valido al ripristino: $nome" }
                }
            }
        }
        default { throw "operazione di rete non ammessa al ripristino: $op" }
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
    catch { Add-CCNetRisultato -Ctx $Ctx -Cat $Nome -Tit 'Controllo non completato' -Stato 'NA' -Msg ([string]$_.Exception.Message) }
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
    if (-not $addr) { $o.errore = 'nome non risolto'; return [pscustomobject]$o }
    $o.ip = $addr.ToString()
    $tcp = New-Object System.Net.Sockets.TcpClient($addr.AddressFamily)
    try {
        $sw.Restart()
        $conn = $tcp.ConnectAsync($addr, $Porta)
        $fatto = $false
        try { $fatto = $conn.Wait($Timeout) } catch { $fatto = $false }
        if (-not $fatto -or -not $tcp.Connected) { $o.errore = 'connessione TCP non riuscita'; return [pscustomobject]$o }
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
            if ($o.tls_ms -lt 0) { $o.errore = 'TLS non riuscito: ' + $_.Exception.GetBaseException().Message }
            else { $o.errore = 'nessuna risposta HTTP: ' + $_.Exception.GetBaseException().Message }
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
    $testo = 'diretto'
    if ($abilitato -eq 1 -and $server) { $testo = "proxy $server" }
    if ($pac) { $testo += " | PAC $pac" }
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
    $cat = 'Sistema'
    if (Test-CCAdmin) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Permessi' -Stato 'OK' -Msg 'eseguito come amministratore' }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Permessi' -Stato 'INFO' -Msg 'eseguito senza diritti di amministratore: alcuni controlli sono parziali' -Act 'Per il controllo completo: aprire lo strumento come amministratore' }
    if ($Ctx.Avvio) {
        $su = (Get-Date) - $Ctx.Avvio
        $Ctx.Dati.avvio = $Ctx.Avvio.ToString('yyyy-MM-dd HH:mm:ss')
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Ultimo avvio' -Stato 'INFO' -Msg ("{0} (acceso da {1}g {2}h {3}m)" -f $Ctx.Avvio.ToString('dd/MM/yyyy HH:mm'), $su.Days, $su.Hours, $su.Minutes)
    }
    $fs = Get-CCNetValoreReg 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled'
    if ($fs -eq 1) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Avvio rapido' -Stato 'INFO' -Msg 'attivo: lo spegnimento non riavvia davvero driver e rete' -Act 'Se i problemi spariscono con "Riavvia" ma non con "Arresta", disattivare l''avvio rapido' }
    if ($Ctx.Dominio) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Dominio' -Stato 'INFO' -Msg "PC in dominio $($Ctx.DominioNome): proxy e criteri possono essere impostati dall'azienda" }
}

function Test-CCNetAdattatori {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'Adattatori e gateway'
    # Niente Get-NetIPConfiguration: su alcune macchine (schede multiple o
    # virtuali, es. runner windows-2025) la sua proprieta' NetAdapter arriva
    # come array e la costruzione dell'oggetto lancia "Exception setting
    # NetAdapter", facendo fallire l'intera sezione. Si usano i cmdlet
    # granulari incrociati per InterfaceIndex: Get-NetAdapter,
    # Get-NetIPAddress, Get-NetRoute, Get-DnsClientServerAddress.
    $attive = @{}
    foreach ($a in @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })) { $attive[[int]$a.InterfaceIndex] = $a }
    if (-not $attive.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Schede di rete' -Stato 'CRIT' -Msg 'nessuna scheda di rete collegata' -Act 'Controllare cavo/Wi-Fi e driver della scheda'; return }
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
        $det = "Descrizione: $($ad.InterfaceDescription)`nIPv4: $ip4`nGateway: $gw`nDNS: $dns`nVelocita': $($ad.LinkSpeed)  MAC: $($ad.MacAddress)"
        $isVpn = ($ad.InterfaceDescription -match $script:CCNetVpnRx -or $alias -match $script:CCNetVpnRx)
        $stato = 'OK'
        $msg = "$ip4"
        $act = ''
        if ($ip4 -match '169\.254\.') { $stato = 'CRIT'; $msg = "$ip4 - indirizzo automatico APIPA: il DHCP non risponde"; $act = 'Controllare router/DHCP; ipconfig /renew' }
        elseif (-not $ip4) { $stato = 'INFO'; $msg = 'nessun indirizzo IPv4' }
        if ($isVpn) { $msg = "VPN o scheda virtuale attiva - $msg"; if ($stato -eq 'OK') { $stato = 'INFO' } }
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit $alias -Stato $stato -Msg $msg -Det $det -Act $act
        if ($gateway.ContainsKey($k)) {
            foreach ($g in @($gateway[$k] | Select-Object -Unique)) { $null = $Ctx.Gateways.Add([pscustomobject]@{ ip = $g; ifindex = $k; alias = $alias; vpn = $isVpn }) }
        }
    }
    $rotte = @(Get-CCNetRotteDefault)
    if ($rotte.Count -gt 1) {
        $det = ($rotte | ForEach-Object { "$($_.NextHop) via $($_.InterfaceAlias) (metrica $($_.RouteMetric))" }) -join "`n"
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Uscite verso Internet' -Stato 'WARN' -Msg "$($rotte.Count) gateway predefiniti contemporaneamente: il traffico puo' alternarsi tra le connessioni" -Det $det -Act 'Lasciare una sola connessione attiva (es. scollegare il Wi-Fi quando c''e'' il cavo) o sistemare le metriche'
    }
    elseif ($rotte.Count -eq 1) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Uscita verso Internet' -Stato 'OK' -Msg "$($rotte[0].NextHop) via $($rotte[0].InterfaceAlias)" }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Uscita verso Internet' -Stato 'CRIT' -Msg 'nessun gateway predefinito IPv4' -Act 'Controllare la configurazione IP o il DHCP' }
    $divise = @(Get-NetRoute -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.DestinationPrefix -in '0.0.0.0/1', '128.0.0.0/1' })
    if ($divise.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Route di VPN' -Stato 'INFO' -Msg "tutto il traffico e' forzato in una VPN ($($divise[0].InterfaceAlias))" -Det (($divise | ForEach-Object { "$($_.DestinationPrefix) -> $($_.NextHop) $($_.InterfaceAlias)" }) -join "`n") }

    # gateway: MAC e possibili duplicati (ARP spoofing)
    $gw0 = @($Ctx.Gateways | Where-Object { -not $_.vpn })[0]
    if ($gw0) {
        $null = Invoke-CCNetPing $gw0.ip 1 500
        $vicino = Get-NetNeighbor -IPAddress $gw0.ip -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($vicino -and $vicino.LinkLayerAddress -and $vicino.LinkLayerAddress -notmatch '^(00-){5}00$') {
            $dup = @(Get-NetNeighbor -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.LinkLayerAddress -eq $vicino.LinkLayerAddress -and $_.IPAddress -ne $gw0.ip -and $_.InterfaceIndex -eq $vicino.InterfaceIndex })
            if ($dup.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'MAC del gateway' -Stato 'WARN' -Msg "il MAC del gateway ($($vicino.LinkLayerAddress)) risponde anche per altri indirizzi" -Det (($dup | ForEach-Object { $_.IPAddress }) -join ', ') -Act 'Possibile ARP spoofing, oppure il router ha piu'' indirizzi: verificare con il tecnico di rete' }
            else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'MAC del gateway' -Stato 'OK' -Msg "$($gw0.ip) = $($vicino.LinkLayerAddress)" }
        }
    }
    # risparmio energetico sulle schede: classico "dopo qualche minuto non va"
    $pm = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' } | ForEach-Object { Get-NetAdapterPowerManagement -Name $_.Name -ErrorAction SilentlyContinue } | Where-Object { $_ -and [string]$_.AllowComputerToTurnOffDevice -eq 'Enabled' })
    if ($pm.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Risparmio energia schede' -Stato 'WARN' -Msg "Windows puo' spegnere la scheda per risparmiare energia: $(($pm | ForEach-Object { $_.Name }) -join ', ')" -Act 'Disattivarlo con l''azione dedicata (causa tipica di cali dopo qualche minuto)' }
    try {
        $lease = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True AND DHCPEnabled=True' -ErrorAction Stop | Where-Object { $_.DHCPLeaseExpires -and $_.DHCPLeaseObtained }
        foreach ($voce in $lease) {
            $durata = ($voce.DHCPLeaseExpires - $voce.DHCPLeaseObtained).TotalMinutes
            if ($durata -gt 0 -and $durata -lt 60) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Lease DHCP' -Stato 'WARN' -Msg ("{0}: il DHCP assegna l'indirizzo per soli {1} minuti" -f $voce.Description, [int]$durata) -Act 'Lease molto brevi possono causare interruzioni: controllare il server DHCP' }
        }
    }
    catch { Write-Verbose 'lease non disponibili' }
}

function Test-CCNetProxy {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'Proxy'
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
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Proxy di sistema (utente)' -Stato 'CRIT' -Msg "il traffico passa da un proxy locale: $server" -Det "Eccezioni: $eccezioni" -Act 'Tipico di adware o programmi che intercettano il traffico; se non lo riconoscete: disattivarlo con l''azione dedicata'
            $Ctx.Fix.Proxy = $true
            $Ctx.Fix.ProxyMotivo = "proxy locale $server"
        }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Proxy di sistema (utente)' -Stato 'WARN' -Msg "proxy attivo: $server" -Det "Eccezioni: $eccezioni" -Act 'Va bene solo se e'' il proxy aziendale; altrimenti disattivarlo da Impostazioni > Rete > Proxy' }
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Proxy di sistema (utente)' -Stato 'OK' -Msg 'nessun proxy manuale' }
    if ($pac) {
        $pacTxt = ''
        try {
            if ($pac -match '^https?://') { $pacTxt = (Invoke-WebRequest -Uri $pac -UseBasicParsing -TimeoutSec 4 -ErrorAction Stop).Content }
            elseif ($pac -match '^file://') { $pacTxt = Get-Content -LiteralPath (([uri]$pac).LocalPath) -Raw -ErrorAction Stop }
        }
        catch { $pacTxt = "(non scaricabile: $($_.Exception.Message))" }
        $sospetto = ($pac -match '^file://' -or $pac -match '(127\.|localhost)' -or $pacTxt -match 'PROXY\s+(127\.|localhost)')
        if ($sospetto) { $Ctx.Fix.Proxy = $true; $Ctx.Fix.ProxyMotivo = "script PAC sospetto $pac" }
        $stato = 'WARN'
        if ($sospetto) { $stato = 'CRIT' }
        $anteprima = (($pacTxt -split "`n") | Select-Object -First 15) -join "`n"
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Script di configurazione (PAC)' -Stato $stato -Msg "il browser decide il proxy con lo script $pac" -Det $anteprima -Act 'Se non e'' aziendale e'' un dirottamento: rimuoverlo con l''azione dedicata'
    }
    if ($autodetect -and -not $Ctx.SoloFix) {
        $wpad = Resolve-CCNetV4 'wpad' 2000
        if ($wpad) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Rilevamento automatico (WPAD)' -Stato 'WARN' -Msg "attivo e il nome 'wpad' risponde ($wpad): qualcuno in rete distribuisce una configurazione proxy" -Act 'Se non e'' voluto, disattivare "Rileva automaticamente impostazioni" (Impostazioni > Rete > Proxy)' }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Rilevamento automatico (WPAD)' -Stato 'INFO' -Msg "attivo, nessun server WPAD trovato (puo' rallentare l'apertura delle prime pagine)" }
    }
    if ($Ctx.SoloFix) { return }
    foreach ($chiave in 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\Internet Settings', 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\Internet Settings') {
        if (Test-Path -LiteralPath $chiave) {
            $voce = Get-ItemProperty -LiteralPath $chiave -ErrorAction SilentlyContinue
            $valori = ($voce.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' } | ForEach-Object { "$($_.Name) = $($_.Value)" }) -join "`n"
            if ($valori) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Criteri proxy (Group Policy)' -Stato 'INFO' -Msg "impostazioni imposte da criterio in $chiave" -Det $valori }
        }
    }
    $wh = Get-CCNetWinHttpProxy
    $Ctx.Fix.WinHttp = $false
    if ($wh) {
        if ($wh -match '(127\.|localhost)') { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Proxy WinHTTP (servizi e Windows Update)' -Stato 'CRIT' -Msg "proxy locale: $wh" -Act 'Azzerare il proxy dei servizi di Windows (azione dedicata: netsh winhttp reset proxy)'; $Ctx.Fix.WinHttp = $true }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Proxy WinHTTP (servizi e Windows Update)' -Stato 'WARN' -Msg "proxy impostato: $wh" -Act 'Se non e'' aziendale: netsh winhttp reset proxy' }
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Proxy WinHTTP (servizi e Windows Update)' -Stato 'OK' -Msg 'accesso diretto' }
    $envp = @()
    foreach ($ambito in 'User', 'Machine') { foreach ($nome in 'HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY') { $val = [Environment]::GetEnvironmentVariable($nome, $ambito); if ($val) { $envp += "$ambito $nome=$val" } } }
    if ($envp.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Variabili d''ambiente proxy' -Stato 'WARN' -Msg 'alcuni programmi usano questo proxy' -Det ($envp -join "`n") -Act 'Rimuoverle da Sistema > Variabili d''ambiente se non volute' }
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
                foreach ($prop in @((Get-ItemProperty -LiteralPath $forza).PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' })) { $bp += "$($browser.n) $alveare estensione imposta: $($prop.Value)" }
            }
        }
    }
    $ffp = Join-Path $env:ProgramFiles 'Mozilla Firefox\distribution\policies.json'
    if (Test-Path -LiteralPath $ffp) { $bp += "Firefox policies.json presente: $ffp" }
    if ($bp.Count) {
        $stato = 'WARN'
        if ($Ctx.Dominio) { $stato = 'INFO' }
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Criteri dei browser' -Stato $stato -Msg 'proxy, ricerca, pagina iniziale o estensioni imposti da criterio' -Det ($bp -join "`n") -Act 'Su un PC non aziendale sono tipici dei dirottatori del browser: AdwCleaner li rimuove'
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Criteri dei browser' -Stato 'OK' -Msg 'nessun criterio su proxy, ricerca o estensioni' }
}

function Test-CCNetHosts {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'Registro e dirottamenti'
    $dbp = [string](Get-CCNetValoreReg $Ctx.TcpipKey 'DataBasePath')
    $Ctx.Fix.DbPath = $false
    if ($dbp -and ([Environment]::ExpandEnvironmentVariables($dbp).TrimEnd('\') -ne (Join-Path $env:SystemRoot 'System32\drivers\etc'))) {
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Percorso del file hosts' -Stato 'CRIT' -Msg "Windows legge il file hosts da una cartella non standard: $dbp" -Act 'Ripristinare %SystemRoot%\System32\drivers\etc con l''azione dedicata'
        $Ctx.Fix.DbPath = $true
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Percorso del file hosts' -Stato 'OK' -Msg 'standard' }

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
                if (Test-CCNetLoopback $ip) { if ($dominio -match $grandi) { $warn += "$ip $dominio  (bloccato)" } }
                elseif (Test-CCNetIpPrivato $ip) { $info += "$ip $dominio" }
                elseif ($dominio -match $grandi) { $crit += "$ip $dominio  (DIROTTATO)"; if ($righeCrit -notcontains [string]$riga) { $righeCrit += [string]$riga } }
                else { $warn += "$ip $dominio  (indirizzo pubblico forzato)" }
            }
        }
        $Ctx.Fix.HostsRighe = @($righeCrit)
        if ($crit.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'File hosts' -Stato 'CRIT' -Msg "$($crit.Count) siti noti mandati verso indirizzi diversi da quelli reali" -Det ($crit -join "`n") -Act 'Rimuovere le righe con l''azione dedicata (si salva una copia del file)' }
        elseif ($warn.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'File hosts' -Stato 'WARN' -Msg "$($voci.Count) voci, $($warn.Count) da verificare" -Det ($warn -join "`n") -Act 'Se non le avete inserite voi, cancellarle dal file hosts' }
        elseif ($voci.Count -gt 500) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'File hosts' -Stato 'INFO' -Msg "$($voci.Count) voci: sembra una lista di blocco pubblicita' (puo' rallentare la risoluzione dei nomi)" }
        elseif ($voci.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'File hosts' -Stato 'INFO' -Msg "$($voci.Count) voci locali" -Det ($info -join "`n") }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'File hosts' -Stato 'OK' -Msg 'pulito (solo commenti)' }
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'File hosts' -Stato 'INFO' -Msg 'file hosts assente (non e'' un problema)' }
}

function Test-CCNetDnsStatici {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'Registro e dirottamenti'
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
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'DNS impostati a mano' -Stato 'CRIT' -Msg "server DNS pubblici sconosciuti: $(($ignoti | ForEach-Object { $_.dns } | Select-Object -Unique) -join ', ')" -Det $det -Act 'Se non li avete scelti voi e'' un dirottamento DNS: l''azione dedicata li rimette automatici (DHCP)'
            $Ctx.Fix.DnsIf = @($ignoti | ForEach-Object { $_.guid } | Select-Object -Unique)
        }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'DNS impostati a mano' -Stato 'INFO' -Msg 'DNS statici, tutti locali o pubblici noti' -Det $det }
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'DNS impostati a mano' -Stato 'OK' -Msg 'nessuno: DNS dal DHCP' }
}

function Test-CCNetWinsock {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'Registro e dirottamenti'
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
    $cattivi = @($cattivi | Select-Object -Unique)
    $Ctx.Fix.Winsock = ($cattivi.Count -gt 0)
    if ($cattivi.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Catalogo Winsock' -Stato 'WARN' -Msg "$($cattivi.Count) componenti non di Windows agganciati allo stack di rete" -Det ($cattivi -join "`n") -Act 'Possono essere antivirus/VPN legittimi o malware. Se non li riconoscete: azione di reset di Winsock (poi riavvio)' }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Catalogo Winsock' -Stato 'OK' -Msg 'solo componenti di Windows' }

    $pr = Get-Item -LiteralPath "$($Ctx.TcpipKey)\PersistentRoutes" -ErrorAction SilentlyContinue
    if ($pr -and $pr.ValueCount) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Route persistenti' -Stato 'WARN' -Msg "$($pr.ValueCount) route aggiunte in modo permanente" -Det (($pr.GetValueNames()) -join "`n") -Act 'Formato: rete,maschera,gateway,metrica. Se non volute: route delete <rete>' }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Route persistenti' -Stato 'OK' -Msg 'nessuna' }

    try {
        $nrpt = @(Get-DnsClientNrptPolicy -ErrorAction Stop)
        if ($nrpt.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Regole DNS (NRPT)' -Stato 'INFO' -Msg "$($nrpt.Count) regole: alcuni domini usano DNS diversi (normale con VPN aziendali)" -Det (($nrpt | ForEach-Object { "$($_.Namespace) -> $($_.NameServers -join ',')" }) -join "`n") }
    }
    catch { Write-Verbose 'NRPT non disponibile' }
}

function Test-CCNetOperazionePropria {
    # True solo per l'operazione MisuraDopo di VM ClearCheck stessa: percorso e
    # nome esatti E script -File uguale al clearcheck.ps1 di questo motore.
    # Un'imitazione con lo stesso nome ma script diverso resta segnalata.
    param(
        [string]$TaskPath,
        [string]$TaskName,
        [string]$Arguments,
        [string]$PercorsoMotore
    )
    if ($TaskPath -ne '\VM ClearCheck\' -or $TaskName -ne 'MisuraDopo') { return $false }
    if (-not $Arguments -or -not $PercorsoMotore) { return $false }
    $m = [regex]::Match($Arguments, '(?i)-File\s+"([^"]+)"|-File\s+(\S+)')
    if (-not $m.Success) { return $false }
    $script = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }
    $norm = {
        param([string]$p)
        ([Environment]::ExpandEnvironmentVariables($p.Trim().Trim('"')) -replace '/', '\').ToLowerInvariant()
    }
    (& $norm $script) -eq (& $norm $PercorsoMotore)
}

function Test-CCNetAvvioSospetto {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'Registro e dirottamenti'
    $wl = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    $shell = [string](Get-CCNetValoreReg $wl 'Shell')
    $userinit = [string](Get-CCNetValoreReg $wl 'Userinit')
    $wlBad = @()
    if ($shell -and $shell.Trim() -notmatch '^(explorer\.exe)$') { $wlBad += "Shell = $shell" }
    if ($userinit -and $userinit.Trim().TrimEnd(',') -notmatch '(?i)^[a-z]:\\windows\\system32\\userinit\.exe$') { $wlBad += "Userinit = $userinit" }
    $ai = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows'
    if ((Get-CCNetValoreReg $ai 'LoadAppInit_DLLs') -eq 1 -and [string](Get-CCNetValoreReg $ai 'AppInit_DLLs')) { $wlBad += "AppInit_DLLs = $(Get-CCNetValoreReg $ai 'AppInit_DLLs')" }
    if ($wlBad.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Avvio di Windows (Winlogon)' -Stato 'CRIT' -Msg 'programmi agganciati all''accesso di Windows' -Det ($wlBad -join "`n") -Act 'Tipico di malware: scansione con Malwarebytes / Microsoft Defender offline' }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Avvio di Windows (Winlogon)' -Stato 'OK' -Msg 'Shell e Userinit standard' }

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
                $voce = "Esecuzione automatica: $($file.FullName)"
                $esecuzioni += $voce
                if ($file.Extension -match '(?i)\.(vbs|js|hta|bat|cmd|ps1)$') { $sospetti += $voce }
            }
        }
    }
    $Ctx.Dati.avvio_automatico = $esecuzioni
    if ($sospetti.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Programmi all''avvio' -Stato 'CRIT' -Msg "$($sospetti.Count) voci con comandi sospetti (script nascosti, download, modifica rete)" -Det ($sospetti -join "`n") -Act 'Verificare e rimuovere con Autoruns (Microsoft Sysinternals) o Gestione attivita'' > Avvio' }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Programmi all''avvio' -Stato 'INFO' -Msg "$($esecuzioni.Count) programmi partono all'accesso: sono i primi sospettati se la rete peggiora qualche minuto dopo l'avvio" -Det ($esecuzioni -join "`n") }

    try {
        $attivita = @(Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and $_.State -ne 'Disabled' })
        $percorsoMotore = Join-Path (Split-Path $PSScriptRoot -Parent) 'clearcheck.ps1'
        $tsos = @()
        $ttutte = @()
        foreach ($task in $attivita) {
            foreach ($az in @($task.Actions)) {
                if (-not $az.Execute) { continue }
                $linea = "$($task.TaskPath)$($task.TaskName): $($az.Execute) $($az.Arguments)"
                $ttutte += $linea
                if (Test-CCNetOperazionePropria -TaskPath ([string]$task.TaskPath) -TaskName ([string]$task.TaskName) -Arguments ([string]$az.Arguments) -PercorsoMotore $percorsoMotore) { continue }
                if ($linea -match $rx) { $tsos += $linea }
            }
        }
        if ($tsos.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Operazioni pianificate' -Stato 'CRIT' -Msg "$($tsos.Count) operazioni con comandi sospetti" -Det ($tsos -join "`n") -Act 'Controllarle in Utilita'' di pianificazione e disabilitare quelle sconosciute' }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Operazioni pianificate' -Stato 'INFO' -Msg "$($ttutte.Count) operazioni non Microsoft attive, nessuna con comandi sospetti" -Det ($ttutte -join "`n") }
    }
    catch { Write-Verbose 'operazioni pianificate non leggibili' }
}

function Test-CCNetCertificati {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'Registro e dirottamenti'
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
    if ($mitm | Where-Object { $_ -like 'CRIT|*' }) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Certificati radice' -Stato 'CRIT' -Msg 'certificati noti per intercettare il traffico HTTPS (adware)' -Det $elenco -Act 'Rimuoverli da certlm.msc / certmgr.msc e disinstallare il programma che li ha messi' }
    elseif ($mitm | Where-Object { $_ -like 'WARN|*' }) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Certificati radice' -Stato 'WARN' -Msg 'certificati di programmi di analisi del traffico (Fiddler, Burp...)' -Det $elenco -Act 'Se non li usate, rimuoverli: possono leggere il traffico HTTPS' }
    elseif ($mitm.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Certificati radice' -Stato 'INFO' -Msg 'antivirus o firewall aziendale ispezionano il traffico HTTPS' -Det $elenco }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Certificati radice' -Stato 'OK' -Msg 'nessun certificato di intercettazione conosciuto' }

    try {
        $fw = @(Get-NetFirewallProfile -ErrorAction Stop | Where-Object { -not $_.Enabled })
        if ($fw.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Firewall di Windows' -Stato 'WARN' -Msg "disattivato per i profili: $(($fw | ForEach-Object { $_.Name }) -join ', ')" -Act 'Riattivarlo, salvo che ci sia un altro firewall' }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Firewall di Windows' -Stato 'OK' -Msg 'attivo su tutti i profili' }
    }
    catch { Write-Verbose 'firewall non leggibile' }
}

function Test-CCNetRegistro {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'Registro e dirottamenti'
    foreach ($funzione in 'Test-CCNetHosts', 'Test-CCNetDnsStatici', 'Test-CCNetWinsock', 'Test-CCNetAvvioSospetto', 'Test-CCNetCertificati') {
        Invoke-CCNetSection -Ctx $Ctx -Nome $cat -Funzione $funzione
    }
}

function Test-CCNetServizi {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'Servizi e filtri di rete'
    $svc = @(Get-CimInstance Win32_Service -ErrorAction Stop)
    $perNome = @{}
    foreach ($servizio in $svc) { $perNome[$servizio.Name] = $servizio }
    $hasWifi = [bool](Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.PhysicalMediaType -match '802\.11' -or $_.InterfaceDescription -match '(?i)wi-?fi|wireless|802\.11' })
    $essenziali = [ordered]@{
        'Dhcp' = 'Client DHCP'; 'Dnscache' = 'Client DNS'; 'NlaSvc' = 'Riconoscimento posizione rete'; 'nsi' = 'Interfaccia archivio di rete'
        'LanmanWorkstation' = 'Workstation'; 'BFE' = 'Base Filtering Engine'; 'mpssvc' = 'Windows Defender Firewall'; 'Wcmsvc' = 'Gestione connessioni Windows'
        'netprofm' = 'Servizio elenco reti'; 'WinHttpAutoProxySvc' = 'Rilevamento automatico proxy WinHTTP'
    }
    if ($hasWifi) { $essenziali['WlanSvc'] = 'Configurazione automatica WLAN' }
    $problemi = @()
    $attivi = 0
    foreach ($nome in $essenziali.Keys) {
        $servizio = $perNome[$nome]
        if (-not $servizio) { continue }
        if ($servizio.StartMode -eq 'Disabled') { $problemi += "CRIT|$($essenziali[$nome]) ($nome) e' DISATTIVATO" }
        elseif ($servizio.State -ne 'Running' -and $nome -notin 'WinHttpAutoProxySvc', 'netprofm') { $problemi += "WARN|$($essenziali[$nome]) ($nome) e' fermo (avvio: $($servizio.StartMode))" }
        else { $attivi++ }
    }
    $elenco = (($problemi | ForEach-Object { $_.Substring(5) }) -join "`n")
    if ($problemi | Where-Object { $_ -like 'CRIT|*' }) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Servizi essenziali di rete' -Stato 'CRIT' -Msg 'servizi necessari alla rete disattivati' -Det $elenco -Act 'Riportarli ad Automatico da services.msc (qualche "ottimizzatore" li disattiva per errore)' }
    elseif ($problemi.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Servizi essenziali di rete' -Stato 'WARN' -Msg 'servizi di rete fermi' -Det $elenco -Act 'Avviarli da services.msc o riavviare il PC' }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Servizi essenziali di rete' -Stato 'OK' -Msg "$attivi servizi essenziali attivi" }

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
        if ($firma -ne 'Valid' -and $firma -ne 'n/d') { $senzaFirma += "$linea  (firma: $firma)" }
        if ("$($servizio.Name) $($servizio.DisplayName) $exe" -match $script:CCNetServiziRx) { $direte += $linea }
    }
    $Ctx.Dati.servizi_terzi = $terzi
    if ($senzaFirma.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Servizi senza firma valida' -Stato 'WARN' -Msg "$($senzaFirma.Count) servizi di terzi in esecuzione senza firma digitale valida" -Det ($senzaFirma -join "`n") -Act 'Verificare che siano programmi conosciuti; in caso di dubbio caricare il file su virustotal.com' }
    if ($direte.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Servizi che toccano la rete' -Stato 'INFO' -Msg 'servizi di terzi legati a proxy, VPN o filtri del traffico: candidati principali se la rete peggiora dopo l''avvio' -Det ($direte -join "`n") -Act 'Provare a fermarli uno alla volta (services.msc) e ripetere il monitoraggio' }
    Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Servizi di terzi in esecuzione' -Stato 'INFO' -Msg "$($terzi.Count) servizi non Microsoft" -Det ($terzi -join "`n")

    $driver = @(Get-CimInstance Win32_SystemDriver -Filter "State='Running'" -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)^(netfilter\d*|nfwfp|windivert\d*|ndisrd|adgnetworkwfpdrv|adgnetworktdidrv)$' -or $_.DisplayName -match '(?i)NetFilter|WinDivert' })
    if ($driver.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Driver di intercettazione' -Stato 'WARN' -Msg 'driver che possono deviare o filtrare il traffico' -Det (($driver | ForEach-Object { "$($_.Name) - $($_.DisplayName) - $($_.PathName)" }) -join "`n") -Act 'NetFilter SDK e WinDivert sono usati da alcuni programmi legittimi ma anche da adware: verificare a quale programma appartengono' }
    try {
        $legami = @(Get-NetAdapterBinding -ErrorAction Stop | Where-Object { $_.Enabled -and $_.ComponentID -notmatch '^(ms_|vms_pp|netvsc_)' -and $_.DisplayName -notmatch '^Microsoft' })
        if ($legami.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Componenti aggiunti alle schede' -Stato 'INFO' -Msg 'filtri di terzi collegati alle schede di rete' -Det (($legami | ForEach-Object { "$($_.Name): $($_.DisplayName) ($($_.ComponentID))" } | Select-Object -Unique) -join "`n") -Act 'Se uno non e'' riconosciuto, disattivarlo nelle Proprieta'' della scheda e riprovare' }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Componenti aggiunti alle schede' -Stato 'OK' -Msg 'solo componenti Microsoft' }
    }
    catch { Write-Verbose 'binding non leggibili' }
}

function Test-CCNetDns {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'DNS'
    if (-not (Get-Command Resolve-DnsName -ErrorAction SilentlyContinue)) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Risoluzione nomi' -Stato 'NA' -Msg 'Resolve-DnsName non disponibile su questo Windows'; return }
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
        if (-not $sys.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Risoluzione $sito" -Stato 'CRIT' -Msg "il DNS del PC non risolve il nome ($err)" -Act 'Provare un altro DNS (es. 1.1.1.1) o ripristinare il DNS automatico'; continue }
        $privati = @($sys | Where-Object { Test-CCNetIpPrivato $_ })
        if ($privati.Count -and $pub.Count -and -not @($pub | Where-Object { Test-CCNetIpPrivato $_ }).Count) {
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Risoluzione $sito" -Stato 'CRIT' -Msg "il DNS del PC risponde con un indirizzo locale ($($privati -join ', ')), quello pubblico con $($pub -join ', ')" -Act 'DNS che blocca o dirotta il sito: controllare router, filtro DNS o malware'
        }
        elseif ($msSys -gt 800) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Risoluzione $sito" -Stato 'WARN' -Msg "lenta: $msSys ms ($($sys -join ', '))" -Act 'DNS lento: valutare un DNS piu'' veloce o verificare il router' }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Risoluzione $sito" -Stato 'OK' -Msg "$msSys ms -> $($sys -join ', ')" }
    }
    $Ctx.Dati.dns = $righe
    if (-not $pubOk) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'DNS pubblico 1.1.1.1' -Stato 'INFO' -Msg 'non raggiungibile direttamente (porta 53 filtrata): confronto non possibile. Normale in reti aziendali' }
    # NXDOMAIN: un nome inesistente non deve avere un indirizzo
    $finto = 'vmnc-' + [guid]::NewGuid().ToString('N').Substring(0, 12) + '.com'
    try {
        $risp = @(Resolve-DnsName -Name $finto -Type A -DnsOnly -QuickTimeout -ErrorAction Stop | Where-Object { $_.IP4Address })
        if ($risp.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Nomi inesistenti' -Stato 'WARN' -Msg "il DNS risponde anche per siti che non esistono ($finto -> $($risp[0].IP4Address))" -Act 'DNS del provider o dirottato che manda gli errori a pagine pubblicitarie: cambiare DNS' }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Nomi inesistenti' -Stato 'OK' -Msg 'gestiti correttamente' }
    }
    catch { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Nomi inesistenti' -Stato 'OK' -Msg 'gestiti correttamente (NXDOMAIN)' }
    try {
        $doh = @(Get-DnsClientDohServerAddress -ErrorAction Stop)
        if ($doh.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'DNS cifrato (DoH)' -Stato 'INFO' -Msg "$($doh.Count) server DoH configurati in Windows" }
    }
    catch { Write-Verbose 'DoH non disponibile' }
    $cache = @(Get-DnsClientCache -ErrorAction SilentlyContinue)
    $cattivi = @($cache | Where-Object { $_.Entry -match '(google|microsoft|bing|facebook|amazon|wikipedia|paypal|apple)\.' -and $_.Data -and (Test-CCNetLoopback $_.Data) })
    if ($cattivi.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Cache DNS' -Stato 'WARN' -Msg 'la cache contiene siti noti puntati a indirizzi locali' -Det (($cattivi | ForEach-Object { "$($_.Entry) -> $($_.Data)" } | Select-Object -Unique -First 20) -join "`n") -Act 'Svuotare la cache DNS (azione dedicata)' }
}

function Test-CCNetConnettivita {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = "Connettivita'"
    $veloce = -not $Ctx.Completa
    $timeoutSito = 6000
    if ($veloce) { $timeoutSito = 4000 }
    $gw0 = @($Ctx.Gateways | Where-Object { -not $_.vpn })[0]
    if (-not $gw0) { $gw0 = @($Ctx.Gateways)[0] }
    if ($gw0) {
        $n = 10
        if ($veloce) { $n = 4 }
        $ping = Invoke-CCNetPing $gw0.ip $n 1000
        if ($ping.Ricevuti -eq 0) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Gateway (router)' -Stato 'WARN' -Msg "$($gw0.ip) non risponde al ping (alcuni router lo bloccano)" }
        elseif ($ping.Perdita -gt 0) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Gateway (router)' -Stato 'CRIT' -Msg "$($gw0.ip): $($ping.Perdita)% pacchetti persi, media $($ping.Media) ms" -Act 'Persi gia'' verso il router: cavo, Wi-Fi debole o scheda di rete. Il problema e'' in casa/ufficio, non su Internet' }
        elseif ($ping.Media -gt 30) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Gateway (router)' -Stato 'WARN' -Msg "$($gw0.ip): media $($ping.Media) ms, max $($ping.Max) ms" -Act 'Latenza alta verso il router: Wi-Fi disturbato o rete locale congestionata' }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Gateway (router)' -Stato 'OK' -Msg "$($gw0.ip): 0% persi, media $($ping.Media) ms" }
    }
    $icmp = $false
    foreach ($bersaglio in '1.1.1.1', '8.8.8.8') {
        $n = 6
        if ($veloce) { $n = 3 }
        $ping = Invoke-CCNetPing $bersaglio $n 1500
        if ($ping.Ricevuti -gt 0) { $icmp = $true }
        if ($ping.Ricevuti -eq 0) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Ping $bersaglio" -Stato 'INFO' -Msg 'nessuna risposta (ICMP filtrato o rete assente)' }
        elseif ($ping.Perdita -ge 20) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Ping $bersaglio" -Stato 'WARN' -Msg "$($ping.Perdita)% persi, media $($ping.Media) ms" }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Ping $bersaglio" -Stato 'OK' -Msg "$($ping.Perdita)% persi, media $($ping.Media) ms" }
    }
    $Ctx.Icmp = $icmp

    # siti: DNS, TCP, TLS, HTTP (diretti) + emittente certificato
    $emittentiNoti = '(?i)O=(DigiCert|GlobalSign|Let''s Encrypt|Internet Security Research|Google Trust Services|Microsoft|Sectigo|COMODO|Amazon|Entrust|GeoTrust|Thawte|RapidSSL|Cloudflare|Certum|Unizeto|Buypass|Actalis|GoDaddy|Starfield|IdenTrust|QuoVadis|SSL Corporation|USERTrust|The USERTRUST|Gandi|HARICA|Hellenic|Deutsche Telekom|T-Systems|ZeroSSL|TrustAsia|Apple|VeriSign|Symantec|SwissSign|Network Solutions|Encryption Everywhere|Baltimore|Trustwave|Certainly|Telia|Izenpe|Firmaprofesional|Namirial|InfoCert|Aruba|Telecom Italia|Asseco|GEANT|TERENA|SECOM|Cybertrust|Verizon|WoSign|Wikimedia)'
    $prove = @()
    foreach ($sito in $Ctx.Siti) {
        $esito = Test-CCNetSito -Sito $sito -Timeout $timeoutSito
        $prove += $esito
        $tm = "DNS $($esito.dns_ms) ms, TCP $($esito.tcp_ms) ms, TLS $($esito.tls_ms) ms, HTTP $($esito.http_ms) ms"
        $det = "IP $($esito.ip)`nCertificato emesso da: $($esito.emittente)`nRisposta: $($esito.http)"
        if ($esito.errore) {
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Sito $sito" -Stato 'CRIT' -Msg "$($esito.errore) ($tm)" -Det $det -Act 'Se il TCP riesce ma il TLS no: filtro HTTPS, antivirus o MTU. Se fallisce il TCP: firewall o instradamento'
        }
        elseif ((Get-CCNetCertStato -Errori ([string]$esito.cert_errori)) -eq 'CRIT') {
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Sito $sito" -Stato 'CRIT' -Msg "certificato non valido ($($esito.cert_errori)): la connessione HTTPS e' intercettata" -Det $det -Act 'Qualcosa tra PC e sito (proxy, antivirus, malware) sostituisce il certificato'
        }
        elseif ($esito.emittente -and $esito.emittente -notmatch $emittentiNoti) {
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Sito $sito" -Stato 'WARN' -Msg "certificato emesso da un'autorita' insolita: $($esito.emittente)" -Det $det -Act 'Tipico di antivirus con scansione HTTPS, proxy aziendali o programmi che intercettano il traffico'
        }
        elseif (($esito.tcp_ms + $esito.tls_ms + $esito.http_ms) -gt 3000) {
            Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Sito $sito" -Stato 'WARN' -Msg "lento: $tm" -Det $det
        }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Sito $sito" -Stato 'OK' -Msg $tm -Det $det }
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
        $come = 'diretto'
        if ($via.Host -ne $primo) { $come = "proxy $($via.Authority)" }
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Come il browser (impostazioni di sistema)' -Stato 'OK' -Msg "$primo in $ms ms ($come)"
    }
    catch {
        $diretto = @($prove | Where-Object { $_.sito -eq $primo -and -not $_.errore })
        if ($diretto.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Come il browser (impostazioni di sistema)' -Stato 'CRIT' -Msg "diretto funziona, con le impostazioni di sistema no: $($_.Exception.GetBaseException().Message)" -Act 'Il proxy configurato e'' guasto o non raggiungibile: vedere sezione Proxy' }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Come il browser (impostazioni di sistema)' -Stato 'WARN' -Msg "non riuscito: $($_.Exception.GetBaseException().Message)" }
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
        if ($ok6) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'IPv6' -Stato 'OK' -Msg "funzionante ($($v6[0].IPAddress))" }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'IPv6' -Stato 'CRIT' -Msg "il PC ha un indirizzo IPv6 ($($v6[0].IPAddress)) ma Internet IPv6 non risponde" -Act 'Causa tipica di siti che "girano" a lungo: sistemare IPv6 sul router o dare precedenza a IPv4 (DisabledComponents=0x20)' }
    }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'IPv6' -Stato 'INFO' -Msg 'nessun indirizzo IPv6 pubblico: si usa solo IPv4' }

    if (-not $Ctx.Completa) { return }

    # MTU: pacchetti grandi con "non frammentare" (solo con -Completa)
    if ($icmp) {
        $mtu = 0
        foreach ($dim in 1472, 1464, 1452, 1440, 1420, 1400, 1372, 1300, 1200) {
            $ping = Invoke-CCNetPing '1.1.1.1' 2 1500 $dim -NonFrammentare
            if ($ping.Ricevuti -gt 0) { $mtu = $dim + 28; break }
        }
        if ($mtu -eq 0) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'MTU del percorso' -Stato 'WARN' -Msg 'i pacchetti grandi non passano (nemmeno 1228 byte)' -Act 'Possibile "buco nero" MTU: pagine che si aprono a meta''. Verificare router/VPN o ridurre la MTU' }
        elseif ($mtu -lt 1500) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'MTU del percorso' -Stato 'INFO' -Msg "MTU massima $mtu byte (PPPoE, VPN o tunnel lungo il percorso)" }
        else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'MTU del percorso' -Stato 'OK' -Msg '1500 byte' }
        $Ctx.Dati.mtu = $mtu
    }

    # IP pubblico (solo con -Completa: e' una connessione verso un servizio esterno)
    try {
        $ipi = Invoke-RestMethod -Uri 'https://ipinfo.io/json' -TimeoutSec 8 -ErrorAction Stop
        $Ctx.Dati.ip_pubblico = $ipi
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Uscita su Internet' -Stato 'INFO' -Msg "$($ipi.ip) - $($ipi.org) - $($ipi.city) $($ipi.country)" -Act 'Se il provider indicato non e'' il vostro, il traffico esce da una VPN o da un proxy'
    }
    catch { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Uscita su Internet' -Stato 'NA' -Msg 'IP pubblico non rilevato' }
}

function Test-CCNetPercorso {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'Percorso dei pacchetti'
    if (-not $Ctx.Icmp) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Traceroute' -Stato 'NA' -Msg 'ICMP bloccato su questa rete: percorso non tracciabile'; return }
    $bersagli = @($Ctx.Traccia)
    if (-not $bersagli.Count) { $bersagli = @('1.1.1.1', [string]$Ctx.Siti[0]) }
    $Ctx.Dati.percorsi = @()
    foreach ($meta in $bersagli) {
        $tr = Invoke-CCNetTraccia -Destinazione $meta
        if (-not $tr) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Percorso verso $meta" -Stato 'WARN' -Msg 'nome non risolto'; continue }
        $Ctx.Dati.percorsi += $tr
        $salti = @($tr.salti)
        $problemi = @()
        $stato = 'OK'
        $primo = @($salti | Where-Object { $_.ip -ne '*' })[0]
        $gws = @($Ctx.Gateways | ForEach-Object { $_.ip })
        if ($primo -and $gws.Count -and $primo.salto -eq 1 -and $primo.ip -notin $gws) {
            $problemi += "il primo salto ($($primo.ip)) non e' il gateway configurato ($($gws -join ', ')): il traffico passa da un altro apparato o da una VPN"
            $stato = 'WARN'
        }
        $vistoPubblico = $false
        foreach ($salto in $salti) {
            if ($salto.ip -eq '*') { continue }
            if (-not $salto.privato) { $vistoPubblico = $true }
            elseif ($vistoPubblico -and $salto.ip -match '^192\.168\.') { $problemi += "salto $($salto.salto): indirizzo di rete domestica $($salto.ip) dopo salti pubblici: instradamento anomalo"; $stato = 'WARN' }
            elseif ($vistoPubblico -and $salto.ip -notmatch '^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.' -and -not ($problemi -match 'interni del provider')) { $problemi += "indirizzi privati dopo salti pubblici (es. $($salto.ip)): di solito router interni del provider"; if ($stato -eq 'OK') { $stato = 'INFO' } }
        }
        $privati0 = @($salti | Where-Object { $_.ip -ne '*' } | Select-Object -First 4 | Where-Object { $_.privato -and $_.ip -notmatch '^100\.' })
        if ($privati0.Count -ge 3) { $problemi += "$($privati0.Count) router privati prima di Internet (doppio NAT o rete annidata)"; if ($stato -eq 'OK') { $stato = 'INFO' } }
        if (-not $tr.raggiunta) { $problemi += "destinazione non raggiunta in $($salti.Count) salti"; $stato = 'WARN' }
        $fine = @($salti | Where-Object { $_.ip -eq $tr.ip } | Select-Object -Last 1)[0]
        if ($fine -and $fine.perdita -gt 0) { $problemi += "$($fine.perdita)% di pacchetti persi fino alla destinazione"; if ($fine.perdita -ge 20) { $stato = 'CRIT' } elseif ($stato -ne 'CRIT') { $stato = 'WARN' } }
        # salto in cui la latenza aumenta e resta alta fino alla fine
        $lat = @($salti | Where-Object { $_.media -ge 0 })
        for ($i = 1; $i -lt $lat.Count; $i++) {
            $salto = $lat[$i].media - $lat[$i - 1].media
            $resto = @($lat[$i..($lat.Count - 1)] | Where-Object { $_.media -lt ($lat[$i - 1].media + $salto / 2) })
            if ($salto -ge 80 -and -not $resto.Count) { $problemi += "la latenza sale di $salto ms al salto $($lat[$i].salto) ($($lat[$i].ip)) e resta alta: il rallentamento nasce li'"; if ($stato -eq 'OK') { $stato = 'WARN' }; break }
        }
        $tabella = ($salti | ForEach-Object {
                $pl = '  -'
                if ($_.perdita -ge 0) { $pl = "{0,3}%" -f $_.perdita }
                $mm = '   *'
                if ($_.media -ge 0) { $mm = "{0,4} ms" -f $_.media }
                "{0,2}  {1,-15} {2} {3}  {4}" -f $_.salto, $_.ip, $mm, $pl, $_.nome
            }) -join "`n"
        $msg = "$($salti.Count) salti, percorso pulito"
        if ($problemi.Count) { $msg = $problemi -join '; ' }
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit "Percorso verso $meta" -Stato $stato -Msg $msg -Det $tabella -Act 'La perdita solo sui salti intermedi e'' normale (i router danno poca priorita'' al ping): conta quella sulla destinazione'
    }
}

function Test-CCNetPorte {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'Connessioni e porte'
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
    $det = "Porte dinamiche: $inizio-$($inizio + $numero - 1) ($numero)`nIn uso: $($effimere.Count) ($pct%), TIME_WAIT: $tw`nProcessi con piu' connessioni:`n$($top -join "`n")"
    $Ctx.Dati.tcp = [ordered]@{ totali = $conns.Count; effimere = $effimere.Count; time_wait = $tw; porte = $numero }
    if ($pct -ge 60) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Porte TCP in uso' -Stato 'CRIT' -Msg "$pct% delle porte dinamiche occupate: a breve nuove connessioni falliranno" -Det $det -Act 'Esaurimento porte: il primo processo in elenco apre troppe connessioni (spesso malware, P2P o programma guasto)' }
    elseif ($pct -ge 25 -or $tw -gt 8000) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Porte TCP in uso' -Stato 'WARN' -Msg "$($effimere.Count) porte in uso ($pct%), $tw in TIME_WAIT" -Det $det -Act 'Tenere d''occhio con il monitoraggio: se cresce nel tempo spiega il "dopo qualche minuto non va"' }
    else { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Porte TCP in uso' -Stato 'OK' -Msg "$($conns.Count) connessioni, $pct% porte dinamiche usate" -Det $det }
}

function Test-CCNetEventi {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    $cat = 'Eventi di rete (24 ore)'
    $da = (Get-Date).AddHours(-24)
    $domande = @(
        @{ n = 'Timeout del DNS (1014)'; f = @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-DNS-Client'; Id = 1014; StartTime = $da }; w = 20; a = 'Il DNS non risponde in tempo: router/DNS lento o connessione che cade' },
        @{ n = 'Porte TCP esaurite (4227/4231)'; f = @{ LogName = 'System'; ProviderName = 'Tcpip'; Id = 4227, 4231; StartTime = $da }; w = 1; a = 'Un programma apre troppe connessioni: vedere Connessioni e porte' },
        @{ n = 'Conflitto di indirizzo IP (4199)'; f = @{ LogName = 'System'; ProviderName = 'Tcpip'; Id = 4199; StartTime = $da }; w = 1; a = 'Un altro dispositivo usa lo stesso IP: dopo qualche minuto la connessione impazzisce. Controllare IP statici/DHCP' },
        @{ n = 'Errori client DHCP'; f = @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Dhcp-Client'; Level = 2, 3; StartTime = $da }; w = 3; a = 'Problemi a ottenere/rinnovare l''indirizzo' },
        @{ n = 'Disconnessioni Wi-Fi (8003)'; f = @{ LogName = 'Microsoft-Windows-WLAN-AutoConfig/Operational'; Id = 8003; StartTime = $da }; w = 5; a = 'Segnale debole, risparmio energetico o driver Wi-Fi' },
        @{ n = 'Rete persa/ritrovata (NCSI 4042)'; f = @{ LogName = 'Microsoft-Windows-NCSI/Operational'; Id = 4042; StartTime = $da }; w = 10; a = 'Windows ha visto cambiare lo stato di Internet piu'' volte' }
    )
    $nessuno = $true
    foreach ($dom in $domande) {
        $eventi = @()
        try { $eventi = @(Get-WinEvent -FilterHashtable $dom.f -MaxEvents 500 -ErrorAction Stop) } catch { $eventi = @() }
        if (-not $eventi.Count) { continue }
        $nessuno = $false
        $det = "Ultimo: $($eventi[0].TimeCreated.ToString('dd/MM HH:mm:ss'))"
        if ($Ctx.Avvio) {
            $dopo = @($eventi | Where-Object { $_.TimeCreated -ge $Ctx.Avvio })
            if ($dopo.Count) { $fm = [int](($dopo[-1].TimeCreated - $Ctx.Avvio).TotalMinutes); $det += "`nDall'ultimo avvio: $($dopo.Count) eventi, il primo $fm minuti dopo l'accensione" }
        }
        if ($dom.f.Id -eq 1014) {
            $nomi = @($eventi | ForEach-Object { try { [string]$_.Properties[0].Value } catch { '' } } | Where-Object { $_ } | Group-Object | Sort-Object Count -Descending | Select-Object -First 8 | ForEach-Object { "$($_.Count)x $($_.Name)" })
            $det += "`nNomi piu' colpiti:`n$($nomi -join "`n")"
        }
        $stato = 'INFO'
        if ($eventi.Count -ge $dom.w) { $stato = 'WARN' }
        if ($dom.f.Id -contains 4199 -or $dom.f.Id -contains 4227) { $stato = 'CRIT' }
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit $dom.n -Stato $stato -Msg "$($eventi.Count) eventi nelle ultime 24 ore" -Det $det -Act $dom.a
    }
    if ($nessuno) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Registro eventi' -Stato 'OK' -Msg 'nessun evento di rete anomalo nelle ultime 24 ore' }
}

# ---------------------------------------------------------------- diagnosi, rapida, suggerimenti ------------------

function Invoke-CCNetEsegui {
    param([Parameter(Mandatory)][hashtable]$Ctx)
    if ($Ctx.Completa) { Invoke-CCNetSection -Ctx $Ctx -Nome 'Sistema' -Funzione 'Test-CCNetSistema' }
    Invoke-CCNetSection -Ctx $Ctx -Nome 'Adattatori e gateway' -Funzione 'Test-CCNetAdattatori'
    Invoke-CCNetSection -Ctx $Ctx -Nome 'Proxy' -Funzione 'Test-CCNetProxy'
    Invoke-CCNetSection -Ctx $Ctx -Nome 'Registro e dirottamenti' -Funzione 'Test-CCNetRegistro'
    if ($Ctx.Completa) { Invoke-CCNetSection -Ctx $Ctx -Nome 'Servizi e filtri di rete' -Funzione 'Test-CCNetServizi' }
    Invoke-CCNetSection -Ctx $Ctx -Nome 'DNS' -Funzione 'Test-CCNetDns'
    Invoke-CCNetSection -Ctx $Ctx -Nome "Connettivita'" -Funzione 'Test-CCNetConnettivita'
    if ($Ctx.Completa) {
        Invoke-CCNetSection -Ctx $Ctx -Nome 'Percorso dei pacchetti' -Funzione 'Test-CCNetPercorso'
        Invoke-CCNetSection -Ctx $Ctx -Nome 'Connessioni e porte' -Funzione 'Test-CCNetPorte'
        Invoke-CCNetSection -Ctx $Ctx -Nome 'Eventi di rete (24 ore)' -Funzione 'Test-CCNetEventi'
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

function Invoke-CCNetQuick {
    [CmdletBinding()]
    param()
    $diag = Invoke-CCNetDiagnosi -Siti @($script:CCNetSitiPredefiniti[0], $script:CCNetSitiPredefiniti[1])
    # Dettaglio dei controlli falliti (gravi e avvisi): il solo conteggio non
    # basta a capire dal rapporto quale controllo e' fallito.
    $dettagli = @($diag.risultati | Where-Object { $_.stato -in 'CRIT', 'WARN' } | ForEach-Object {
        $livello = 'Avviso'
        if ($_.stato -eq 'CRIT') { $livello = 'Critico' }
        $riga = "$livello - $($_.titolo): $($_.messaggio)"
        if ($riga.Length -gt 200) { $riga = $riga.Substring(0, 197) + '...' }
        $riga
    })
    [pscustomobject][ordered]@{
        critici  = @($diag.risultati | Where-Object { $_.stato -eq 'CRIT' }).Count
        avvisi   = @($diag.risultati | Where-Object { $_.stato -eq 'WARN' }).Count
        dettagli = $dettagli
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
            Invoke-CCNetSection -Ctx $Ctx -Nome 'Rete' -Funzione $funzione
        }
    }
    $fix = $Ctx.Fix
    if ($fix.Proxy) {
        [pscustomobject]@{ operazione = 'proxy-utente-off'; parametri = [pscustomobject]@{}; motivo = [string]$fix.ProxyMotivo }
    }
    if (@($fix.HostsRighe).Count -gt 0) {
        [pscustomobject]@{ operazione = 'hosts-pulisci'; parametri = [pscustomobject]@{ percorso = [string]$Ctx.HostsPath; righe = @($fix.HostsRighe) }; motivo = "$(@($fix.HostsRighe).Count) righe che deviano siti noti verso indirizzi falsi" }
    }
    if ($fix.DbPath) {
        [pscustomobject]@{ operazione = 'hosts-percorso'; parametri = [pscustomobject]@{}; motivo = 'percorso del file hosts non standard' }
    }
    if (@($fix.DnsIf).Count -gt 0) {
        [pscustomobject]@{ operazione = 'dns-dhcp'; parametri = [pscustomobject]@{ interfacce = @($fix.DnsIf) }; motivo = 'server DNS sconosciuti impostati a mano' }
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
    $info = @{
        'flush-dns'        = @{ t = 'Svuota la memoria dei nomi di siti (DNS)'; s = "Cancella i nomi di siti che il computer ricorda. Se qualche sito non si apre o porta nel posto sbagliato, si rimette in ordine da solo."; l = 'sicura'; r = $false }
        'flush-arp'        = @{ t = 'Svuota la memoria degli apparecchi della rete'; s = "Cancella l'elenco degli apparecchi della rete che il computer ricorda (ARP). Si ricostruisce da solo in pochi secondi."; l = 'sicura'; r = $false }
        'reset-winhttp'    = @{ t = 'Azzera il proxy dei servizi di Windows'; s = "Toglie il proxy (un intermediario per la connessione) usato dai servizi di Windows e da Windows Update. Utile se e' stato impostato da un programma che non riconosci. Il proxy precedente si puo' ripristinare."; l = 'avanzata'; r = $false }
        'reset-winsock'    = @{ t = 'Ripristina Winsock (richiede il riavvio)'; s = "Riporta allo stato di fabbrica il catalogo che Windows usa per la rete, togliendo i componenti aggiunti da altri programmi. Antivirus e VPN potrebbero doversi reinstallare. Gli indirizzi di rete impostati a mano vengono salvati prima, ripristinati subito dopo e ricontrollati al primo accesso dopo il riavvio."; l = 'avanzata'; r = $true }
        'reset-ip'         = @{ t = 'Ripristina la configurazione TCP/IP (richiede il riavvio)'; s = "Riporta alla configurazione di fabbrica il modo in cui il computer parla in rete. Gli indirizzi impostati a mano (IP, gateway, DNS) vengono salvati prima, ripristinati subito dopo con verifica e ricontrollati al primo accesso dopo il riavvio; da Storico si possono riapplicare."; l = 'avanzata'; r = $true }
        'proxy-utente-off' = @{ t = "Disattiva il proxy locale e lo script di configurazione dell'utente"; s = "Il traffico di Internet passa da un proxy (un intermediario) sul tuo stesso computer, tipico di programmi pubblicitari. Disattivandolo la navigazione torna diretta; il vecchio valore si puo' ripristinare."; l = 'avanzata'; r = $false }
        'hosts-pulisci'    = @{ t = 'Rimuove dal file hosts le righe che deviano siti noti'; s = "Alcune righe del file hosts mandano siti conosciuti verso indirizzi falsi. Le righe vengono tolte; si conserva una copia del file e si puo' ripristinare."; l = 'avanzata'; r = $false }
        'hosts-percorso'   = @{ t = 'Ripristina il percorso standard del file hosts'; s = "Windows legge il file hosts da una cartella insolita. Si rimette la cartella standard; il valore precedente si puo' ripristinare."; l = 'avanzata'; r = $false }
        'dns-dhcp'         = @{ t = 'Riporta i DNS automatici sulle schede con DNS sconosciuti'; s = "Alcune schede usano server DNS (che traducono i nomi dei siti) sconosciuti, tipico dei dirottamenti. Si rimettono quelli automatici del router; i valori precedenti si possono ripristinare."; l = 'avanzata'; r = $false }
    }[$Operazione]
    $tipo = 'rete'
    if ($Operazione -like 'reset-*') { $tipo = 'rete-reset' }
    $par = [ordered]@{ operazione = $Operazione }
    if ($null -ne $Parametri) { foreach ($prop in @($Parametri.PSObject.Properties)) { $par[$prop.Name] = $prop.Value } }
    $spiegazione = $info.s
    if ($Motivo) { $spiegazione = "$Motivo. $spiegazione" }
    if ($Operazione -in 'reset-ip', 'reset-winsock') {
        # Nel piano si dichiara l'indirizzo manuale di questo PC, se c'e':
        # verra' salvato prima del reset e ripristinato subito dopo.
        try {
            $manuali = @(Get-CCNetSchedeManuali -Fotografia (Get-CCNetFotografiaIp))
            if ($manuali.Count) {
                $elenco = ($manuali | ForEach-Object { Format-CCNetValoriManuali $_ }) -join '; '
                $spiegazione += " Su questo PC c'e' una configurazione manuale ($elenco): verra' salvata prima del reset, ripristinata subito dopo e ricontrollata dopo il riavvio."
            }
        }
        catch { Write-Verbose "Indirizzi manuali non rilevati per il piano: $($_.Exception.Message)" }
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
    $s['Proxy utente'] = Get-CCNetProxyRiassunto
    $s['Proxy WinHTTP'] = Get-CCNetWinHttpProxy
    $s['File hosts'] = 'assente'
    if (Test-Path -LiteralPath $Ctx.HostsPath) { $s['File hosts'] = (Get-FileHash -LiteralPath $Ctx.HostsPath -Algorithm SHA256).Hash.Substring(0, 16) }
    $s['Server DNS'] = (@(Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.ServerAddresses } | ForEach-Object { "$($_.InterfaceAlias)=$($_.ServerAddresses -join ',')" }) -join '; ')
    $rotte = @(Get-CCNetRotteDefault)
    $s['Gateway'] = (@($rotte | ForEach-Object { "$($_.NextHop) via $($_.InterfaceAlias)" }) -join '; ')
    $s['Schede attive'] = (@(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' } | ForEach-Object { $_.Name }) -join ', ')
    $s['MAC gateway'] = ''
    if ($rotte.Count) { $s['MAC gateway'] = [string](Get-NetNeighbor -IPAddress $rotte[0].NextHop -ErrorAction SilentlyContinue | Select-Object -First 1).LinkLayerAddress }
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
    $cat = 'Monitoraggio'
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
        foreach ($chiave in $snap.Keys) { if ([string]$snap[$chiave] -ne [string]$prima[$chiave]) { $cambi += "$chiave`: '$($prima[$chiave])' -> '$($snap[$chiave])'" } }
        $procOra = @{}
        $nuovi = @()
        foreach ($proc in @(Get-Process -ErrorAction SilentlyContinue)) {
            $procOra[$proc.ProcessName] = 1
            if (-not $procPrima.ContainsKey($proc.ProcessName) -and $proc.ProcessName -notmatch $rumore) { $nuovi += $proc.ProcessName }
        }
        $nuovi = @($nuovi | Select-Object -Unique)
        if ($nuovi.Count) { $cambi += "Programmi avviati: $($nuovi -join ', ')" }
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
        if ($dms -lt 0) { $esito = 'DNS fallito' }
        elseif ($sito.errore) { $esito = "$($sito.sito): $($sito.errore)" }
        elseif (($sito.tcp_ms + $sito.tls_ms + $sito.http_ms) -gt 3000 -or $dms -gt 1000) { $esito = 'lento' }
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
    if (-not $cattivi.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Andamento' -Stato 'OK' -Msg "$($campioni.Count) campioni in $Minuti minuti, nessun problema" }
    else {
        $primoCattivo = $cattivi[0]
        $indice = $campioni.IndexOf($primoCattivo)
        $da = $campioni[[math]::Max(0, $indice - 2)].ora
        $prima2 = @($eventi | Where-Object { $_.ora -le $primoCattivo.ora -and $_.ora -ge $da })
        $det = "Primo problema alle $($primoCattivo.ora)"
        if ($primoCattivo.minuti_da_avvio -ge 0) { $det += " ($($primoCattivo.minuti_da_avvio) minuti dopo l'accensione)" }
        $det += ": $($primoCattivo.esito)"
        if ($prima2.Count) { $det += "`nSubito prima e' cambiato:`n" + (($prima2 | ForEach-Object { "$($_.ora)  $($_.cosa)" }) -join "`n") }
        else { $det += "`nNessun cambiamento di configurazione rilevato subito prima: guardare connessioni, gateway_ms e dns_ms nel CSV" }
        $stato = 'WARN'
        if ($cattivi.Count -ge [math]::Max(2, $campioni.Count / 4)) { $stato = 'CRIT' }
        Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Andamento' -Stato $stato -Msg "$($cattivi.Count) campioni su $($campioni.Count) con problemi" -Det $det -Act 'Il cambiamento elencato subito prima del primo problema e'' il primo sospettato'
    }
    if ($eventi.Count) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Cambiamenti durante il monitoraggio' -Stato 'WARN' -Msg "$($eventi.Count) cambiamenti" -Det (($eventi | ForEach-Object { "$($_.ora)  $($_.cosa)" }) -join "`n") }
    $cn0 = $campioni[0].connessioni
    $cn1 = $campioni[$campioni.Count - 1].connessioni
    if ($campioni.Count -ge 4 -and $cn1 -gt (2 * [math]::Max(200, $cn0))) { Add-CCNetRisultato -Ctx $Ctx -Cat $cat -Tit 'Crescita connessioni' -Stato 'WARN' -Msg "le connessioni TCP sono passate da $cn0 a $cn1" -Act 'Un programma accumula connessioni: controllare quale' }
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
    if ($LASTEXITCODE -ne 0) { throw "$Exe ha restituito il codice $LASTEXITCODE" }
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
    if ($parti.Count -eq 0) { return "scheda '$($Scheda.nome)'" }
    "scheda '$($Scheda.nome)': " + ($parti -join '; ')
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
            if ($if4 -and [string]$if4.Dhcp -eq 'Enabled') { $mancanti += "scheda '$($s.nome)': DHCP IPv4 ancora attivo" }
            foreach ($ind in @($s.indirizzi4)) {
                $trovato = @($Dati.indirizzi4 | Where-Object { [int]$_.InterfaceIndex -eq $indice -and [string]$_.IPAddress -eq [string]$ind.ip -and [int]$_.PrefixLength -eq [int]$ind.prefisso }).Count -gt 0
                if (-not $trovato) { $mancanti += "scheda '$($s.nome)': indirizzo $($ind.ip)/$($ind.prefisso) assente" }
            }
            foreach ($g in @($s.gateway4)) {
                $trovato = @($Dati.rotte4 | Where-Object { [int]$_.InterfaceIndex -eq $indice -and [string]$_.NextHop -eq [string]$g }).Count -gt 0
                if (-not $trovato) { $mancanti += "scheda '$($s.nome)': gateway $g assente" }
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
                if ($validi.Count -eq 0) { $mancanti += "scheda '$($s.nome)': indirizzo IPv4 assente (gateway senza indirizzo)" }
            }
        }
        if (-not [bool]$s.dhcp6) {
            $if6 = @($Dati.interfacce6 | Where-Object { [int]$_.InterfaceIndex -eq $indice })[0]
            if ($if6 -and [string]$if6.Dhcp -eq 'Enabled') { $mancanti += "scheda '$($s.nome)': DHCP IPv6 ancora attivo" }
            foreach ($ind in @($s.indirizzi6)) {
                $trovato = @($Dati.indirizzi6 | Where-Object { [int]$_.InterfaceIndex -eq $indice -and [string]$_.IPAddress -eq [string]$ind.ip -and [int]$_.PrefixLength -eq [int]$ind.prefisso }).Count -gt 0
                if (-not $trovato) { $mancanti += "scheda '$($s.nome)': indirizzo $($ind.ip)/$($ind.prefisso) assente" }
            }
            foreach ($g in @($s.gateway6)) {
                $trovato = @($Dati.rotte6 | Where-Object { [int]$_.InterfaceIndex -eq $indice -and [string]$_.NextHop -eq [string]$g }).Count -gt 0
                if (-not $trovato) { $mancanti += "scheda '$($s.nome)': gateway $g assente" }
            }
            if (@($s.gateway6).Count -and @($s.indirizzi6).Count -eq 0) {
                $globali = @($Dati.indirizzi6 | Where-Object {
                    [int]$_.InterfaceIndex -eq $indice -and
                    [string]$_.IPAddress -notlike 'fe80:*' -and
                    [string]$_.IPAddress -ne '::1' -and
                    [string]$_.IPAddress
                })
                if ($globali.Count -eq 0) { $mancanti += "scheda '$($s.nome)': indirizzo IPv6 assente (gateway senza indirizzo)" }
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
                if ($dnsOra -notcontains $srv) { $mancanti += "scheda '$($s.nome)': DNS $srv assente" }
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
        default { throw "operazione di ripristino IP sconosciuta: $($Operazione.tipo)" }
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
            $msg = ($manuali | ForEach-Object { "Indirizzo manuale gia' presente e verificato sulla $(Format-CCNetValoriManuali $_)." }) -join ' '
            return [pscustomobject][ordered]@{ messaggio = $msg; schede = @($manuali | ForEach-Object { [string]$_.nome }) }
        }
    }
    $errori = @()
    $mancanti = @('da verificare')
    for ($tentativo = 1; $tentativo -le $TentativiRiapplicazione; $tentativo++) {
        $errori = @()
        foreach ($op in @(Get-CCNetOperazioniRipristinoIp -Fotografia $Fotografia)) {
            try { Invoke-CCNetRipristinoSingolo -Operazione $op }
            catch { $errori += "$($op.tipo) scheda $($op.indice): $($_.Exception.Message)" }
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
        if ($errori.Count) { $det += ' | errori: ' + ($errori -join '; ') }
        throw "Non e' stato possibile ripristinare l'indirizzo manuale dopo il reset. Valori da reimpostare a mano: $valori. Dettaglio: $det"
    }
    $msg = ($manuali | ForEach-Object {
        $ind = @($_.indirizzi4 | ForEach-Object { [string]$_.ip }) + @($_.indirizzi6 | ForEach-Object { [string]$_.ip })
        if ($ind.Count) { "Indirizzo manuale $($ind -join ', ') riapplicato e verificato sulla $(Format-CCNetValoriManuali $_)." }
        else { "Configurazione manuale riapplicata e verificata sulla $(Format-CCNetValoriManuali $_)." }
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
        return [pscustomobject][ordered]@{ decisione = 'segnala'; motivo = "scheda '$($Scheda.nome)' non trovata dopo il riavvio" }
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
            return [pscustomobject][ordered]@{ decisione = 'segnala'; motivo = "scheda '$($Scheda.nome)' in DHCP con indirizzo valido ($($validi -join ', '))" }
        }
        return [pscustomobject][ordered]@{ decisione = 'riapplica'; motivo = ($mancanti -join '; ') }
    }
    if ($ind6Foto.Count -gt 0) {
        $globali = @($Dati.indirizzi6 | Where-Object {
            [int]$_.InterfaceIndex -eq $indice -and [string]$_.IPAddress -notlike 'fe80:*' -and [string]$_.IPAddress -ne '::1'
        })
        if ($globali.Count -gt 0) {
            return [pscustomobject][ordered]@{ decisione = 'segnala'; motivo = "scheda '$($Scheda.nome)' con indirizzo IPv6 attivo diverso da quello salvato" }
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
            $messaggi += "L'indirizzo manuale non era presente dopo il riavvio: ripristinato dai valori salvati ($valori)."
        }
        catch {
            $esito = 'errore'
            $messaggi += "L'indirizzo manuale non era presente dopo il riavvio e non e' stato possibile ripristinarlo. Valori da reimpostare a mano: $valori. Dettaglio: $($_.Exception.Message)"
        }
    }
    foreach ($seg in $segnalazioni) {
        if ($esito -eq 'ok') { $esito = 'segnalato' }
        $messaggi += "Verifica dopo il riavvio: $($seg.motivo); la configurazione salvata non e' stata forzata. Valori salvati: $(Format-CCNetValoriManuali $seg.scheda). Da Storico si puo' riapplicare."
    }
    if ($esito -eq 'ok') {
        $valori = ($manuali | ForEach-Object { Format-CCNetValoriManuali $_ }) -join '; '
        $messaggi += "Verifica dopo il riavvio: indirizzo manuale presente e verificato ($valori)."
    }
    [pscustomobject][ordered]@{ esito = $esito; messaggio = ($messaggi -join ' ') }
}

# Difesa al ripristino: la fotografia arriva dal file di sessione, che da
# amministratore non decide valori arbitrari. Indirizzi, gateway e DNS devono
# essere IP validi della famiglia giusta, con conteggi limitati.
function Assert-CCNetFotografiaAmmessa {
    param($Fotografia)
    if ($null -eq $Fotografia) { throw 'fotografia degli indirizzi mancante' }
    $schede = @($Fotografia.schede)
    if ($schede.Count -gt 64) { throw 'fotografia degli indirizzi non valida: troppe schede' }
    $rxGuid = '^\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}$'
    foreach ($s in $schede) {
        if ($null -eq $s) { throw 'fotografia degli indirizzi non valida: scheda vuota' }
        $indice = 0
        if (-not [int]::TryParse([string]$s.indice, [ref]$indice) -or $indice -le 0) { throw "fotografia degli indirizzi non valida: indice scheda '$($s.indice)'" }
        if ([string]$s.guid -notmatch $rxGuid) { throw "fotografia degli indirizzi non valida: guid scheda '$($s.guid)'" }
        if ([string]$s.nome -match '[\x00-\x1f\x7f]' -or ([string]$s.nome).Length -gt 256) { throw 'fotografia degli indirizzi non valida: nome scheda' }
        foreach ($famiglia in @(@{ ind = 'indirizzi4'; gw = 'gateway4'; dns = 'dns4'; max = 32; inet = [System.Net.Sockets.AddressFamily]::InterNetwork },
                @{ ind = 'indirizzi6'; gw = 'gateway6'; dns = 'dns6'; max = 128; inet = [System.Net.Sockets.AddressFamily]::InterNetworkV6 })) {
            $ind = @($s.($famiglia.ind))
            if ($ind.Count -gt 32) { throw 'fotografia degli indirizzi non valida: troppi indirizzi' }
            foreach ($i in $ind) {
                $ip = $null
                if (-not [System.Net.IPAddress]::TryParse([string]$i.ip, [ref]$ip) -or $ip.AddressFamily -ne $famiglia.inet) { throw "fotografia degli indirizzi non valida: IP '$($i.ip)'" }
                $pref = 0
                if (-not [int]::TryParse([string]$i.prefisso, [ref]$pref) -or $pref -lt 0 -or $pref -gt $famiglia.max) { throw "fotografia degli indirizzi non valida: prefisso '$($i.prefisso)'" }
            }
            foreach ($g in @($s.($famiglia.gw))) {
                $ip = $null
                if (-not [System.Net.IPAddress]::TryParse([string]$g, [ref]$ip) -or $ip.AddressFamily -ne $famiglia.inet) { throw "fotografia degli indirizzi non valida: gateway '$g'" }
            }
            $dns = @($s.($famiglia.dns))
            if ($dns.Count -gt 16) { throw 'fotografia degli indirizzi non valida: troppi DNS' }
            foreach ($d in $dns) {
                $ip = $null
                if (-not [System.Net.IPAddress]::TryParse([string]$d, [ref]$ip) -or $ip.AddressFamily -ne $famiglia.inet) { throw "fotografia degli indirizzi non valida: DNS '$d'" }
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
    # Senza fotografia non si resetta: non si puo' sapere se un indirizzo
    # manuale andrebbe perso.
    if (@($foto.schede).Count -eq 0) {
        throw "fotografia degli indirizzi non riuscita (nessuna scheda rilevata): reset non eseguito, per non perdere un eventuale indirizzo manuale"
    }
    $codice = Invoke-CCNetComandoCodice -Exe 'netsh.exe' -Argomenti $Argomenti
    $manuali = @(Get-CCNetSchedeManuali -Fotografia $foto)
    if ($manuali.Count -eq 0) {
        if ($codice -ne 0) { throw "netsh.exe ha restituito il codice $codice" }
        return $null
    }
    $dettaglio = Restore-CCNetFotografiaIp -Fotografia $foto -Forza
    if ($codice -ne 0) {
        $dettaglio | Add-Member -NotePropertyName 'avviso' -NotePropertyValue "netsh ha restituito il codice ${codice}: alcune chiavi non sono state azzerate, ma la configurazione manuale e' stata ripristinata e verificata."
    }
    $dettaglio
}

function Get-CCNetStatoOperazione {
    param($Azione)
    $op = [string](Get-CCNetParametro $Azione 'operazione')
    switch ($op) {
        'reset-ip' {
            return [pscustomobject][ordered]@{ operazione = $op; ip = (Get-CCNetFotografiaIp) }
        }
        'reset-winsock' {
            return [pscustomobject][ordered]@{ operazione = $op; ip = (Get-CCNetFotografiaIp) }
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
        default { throw "Operazione di rete sconosciuta: $op" }
    }
}

function Restore-CCNetOperazione {
    param($Azione, $Stato)
    $op = [string](Get-CCNetParametro $Azione 'operazione')
    if ($null -eq $Stato) { return }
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
            if ($null -eq $foto) { throw "fotografia degli indirizzi mancante: il reset TCP/IP non si annulla" }
            # Solo schede in DHCP: la configurazione fotografata e' gia' quella
            # attuale, non c'e' nulla da riapplicare (il reset in se' resta).
            if (@(Get-CCNetSchedeManuali -Fotografia $foto).Count -eq 0) { return }
            $null = Restore-CCNetFotografiaIp -Fotografia $foto
        }
        'reset-winsock' {
            $foto = Get-CCNetProprieta $Stato 'ip'
            if ($null -eq $foto) { throw "fotografia degli indirizzi mancante: il reset Winsock non si annulla" }
            if (@(Get-CCNetSchedeManuali -Fotografia $foto).Count -eq 0) { return }
            $null = Restore-CCNetFotografiaIp -Fotografia $foto
        }
        'reset-winhttp' {
            $w = Get-CCNetProprieta $Stato 'winhttp'
            $server = ''
            $bypass = ''
            if ($null -ne $w) { $server = [string](Get-CCNetProprieta $w 'server'); $bypass = [string](Get-CCNetProprieta $w 'bypass') }
            if (-not $server) { throw "nessun proxy WinHTTP da ripristinare: l'azzeramento resta" }
            $arg = @('winhttp', 'set', 'proxy', "proxy-server=`"$server`"")
            if ($bypass) { $arg += "bypass-list=`"$bypass`"" }
            $codice = Invoke-CCNetComandoCodice -Exe 'netsh.exe' -Argomenti $arg
            if ($codice -ne 0) { throw "netsh.exe ha restituito il codice $codice ripristinando il proxy WinHTTP '$server'" }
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
