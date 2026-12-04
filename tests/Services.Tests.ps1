BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:VecchioData = $env:VMCC_DATA
    $env:VMCC_DATA = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-svc-' + [guid]::NewGuid().ToString('N'))
    $script:Cartella = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-svccat-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $script:Cartella -Force
    $script:Nome = 'VMCCTest'
    $script:Protetti = @('WinDefend', 'wscsvc', 'mpssvc', 'BFE', 'wuauserv', 'UsoSvc', 'Audiosrv', 'AudioEndpointBuilder',
        'Dhcp', 'Dnscache', 'NlaSvc', 'nsi', 'LanmanWorkstation', 'Wcmsvc', 'WlanSvc', 'CryptSvc', 'EventLog', 'RpcSs', 'Schedule', 'Winmgmt')

    $null = & sc.exe delete $script:Nome 2>&1
    $null = & sc.exe create $script:Nome binPath= 'C:\Windows\System32\svchost.exe -k vmcctest' start= auto
    if ($LASTEXITCODE -ne 0) { throw 'impossibile creare il servizio di prova VMCCTest' }

    function New-TestServizio {
        param([string]$Id = 'svc-prova', [string]$Nome = 'VMCCTest', [string]$Avvio = 'Disabled')
        [pscustomobject]@{
            id = $Id; modulo = 'servizi'; titolo = ('Servizio ' + $Id); spiegazione = 'prova'
            livello = 'sicura'; tipo = 'servizio'
            parametri = [pscustomobject]@{ nome = $Nome; avvio = $Avvio }
            bloccata_da = @(); sintomi = @(); riavvio = $false
        }
    }
    function Get-TestEsecutore { param([string]$Tipo, [string]$Fase, $Azione)
        $ex = Get-CCExecutor -Tipo $Tipo
        $sb = $ex.$Fase
        & $sb $Azione
    }
    function Get-TestStato { Get-TestEsecutore -Tipo 'servizio' -Fase 'GetState' -Azione (New-TestServizio) }
    function Set-TestAvvio {
        param([string]$Modo)
        $null = & sc.exe config $script:Nome start= $Modo
    }
}

AfterAll {
    $null = & sc.exe stop $script:Nome 2>&1
    $null = & sc.exe delete $script:Nome 2>&1
    if (Test-Path -LiteralPath $script:Cartella) { Remove-Item -LiteralPath $script:Cartella -Recurse -Force -ErrorAction SilentlyContinue }
    if ($env:VMCC_DATA -and (Test-Path -LiteralPath $env:VMCC_DATA)) { Remove-Item -LiteralPath $env:VMCC_DATA -Recurse -Force -ErrorAction SilentlyContinue }
    $env:VMCC_DATA = $script:VecchioData
}

Describe 'Servizi' {
    It 'servizio: auto -> disabled -> ripristino auto' {
        Set-TestAvvio 'auto'
        (Get-TestStato).avvio | Should -Be 'Auto'
        $s = Invoke-CCApply -Azioni @(New-TestServizio -Avvio 'Disabled')
        $s.voci[0].esito | Should -Be 'fatto'
        (Get-TestStato).avvio | Should -Be 'Disabled'
        $r = @(Invoke-CCRestore -Sessione $s.id)
        $r[0].esito | Should -Be 'ripristinata'
        $st = Get-TestStato
        $st.avvio | Should -Be 'Auto'
        $st.ritardato | Should -BeFalse
    }

    It 'servizio: delayed-auto viene ripristinato come ritardato' {
        Set-TestAvvio 'delayed-auto'
        $st = Get-TestStato
        $st.avvio | Should -Be 'Auto'
        $st.ritardato | Should -BeTrue
        $s = Invoke-CCApply -Azioni @(New-TestServizio -Avvio 'Manual')
        $s.voci[0].esito | Should -Be 'fatto'
        (Get-TestStato).avvio | Should -Be 'Manual'
        $null = Invoke-CCRestore -Sessione $s.id
        $st = Get-TestStato
        $st.avvio | Should -Be 'Auto'
        $st.ritardato | Should -BeTrue
    }

    It "servizio gia' manuale: l'azione Manual non compare nel piano" {
        $p = Join-Path $script:Cartella 'piano.json'
        $json = ConvertTo-Json -InputObject @(New-TestServizio -Id 'svc-manuale' -Avvio 'Manual') -Depth 6
        [System.IO.File]::WriteAllText($p, $json, (New-Object System.Text.UTF8Encoding($false)))
        Set-TestAvvio 'demand'
        @(Get-CCPlan -Percorso $p | Where-Object { $_.id -eq 'svc-manuale' }).Count | Should -Be 0
        Set-TestAvvio 'auto'
        @(Get-CCPlan -Percorso $p | Where-Object { $_.id -eq 'svc-manuale' }).Count | Should -Be 1
    }

    It 'servizio inesistente: GetState restituisce $null' {
        $a = New-TestServizio -Nome 'VMCCNonEsiste'
        Get-TestEsecutore -Tipo 'servizio' -Fase 'GetState' -Azione $a | Should -BeNullOrEmpty
        Get-TestEsecutore -Tipo 'servizio' -Fase 'GetState' -Azione $a | Should -Be $null
    }

    It 'scheda-energia senza istanza WMI: GetState $null' {
        $a = [pscustomobject]@{ id = 'x'; tipo = 'scheda-energia'; parametri = [pscustomobject]@{ scheda = 'VMCC-Scheda-Inesistente' } }
        Get-TestEsecutore -Tipo 'scheda-energia' -Fase 'GetState' -Azione $a | Should -Be $null
        Get-TestEsecutore -Tipo 'scheda-energia' -Fase 'Esiste' -Azione $a | Should -BeFalse
    }

    It 'tutte le azioni servizio del catalogo hanno nomi non protetti' {
        $sv = @(Get-CCCatalog | Where-Object { $_.tipo -eq 'servizio' })
        $sv.Count | Should -BeGreaterOrEqual 10
        foreach ($a in $sv) {
            $script:Protetti | Should -Not -Contain $a.parametri.nome -Because $a.id
            $a.livello | Should -Be 'sicura' -Because $a.id
        }
        @(Get-CCCatalog | Where-Object { $_.tipo -eq 'scheda-energia' }).Count | Should -BeGreaterOrEqual 1
    }
}
