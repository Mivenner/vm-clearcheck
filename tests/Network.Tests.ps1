BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    $script:Cli = Join-Path $script:Root 'engine\clearcheck.ps1'
    if ($PSVersionTable.PSEdition -eq 'Core') { $script:Exe = (Get-Process -Id $PID).Path } else { $script:Exe = 'powershell.exe' }
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:VecchioData = $env:VMCC_DATA
    . (Join-Path $PSScriptRoot 'Supporto.ps1')
    $script:BaseFidata = New-TestBaseFidata
    $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-rete-'

    $script:ChiaveProxy = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    $script:NomiProxy = @('ProxyEnable', 'ProxyServer', 'AutoConfigURL')
    $script:ChiaveProva = 'HKCU:\Software\VMCCTest\Rete\Tcpip'

    function Get-TestValoreReg {
        param([string]$Chiave, [string]$Nome)
        if (-not (Test-Path -LiteralPath $Chiave)) { return $null }
        $p = (Get-ItemProperty -LiteralPath $Chiave -ErrorAction SilentlyContinue).PSObject.Properties[$Nome]
        if ($null -eq $p) { return $null }
        $p.Value
    }
    function Restore-TestProxy {
        foreach ($n in $script:NomiProxy) {
            $o = $script:ProxyOriginale[$n]
            if ($o.esiste) { $null = Set-ItemProperty -LiteralPath $script:ChiaveProxy -Name $n -Value $o.valore -Type $o.tipo }
            else { Remove-ItemProperty -LiteralPath $script:ChiaveProxy -Name $n -ErrorAction SilentlyContinue }
        }
    }
    function Set-TestProxy {
        param($Abilitato, $Server, $Pac)
        $k = $script:ChiaveProxy
        if ($null -eq $Abilitato) { Remove-ItemProperty -LiteralPath $k -Name 'ProxyEnable' -ErrorAction SilentlyContinue } else { $null = Set-ItemProperty -LiteralPath $k -Name 'ProxyEnable' -Value $Abilitato -Type DWord }
        if ($null -eq $Server) { Remove-ItemProperty -LiteralPath $k -Name 'ProxyServer' -ErrorAction SilentlyContinue } else { $null = Set-ItemProperty -LiteralPath $k -Name 'ProxyServer' -Value $Server -Type String }
        if ($null -eq $Pac) { Remove-ItemProperty -LiteralPath $k -Name 'AutoConfigURL' -ErrorAction SilentlyContinue } else { $null = Set-ItemProperty -LiteralPath $k -Name 'AutoConfigURL' -Value $Pac -Type String }
    }

    # Valori reali di HKCU: salvati ora, ripristinati esattamente in AfterAll (si toglie quello che prima non c'era).
    $script:ProxyOriginale = @{}
    foreach ($n in $script:NomiProxy) {
        $v = Get-TestValoreReg -Chiave $script:ChiaveProxy -Nome $n
        if ($null -eq $v) { $script:ProxyOriginale[$n] = @{ esiste = $false } }
        else { $script:ProxyOriginale[$n] = @{ esiste = $true; valore = $v; tipo = [string](Get-Item -LiteralPath $script:ChiaveProxy).GetValueKind($n) } }
    }

    function Get-TestHash { param([string]$Percorso) (Get-FileHash -LiteralPath $Percorso -Algorithm SHA256).Hash }
}

AfterAll {
    $env:VMCC_HOSTS = $null
    $env:VMCC_TCPIP = $null
    try { Restore-TestProxy } catch { $null = $_ }
    try { Remove-Item -LiteralPath 'HKCU:\Software\VMCCTest\Rete' -Recurse -Force -ErrorAction SilentlyContinue } catch { $null = $_ }
    Remove-TestBaseFidata $script:BaseFidata
    $env:VMCC_DATA = $script:VecchioData
}

Describe 'Select-CCNetWinsockUnici' {
    It 'lo stesso componente 32/64 bit e una voce sola' {
        $voci = @(
            'NSP: C:\Program Files\Bonjour\mdnsNSP.dll  Bonjour',
            'NSP: C:\Program Files (x86)\Bonjour\mdnsNSP.dll  Bonjour',
            'LSP: C:\Program Files\Altro\altro.dll'
        )
        @(Select-CCNetWinsockUnici -Voci $voci).Count | Should -Be 2
    }
}

Describe 'Invoke-CCNetDiagnosi rapida' {
    BeforeAll {
        # La diagnosi interroga la rete vera (DNS e siti): su un runner CI un
        # intoppo transitorio di rete puo' far fallire una sezione una volta
        # sola. Riprova fino a tre volte; se una sezione continua a non
        # completarsi, il test sotto fallisce comunque con categoria e motivo.
        $script:Diag = $null
        foreach ($tentativo in 1..3) {
            $script:Diag = Invoke-CCNetDiagnosi -Siti 'www.github.com', 'www.microsoft.com'
            $na = @($script:Diag.risultati | Where-Object { $_.titolo -eq 'Controllo non completato' })
            if ($na.Count -eq 0) { break }
            if ($tentativo -lt 3) { Start-Sleep -Seconds 5 }
        }
    }
    It "nessun 'Controllo non completato'" {
        $na = @($script:Diag.risultati | Where-Object { $_.titolo -eq 'Controllo non completato' })
        (($na | ForEach-Object { $_.categoria + ': ' + $_.messaggio }) -join ' | ') | Should -Be ''
    }
    It 'niente Get-NetIPConfiguration nel modulo rete' {
        # Su alcune macchine (schede multiple o virtuali) Get-NetIPConfiguration
        # lancia "Exception setting NetAdapter" gia' costruendo l'oggetto,
        # perche' la proprieta' NetAdapter arriva come array: la sezione
        # Adattatori deve usare i cmdlet granulari incrociati per
        # InterfaceIndex (Get-NetAdapter, Get-NetIPAddress, Get-NetRoute,
        # Get-DnsClientServerAddress).
        $sorgente = Get-Content -LiteralPath (Join-Path $script:Root 'engine\modules\Network.ps1') -Raw
        $sorgente | Should -Not -Match '\.NetAdapter\.'
        $sorgente | Should -Not -Match 'Get-NetIPConfiguration\s+[-|]'
    }
    It 'almeno 15 risultati con i campi attesi' {
        @($script:Diag.risultati).Count | Should -BeGreaterOrEqual 15
        foreach ($x in @($script:Diag.risultati)) {
            ($x.PSObject.Properties.Name -join ',') | Should -Be 'categoria,titolo,stato,messaggio,dettagli,azione'
            @('OK', 'INFO', 'WARN', 'CRIT', 'NA') | Should -Contain $x.stato
        }
    }
    It 'categoria <_> presente' -ForEach @('Adattatori', 'Proxy', 'Registro', 'DNS', "Connettivita'") {
        $nome = $_
        @($script:Diag.risultati | Where-Object { $_.categoria -like "$nome*" }).Count | Should -BeGreaterThan 0
    }
    It 'senza -Completa niente IP pubblico, traceroute, MTU' {
        $script:Diag.dati.PSObject.Properties['ip_pubblico'] | Should -BeNullOrEmpty
        $script:Diag.dati.PSObject.Properties['percorsi'] | Should -BeNullOrEmpty
        $script:Diag.dati.PSObject.Properties['mtu'] | Should -BeNullOrEmpty
        @($script:Diag.risultati | Where-Object { $_.categoria -eq 'Percorso dei pacchetti' }).Count | Should -Be 0
    }
    It 'Invoke-CCNetQuick restituisce critici e avvisi interi' {
        $q = Invoke-CCNetQuick
        $q.critici | Should -BeOfType [int]
        $q.avvisi | Should -BeOfType [int]
        $q.critici | Should -BeGreaterOrEqual 0
        foreach ($d in @($q.dettagli)) {
            $d | Should -BeOfType [string]
            $d.Length | Should -BeLessOrEqual 300
        }
        if (($q.critici + $q.avvisi) -gt 0) { @($q.dettagli).Count | Should -BeGreaterThan 0 }
    }
}

