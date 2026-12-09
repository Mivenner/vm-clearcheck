BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    $script:Cli = Join-Path $script:Root 'engine\clearcheck.ps1'
    if ($PSVersionTable.PSEdition -eq 'Core') { $script:Exe = (Get-Process -Id $PID).Path } else { $script:Exe = 'powershell.exe' }
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:VecchioData = $env:VMCC_DATA
    . (Join-Path $PSScriptRoot 'Supporto.ps1')
    $script:BaseFidata = New-TestBaseFidata
    $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-avvio-'

    $script:ChiaveRun = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    $script:ChiaveApp = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
    $script:NomeRun = 'VMCCTestUpdater'
    $script:NomeSosp = 'VMCCTestSospetta'
    # La lettera accentata si costruisce a runtime: i file .ps1 restano ASCII.
    $script:Accento = [string][char]0x00D2
    $script:Comando = '"C:\Program Files\Vm Test ' + $script:Accento + '\updater.exe" /bg'

    function Remove-TestVoci {
        foreach ($n in @($script:NomeRun, $script:NomeSosp)) {
            try { Remove-ItemProperty -LiteralPath $script:ChiaveRun -Name $n -ErrorAction SilentlyContinue } catch { $null = $_ }
            try { Remove-ItemProperty -LiteralPath $script:ChiaveApp -Name $n -ErrorAction SilentlyContinue } catch { $null = $_ }
        }
        try { Unregister-ScheduledTask -TaskPath '\VMCCTest\' -TaskName 'Aggiorna' -Confirm:$false -ErrorAction SilentlyContinue } catch { $null = $_ }
    }
    Remove-TestVoci
    if (-not (Test-Path -LiteralPath $script:ChiaveRun)) { $null = New-Item -Path $script:ChiaveRun -Force }
    $null = Set-ItemProperty -LiteralPath $script:ChiaveRun -Name $script:NomeRun -Value $script:Comando -Type String
    $null = Set-ItemProperty -LiteralPath $script:ChiaveRun -Name $script:NomeSosp -Value 'powershell -w hidden -enc AAAAAAAA' -Type String
    $azioneTask = New-ScheduledTaskAction -Execute 'C:\Windows\System32\cmd.exe' -Argument '/c exit'
    $triggerTask = New-ScheduledTaskTrigger -AtLogOn
    $null = Register-ScheduledTask -TaskPath '\VMCCTest\' -TaskName 'Aggiorna' -Action $azioneTask -Trigger $triggerTask -Force

    function Get-TestVoce {
        param([string]$Nome)
        @(Get-CCStartupItems | Where-Object { $_.nome -eq $Nome })[0]
    }
    function New-TestAzioneRun {
        [pscustomobject]@{
            id = 'avvio-prova-run'; modulo = 'avvio'; titolo = 'prova'; spiegazione = 'prova'
            livello = 'avanzata'; tipo = 'avvio-run'
            parametri = [pscustomobject]@{ approvato = 'Run'; radice = 'HKCU'; nome = 'VMCCTestUpdater' }
            bloccata_da = @(); sintomi = @(); riavvio = $false
        }
    }
    function New-TestAzioneAttivita {
        [pscustomobject]@{
            id = 'avvio-prova-attivita'; modulo = 'avvio'; titolo = 'prova'; spiegazione = 'prova'
            livello = 'avanzata'; tipo = 'attivita'
            parametri = [pscustomobject]@{ percorso = '\VMCCTest\'; nome = 'Aggiorna' }
            bloccata_da = @(); sintomi = @(); riavvio = $false
        }
    }
    function Get-TestApprovato {
        param([string]$Nome = 'VMCCTestUpdater')
        if (-not (Test-Path -LiteralPath $script:ChiaveApp)) { return $null }
        $p = (Get-ItemProperty -LiteralPath $script:ChiaveApp -ErrorAction SilentlyContinue).PSObject.Properties[$Nome]
        if ($null -eq $p) { return $null }
        , ([byte[]]$p.Value)
    }
    function Register-TestNoti {
        param($Noti)
        $notiLocali = $Noti
        $sorgente = { param($Profilo, $Modalita) New-CCAvvioAzioni -Modalita $Modalita -Noti $notiLocali }.GetNewClosure()
        Register-CCPlanSource -Nome 'avvio' -Source $sorgente
    }
}

AfterAll {
    Remove-TestVoci
    Remove-TestBaseFidata $script:BaseFidata
    $env:VMCC_DATA = $script:VecchioData
}

Describe 'Id delle voci di avvio' {
    It 'ConvertTo-CCIdAscii da solo [a-z0-9-], anche con lettere che somigliano a s e k' {
        $strani = 'Upd' + [char]0x17F + 'ater ' + [char]0x212A + 'ey ' + [char]0x130 + 'stanbul ' + [char]0xE8 + ' ' + [char]0x4E2D + [char]0x6587
        foreach ($t in $strani, ('A' * 200), '', '---', ([string][char]0x17F)) {
            $id = InModuleScope VMClearCheck -Parameters @{ T = $t } { ConvertTo-CCIdAscii -Testo $T }
            $id | Should -MatchExactly '^[a-z0-9][a-z0-9-]*$' -Because $t
            $id.Length | Should -BeLessOrEqual 67 -Because $t
        }
    }
    It 'il piu lungo id di avvio ha 89 caratteri (l app ne accetta fino a 128)' {
        $nome = 'N' * 300
        $lunghi = foreach ($o in @(@('run-macchina', 'Run32'), @('cartella-comune', ''), @('servizio-terzi', ''), @('attivita', ''))) {
            InModuleScope VMClearCheck -Parameters @{ O = $o[0]; A = $o[1]; N = $nome } { Get-CCAvvioId -Origine $O -Approvato $A -Nome $N -PercorsoTask '\' }
        }
        ($lunghi | ForEach-Object { $_.Length } | Measure-Object -Maximum).Maximum | Should -Be 89
        foreach ($id in $lunghi) { $id | Should -MatchExactly '^[a-z0-9][a-z0-9._-]{0,127}$' }
    }
}

Describe 'Programmi all avvio' {
    It "l'inventario trova la voce Run con percorso accentato e il JSON resta valido" {
        $v = Get-TestVoce -Nome $script:NomeRun
        $v | Should -Not -BeNullOrEmpty
        $v.origine | Should -Be 'run-utente'
        $v.comando | Should -Be $script:Comando
        $v.percorso_file | Should -Be ('C:\Program Files\Vm Test ' + $script:Accento + '\updater.exe')
        $v.attiva | Should -BeTrue
        $v.sospetta | Should -BeFalse
        $v.id | Should -Match '^[A-Za-z0-9._-]+$'
        $json = ConvertTo-Json -InputObject @(Get-CCStartupItems) -Depth 6
        $letto = @(ConvertFrom-Json -InputObject $json)
        @($letto | Where-Object { $_.nome -eq $script:NomeRun }).Count | Should -Be 1
        $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Cli -Comando avvio 2>$null
        $j = (($out | ForEach-Object { "$_" }) -join "`n") | ConvertFrom-Json
        $j.ok | Should -BeTrue
        $j.comando | Should -Be 'avvio'
        @($j.dati | Where-Object { $_.nome -eq $script:NomeRun }).Count | Should -Be 1
    }

    It "disattivare e ripristinare una voce Run come Gestione attivita'" {
        Get-TestApprovato | Should -BeNullOrEmpty
        $s = Invoke-CCApply -Azioni @(New-TestAzioneRun)
        $s.voci[0].esito | Should -Be 'fatto'
        $b = Get-TestApprovato
        $b.Count | Should -Be 12
        $b[0] | Should -Be 3
        (Get-ItemProperty -LiteralPath $script:ChiaveRun -Name $script:NomeRun).$($script:NomeRun) | Should -Be $script:Comando
        (Get-TestVoce -Nome $script:NomeRun).attiva | Should -BeFalse
        $r = @(Invoke-CCRestore -Sessione $s.id)
        $r[0].esito | Should -Be 'ripristinata'
        Get-TestApprovato | Should -BeNullOrEmpty
        (Get-ItemProperty -LiteralPath $script:ChiaveRun -Name $script:NomeRun).$($script:NomeRun) | Should -Be $script:Comando
        (Get-TestVoce -Nome $script:NomeRun).attiva | Should -BeTrue
    }

    It "disattivare ripristina il valore precedente se StartupApproved esisteva" {
        if (-not (Test-Path -LiteralPath $script:ChiaveApp)) { $null = New-Item -Path $script:ChiaveApp -Force }
        $prima = [byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        $null = Set-ItemProperty -LiteralPath $script:ChiaveApp -Name $script:NomeRun -Value $prima -Type Binary
        $s = Invoke-CCApply -Azioni @(New-TestAzioneRun)
        (Get-TestApprovato)[0] | Should -Be 3
        $null = Invoke-CCRestore -Sessione $s.id
        $dopo = Get-TestApprovato
        ($dopo -join ',') | Should -Be ($prima -join ',')
        Remove-ItemProperty -LiteralPath $script:ChiaveApp -Name $script:NomeRun -ErrorAction SilentlyContinue
    }

    It "attivita': disattiva e riattiva" {
        $ex = Get-CCExecutor -Tipo 'attivita'
        $ex | Should -Not -BeNullOrEmpty
        (Get-ScheduledTask -TaskPath '\VMCCTest\' -TaskName 'Aggiorna').State | Should -Not -Be 'Disabled'
        $voce = @(Get-CCStartupItems | Where-Object { $_.origine -eq 'attivita' -and $_.nome -eq 'Aggiorna' })
        $voce.Count | Should -Be 1
        $voce[0].attiva | Should -BeTrue
        $s = Invoke-CCApply -Azioni @(New-TestAzioneAttivita)
        $s.voci[0].esito | Should -Be 'fatto'
        (Get-ScheduledTask -TaskPath '\VMCCTest\' -TaskName 'Aggiorna').State | Should -Be 'Disabled'
        $r = @(Invoke-CCRestore -Sessione $s.id)
        $r[0].esito | Should -Be 'ripristinata'
        (Get-ScheduledTask -TaskPath '\VMCCTest\' -TaskName 'Aggiorna').State | Should -Not -Be 'Disabled'
    }

    It "attivita' inesistente: non esiste" {
        $a = New-TestAzioneAttivita
        $a.parametri.nome = 'NonEsiste'
        $ex = Get-CCExecutor -Tipo 'attivita'
        [bool](& $ex.Esiste $a) | Should -BeFalse
    }

    It "voce nota: compare al cliente se il modello e' sicuro" {
        $noti = @([pscustomobject]@{ modello = 'VMCCTestUpdater'; nota = 'aggiornamento automatico di prova'; livello = 'sicura' })
        Register-TestNoti -Noti $noti
        $id = 'avvio-run-utente-vmcctestupdater'
        @(Get-CCPlan -Modalita cliente | Where-Object { $_.id -eq $id }).Count | Should -Be 1
        $p = @(Get-CCPlan -Modalita tecnico | Where-Object { $_.id -eq $id })
        $p.Count | Should -Be 1
        $p[0].livello | Should -Be 'sicura'
        $p[0].modulo | Should -Be 'avvio'
    }

    It "voce nota ma avanzata: solo al tecnico" {
        $noti = @([pscustomobject]@{ modello = 'VMCCTestUpdater'; nota = 'aggiornamento automatico di prova'; livello = 'avanzata' })
        Register-TestNoti -Noti $noti
        $id = 'avvio-run-utente-vmcctestupdater'
        @(Get-CCPlan -Modalita cliente | Where-Object { $_.id -eq $id }).Count | Should -Be 0
        @(Get-CCPlan -Modalita tecnico | Where-Object { $_.id -eq $id }).Count | Should -Be 1
    }

    It "voce sconosciuta: solo al tecnico" {
        Register-TestNoti -Noti @()
        $id = 'avvio-run-utente-vmcctestupdater'
        @(Get-CCPlan -Modalita cliente | Where-Object { $_.id -eq $id }).Count | Should -Be 0
        $p = @(Get-CCPlan -Modalita tecnico | Where-Object { $_.id -eq $id })
        $p.Count | Should -Be 1
        $p[0].livello | Should -Be 'avanzata'
    }

    It "voce gia' disattivata non compare nel piano" {
        Register-TestNoti -Noti @()
        $s = Invoke-CCApply -Azioni @(New-TestAzioneRun)
        @(Get-CCPlan -Modalita tecnico | Where-Object { $_.id -eq 'avvio-run-utente-vmcctestupdater' }).Count | Should -Be 0
        $null = Invoke-CCRestore -Sessione $s.id
    }

    It "comando sospetto viene segnalato" {
        $v = Get-TestVoce -Nome $script:NomeSosp
        $v | Should -Not -BeNullOrEmpty
        $v.sospetta | Should -BeTrue
        (Get-TestVoce -Nome $script:NomeRun).sospetta | Should -BeFalse
    }

    It "servizi di terzi: solo avanzata, mai protetti, id ASCII anche con accenti" {
        $voci = @(
            [pscustomobject]@{ id = 'x'; origine = 'servizio-terzi'; nome = 'WinDefend'; comando = 'C:\x.exe'; percorso_file = 'C:\x.exe'; editore = ''; firma = 'n/d'; attiva = $true; nota = ''; sospetta = $false; approvato = ''; radice = '' }
            [pscustomobject]@{ id = 'y'; origine = 'servizio-terzi'; nome = ('Acme Servizio ' + $script:Accento); comando = 'C:\Acme\s.exe'; percorso_file = 'C:\Acme\s.exe'; editore = 'Acme'; firma = 'Valid'; attiva = $true; nota = ''; sospetta = $false; approvato = ''; radice = '' }
        )
        $noti = @([pscustomobject]@{ modello = 'Acme'; nota = 'prova'; livello = 'sicura' })
        $az = @(New-CCAvvioAzioni -Modalita tecnico -Voci $voci -Noti $noti)
        $az.Count | Should -Be 1
        $az[0].tipo | Should -Be 'servizio'
        $az[0].livello | Should -Be 'avanzata'
        $az[0].parametri.avvio | Should -Be 'Manual'
        $az[0].id | Should -Match '^[A-Za-z0-9._-]+$'
        $az[0].id | Should -BeLike 'avvio-servizio-terzi-acme-servizio-o*'
    }

    It "le attivita' di VM ClearCheck non si propongono e non si disattivano" {
        $voci = @(
            [pscustomobject]@{ id = 'a'; origine = 'attivita'; nome = 'MisuraDopo'; comando = 'powershell.exe -File x.ps1'; percorso_file = 'powershell.exe'; editore = ''; firma = 'n/d'; attiva = $true; nota = ''; sospetta = $false; approvato = ''; radice = ''; percorso_task = '\VM ClearCheck\' }
            [pscustomobject]@{ id = 'b'; origine = 'attivita'; nome = 'Acme Update'; comando = 'C:\Acme\u.exe'; percorso_file = 'C:\Acme\u.exe'; editore = 'Acme'; firma = 'Valid'; attiva = $true; nota = ''; sospetta = $false; approvato = ''; radice = ''; percorso_task = '\' }
        )
        $az = @(New-CCAvvioAzioni -Modalita tecnico -Voci $voci -Noti @())
        @($az | ForEach-Object { $_.parametri.nome }) | Should -Be @('Acme Update')
        $ex = Get-CCExecutor -Tipo 'attivita'
        $propria = [pscustomobject]@{ id = 'x'; tipo = 'attivita'; parametri = [pscustomobject]@{ percorso = 'VM ClearCheck'; nome = 'MisuraDopo' } }
        { & $ex.Apply $propria } | Should -Throw '*VM ClearCheck*'
    }

    It "OneDrive non viene mai proposto al cliente e avvio-noti.json e' valido" {
        $grezzi = @(Read-CCJson -Percorso (Join-Path $script:Root 'engine\catalog\avvio-noti.json'))
        $grezzi.Count | Should -BeGreaterThan 3
        foreach ($n in $grezzi) {
            { [regex]::new([string]$n.modello) } | Should -Not -Throw
            @('sicura', 'avanzata') | Should -Contain ([string]$n.livello)
            ([string]$n.id) | Should -Not -BeNullOrEmpty
        }
        # La nota sta in catalog/testi.<lingua>.json: Get-CCAvvioNoti la fonde per id.
        $noti = @(Get-CCAvvioNoti)
        $noti.Count | Should -Be $grezzi.Count
        foreach ($n in $noti) {
            ([string]$n.nota) | Should -Not -BeNullOrEmpty -Because ([string]$n.id)
        }
        $voce = [pscustomobject]@{ id = 'z'; origine = 'run-utente'; nome = 'OneDrive'; comando = '"C:\Users\x\AppData\Local\Microsoft\OneDrive\OneDrive.exe" /background'
            percorso_file = 'C:\Users\x\AppData\Local\Microsoft\OneDrive\OneDrive.exe'; editore = 'Microsoft'; firma = 'Valid'; attiva = $true; nota = ''; sospetta = $false; approvato = 'Run'; radice = 'HKCU' }
        @(New-CCAvvioAzioni -Modalita cliente -Voci @($voce) -Noti $noti).Count | Should -Be 0
    }
}