Describe 'ConvertTo-CCNetDettagliRapidi' {
    BeforeAll {
        function New-TestRisultatoRete {
            param([string]$Stato, [string]$Titolo, [string]$Messaggio, [string]$Dettagli = '')
            New-CCResult -Categoria 'Registro' -Titolo $Titolo -Stato $Stato -Messaggio $Messaggio -Dettagli $Dettagli
        }
    }

    It 'nomina le operazioni sospette sotto la loro intestazione' {
        $r = New-TestRisultatoRete -Stato 'CRIT' -Titolo 'Operazioni pianificate' -Messaggio '2 operazioni con comandi sospetti' -Dettagli "\InetHealth: conhost.exe --headless powershell -e JABz...`n\exodusUpdate: C:\Users\Michele\AppData\Roaming\exodusUpdater\exodus.exe "
        $righe = @(ConvertTo-CCNetDettagliRapidi -Risultati @($r))
        $righe.Count | Should -Be 3
        $righe[0] | Should -Be 'Critico - Operazioni pianificate: 2 operazioni con comandi sospetti'
        $righe[1] | Should -Match 'InetHealth: conhost\.exe'
        $righe[2] | Should -Match 'exodusUpdate: C:\\Users\\Michele'
        $righe[1].StartsWith('  ') | Should -BeTrue
    }
    It 'gli avvisi hanno la loro intestazione e gli altri stati restano fuori' {
        $ris = @(
            (New-TestRisultatoRete -Stato 'WARN' -Titolo 'Firewall' -Messaggio 'profilo spento'),
            (New-TestRisultatoRete -Stato 'OK' -Titolo 'DNS' -Messaggio 'ok' -Dettagli 'dettaglio ok'),
            (New-TestRisultatoRete -Stato 'INFO' -Titolo 'Avvio' -Messaggio 'info' -Dettagli 'dettaglio info')
        )
        $righe = @(ConvertTo-CCNetDettagliRapidi -Risultati $ris)
        $righe.Count | Should -Be 1
        $righe[0] | Should -Be 'Avviso - Firewall: profilo spento'
    }
    It 'oltre 10 righe di dettaglio tronca e dichiara le altre' {
        $det = ((1..13 | ForEach-Object { "operazione $_" }) -join "`n")
        $righe = @(ConvertTo-CCNetDettagliRapidi -Risultati @((New-TestRisultatoRete -Stato 'CRIT' -Titolo 'Operazioni pianificate' -Messaggio '13 operazioni con comandi sospetti' -Dettagli $det)))
        $righe.Count | Should -Be 12
        $righe[11] | Should -Match '\+3 altre righe$'
        $det11 = ((1..11 | ForEach-Object { "operazione $_" }) -join "`n")
        $righe11 = @(ConvertTo-CCNetDettagliRapidi -Risultati @((New-TestRisultatoRete -Stato 'CRIT' -Titolo 'Operazioni pianificate' -Messaggio '11 operazioni con comandi sospetti' -Dettagli $det11)))
        $righe11[11] | Should -Match '\+1 altra riga$'
    }
    It 'le righe lunghissime vengono troncate a 300 caratteri' {
        $lunga = '\Operazione: eseguibile.exe ' + ('A' * 500)
        $righe = @(ConvertTo-CCNetDettagliRapidi -Risultati @((New-TestRisultatoRete -Stato 'CRIT' -Titolo 'Operazioni pianificate' -Messaggio '1 operazioni con comandi sospetti' -Dettagli $lunga)))
        $righe[1].Length | Should -Be 300
        $righe[1] | Should -Match '\.\.\.$'
    }
    It 'il tetto complessivo ferma a 60 righe e dichiara le omesse' {
        $ris = @()
        foreach ($i in 1..8) {
            $det = ((1..10 | ForEach-Object { "voce $_" }) -join "`n")
            $ris += New-TestRisultatoRete -Stato 'CRIT' -Titolo "Controllo $i" -Messaggio 'fallito' -Dettagli $det
        }
        $righe = @(ConvertTo-CCNetDettagliRapidi -Risultati $ris)
        $righe.Count | Should -Be 61
        $righe[60] | Should -Match '\+28 altre righe$'
    }
    It 'in inglese intestazioni e conteggio sono tradotti' {
        try {
            $null = Set-CCLingua -Codice 'en'
            $det = ((1..11 | ForEach-Object { "task $_" }) -join "`n")
            $righe = @(ConvertTo-CCNetDettagliRapidi -Risultati @((New-TestRisultatoRete -Stato 'CRIT' -Titolo 'Scheduled tasks' -Messaggio '11 tasks with suspicious commands' -Dettagli $det)))
            $righe[0] | Should -Be 'Critical - Scheduled tasks: 11 tasks with suspicious commands'
            $righe[11] | Should -Match '\+1 more line$'
        }
        finally { $null = Set-CCLingua -Codice 'it' }
    }
    It 'Invoke-CCNetQuick dettaglia i controlli falliti, non solo il conteggio' {
        $q = Invoke-CCNetQuick
        $intestazioni = @($q.dettagli | Where-Object { $_ -match '^(Critico|Avviso) - .+: .+' })
        $intestazioni.Count | Should -Be ($q.critici + $q.avvisi)
        foreach ($d in @($q.dettagli)) {
            $d | Should -Match '^(Critico|Avviso) - .+: .+|^  .+'
        }
    }
}

Describe 'File hosts' {
    BeforeAll {
        $script:Hosts = Join-Path $TestDrive 'hosts'
        $righe = @('# prova', '127.0.0.1 localhost', '1.2.3.4 www.paypal.com', '10.0.0.5 nas.locale')
        [IO.File]::WriteAllText($script:Hosts, (($righe -join "`r`n") + "`r`n"), (New-Object System.Text.ASCIIEncoding))
        $script:Pulito = Join-Path $TestDrive 'hosts-pulito'
        [IO.File]::WriteAllText($script:Pulito, "# solo commenti`r`n", (New-Object System.Text.ASCIIEncoding))
    }
    It 'dirottamento finto: CRIT e proposta hosts-pulisci' {
        $ctx = New-CCNetContext -HostsPath $script:Hosts -Siti @('www.github.com') -SoloFix
        Test-CCNetHosts -Ctx $ctx
        $voce = @($ctx.Risultati | Where-Object { $_.titolo -eq 'File hosts' })[0]
        $voce.stato | Should -Be 'CRIT'
        $fix = @(Get-CCNetFixes -Ctx $ctx | Where-Object { $_.operazione -eq 'hosts-pulisci' })
        $fix.Count | Should -Be 1
        $fix[0].parametri.percorso | Should -Be $script:Hosts
        @($fix[0].parametri.righe) | Should -Contain '1.2.3.4 www.paypal.com'
    }
    It 'file hosts pulito: nessuna proposta' {
        $ctx = New-CCNetContext -HostsPath $script:Pulito -Siti @('www.github.com') -SoloFix
        Test-CCNetHosts -Ctx $ctx
        @(Get-CCNetFixes -Ctx $ctx | Where-Object { $_.operazione -eq 'hosts-pulisci' }).Count | Should -Be 0
    }
    It 'applica e ripristina: il file torna identico (hash)' {
        $ctx = New-CCNetContext -HostsPath $script:Hosts -Siti @('www.github.com') -SoloFix
        Test-CCNetHosts -Ctx $ctx
        $fix = @(Get-CCNetFixes -Ctx $ctx | Where-Object { $_.operazione -eq 'hosts-pulisci' })[0]
        $az = New-CCNetAzione -Operazione $fix.operazione -Parametri $fix.parametri -Motivo $fix.motivo
        { Assert-CCAzione -Azione $az } | Should -Not -Throw
        $az.livello | Should -Be 'avanzata'
        $prima = Get-TestHash $script:Hosts
        $sess = Invoke-CCApply -Azioni @($az) -Descrizione 'prova hosts'
        @($sess.voci)[0].esito | Should -Be 'fatto'
        $testo = Get-Content -LiteralPath $script:Hosts -Raw
        $testo | Should -Not -Match 'paypal'
        $testo | Should -Match 'nas\.locale'
        (Get-TestHash $script:Hosts) | Should -Not -Be $prima
        # Il ripristino accetta solo il file hosts configurato: qui quello di prova (VMCC_HOSTS).
        $env:VMCC_HOSTS = $script:Hosts
        try { $esiti = @(Invoke-CCRestore -Sessione $sess.id) }
        finally { $env:VMCC_HOSTS = $null }
        $esiti[0].esito | Should -Be 'ripristinata'
        (Get-TestHash $script:Hosts) | Should -Be $prima
    }
    It 'percorso hosts non standard: CRIT, proposta e ripristino del valore' {
        $null = New-Item -Path $script:ChiaveProva -Force
        $null = Set-ItemProperty -LiteralPath $script:ChiaveProva -Name 'DataBasePath' -Value 'D:\evil' -Type String
        $ctx = New-CCNetContext -HostsPath $script:Pulito -Siti @('www.github.com') -TcpipKey $script:ChiaveProva -SoloFix
        Test-CCNetHosts -Ctx $ctx
        @($ctx.Risultati | Where-Object { $_.titolo -eq 'Percorso del file hosts' })[0].stato | Should -Be 'CRIT'
        $fix = @(Get-CCNetFixes -Ctx $ctx | Where-Object { $_.operazione -eq 'hosts-percorso' })
        $fix.Count | Should -Be 1
        $az = New-CCNetAzione -Operazione 'hosts-percorso' -Parametri ([pscustomobject]@{ chiave = $script:ChiaveProva }) -Motivo $fix[0].motivo
        $sess = Invoke-CCApply -Azioni @($az) -Descrizione 'prova percorso'
        @($sess.voci)[0].esito | Should -Be 'fatto'
        $grezzo = (Get-Item -LiteralPath $script:ChiaveProva).GetValue('DataBasePath', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $grezzo | Should -Be '%SystemRoot%\System32\drivers\etc'
        $env:VMCC_TCPIP = $script:ChiaveProva
        try { $esiti = @(Invoke-CCRestore -Sessione $sess.id) }
        finally { $env:VMCC_TCPIP = $null }
        $esiti[0].esito | Should -Be 'ripristinata'
        (Get-TestValoreReg -Chiave $script:ChiaveProva -Nome 'DataBasePath') | Should -Be 'D:\evil'
    }
}

Describe 'proxy-utente-off' {
    It 'rileva il proxy locale, lo disattiva e lo ripristina' {
        try {
            Set-TestProxy -Abilitato 1 -Server '127.0.0.1:8888' -Pac 'http://127.0.0.1:1/p.pac'
            $ctx = New-CCNetContext -Siti @('www.github.com') -SoloFix
            Test-CCNetProxy -Ctx $ctx
            @(Get-CCNetFixes -Ctx $ctx | Where-Object { $_.operazione -eq 'proxy-utente-off' }).Count | Should -Be 1
            $az = New-CCNetAzione -Operazione 'proxy-utente-off'
            { Assert-CCAzione -Azione $az } | Should -Not -Throw
            $sess = Invoke-CCApply -Azioni @($az) -Descrizione 'prova proxy'
            @($sess.voci)[0].esito | Should -Be 'fatto'
            (Get-TestValoreReg -Chiave $script:ChiaveProxy -Nome 'ProxyEnable') | Should -Be 0
            (Get-TestValoreReg -Chiave $script:ChiaveProxy -Nome 'ProxyServer') | Should -BeNullOrEmpty
            (Get-TestValoreReg -Chiave $script:ChiaveProxy -Nome 'AutoConfigURL') | Should -BeNullOrEmpty
            $esiti = @(Invoke-CCRestore -Sessione $sess.id)
            $esiti[0].esito | Should -Be 'ripristinata'
            (Get-TestValoreReg -Chiave $script:ChiaveProxy -Nome 'ProxyEnable') | Should -Be 1
            (Get-TestValoreReg -Chiave $script:ChiaveProxy -Nome 'ProxyServer') | Should -Be '127.0.0.1:8888'
            (Get-TestValoreReg -Chiave $script:ChiaveProxy -Nome 'AutoConfigURL') | Should -Be 'http://127.0.0.1:1/p.pac'
        }
        finally { Restore-TestProxy }
    }
    It 'se prima i valori non esistevano, il ripristino li toglie' {
        try {
            Set-TestProxy -Abilitato $null -Server $null -Pac $null
            $az = New-CCNetAzione -Operazione 'proxy-utente-off'
            $sess = Invoke-CCApply -Azioni @($az) -Descrizione 'prova proxy assente'
            (Get-TestValoreReg -Chiave $script:ChiaveProxy -Nome 'ProxyEnable') | Should -Be 0
            $null = Invoke-CCRestore -Sessione $sess.id
            (Get-TestValoreReg -Chiave $script:ChiaveProxy -Nome 'ProxyEnable') | Should -BeNullOrEmpty
            (Get-TestValoreReg -Chiave $script:ChiaveProxy -Nome 'ProxyServer') | Should -BeNullOrEmpty
            (Get-TestValoreReg -Chiave $script:ChiaveProxy -Nome 'AutoConfigURL') | Should -BeNullOrEmpty
        }
        finally { Restore-TestProxy }
    }
}

Describe 'Azioni di rete nel piano' {
    It 'il cliente vede solo flush-dns e flush-arp' {
        $ids = @(Get-CCPlan -Modalita cliente | Where-Object { $_.id -match '^rete-(flush|reset|proxy|hosts|dns)' } | ForEach-Object { $_.id } | Sort-Object)
        ($ids -join ',') | Should -Be 'rete-flush-arp,rete-flush-dns'
    }
    It 'il tecnico vede anche i reset (avanzata)' {
        $piano = @(Get-CCPlan -Modalita tecnico)
        foreach ($id in 'rete-flush-dns', 'rete-flush-arp', 'rete-reset-winhttp', 'rete-reset-winsock', 'rete-reset-ip') {
            @($piano | Where-Object { $_.id -eq $id }).Count | Should -Be 1
        }
        @($piano | Where-Object { $_.id -eq 'rete-reset-ip' })[0].livello | Should -Be 'avanzata'
        @($piano | Where-Object { $_.id -eq 'rete-reset-winsock' })[0].riavvio | Should -BeTrue
    }
    It 'livello e reversibilita di <op>' -ForEach @(
        @{ op = 'flush-dns'; livello = 'sicura'; tipo = 'rete'; rev = $true },
        @{ op = 'flush-arp'; livello = 'sicura'; tipo = 'rete'; rev = $true },
        @{ op = 'reset-winhttp'; livello = 'avanzata'; tipo = 'rete-reset'; rev = $true },
        @{ op = 'reset-winsock'; livello = 'avanzata'; tipo = 'rete-reset'; rev = $true },
        @{ op = 'reset-ip'; livello = 'avanzata'; tipo = 'rete-reset'; rev = $true },
        @{ op = 'proxy-utente-off'; livello = 'avanzata'; tipo = 'rete'; rev = $true },
        @{ op = 'hosts-pulisci'; livello = 'avanzata'; tipo = 'rete'; rev = $true },
        @{ op = 'hosts-percorso'; livello = 'avanzata'; tipo = 'rete'; rev = $true },
        @{ op = 'dns-dhcp'; livello = 'avanzata'; tipo = 'rete'; rev = $true }
    ) {
        $az = New-CCNetAzione -Operazione $op
        { Assert-CCAzione -Azione $az } | Should -Not -Throw
        $az.livello | Should -Be $livello
        $az.tipo | Should -Be $tipo
        $az.modulo | Should -Be 'rete'
        (Get-CCExecutor -Tipo $az.tipo).Reversibile | Should -Be $rev
    }
    It 'le azioni generate entrano nel piano del tecnico, non in quello del cliente' {
        Mock -ModuleName VMClearCheck Get-CCNetFixes {
            [pscustomobject]@{ operazione = 'proxy-utente-off'; parametri = [pscustomobject]@{}; motivo = 'prova' }
        }
        @(Get-CCPlan -Modalita tecnico | Where-Object { $_.id -eq 'rete-proxy-utente-off' }).Count | Should -Be 1
        @(Get-CCPlan -Modalita cliente | Where-Object { $_.id -eq 'rete-proxy-utente-off' }).Count | Should -Be 0
    }
    It 'dns-dhcp: lo stato salvato contiene i server precedenti' {
        Mock -ModuleName VMClearCheck Get-CCNetNameServer { if ($Ipv6) { '2001:4860:4860::8888' } else { '9.9.9.9 1.2.3.4' } }
        $az = New-CCNetAzione -Operazione 'dns-dhcp' -Parametri ([pscustomobject]@{ interfacce = @('{00000000-0000-0000-0000-000000000001}', 'globale') })
        $az.livello | Should -Be 'avanzata'
        $ex = Get-CCExecutor -Tipo 'rete'
        $stato = & $ex.GetState $az
        @($stato.interfacce).Count | Should -Be 2
        @($stato.interfacce[0].server) | Should -Contain '9.9.9.9'
        @($stato.interfacce[0].server) | Should -Contain '1.2.3.4'
        $stato.interfacce[1].guid | Should -Be 'globale'
        @($stato.interfacce[0].server6) | Should -Contain '2001:4860:4860::8888'
        @($stato.interfacce[0].server) | Should -Not -Contain '2001:4860:4860::8888'
    }
    It 'dns sconosciuti: Get-CCNetFixes propone dns-dhcp' {
        $ctx = New-CCNetContext -Siti @('www.github.com') -SoloFix
        $ctx.Fix.DnsIf = @('{00000000-0000-0000-0000-000000000001}')
        $fix = @(Get-CCNetFixes -Ctx $ctx | Where-Object { $_.operazione -eq 'dns-dhcp' })
        $fix.Count | Should -Be 1
        @($fix[0].parametri.interfacce).Count | Should -Be 1
    }
    It 'Get-CCNetFixes senza contesto non fallisce' {
        { $null = @(Get-CCNetFixes) } | Should -Not -Throw
    }
}

Describe 'Get-CCNetCertStato' {
    It "errori '<e>' -> <atteso>" -ForEach @(
        @{ e = ''; atteso = 'OK' },
        @{ e = 'None'; atteso = 'OK' },
        @{ e = 'RemoteCertificateNameMismatch'; atteso = 'CRIT' },
        @{ e = 'RemoteCertificateChainErrors'; atteso = 'CRIT' },
        @{ e = 'RemoteCertificateNameMismatch, RemoteCertificateChainErrors'; atteso = 'CRIT' }
    ) {
        Get-CCNetCertStato -Errori $e | Should -Be $atteso
    }
}

Describe 'Test-CCNetSito' {
    It 'un sito vero risponde via TLS senza errori di certificato (il contenitore degli errori funziona)' {
        $r = Test-CCNetSito -Sito 'www.github.com' -Timeout 8000
        $r.errore | Should -Be ''
        $r.tls_ms | Should -BeGreaterOrEqual 0
        $r.cert_errori | Should -Be ''
        $r.emittente | Should -Not -BeNullOrEmpty
    }
}

Describe 'Cartella del monitoraggio' {
    It 'senza amministratore il CSV va nella cartella locale dell utente, mai nella cartella dati' {
        $vecchio = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-mon-'
            Mock -ModuleName VMClearCheck Test-CCAdmin { $false }
            $d = Get-CCCartellaMonitor
            $d | Should -BeLike ((Join-Path ([System.Environment]::GetFolderPath('LocalApplicationData')) 'VM ClearCheck') + '*')
            Test-Path -LiteralPath $d -PathType Container | Should -BeTrue
            Test-Path -LiteralPath $env:VMCC_DATA | Should -BeFalse
        }
        finally { $env:VMCC_DATA = $vecchio }
    }
    It 'da amministratore il CSV va in report nella cartella dati' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        Get-CCCartellaMonitor | Should -Be (Get-CCDataDir -Sub 'report')
    }
}

Describe 'Invoke-CCNetMonitor' {
    It 'almeno 2 campioni, CSV in report\ e il riepilogo non sovrascrive i risultati' {
        $m = Invoke-CCNetMonitor -Minuti 1 -Intervallo 15 -Siti 'www.github.com'
        $camp = @($m.dati.monitoraggio.campioni)
        $camp.Count | Should -BeGreaterOrEqual 2
        # regressione $r/$R: i risultati della diagnosi restano e il riepilogo e' un risultato vero
        @($m.risultati).Count | Should -BeGreaterOrEqual 15
        @($m.risultati | Where-Object { $_.categoria -eq 'Monitoraggio' -and $_.titolo -eq 'Andamento' }).Count | Should -Be 1
        foreach ($x in @($m.risultati)) { $x.PSObject.Properties['categoria'] | Should -Not -BeNullOrEmpty }
        $csv = [string]$m.dati.monitoraggio.csv
        Test-Path -LiteralPath $csv | Should -BeTrue
        $csv | Should -BeLike ((Join-Path (Get-CCDataDir -Sub 'report') '') + '*')
        @(Get-Content -LiteralPath $csv).Count | Should -Be ($camp.Count + 1)
        $camp[0].PSObject.Properties['esito'] | Should -Not -BeNullOrEmpty
    }
}

Describe 'CLI rete' {
    It 'rete esce con 0, 1 o 2 e produce la diagnosi' {
        $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Cli -Comando rete 2>$null
        $codice = $LASTEXITCODE
        @(0, 1, 2) | Should -Contain $codice
        $j = (($out | ForEach-Object { "$_" }) -join "`n") | ConvertFrom-Json
        $j.ok | Should -BeTrue
        $j.comando | Should -Be 'rete'
        @($j.dati.risultati).Count | Should -BeGreaterOrEqual 15
    }
}

Describe 'Fotografia indirizzi manuali (reset TCP/IP)' {
    BeforeAll {
        # Dati grezzi finti con la stessa forma di Get-CCNetDatiIpGrezzi:
        # Ethernet con indirizzo manuale, Wi-Fi in DHCP.
        function New-TestDatiIp {
            param([ValidateSet('manuale', 'dopo-reset', 'dhcp', 'apipa')][string]$Stato = 'manuale')
            $guidEth = [guid]'11111111-1111-1111-1111-111111111111'
            $guidWifi = [guid]'22222222-2222-2222-2222-222222222222'
            $guidBt = [guid]'33333333-3333-3333-3333-333333333333'
            $schede = @(
                [pscustomobject]@{ Name = 'Ethernet'; InterfaceIndex = 7; InterfaceGuid = $guidEth; Status = 'Up' }
                [pscustomobject]@{ Name = 'Wi-Fi'; InterfaceIndex = 9; InterfaceGuid = $guidWifi; Status = 'Up' }
                # Come sul PC vero: Bluetooth scollegata, IPv6 con DHCP disattivato di serie.
                [pscustomobject]@{ Name = 'Connessione di rete Bluetooth'; InterfaceIndex = 11; InterfaceGuid = $guidBt; Status = 'Disconnected' }
            )
            $dnsReg = @{
                "{$guidEth}"  = [pscustomobject]@{ server4 = ''; server6 = '' }
                "{$guidWifi}" = [pscustomobject]@{ server4 = ''; server6 = '' }
                "{$guidBt}"   = [pscustomobject]@{ server4 = ''; server6 = '' }
            }
            if ($Stato -eq 'manuale') {
                $dnsReg["{$guidEth}"] = [pscustomobject]@{ server4 = '192.168.1.1,8.8.8.8'; server6 = '' }
                return [pscustomobject][ordered]@{
                    schede = $schede
                    interfacce4 = @(
                        [pscustomobject]@{ InterfaceIndex = 7; Dhcp = 'Disabled' }
                        [pscustomobject]@{ InterfaceIndex = 9; Dhcp = 'Enabled' }
                    )
                    interfacce6 = @(
                        [pscustomobject]@{ InterfaceIndex = 7; Dhcp = 'Enabled' }
                        [pscustomobject]@{ InterfaceIndex = 11; Dhcp = 'Disabled' }
                    )
                    indirizzi4 = @(
                        [pscustomobject]@{ InterfaceIndex = 7; IPAddress = '192.168.1.50'; PrefixLength = 24; PrefixOrigin = 'Manual' }
                        [pscustomobject]@{ InterfaceIndex = 9; IPAddress = '192.168.1.80'; PrefixLength = 24; PrefixOrigin = 'Dhcp' }
                    )
                    indirizzi6 = @()
                    rotte4 = @(
                        [pscustomobject]@{ InterfaceIndex = 7; NextHop = '192.168.1.1' }
                        [pscustomobject]@{ InterfaceIndex = 9; NextHop = '192.168.1.1' }
                    )
                    rotte6 = @()
                    dns4 = @(
                        [pscustomobject]@{ InterfaceIndex = 7; ServerAddresses = @('192.168.1.1', '8.8.8.8') }
                        [pscustomobject]@{ InterfaceIndex = 9; ServerAddresses = @('192.168.1.1') }
                    )
                    dns6 = @()
                    dns_registro = $dnsReg
                }
            }
            if ($Stato -eq 'dopo-reset') {
                # Dopo netsh int ip reset: DHCP riattivo, indirizzo APIPA, niente gateway ne' DNS manuali.
                return [pscustomobject][ordered]@{
                    schede = $schede
                    interfacce4 = @(
                        [pscustomobject]@{ InterfaceIndex = 7; Dhcp = 'Enabled' }
                        [pscustomobject]@{ InterfaceIndex = 9; Dhcp = 'Enabled' }
                    )
                    interfacce6 = @([pscustomobject]@{ InterfaceIndex = 7; Dhcp = 'Enabled' })
                    indirizzi4 = @(
                        [pscustomobject]@{ InterfaceIndex = 7; IPAddress = '169.254.10.20'; PrefixLength = 16; PrefixOrigin = 'Dhcp' }
                        [pscustomobject]@{ InterfaceIndex = 9; IPAddress = '192.168.1.80'; PrefixLength = 24; PrefixOrigin = 'Dhcp' }
                    )
                    indirizzi6 = @()
                    rotte4 = @([pscustomobject]@{ InterfaceIndex = 9; NextHop = '192.168.1.1' })
                    rotte6 = @()
                    dns4 = @([pscustomobject]@{ InterfaceIndex = 9; ServerAddresses = @('192.168.1.1') })
                    dns6 = @()
                    dns_registro = $dnsReg
                }
            }
            if ($Stato -eq 'apipa') {
                # Stato sul PC vero dopo il riavvio del 2026-12-09: DHCP
                # disattivato, indirizzo di emergenza APIPA, nessun gateway,
                # DNS manuali presenti.
                $dnsReg["{$guidEth}"] = [pscustomobject]@{ server4 = '8.8.8.8,8.8.4.4'; server6 = '' }
                return [pscustomobject][ordered]@{
                    schede = $schede
                    interfacce4 = @(
                        [pscustomobject]@{ InterfaceIndex = 7; Dhcp = 'Disabled' }
                        [pscustomobject]@{ InterfaceIndex = 9; Dhcp = 'Enabled' }
                    )
                    interfacce6 = @([pscustomobject]@{ InterfaceIndex = 7; Dhcp = 'Enabled' })
                    indirizzi4 = @(
                        [pscustomobject]@{ InterfaceIndex = 7; IPAddress = '169.254.250.195'; PrefixLength = 16; PrefixOrigin = 'Dhcp' }
                        [pscustomobject]@{ InterfaceIndex = 9; IPAddress = '192.168.1.80'; PrefixLength = 24; PrefixOrigin = 'Dhcp' }
                    )
                    indirizzi6 = @()
                    rotte4 = @([pscustomobject]@{ InterfaceIndex = 9; NextHop = '192.168.1.1' })
                    rotte6 = @()
                    dns4 = @(
                        [pscustomobject]@{ InterfaceIndex = 7; ServerAddresses = @('8.8.8.8', '8.8.4.4') }
                        [pscustomobject]@{ InterfaceIndex = 9; ServerAddresses = @('192.168.1.1') }
                    )
                    dns6 = @()
                    dns_registro = $dnsReg
                }
            }
            # Solo DHCP: nessuna configurazione manuale da salvare.
            [pscustomobject][ordered]@{
                schede = $schede
                interfacce4 = @(
                    [pscustomobject]@{ InterfaceIndex = 7; Dhcp = 'Enabled' }
                    [pscustomobject]@{ InterfaceIndex = 9; Dhcp = 'Enabled' }
                )
                interfacce6 = @()
                indirizzi4 = @(
                    [pscustomobject]@{ InterfaceIndex = 7; IPAddress = '192.168.1.51'; PrefixLength = 24; PrefixOrigin = 'Dhcp' }
                    [pscustomobject]@{ InterfaceIndex = 9; IPAddress = '192.168.1.80'; PrefixLength = 24; PrefixOrigin = 'Dhcp' }
                )
                indirizzi6 = @()
                rotte4 = @([pscustomobject]@{ InterfaceIndex = 7; NextHop = '192.168.1.1' })
                rotte6 = @()
                dns4 = @([pscustomobject]@{ InterfaceIndex = 7; ServerAddresses = @('192.168.1.1') })
                dns6 = @()
                dns_registro = $dnsReg
            }
        }
        function Get-TestFoto { param([string]$Stato = 'manuale') ConvertTo-CCNetFotografiaIp -Dati (New-TestDatiIp -Stato $Stato) }
    }

    BeforeEach {
        $script:OpsEseguite = @()
        $script:ChiamateDati = 0
    }

    It 'fotografia: scheda manuale riconosciuta, DHCP no' {
        $foto = Get-TestFoto
        $manuali = @(Get-CCNetSchedeManuali -Fotografia $foto)
        $manuali.Count | Should -Be 1
        $manuali[0].nome | Should -Be 'Ethernet'
        $manuali[0].indirizzi4[0].ip | Should -Be '192.168.1.50'
        $manuali[0].indirizzi4[0].prefisso | Should -Be 24
        $manuali[0].gateway4 | Should -Contain '192.168.1.1'
        $manuali[0].dns4 | Should -Contain '8.8.8.8'
        $manuali[0].dns_manuale4 | Should -BeTrue
        $wifi = @($foto.schede | Where-Object { $_.nome -eq 'Wi-Fi' })[0]
        $wifi.manuale | Should -BeFalse
    }

    It 'fotografia: scheda manuale scollegata inclusa, DHCP scollegata esclusa' {
        $dati = New-TestDatiIp
        $dati.schede[0].Status = 'Disconnected'
        $dati.schede[1].Status = 'Disconnected'
        $foto = ConvertTo-CCNetFotografiaIp -Dati $dati
        @($foto.schede).Count | Should -Be 1
        $foto.schede[0].nome | Should -Be 'Ethernet'
        $foto.schede[0].attiva | Should -BeFalse
    }

    It 'operazioni di ripristino: dhcp-off, indirizzo con gateway, DNS' {
        $ops = @(Get-CCNetOperazioniRipristinoIp -Fotografia (Get-TestFoto))
        $ops[0].tipo | Should -Be 'dhcp-off'
        $ind = @($ops | Where-Object { $_.tipo -eq 'indirizzo' })[0]
        $ind.ip | Should -Be '192.168.1.50'
        $ind.prefisso | Should -Be 24
        $ind.gateway | Should -Be '192.168.1.1'
        $dns = @($ops | Where-Object { $_.tipo -eq 'dns' })[0]
        $dns.server | Should -Contain '192.168.1.1'
        $dns.server | Should -Contain '8.8.8.8'
    }

    It 'operazioni di ripristino: solo DHCP, nessuna operazione' {
        @(Get-CCNetOperazioniRipristinoIp -Fotografia (Get-TestFoto -Stato 'dhcp')).Count | Should -Be 0
    }

    It 'ripristino riuscito: operazioni eseguite e verifica superata' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi {
            $script:ChiamateDati++
            if ($script:ChiamateDati -eq 1) { New-TestDatiIp -Stato 'dopo-reset' } else { New-TestDatiIp -Stato 'manuale' }
        }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo {
            param($Operazione)
            $script:OpsEseguite += $Operazione
        }
        $dettaglio = Restore-CCNetFotografiaIp -Fotografia (Get-TestFoto) -TentativiVerifica 1 -PausaVerifica 0
        $dettaglio.messaggio | Should -BeLike '*192.168.1.50*riapplicato e verificato*Ethernet*'
        $script:OpsEseguite.Count | Should -BeGreaterThan 0
        @($script:OpsEseguite | Where-Object { $_.tipo -eq 'indirizzo' }).Count | Should -Be 1
    }

    It 'ripristino: configurazione gia presente, nessuna operazione' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'manuale' }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $dettaglio = Restore-CCNetFotografiaIp -Fotografia (Get-TestFoto) -TentativiVerifica 1 -PausaVerifica 0
        $dettaglio.messaggio | Should -BeLike "*gia' presente*"
        $script:OpsEseguite.Count | Should -Be 0
    }

    It 'ripristino fallito: errore onesto con i valori da reimpostare' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'dopo-reset' }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) throw 'accesso negato' }
        $errore = $null
        try { Restore-CCNetFotografiaIp -Fotografia (Get-TestFoto) -TentativiVerifica 1 -PausaVerifica 0 } catch { $errore = $_.Exception.Message }
        $errore | Should -BeLike '*reimpostare a mano*192.168.1.50*192.168.1.1*8.8.8.8*'
    }

    It 'ripristino non verificato: errore onesto con cosa manca' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'dopo-reset' }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) }
        $errore = $null
        try { Restore-CCNetFotografiaIp -Fotografia (Get-TestFoto) -TentativiVerifica 1 -PausaVerifica 0 } catch { $errore = $_.Exception.Message }
        $errore | Should -BeLike '*192.168.1.50/24 assente*'
    }

    It 'fotografia manomessa rifiutata' {
        $foto = Get-TestFoto
        $foto.schede[0].indirizzi4[0].ip = '999.1.1.1'
        { Assert-CCNetFotografiaAmmessa -Fotografia $foto } | Should -Throw '*non valida*'
        $foto2 = Get-TestFoto
        $foto2.schede[0].indirizzi4[0].prefisso = 99
        { Assert-CCNetFotografiaAmmessa -Fotografia $foto2 } | Should -Throw '*non valida*'
    }

    It 'GetState di reset-ip salva la fotografia in sessione' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'manuale' }
        $ex = Get-CCExecutor -Tipo 'rete-reset'
        $stato = & $ex.GetState (New-CCNetAzione -Operazione 'reset-ip')
        @(Get-CCNetSchedeManuali -Fotografia $stato.ip).Count | Should -Be 1
        $stato.ip.schede[0].indirizzi4[0].ip | Should -Be '192.168.1.50'
    }

    It 'reset-ip con codice netsh 1 e IP manuale: fatto con avviso, indirizzo ripristinato' {
        Mock -ModuleName VMClearCheck Invoke-CCNetComandoCodice { 1 }
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi {
            $script:ChiamateDati++
            # 1: nota nel piano, 2: fotografia pre-reset, 3: verifica iniziale, 4+: dopo il ripristino
            if ($script:ChiamateDati -le 2) { New-TestDatiIp -Stato 'manuale' }
            elseif ($script:ChiamateDati -eq 3) { New-TestDatiIp -Stato 'dopo-reset' }
            else { New-TestDatiIp -Stato 'manuale' }
        }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $dettaglio = Invoke-CCNetApplica -Azione (New-CCNetAzione -Operazione 'reset-ip')
        $dettaglio.avviso | Should -BeLike '*codice 1*ripristinata e verificata*'
        $dettaglio.messaggio | Should -BeLike '*192.168.1.50*riapplicato e verificato*'
    }

    It 'reset-ip su PC solo DHCP con codice 1: errore come prima' {
        Mock -ModuleName VMClearCheck Invoke-CCNetComandoCodice { 1 }
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'dhcp' }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        { Invoke-CCNetApplica -Azione (New-CCNetAzione -Operazione 'reset-ip') } | Should -Throw '*codice 1*'
        $script:OpsEseguite.Count | Should -Be 0
    }

    It 'reset-ip su PC solo DHCP con codice 0: nessun dettaglio, nessuna operazione' {
        Mock -ModuleName VMClearCheck Invoke-CCNetComandoCodice { 0 }
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'dhcp' }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        Invoke-CCNetApplica -Azione (New-CCNetAzione -Operazione 'reset-ip') | Should -BeNullOrEmpty
        $script:OpsEseguite.Count | Should -Be 0
    }

    It 'ripristino da Storico: la fotografia salvata viene riapplicata' {
        $az = New-CCNetAzione -Operazione 'reset-ip'
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi {
            $script:ChiamateDati++
            if ($script:ChiamateDati -eq 1) { New-TestDatiIp -Stato 'dopo-reset' } else { New-TestDatiIp -Stato 'manuale' }
        }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $ex = Get-CCExecutor -Tipo 'rete-reset'
        $stato = [pscustomobject][ordered]@{ operazione = 'reset-ip'; ip = (Get-TestFoto) }
        & $ex.Restore $az $stato
        $script:OpsEseguite.Count | Should -BeGreaterThan 0
    }

    It 'ripristino da Storico con fotografia solo DHCP: nessuna operazione, nessun errore' {
        $ex = Get-CCExecutor -Tipo 'rete-reset'
        $stato = [pscustomobject][ordered]@{ operazione = 'reset-ip'; ip = (Get-TestFoto -Stato 'dhcp') }
        Mock -ModuleName VMClearCheck Restore-CCNetFotografiaIp { throw 'non doveva essere chiamata' }
        { & $ex.Restore (New-CCNetAzione -Operazione 'reset-ip') $stato } | Should -Not -Throw
    }

    It 'ripristino da Storico senza fotografia: errore onesto' {
        $ex = Get-CCExecutor -Tipo 'rete-reset'
        $stato = [pscustomobject][ordered]@{ operazione = 'reset-ip' }
        { & $ex.Restore (New-CCNetAzione -Operazione 'reset-ip') $stato } | Should -Throw '*fotografia degli indirizzi mancante*'
    }

    It 'reset-winhttp: fotografia e ripristino del proxy' {
        Mock -ModuleName VMClearCheck Get-CCNetWinHttpProxyDettaglio {
            [pscustomobject][ordered]@{ server = 'proxy.azienda.local:8080'; bypass = '<local>' }
        }
        $script:ArgNetsh = @()
        Mock -ModuleName VMClearCheck Invoke-CCNetComandoCodice {
            param($Exe, $Argomenti)
            $script:ArgNetsh = @($Argomenti)
            0
        }
        $ex = Get-CCExecutor -Tipo 'rete-reset'
        $stato = & $ex.GetState (New-CCNetAzione -Operazione 'reset-winhttp')
        $stato.winhttp.server | Should -Be 'proxy.azienda.local:8080'
        & $ex.Restore (New-CCNetAzione -Operazione 'reset-winhttp') $stato
        ($script:ArgNetsh -join ' ') | Should -BeLike '*proxy-server="proxy.azienda.local:8080"*'
        ($script:ArgNetsh -join ' ') | Should -BeLike '*bypass-list="<local>"*'
    }

    It 'piano: con IP manuale la spiegazione dichiara salvataggio e ripristino' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'manuale' }
        $az = New-CCNetAzione -Operazione 'reset-ip'
        $az.spiegazione | Should -BeLike '*192.168.1.50*salvata prima del reset, ripristinata subito dopo e ricontrollata dopo il riavvio*'
    }

    It 'piano: senza IP manuale nessun indirizzo inventato nella spiegazione' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'dhcp' }
        $az = New-CCNetAzione -Operazione 'reset-ip'
        $az.spiegazione | Should -BeLike '*salvati prima, ripristinati subito dopo con verifica e ricontrollati al primo accesso dopo il riavvio*'
        $az.spiegazione | Should -Not -BeLike '*Su questo PC*'
    }

    It 'fotografia: scheda con solo DHCP IPv6 disattivato non e manuale, niente righe vuote' {
        $foto = Get-TestFoto
        @($foto.schede | Where-Object { $_.nome -like '*Bluetooth*' }).Count | Should -Be 0
        @(Get-CCNetSchedeManuali -Fotografia $foto).Count | Should -Be 1
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'manuale' }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $dettaglio = Restore-CCNetFotografiaIp -Fotografia $foto -Forza -TentativiVerifica 1 -PausaVerifica 0
        $dettaglio.messaggio | Should -BeLike '*Ethernet*'
        $dettaglio.messaggio | Should -Not -BeLike '*Bluetooth*'
        $dettaglio.messaggio | Should -Not -BeLike "*verificato: .*"
    }

    It 'riapplicazione forzata dopo reset: lo stato in funzione non basta (caso EULALIA)' {
        # Dopo netsh lo stato in funzione mostra ancora il vecchio indirizzo
        # fino al riavvio: con -Forza la riapplicazione avviene comunque.
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'manuale' }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $dettaglio = Restore-CCNetFotografiaIp -Fotografia (Get-TestFoto) -Forza -TentativiVerifica 1 -PausaVerifica 0
        @($script:OpsEseguite | Where-Object { $_.tipo -eq 'indirizzo' }).Count | Should -Be 1
        $dettaglio.messaggio | Should -BeLike '*riapplicato e verificato*'
        $dettaglio.messaggio | Should -Not -BeLike "*gia' presente*"
    }

    It 'reset-ip con stato in funzione intatto: la riapplicazione avviene comunque' {
        Mock -ModuleName VMClearCheck Invoke-CCNetComandoCodice { 1 }
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'manuale' }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $dettaglio = Invoke-CCNetApplica -Azione (New-CCNetAzione -Operazione 'reset-ip')
        @($script:OpsEseguite | Where-Object { $_.tipo -eq 'indirizzo' }).Count | Should -Be 1
        $dettaglio.messaggio | Should -BeLike '*riapplicato e verificato*'
        $dettaglio.avviso | Should -BeLike '*codice 1*'
    }

    It 'secondo tentativo: verifica fallita al primo giro, riuscita al secondo' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi {
            $script:ChiamateDati++
            if ($script:ChiamateDati -eq 1) { New-TestDatiIp -Stato 'dopo-reset' } else { New-TestDatiIp -Stato 'manuale' }
        }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $dettaglio = Restore-CCNetFotografiaIp -Fotografia (Get-TestFoto) -Forza -TentativiVerifica 1 -PausaVerifica 0
        @($script:OpsEseguite | Where-Object { $_.tipo -eq 'indirizzo' }).Count | Should -Be 2
        $dettaglio.messaggio | Should -BeLike '*riapplicato e verificato*'
    }

    It 'entrambi i tentativi falliscono: errore onesto con i valori' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'dopo-reset' }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $errore = $null
        try { Restore-CCNetFotografiaIp -Fotografia (Get-TestFoto) -Forza -TentativiVerifica 1 -PausaVerifica 0 } catch { $errore = $_.Exception.Message }
        $errore | Should -BeLike '*reimpostare a mano*192.168.1.50*'
        @($script:OpsEseguite | Where-Object { $_.tipo -eq 'indirizzo' }).Count | Should -Be 2
    }

    It 'verifica post-riavvio: indirizzo presente, nessuna azione' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'manuale' }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $r = Invoke-CCVerificaIpPostRiavvio -Fotografia (Get-TestFoto)
        $r.esito | Should -Be 'ok'
        $r.messaggio | Should -BeLike '*presente e verificato*192.168.1.50*'
        $script:OpsEseguite.Count | Should -Be 0
    }

    It 'verifica post-riavvio: APIPA dopo il riavvio, indirizzo riapplicato dai valori salvati' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi {
            $script:ChiamateDati++
            if ($script:ChiamateDati -eq 1) { New-TestDatiIp -Stato 'apipa' } else { New-TestDatiIp -Stato 'manuale' }
        }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $r = Invoke-CCVerificaIpPostRiavvio -Fotografia (Get-TestFoto)
        $r.esito | Should -Be 'ripristinato'
        $r.messaggio | Should -BeLike '*non era presente dopo il riavvio*ripristinato dai valori salvati*192.168.1.50*'
        @($script:OpsEseguite | Where-Object { $_.tipo -eq 'indirizzo' }).Count | Should -Be 1
    }

    It 'verifica post-riavvio: DHCP con indirizzo valido, solo segnalazione' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'dhcp' }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $r = Invoke-CCVerificaIpPostRiavvio -Fotografia (Get-TestFoto)
        $r.esito | Should -Be 'segnalato'
        $r.messaggio | Should -BeLike "*DHCP con indirizzo valido*non e' stata forzata*192.168.1.50*"
        $script:OpsEseguite.Count | Should -Be 0
    }

    It 'verifica post-riavvio: riapplicazione fallita, errore con i valori' {
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { New-TestDatiIp -Stato 'apipa' }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) throw 'accesso negato' }
        $r = Invoke-CCVerificaIpPostRiavvio -Fotografia (Get-TestFoto)
        $r.esito | Should -Be 'errore'
        $r.messaggio | Should -BeLike '*non e'' stato possibile ripristinarlo*reimpostare a mano*192.168.1.50*'
    }

    It 'verifica post-riavvio: scheda sparita, solo segnalazione' {
        $dati = New-TestDatiIp -Stato 'dhcp'
        $dati.schede = @($dati.schede | Where-Object { $_.Name -ne 'Ethernet' })
        $scheda = @(Get-CCNetSchedeManuali -Fotografia (Get-TestFoto))[0]
        $decisione = Get-CCNetDecisionePostRiavvio -Scheda $scheda -Dati $dati
        $decisione.decisione | Should -Be 'segnala'
        $decisione.motivo | Should -BeLike '*non trovata*'
    }

    It 'operazioni di ripristino: rotte predefinite rimosse prima dell indirizzo con gateway' {
        $ops = @(Get-CCNetOperazioniRipristinoIp -Fotografia (Get-TestFoto))
        $tipi = @($ops | ForEach-Object { $_.tipo })
        $tipi | Should -Contain 'rimuovi-rotte'
        $iRotte = [array]::IndexOf($tipi, 'rimuovi-rotte')
        $iInd = [array]::IndexOf($tipi, 'indirizzo')
        $iRotte | Should -BeLessThan $iInd
        $ops[$iRotte].destinazione | Should -Be '0.0.0.0/0'
        $ops[$iRotte].indice | Should -Be 7
    }

    It 'caso DefaultGateway gia presente: la riapplicazione riesce dopo la rimozione delle rotte' {
        # Simula il difetto del 2026-12-10: nello stack in funzione la rotta
        # predefinita esiste ancora e New-NetIPAddress -DefaultGateway
        # fallisce con "Instance DefaultGateway already exists" finche' la
        # rotta non viene rimossa.
        $script:RottaPresente = $true
        $script:IndirizzoOk = $false
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo {
            param($Operazione)
            switch ([string]$Operazione.tipo) {
                'rimuovi-rotte' { $script:RottaPresente = $false }
                'indirizzo' {
                    if ([string]$Operazione.gateway -and $script:RottaPresente) { throw 'Instance DefaultGateway already exists' }
                    $script:IndirizzoOk = $true
                }
            }
            $script:OpsEseguite += $Operazione
        }
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi {
            if ($script:IndirizzoOk) { New-TestDatiIp -Stato 'manuale' } else { New-TestDatiIp -Stato 'dopo-reset' }
        }
        $dettaglio = Restore-CCNetFotografiaIp -Fotografia (Get-TestFoto) -Forza -TentativiVerifica 1 -PausaVerifica 0
        $script:IndirizzoOk | Should -BeTrue
        $dettaglio.messaggio | Should -BeLike '*192.168.1.50 riapplicato e verificato*192.168.1.1*'
    }

    It 'verifica: gateway e DNS presenti ma indirizzo assente, verifica fallita' {
        # Fotografia degradata (presa dopo che un reset precedente aveva
        # gia' tolto l'indirizzo): gateway e DNS ci sono, l'indirizzo no.
        $dati = New-TestDatiIp -Stato 'apipa'
        $dati.rotte4 = @($dati.rotte4) + [pscustomobject]@{ InterfaceIndex = 7; NextHop = '192.168.1.1' }
        $foto = ConvertTo-CCNetFotografiaIp -Dati $dati
        $manuali = @(Get-CCNetSchedeManuali -Fotografia $foto)
        $manuali.Count | Should -Be 1
        @($manuali[0].indirizzi4).Count | Should -Be 0
        $mancanti = @(Test-CCNetFotografiaRipristinata -Fotografia $foto -Dati $dati)
        $mancanti | Should -Contain "scheda 'Ethernet': indirizzo IPv4 assente (gateway senza indirizzo)"
    }

    It 'fotografia degradata: mai verificata senza indirizzo, errore onesto' {
        $dati = New-TestDatiIp -Stato 'apipa'
        $dati.rotte4 = @($dati.rotte4) + [pscustomobject]@{ InterfaceIndex = 7; NextHop = '192.168.1.1' }
        $foto = ConvertTo-CCNetFotografiaIp -Dati $dati
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi { $dati }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $errore = $null
        try { Restore-CCNetFotografiaIp -Fotografia $foto -Forza -TentativiVerifica 1 -PausaVerifica 0 } catch { $errore = $_.Exception.Message }
        $errore | Should -BeLike '*reimpostare a mano*indirizzo IPv4 assente*'
        $errore | Should -Not -BeLike '*riapplicata e verificata*'
    }

    It 'fusione fotografie: l indirizzo della prima fotografia non si perde' {
        $datiDegradati = New-TestDatiIp -Stato 'apipa'
        $datiDegradati.rotte4 = @($datiDegradati.rotte4) + [pscustomobject]@{ InterfaceIndex = 7; NextHop = '192.168.1.1' }
        $fotoDegradata = ConvertTo-CCNetFotografiaIp -Dati $datiDegradati
        $fusa = Merge-CCNetFotografieIp -Fotografie @((Get-TestFoto), $fotoDegradata)
        $manuali = @(Get-CCNetSchedeManuali -Fotografia $fusa)
        $manuali.Count | Should -Be 1
        $manuali[0].indirizzi4[0].ip | Should -Be '192.168.1.50'
        $manuali[0].dhcp4 | Should -BeFalse
        $manuali[0].gateway4 | Should -Contain '192.168.1.1'
        $ops = @(Get-CCNetOperazioniRipristinoIp -Fotografia $fusa)
        @($ops | Where-Object { $_.tipo -eq 'indirizzo' }).Count | Should -Be 1
    }
}

Describe 'Test-CCNetOperazionePropria' {
    BeforeAll {
        $script:MotoreProprio = 'C:\ProgramData\VM ClearCheck\motore\clearcheck.ps1'
        $script:ArgPropria = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\ProgramData\VM ClearCheck\motore\clearcheck.ps1" -Comando misura-dopo'
    }

    It 'riconosce l operazione MisuraDopo di VM ClearCheck' {
        Test-CCNetOperazionePropria -TaskPath '\VM ClearCheck\' -TaskName 'MisuraDopo' -Arguments $script:ArgPropria -PercorsoMotore $script:MotoreProprio | Should -BeTrue
    }

    It 'un imitazione con lo stesso nome ma script diverso resta segnalata' {
        $arg = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\Users\Public\clearcheck.ps1" -Comando misura-dopo'
        Test-CCNetOperazionePropria -TaskPath '\VM ClearCheck\' -TaskName 'MisuraDopo' -Arguments $arg -PercorsoMotore $script:MotoreProprio | Should -BeFalse
    }

    It 'nome o percorso diversi non sono esclusi' {
        Test-CCNetOperazionePropria -TaskPath '\VM ClearCheck\' -TaskName 'AltraOperazione' -Arguments $script:ArgPropria -PercorsoMotore $script:MotoreProprio | Should -BeFalse
        Test-CCNetOperazionePropria -TaskPath '\' -TaskName 'MisuraDopo' -Arguments $script:ArgPropria -PercorsoMotore $script:MotoreProprio | Should -BeFalse
    }

    It 'maiuscole e barre diverse non ingannano il confronto' {
        $arg = '-File "c:/programdata/vm clearcheck/motore/CLEARCHECK.PS1" -Comando misura-dopo'
        Test-CCNetOperazionePropria -TaskPath '\VM ClearCheck\' -TaskName 'MisuraDopo' -Arguments $arg -PercorsoMotore $script:MotoreProprio | Should -BeTrue
    }

    It 'riconosce la copia canonica ProgramData anche se il motore gira dalla cartella app' {
        # Regressione 0.6.1 (report 2026-12-14): l'attivita' punta sempre alla
        # copia in ProgramData, il motore in esecuzione sta altrove.
        $motoreApp = 'C:\Program Files\VM ClearCheck\engine\clearcheck.ps1'
        Test-CCNetOperazionePropria -TaskPath '\VM ClearCheck\' -TaskName 'MisuraDopo' -Arguments $script:ArgPropria -PercorsoMotore $motoreApp -PercorsoCanonico $script:MotoreProprio | Should -BeTrue
    }

    It 'un percorso quasi canonico resta segnalato' {
        $arg = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\ProgramData\VM ClearCheck\motore2\clearcheck.ps1" -Comando misura-dopo'
        Test-CCNetOperazionePropria -TaskPath '\VM ClearCheck\' -TaskName 'MisuraDopo' -Arguments $arg -PercorsoMotore 'C:\Program Files\VM ClearCheck\engine\clearcheck.ps1' -PercorsoCanonico $script:MotoreProprio | Should -BeFalse
    }

    It 'senza -Comando misura-dopo non esclude' {
        $arg = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\ProgramData\VM ClearCheck\motore\clearcheck.ps1"'
        Test-CCNetOperazionePropria -TaskPath '\VM ClearCheck\' -TaskName 'MisuraDopo' -Arguments $arg -PercorsoMotore $script:MotoreProprio | Should -BeFalse
    }

    It 'senza -File o senza percorso motore non esclude' {
        Test-CCNetOperazionePropria -TaskPath '\VM ClearCheck\' -TaskName 'MisuraDopo' -Arguments '-Comando misura-dopo' -PercorsoMotore $script:MotoreProprio | Should -BeFalse
        Test-CCNetOperazionePropria -TaskPath '\VM ClearCheck\' -TaskName 'MisuraDopo' -Arguments $script:ArgPropria -PercorsoMotore '' | Should -BeFalse
    }
}
