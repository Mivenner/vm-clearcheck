BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    $script:Cli = Join-Path $script:Root 'engine\clearcheck.ps1'
    if ($PSVersionTable.PSEdition -eq 'Core') { $script:Exe = (Get-Process -Id $PID).Path } else { $script:Exe = 'powershell.exe' }
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:VecchioData = $env:VMCC_DATA
    . (Join-Path $PSScriptRoot 'Supporto.ps1')
    $script:BaseFidata = New-TestBaseFidata
    $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-misura-'
    # La misura dopo il riavvio si programma solo nella cartella predefinita: qui la predefinita e' quella di prova.
    $script:DatiMisura = $env:VMCC_DATA
    & (Get-Module VMClearCheck) { param($x) $script:CCDataDirPredefinitaTest = $x } $script:DatiMisura
    $script:TaskPath = '\VMCCTest\'
    $script:TaskName = 'MisuraDopoProva'

    function Remove-TestTask {
        try { Unregister-ScheduledTask -TaskPath $script:TaskPath -TaskName $script:TaskName -Confirm:$false -ErrorAction SilentlyContinue } catch { $null = $_ }
    }
    function Get-TestTask {
        @(Get-ScheduledTask -TaskPath $script:TaskPath -TaskName $script:TaskName -ErrorAction SilentlyContinue)[0]
    }
    function New-TestMisura {
        param([hashtable]$Valori = @{})
        $m = [ordered]@{
            data = '2026-12-04T10:00:00'; avvio_s = $null; avvio_principale_s = $null; ram_usata_pct = $null
            ram_totale_gb = $null; processi = $null; avvio_attivi = $null; servizi_automatici_attivi = $null
            spazio_libero_gb = $null; spazio_libero_pct = $null; rete = $null
        }
        foreach ($k in $Valori.Keys) { $m[$k] = $Valori[$k] }
        [pscustomobject]$m
    }
    # stdout di misura/punteggio: righe di progresso compatte, poi la busta.
    function Read-TestBustaConProgresso {
        param($Out)
        $righe = @($Out | ForEach-Object { "$_" })
        $progresso = @($righe | Where-Object { $_ -match '^\{"progresso":true,' } | ForEach-Object { $_ | ConvertFrom-Json })
        $busta = (($righe | Where-Object { $_ -notmatch '^\{"progresso":true,' }) -join "`n") | ConvertFrom-Json
        [pscustomobject]@{ progresso = $progresso; busta = $busta }
    }
    Remove-TestTask
    # La prova di rete e' lenta e non serve a questi test.
    Mock -ModuleName VMClearCheck Invoke-CCNetQuick { $null }
}

AfterAll {
    Remove-TestTask
    Remove-TestBaseFidata $script:BaseFidata
    $env:VMCC_DATA = $script:VecchioData
}

Describe 'Get-CCScore' {
    It 'misura perfetta: 100' {
        $m = New-TestMisura -Valori @{ avvio_s = 20; ram_usata_pct = 40; avvio_attivi = 5; spazio_libero_pct = 50; rete = [pscustomobject]@{ critici = 0; avvisi = 0 } }
        (Get-CCScore -Misura $m).punteggio | Should -Be 100
    }
    It 'tutto null: 100 e nessuna penalita' {
        $p = Get-CCScore -Misura (New-TestMisura)
        $p.punteggio | Should -Be 100
        @($p.penalita).Count | Should -Be 0
    }
    It 'caso <nome>: punteggio <atteso>' -ForEach @(
        @{ nome = 'avvio 90 s'; valori = @{ avvio_s = 90 }; atteso = 80 }
        @{ nome = 'RAM 90%'; valori = @{ ram_usata_pct = 90 }; atteso = 80 }
        @{ nome = '20 programmi all avvio'; valori = @{ avvio_attivi = 20 }; atteso = 85 }
        @{ nome = 'spazio 10%'; valori = @{ spazio_libero_pct = 10 }; atteso = 80 }
        @{ nome = 'spazio 20%'; valori = @{ spazio_libero_pct = 20 }; atteso = 90 }
        @{ nome = 'rete 3 critici 5 avvisi'; valori = @{ rete = [pscustomobject]@{ critici = 3; avvisi = 5 } }; atteso = 70 }
        @{ nome = 'avvio 31 (arrotonda come a scuola)'; valori = @{ avvio_s = 31.5 }; atteso = 99 }
    ) {
        $p = Get-CCScore -Misura (New-TestMisura -Valori $valori)
        $p.punteggio | Should -Be $atteso
        @($p.penalita).Count | Should -BeGreaterThan 0
        $primo = @($p.penalita)[0]
        ($primo.PSObject.Properties.Name -join ',') | Should -Be 'voce,punti,motivo'
    }
    It 'il punteggio non scende sotto 0' {
        $m = New-TestMisura -Valori @{ avvio_s = 300; ram_usata_pct = 99; avvio_attivi = 40; spazio_libero_pct = 1; rete = [pscustomobject]@{ critici = 9; avvisi = 9 } }
        (Get-CCScore -Misura $m).punteggio | Should -Be 0
    }
}

Describe 'Compare-CCMeasure' {
    It 'avvio 90 -> 60 e migliorato' {
        $r = @(Compare-CCMeasure -Prima (New-TestMisura -Valori @{ avvio_s = 90 }) -Dopo (New-TestMisura -Valori @{ avvio_s = 60 }))
        $r.Count | Should -Be 1
        $r[0].voce | Should -Be 'avvio_s'
        $r[0].prima | Should -Be 90
        $r[0].dopo | Should -Be 60
        $r[0].differenza | Should -Be -30
        $r[0].migliorato | Should -BeTrue
    }
    It 'RAM 40 -> 45 non e migliorata' {
        $r = @(Compare-CCMeasure -Prima (New-TestMisura -Valori @{ ram_usata_pct = 40 }) -Dopo (New-TestMisura -Valori @{ ram_usata_pct = 45 }))
        $r[0].migliorato | Should -BeFalse
    }
    It 'spazio libero: piu alto e meglio' {
        $r = @(Compare-CCMeasure -Prima (New-TestMisura -Valori @{ spazio_libero_gb = 10 }) -Dopo (New-TestMisura -Valori @{ spazio_libero_gb = 15 }))
        $r[0].migliorato | Should -BeTrue
    }
    It 'salta le voci con un lato null' {
        $r = @(Compare-CCMeasure -Prima (New-TestMisura -Valori @{ avvio_s = 90 }) -Dopo (New-TestMisura))
        $r.Count | Should -Be 0
    }
}

Describe 'Get-CCMeasure' {
    It 'restituisce tutti i campi e salva il file' {
        $m = Get-CCMeasure -Secondi 5
        $attesi = 'data', 'avvio_s', 'avvio_principale_s', 'ram_usata_pct', 'ram_totale_gb', 'processi', 'avvio_attivi', 'servizi_automatici_attivi', 'spazio_libero_gb', 'spazio_libero_pct', 'rete'
        foreach ($c in $attesi) { $m.PSObject.Properties.Name | Should -Contain $c }
        $m.ram_usata_pct | Should -BeGreaterThan 0
        $m.ram_totale_gb | Should -BeGreaterThan 0
        $m.processi | Should -BeGreaterThan 0
        $m.spazio_libero_gb | Should -BeGreaterThan 0
        $dir = Join-Path $env:VMCC_DATA 'misure'
        $file = @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -File)
        $file.Count | Should -BeGreaterThan 0
        $letto = Get-Content -LiteralPath $file[0].FullName -Raw | ConvertFrom-Json
        $letto.PSObject.Properties.Name | Should -Contain 'ram_usata_pct'
        $file[0].BaseName | Should -Match '^\d{8}-\d{6}'
    }
    It 'segnala il progresso reale: aree rapide chiuse prima del sistema, coi valori' {
        $eventi = New-Object System.Collections.ArrayList
        $progresso = {
            param($Area, $Stato, $Valori)
            $null = $eventi.Add([pscustomobject]@{ area = $Area; stato = $Stato; valori = $Valori })
        }.GetNewClosure()
        $m = Get-CCMeasure -Secondi 5 -Progresso $progresso
        $m.ram_usata_pct | Should -BeGreaterThan 0
        # Ogni area si attiva e si chiude una volta; le rapide (dischi, avvio,
        # rete) si chiudono prima del campionamento RAM del sistema.
        @($eventi | ForEach-Object { $_.area + ':' + $_.stato }) | Should -Be @(
            'dischi:attiva', 'dischi:fatta', 'avvio:attiva', 'avvio:fatta',
            'rete:attiva', 'rete:fatta', 'sistema:attiva', 'sistema:fatta'
        )
        $fatte = @{}
        foreach ($e in $eventi) { if ($e.stato -eq 'fatta') { $fatte[$e.area] = $e.valori } }
        $fatte['dischi']['spazio_libero_gb'] | Should -Be $m.spazio_libero_gb
        $fatte['avvio']['avvio_attivi'] | Should -Be $m.avvio_attivi
        if ($null -ne $m.rete) {
            $fatte['rete']['critici'] | Should -Be $m.rete.critici
            $fatte['rete']['avvisi'] | Should -Be $m.rete.avvisi
        }
        $fatte['sistema']['ram_usata_pct'] | Should -Be $m.ram_usata_pct
    }
}

Describe 'Tempi di avvio' {
    It 'un evento piu vecchio dell avvio in corso da avvio_s null' {
        Mock -ModuleName VMClearCheck Get-WinEvent {
            $o = [pscustomobject]@{ TimeCreated = (Get-Date).AddYears(-1) }
            $o | Add-Member -MemberType ScriptMethod -Name ToXml -Value { '<Event><EventData><Data Name="BootTime">90000</Data><Data Name="MainPathBootTime">50000</Data></EventData></Event>' }
            $o
        }
        $t = InModuleScope VMClearCheck { Get-CCAvvioTempi }
        $t.avvio_s | Should -BeNullOrEmpty
        $t.avvio_principale_s | Should -BeNullOrEmpty
    }
    It 'un evento dell avvio in corso viene letto in secondi' {
        Mock -ModuleName VMClearCheck Get-WinEvent {
            $o = [pscustomobject]@{ TimeCreated = (Get-Date).AddMinutes(1) }
            $o | Add-Member -MemberType ScriptMethod -Name ToXml -Value { '<Event><EventData><Data Name="BootTime">90000</Data><Data Name="MainPathBootTime">50000</Data></EventData></Event>' }
            $o
        }
        $t = InModuleScope VMClearCheck { Get-CCAvvioTempi }
        $t.avvio_s | Should -Be 90
        $t.avvio_principale_s | Should -Be 50
    }
}

Describe 'Scrittura non riuscita' {
    It 'Get-CCMeasure restituisce la misura con salvata false se il salvataggio fallisce' {
        Mock -ModuleName VMClearCheck Write-CCJsonFile { throw (New-Object System.UnauthorizedAccessException('negato')) }
        $m = Get-CCMeasure -Secondi 5 -WarningAction SilentlyContinue
        $m | Should -Not -BeNullOrEmpty
        $m.salvata | Should -BeFalse
        $m.ram_usata_pct | Should -BeGreaterThan 0
    }
    It 'Get-CCMeasure con salvataggio riuscito ha salvata true' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        (Get-CCMeasure -Secondi 5).salvata | Should -BeTrue
    }
    It 'Get-CCDataDir senza amministratore non crea niente' {
        $vecchio = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-nonadmin-'
            Mock -ModuleName VMClearCheck Test-CCAdmin { $false }
            $d = Get-CCDataDir -Sub 'misure'
            $d | Should -Be (Join-Path $env:VMCC_DATA 'misure')
            Test-Path -LiteralPath $env:VMCC_DATA | Should -BeFalse
            (Get-CCDataDir) | Should -Be $env:VMCC_DATA
            Test-Path -LiteralPath $env:VMCC_DATA | Should -BeFalse
        }
        finally { $env:VMCC_DATA = $vecchio }
    }
    It 'Get-CCMeasure senza amministratore non salva, non avvisa e non tocca la cartella dati' {
        $vecchio = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-nonadmin-'
            Mock -ModuleName VMClearCheck Test-CCAdmin { $false }
            Mock -ModuleName VMClearCheck Write-CCJsonFile { throw 'non doveva scrivere' }
            Mock -ModuleName VMClearCheck Write-CCAvviso { }
            $m = Get-CCMeasure -Secondi 5
            $m.salvata | Should -BeFalse
            $m.ram_usata_pct | Should -BeGreaterThan 0
            Should -Invoke -ModuleName VMClearCheck Write-CCJsonFile -Times 0 -Exactly
            Should -Invoke -ModuleName VMClearCheck Write-CCAvviso -Times 0 -Exactly
            Test-Path -LiteralPath $env:VMCC_DATA | Should -BeFalse
        }
        finally { $env:VMCC_DATA = $vecchio }
    }
    It 'Get-CCDataDir restituisce il percorso ma non crea niente se la protezione fallisce' {
        $vecchio = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-prot-'
            Mock -ModuleName VMClearCheck Test-CCAdmin { $true }
            Mock -ModuleName VMClearCheck New-CCCartellaProtetta { throw 'non supportato' }
            $d = Get-CCDataDir -Sub 'misure' -WarningAction SilentlyContinue
            $d | Should -Be (Join-Path $env:VMCC_DATA 'misure')
            Test-Path -LiteralPath $env:VMCC_DATA | Should -BeFalse
            { Assert-CCDataDirProtetta } | Should -Throw '*proteggere*'
        }
        finally { $env:VMCC_DATA = $vecchio; Clear-CCRadiciBloccate }
    }
}

Describe 'Read-CCMisuraPrima' {
    BeforeAll {
        $script:CartellaMP = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-mp-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $script:CartellaMP -Force
        function Write-TestMisuraPrima {
            param([string]$Testo)
            $f = Join-Path $script:CartellaMP ('misura-' + [guid]::NewGuid().ToString() + '.json')
            [System.IO.File]::WriteAllText($f, $Testo, (New-Object System.Text.UTF8Encoding($false)))
            $f
        }
        function New-TestTestoMisura {
            param([hashtable]$Cambia = @{}, [string[]]$Togli = @())
            $m = [ordered]@{
                data = (Get-Date).AddMinutes(-10).ToString('yyyy-MM-ddTHH:mm:ss'); avvio_s = 41.5; avvio_principale_s = $null
                ram_usata_pct = 63.2; ram_totale_gb = 7.9; processi = 4242; avvio_attivi = 12; servizi_automatici_attivi = 80
                spazio_libero_gb = 101.5; spazio_libero_pct = 22.4; rete = [ordered]@{ critici = 0; avvisi = 1 }; salvata = $false
            }
            foreach ($k in $Cambia.Keys) { $m[$k] = $Cambia[$k] }
            foreach ($k in $Togli) { $m.Remove($k) }
            ConvertTo-Json -InputObject $m -Depth 4
        }
    }
    AfterAll { Remove-Item -LiteralPath $script:CartellaMP -Recurse -Force -ErrorAction SilentlyContinue }

    It 'una misura valida torna ricostruita con i soli campi noti' {
        $testo = (New-TestTestoMisura -Cambia @{ extra = 'non serve'; percorso = 'C:\Windows' })
        $m = Read-CCMisuraPrima -Percorso (Write-TestMisuraPrima $testo)
        $m.processi | Should -Be 4242
        $m.processi | Should -BeOfType [int]
        $m.ram_usata_pct | Should -Be 63.2
        $m.avvio_principale_s | Should -BeNullOrEmpty
        $m.rete.avvisi | Should -Be 1
        $m.salvata | Should -BeFalse
        $m.data | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$'
        $m.PSObject.Properties.Name | Should -Not -Contain 'extra'
        $m.PSObject.Properties.Name | Should -Not -Contain 'percorso'
        ($m.PSObject.Properties.Name -join ',') | Should -Be 'data,avvio_s,avvio_principale_s,ram_usata_pct,ram_totale_gb,processi,avvio_attivi,servizi_automatici_attivi,spazio_libero_gb,spazio_libero_pct,rete,salvata'
        (Get-CCScore -Misura $m).punteggio | Should -BeLessThan 100
    }
    It 'campi mancanti valgono null e rete null e'' accettata' {
        $m = Read-CCMisuraPrima -Percorso (Write-TestMisuraPrima (New-TestTestoMisura -Togli @('processi') -Cambia @{ rete = $null }))
        $m.processi | Should -BeNullOrEmpty
        $m.rete | Should -BeNullOrEmpty
    }
    It 'i dettagli di rete validi sono conservati' {
        # Via ConvertFrom-CCMisuraPrima: Read-CCMisuraPrima richiede un
        # percorso Windows (C:\...), non esercitabile su Linux.
        $m0 = New-TestTestoMisura -Cambia @{ rete = @{ critici = 1; avvisi = 1; dettagli = @('Critico - Gateway predefinito: non risponde', 'Avviso - DNS: risposte lente') } } | ConvertFrom-Json
        $m = ConvertFrom-CCMisuraPrima -Misura $m0
        @($m.rete.dettagli).Count | Should -Be 2
        $m.rete.dettagli[0] | Should -BeLike 'Critico - Gateway*'
    }
    It 'rifiuta dettagli di rete non validi' {
        foreach ($dettagli in @(@(5), @('x' * 301), @(1..101 | ForEach-Object { "riga $_" }))) {
            $m0 = New-TestTestoMisura -Cambia @{ rete = @{ critici = 1; avvisi = 0; dettagli = $dettagli } } | ConvertFrom-Json
            { ConvertFrom-CCMisuraPrima -Misura $m0 } | Should -Throw '*dettagli*'
        }
    }
    It 'rifiuta <nome>' -ForEach @(
        @{ nome = 'un numero scritto come testo'; cambia = @{ processi = '4242' } }
        @{ nome = 'un booleano'; cambia = @{ avvio_attivi = $true } }
        @{ nome = 'un numero negativo'; cambia = @{ avvio_s = -1 } }
        @{ nome = 'una percentuale oltre 100'; cambia = @{ ram_usata_pct = 100.5 } }
        @{ nome = 'un conteggio con decimali'; cambia = @{ processi = 10.5 } }
        @{ nome = 'un oggetto al posto di un numero'; cambia = @{ spazio_libero_gb = @{ a = 1 } } }
        @{ nome = 'una rete non oggetto'; cambia = @{ rete = 'tutto ok' } }
        @{ nome = 'una rete con testo'; cambia = @{ rete = @{ critici = '0'; avvisi = 0 } } }
        @{ nome = 'una data non valida'; cambia = @{ data = 'ieri' } }
        @{ nome = 'una data numerica'; cambia = @{ data = 5 } }
    ) {
        $f = Write-TestMisuraPrima (New-TestTestoMisura -Cambia $cambia)
        { Read-CCMisuraPrima -Percorso $f } | Should -Throw
    }
    It 'rifiuta file che non sono un oggetto JSON' {
        foreach ($t in '[1,2]', '"misura"', 'non json', '5') {
            { Read-CCMisuraPrima -Percorso (Write-TestMisuraPrima $t) } | Should -Throw -Because $t
        }
        { Read-CCMisuraPrima -Percorso (Write-TestMisuraPrima ('[' + (New-TestTestoMisura) + ']')) } | Should -Throw
        { Read-CCMisuraPrima -Percorso (Write-TestMisuraPrima (New-TestTestoMisura -Togli @('data'))) } | Should -Throw '*data*'
    }
    It 'rifiuta percorsi relativi, di rete, inesistenti e file troppo grandi' {
        { Read-CCMisuraPrima -Percorso 'misura.json' } | Should -Throw '*percorso completo*'
        { Read-CCMisuraPrima -Percorso '\\server\c$\misura.json' } | Should -Throw '*percorso completo*'
        { Read-CCMisuraPrima -Percorso (Join-Path $script:CartellaMP 'manca.json') } | Should -Throw '*non trovato*'
        $grande = Write-TestMisuraPrima ('{"x":"' + ('y' * 70000) + '"}')
        { Read-CCMisuraPrima -Percorso $grande } | Should -Throw '*troppo grande*'
    }
    It 'una misura vecchia di oltre 2 ore o nel futuro non si usa' {
        $vecchia = New-TestTestoMisura -Cambia @{ data = (Get-Date).AddHours(-3).ToString('yyyy-MM-ddTHH:mm:ss') }
        Read-CCMisuraPrima -Percorso (Write-TestMisuraPrima $vecchia) | Should -BeNullOrEmpty
        $futura = New-TestTestoMisura -Cambia @{ data = (Get-Date).AddHours(1).ToString('yyyy-MM-ddTHH:mm:ss') }
        Read-CCMisuraPrima -Percorso (Write-TestMisuraPrima $futura) | Should -BeNullOrEmpty
    }
    It 'i dettagli di rete validi vengono conservati' {
        $rete = [ordered]@{ critici = 1; avvisi = 0; dettagli = @('Critico - Operazioni pianificate: 2 operazioni con comandi sospetti', '\InetHealth: conhost.exe --headless powershell -e JABz...') }
        $m = Read-CCMisuraPrima -Percorso (Write-TestMisuraPrima (New-TestTestoMisura -Cambia @{ rete = $rete }))
        @($m.rete.dettagli).Count | Should -Be 2
        $m.rete.dettagli[1] | Should -Match 'InetHealth'
    }
    It 'una misura vecchia senza dettagli di rete resta accettata' {
        $m = Read-CCMisuraPrima -Percorso (Write-TestMisuraPrima (New-TestTestoMisura))
        @($m.rete.dettagli).Count | Should -Be 0
    }
    It 'rifiuta dettagli di rete non validi' {
        $casi = @(
            [ordered]@{ critici = 0; avvisi = 0; dettagli = @(1, 2) }
            [ordered]@{ critici = 0; avvisi = 0; dettagli = @(1..101 | ForEach-Object { "riga $_" }) }
            [ordered]@{ critici = 0; avvisi = 0; dettagli = @(('x' * 301)) }
            [ordered]@{ critici = 0; avvisi = 0; dettagli = @('riga' + [char]1 + 'sporca') }
        )
        foreach ($rete in $casi) {
            $f = Write-TestMisuraPrima (New-TestTestoMisura -Cambia @{ rete = $rete })
            { Read-CCMisuraPrima -Percorso $f } | Should -Throw
        }
    }
    It 'il file non viene mai cambiato' {
        $f = Write-TestMisuraPrima (New-TestTestoMisura)
        $hash = (Get-FileHash -LiteralPath $f).Hash
        $null = Read-CCMisuraPrima -Percorso $f
        (Get-FileHash -LiteralPath $f).Hash | Should -Be $hash
    }
}

Describe 'Get-CCOldPcAdvice' {
    It 'non lancia errori e restituisce risultati PC vecchio' {
        $r = @(Get-CCOldPcAdvice)
        foreach ($x in $r) {
            $x.categoria | Should -Be 'PC vecchio'
            $x.stato | Should -BeIn @('INFO', 'WARN', 'CRIT')
        }
    }
    It 'disco di sistema HDD guasto: CRIT Disco in pericolo e rimando all assistente' {
        Mock -ModuleName VMClearCheck Get-CCDiscoFisicoSistema { [pscustomobject]@{ DeviceId = '0'; MediaType = 'HDD'; HealthStatus = 'Unhealthy' } }
        $r = @(Get-CCOldPcAdvice)
        $crit = @($r | Where-Object { $_.titolo -eq 'Disco in pericolo' })
        $crit.Count | Should -Be 1
        $crit[0].stato | Should -Be 'CRIT'
        $crit[0].messaggio | Should -Be 'Copia subito foto e documenti e chiama il tecnico'
        ($r | Where-Object { $_.titolo -eq 'Disco lento' }).dettagli | Should -Match 'assistente di VM ClearCheck'
    }
}

Describe 'Misura dopo il riavvio' {
    BeforeEach { Remove-TestTask }
    AfterEach { Remove-TestTask }

    It 'rifiuta un id di sessione non valido' {
        { Register-CCAfterReboot -Sessione 'boh' -TaskPath $script:TaskPath -TaskName $script:TaskName } | Should -Throw
        Get-TestTask | Should -BeNullOrEmpty
    }
    It 'registra l attivita all accesso con privilegi massimi e copia il motore' {
        Register-CCAfterReboot -Sessione '20261204-101500-ab12' -TaskPath $script:TaskPath -TaskName $script:TaskName
        $t = Get-TestTask
        $t | Should -Not -BeNullOrEmpty
        $t.Principal.RunLevel | Should -Be 'Highest'
        $az = @($t.Actions)[0]
        $az.Execute | Should -Match 'powershell'
        $az.Arguments | Should -Match 'misura-dopo'
        # Un'attivita' sola per tutte le sessioni in attesa: nessun id negli argomenti.
        $az.Arguments | Should -Not -Match '-Sessione'
        $az.Arguments | Should -Match '-WindowStyle Hidden'
        $copia = Join-Path (Join-Path $env:VMCC_DATA 'motore') 'clearcheck.ps1'
        Test-Path -LiteralPath $copia | Should -BeTrue
        $az.Arguments | Should -Match ([regex]::Escape('"' + $copia + '"'))
    }
    It 'misura-dopo salva la misura nella sessione e cancella l attivita' {
        $id = '20261204-101600-cd34'
        Save-CCSession -Sessione ([pscustomobject]@{ id = $id; creata = '2026-12-04T10:16:00.000' })
        Register-CCAfterReboot -Sessione $id -TaskPath $script:TaskPath -TaskName $script:TaskName
        Get-TestTask | Should -Not -BeNullOrEmpty
        $m = Invoke-CCAfterRebootMeasure -Sessione $id -Secondi 5 -AttesaSecondi 0 -TaskPath $script:TaskPath -TaskName $script:TaskName
        $m.PSObject.Properties.Name | Should -Contain 'ram_usata_pct'
        Get-TestTask | Should -BeNullOrEmpty
        $s = Get-CCSession -Id $id
        $s.misura_dopo | Should -Not -BeNullOrEmpty
        $s.misura_dopo.PSObject.Properties.Name | Should -Contain 'processi'
        $s.id | Should -Be $id
    }
    It 'misura-dopo riempie tutte le sessioni in attesa; registrare di nuovo non le perde' {
        foreach ($id in '20261204-102000-aa01', '20261204-102100-aa02') {
            Save-CCSession -Sessione ([pscustomobject]@{ id = $id; creata = '2026-12-04T10:20:00.000'; voci = @(); misura_dopo_attesa = $true })
            Register-CCAfterReboot -Sessione $id -TaskPath $script:TaskPath -TaskName $script:TaskName
        }
        Save-CCSession -Sessione ([pscustomobject]@{ id = '20261204-102200-aa03'; creata = '2026-12-04T10:22:00.000'; voci = @() })
        Get-TestTask | Should -Not -BeNullOrEmpty
        $m = Invoke-CCAfterRebootMeasure -Secondi 5 -AttesaSecondi 0 -TaskPath $script:TaskPath -TaskName $script:TaskName
        $m | Should -Not -BeNullOrEmpty
        foreach ($id in '20261204-102000-aa01', '20261204-102100-aa02') {
            $s = Get-CCSession -Id $id
            $s.misura_dopo | Should -Not -BeNullOrEmpty -Because $id
            $s.misura_dopo_attesa | Should -BeFalse -Because $id
        }
        (Get-CCSession -Id '20261204-102200-aa03').PSObject.Properties['misura_dopo'] | Should -BeNullOrEmpty
        Get-TestTask | Should -BeNullOrEmpty
    }
    It 'dopo applica: misura subito se non serve il riavvio, altrimenti attivita e sessione in attesa' {
        Mock -ModuleName VMClearCheck Get-CCMeasure { [pscustomobject]@{ data = '2026-12-04T11:00:00'; processi = 42 } }
        Mock -ModuleName VMClearCheck Register-CCAfterReboot { }
        $voceReg = [pscustomobject]@{ esito = 'fatto'; riavvio = $false; tipo = 'registro'; azione = [pscustomobject]@{ modulo = 'impostazioni' } }
        $subito = [pscustomobject]@{ id = '20261204-103000-bb01'; creata = '2026-12-04T10:30:00.000'; voci = @($voceReg) }
        $avvisi = @(Complete-CCMisuraDopo -Sessione $subito)
        $avvisi.Count | Should -Be 0
        $letta = Get-CCSession -Id '20261204-103000-bb01'
        $letta.misura_dopo.processi | Should -Be 42
        $letta.misura_dopo_attesa | Should -BeFalse
        $letta.misura_dopo_programmata | Should -BeFalse
        Should -Invoke Register-CCAfterReboot -ModuleName VMClearCheck -Times 0 -Exactly

        $voceSvc = [pscustomobject]@{ esito = 'fatto'; riavvio = $false; tipo = 'servizio'; azione = [pscustomobject]@{ modulo = 'servizi' } }
        $dopo = [pscustomobject]@{ id = '20261204-103100-bb02'; creata = '2026-12-04T10:31:00.000'; voci = @($voceSvc) }
        $null = Complete-CCMisuraDopo -Sessione $dopo
        $letta = Get-CCSession -Id '20261204-103100-bb02'
        $letta.misura_dopo_attesa | Should -BeTrue
        $letta.misura_dopo_programmata | Should -BeTrue
        $letta.PSObject.Properties['misura_dopo'] | Should -BeNullOrEmpty
        Should -Invoke Register-CCAfterReboot -ModuleName VMClearCheck -Times 1 -Exactly
    }
    It 'la cartella motore e protetta: proprietario Administrators, utenti solo lettura' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $motore = Join-Path $env:VMCC_DATA 'motore'
        New-Item -ItemType Directory -Path $motore -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $motore 'vecchio.txt') -Value 'x'
        Register-CCAfterReboot -Sessione '20261204-101800-aa11' -TaskPath $script:TaskPath -TaskName $script:TaskName
        Test-Path -LiteralPath (Join-Path $motore 'vecchio.txt') | Should -BeFalse
        $acl = Get-Acl -LiteralPath $motore
        $acl.AreAccessRulesProtected | Should -BeTrue
        $acl.GetOwner([System.Security.Principal.SecurityIdentifier]).Value | Should -Be 'S-1-5-32-544'
        $scrive = [System.Security.AccessControl.FileSystemRights]'WriteData, AppendData, WriteExtendedAttributes, WriteAttributes, Delete, DeleteSubdirectoriesAndFiles, ChangePermissions, TakeOwnership'
        foreach ($r in @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))) {
            if ($r.IdentityReference.Value -eq 'S-1-5-32-545' -and $r.AccessControlType -eq 'Allow') {
                (($r.FileSystemRights -band $scrive) -ne 0) | Should -BeFalse
            }
        }
        $utenti = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]) | Where-Object { $_.IdentityReference.Value -eq 'S-1-5-32-545' })
        $utenti.Count | Should -BeGreaterThan 0
        # il file copiato eredita la protezione
        $f = Get-Acl -LiteralPath (Join-Path $motore 'clearcheck.ps1')
        $f.GetOwner([System.Security.Principal.SecurityIdentifier]).Value | Should -Be 'S-1-5-32-544'
    }
    It 'una junction al posto di motore: la cartella dati non e protetta, niente attivita e la destinazione non si tocca' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $vecchio = $env:VMCC_DATA
        $radice = New-TestPercorsoDati 'vmcc-mot-'
        $fuori = New-TestPercorsoDati 'vmcc-motfuori-'
        $motore = Join-Path $radice 'motore'
        try {
            $null = New-Item -ItemType Directory -Path $radice, $fuori -Force
            # Radice gia' degli Amministratori: si arriva al controllo del contenuto (la junction).
            $null = & icacls.exe $radice /setowner '*S-1-5-32-544' /Q
            [System.IO.File]::WriteAllText((Join-Path $fuori 'importante.txt'), 'da non cancellare')
            $null = New-Item -ItemType Junction -Path $motore -Target $fuori
            Clear-CCRadiciBloccate
            $env:VMCC_DATA = $radice
            & (Get-Module VMClearCheck) { param($x) $script:CCDataDirPredefinitaTest = $x } $radice
            { Register-CCAfterReboot -Sessione '20261204-101900-bb22' -TaskPath $script:TaskPath -TaskName $script:TaskName -WarningAction SilentlyContinue } | Should -Throw '*proteggere*'
            Get-TestTask | Should -BeNullOrEmpty
            Test-Path -LiteralPath (Join-Path $fuori 'importante.txt') | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $fuori 'clearcheck.ps1') | Should -BeFalse
        }
        finally {
            $env:VMCC_DATA = $vecchio
            & (Get-Module VMClearCheck) { param($x) $script:CCDataDirPredefinitaTest = $x } $script:DatiMisura
            Clear-CCRadiciBloccate
            if ((Test-Path -LiteralPath $motore) -and (Test-CCReparsePoint -Path $motore)) { [System.IO.Directory]::Delete($motore, $false) }
        }
    }
    It 'con una VMCC_DATA diversa dalla predefinita non si registra nessuna attivita' {
        $vecchio = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-altra-'
            { Register-CCAfterReboot -Sessione '20261204-101950-cc33' -TaskPath $script:TaskPath -TaskName $script:TaskName } | Should -Throw '*predefinita*'
            Get-TestTask | Should -BeNullOrEmpty
            Test-Path -LiteralPath (Join-Path $env:VMCC_DATA 'motore') | Should -BeFalse
            # applica non fallisce: misura subito e lo dice.
            Mock -ModuleName VMClearCheck Get-CCMeasure { [pscustomobject]@{ data = '2026-12-04T11:00:00'; processi = 7 } }
            $voceSvc = [pscustomobject]@{ esito = 'fatto'; riavvio = $false; tipo = 'servizio'; azione = [pscustomobject]@{ modulo = 'servizi' } }
            $sess = [pscustomobject]@{ id = '20261204-101951-cc34'; creata = '2026-12-04T10:19:51.000'; voci = @($voceSvc) }
            $avvisi = @(Complete-CCMisuraDopo -Sessione $sess)
            ($avvisi -join ' ') | Should -Match 'non programmata'
            $sess.misura_dopo_attesa | Should -BeFalse
            $sess.misura_dopo.processi | Should -Be 7
            Get-TestTask | Should -BeNullOrEmpty
        }
        finally { $env:VMCC_DATA = $vecchio }
    }
    It 'cancella l attivita anche se la sessione non esiste' {
        $id = '20261204-101700-ef56'
        Register-CCAfterReboot -Sessione $id -TaskPath $script:TaskPath -TaskName $script:TaskName
        { Invoke-CCAfterRebootMeasure -Sessione $id -Secondi 5 -AttesaSecondi 0 -TaskPath $script:TaskPath -TaskName $script:TaskName } | Should -Throw
        Get-TestTask | Should -BeNullOrEmpty
    }
}

Describe 'Verifica IP dopo il riavvio (sessione)' {
    BeforeAll {
        function New-TestFotoSessione {
            [pscustomobject][ordered]@{ schede = @(
                [pscustomobject][ordered]@{
                    nome = 'Ethernet'; indice = 7; guid = '{11111111-1111-1111-1111-111111111111}'; attiva = $true
                    dhcp4 = $false; dhcp6 = $true
                    indirizzi4 = @([pscustomobject][ordered]@{ ip = '192.168.1.50'; prefisso = 24 })
                    indirizzi6 = @(); gateway4 = @('192.168.1.1'); gateway6 = @()
                    dns4 = @('8.8.8.8'); dns6 = @(); dns_manuale4 = $true; dns_manuale6 = $false
                    manuale = $true
                }
            ) }
        }
        function New-TestDatiSessione {
            param([ValidateSet('manuale', 'apipa')][string]$Stato)
            $base = [ordered]@{
                schede = @([pscustomobject]@{ Name = 'Ethernet'; InterfaceIndex = 7; InterfaceGuid = [guid]'11111111-1111-1111-1111-111111111111'; Status = 'Up' })
                interfacce4 = @([pscustomobject]@{ InterfaceIndex = 7; Dhcp = 'Disabled' })
                interfacce6 = @([pscustomobject]@{ InterfaceIndex = 7; Dhcp = 'Enabled' })
                indirizzi6 = @(); rotte6 = @(); dns6 = @()
                dns_registro = @{ '{11111111-1111-1111-1111-111111111111}' = [pscustomobject]@{ server4 = '8.8.8.8'; server6 = '' } }
            }
            if ($Stato -eq 'manuale') {
                $base.indirizzi4 = @([pscustomobject]@{ InterfaceIndex = 7; IPAddress = '192.168.1.50'; PrefixLength = 24; PrefixOrigin = 'Manual' })
                $base.rotte4 = @([pscustomobject]@{ InterfaceIndex = 7; NextHop = '192.168.1.1' })
            }
            else {
                $base.indirizzi4 = @([pscustomobject]@{ InterfaceIndex = 7; IPAddress = '169.254.250.195'; PrefixLength = 16; PrefixOrigin = 'Dhcp' })
                $base.rotte4 = @()
            }
            $base.dns4 = @([pscustomobject]@{ InterfaceIndex = 7; ServerAddresses = @('8.8.8.8') })
            [pscustomobject]$base
        }
        function New-TestSessioneReset {
            param([bool]$Ripristinata = $false)
            $voce = [pscustomobject][ordered]@{
                id_azione = 'rete-reset-ip'; tipo = 'rete-reset'; esito = 'fatto'; ripristinata = $Ripristinata
                stato_prima = [pscustomobject][ordered]@{ operazione = 'reset-ip'; ip = (New-TestFotoSessione) }
            }
            [pscustomobject][ordered]@{ id = '20261209-142220-ho0a'; creata = '2026-12-09T14:22:20.000'; voci = @($voce); misura_dopo_attesa = $true }
        }
    }
    BeforeEach {
        $script:Salvate = @()
        $script:ChiamateDati = 0
        $script:OpsEseguite = @()
    }

    It 'in attesa finche non c e un esito registrato' {
        $s = New-TestSessioneReset
        Test-CCVerificaIpInAttesa -Sessione $s | Should -BeTrue
        $s | Add-Member -NotePropertyName verifica_ip -NotePropertyValue ([pscustomobject]@{ esito = 'ok' }) -Force
        Test-CCVerificaIpInAttesa -Sessione $s | Should -BeFalse
        Test-CCVerificaIpInAttesa -Sessione (New-TestSessioneReset -Ripristinata $true) | Should -BeFalse
        Test-CCVerificaIpInAttesa -Sessione ([pscustomobject]@{ id = 'x'; voci = @() }) | Should -BeFalse
        $inErrore = New-TestSessioneReset
        $inErrore.voci[0].esito = 'errore'
        Test-CCVerificaIpInAttesa -Sessione $inErrore | Should -BeTrue
    }

    It 'fotografia di verifica: fusione dei reset, l indirizzo non si perde' {
        # Winsock in errore con fotografia buona, poi reset-ip con
        # fotografia degradata (indirizzo gia' tolto): la verifica
        # post-riavvio deve usare la fusione, non l'ultima fotografia.
        $s = New-TestSessioneReset
        $fotoDegradata = New-TestFotoSessione
        $fotoDegradata.schede[0].indirizzi4 = @()
        $voceWinsock = [pscustomobject][ordered]@{
            id_azione = 'rete-reset-winsock'; tipo = 'rete-reset'; esito = 'errore'; ripristinata = $false
            stato_prima = [pscustomobject][ordered]@{ operazione = 'reset-winsock'; ip = (New-TestFotoSessione) }
        }
        $s.voci[0].stato_prima.ip = $fotoDegradata
        $s.voci = @($voceWinsock, $s.voci[0])
        $foto = Get-CCFotografiaVerificaIp -Sessione $s
        $manuali = @(Get-CCNetSchedeManuali -Fotografia $foto)
        $manuali.Count | Should -Be 1
        $manuali[0].indirizzi4[0].ip | Should -Be '192.168.1.50'
        Test-CCVerificaIpInAttesa -Sessione $s | Should -BeTrue
    }

    It 'registra esito e messaggio e salva la sessione' {
        Mock -ModuleName VMClearCheck Save-CCSession { param($Sessione) $script:Salvate += $Sessione }
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi {
            $script:ChiamateDati++
            if ($script:ChiamateDati -eq 1) { New-TestDatiSessione -Stato 'apipa' } else { New-TestDatiSessione -Stato 'manuale' }
        }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $s = New-TestSessioneReset
        $v = Invoke-CCVerificaIpSessione -Sessione $s
        $v.esito | Should -Be 'ripristinato'
        $v.messaggio | Should -BeLike '*ripristinato dai valori salvati*192.168.1.50*'
        $v.data | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$'
        $s.verifica_ip.esito | Should -Be 'ripristinato'
        $script:Salvate.Count | Should -Be 1
        Test-CCVerificaIpInAttesa -Sessione $s | Should -BeFalse
    }

    It 'misura-dopo fa verifica IP e misura sulla stessa sessione senza sovrascriversi' {
        Mock -ModuleName VMClearCheck Save-CCSession { param($Sessione) $script:Salvate += $Sessione }
        Mock -ModuleName VMClearCheck Unregister-CCAfterReboot { }
        Mock -ModuleName VMClearCheck Get-CCAvvioTempi { [pscustomobject]@{ avvio_s = 42 } }
        Mock -ModuleName VMClearCheck Get-CCMeasure { [pscustomobject]@{ data = '2026-12-09T15:00:00'; processi = 10 } }
        Mock -ModuleName VMClearCheck Get-CCNetDatiIpGrezzi {
            $script:ChiamateDati++
            if ($script:ChiamateDati -eq 1) { New-TestDatiSessione -Stato 'apipa' } else { New-TestDatiSessione -Stato 'manuale' }
        }
        Mock -ModuleName VMClearCheck Invoke-CCNetRipristinoSingolo { param($Operazione) $script:OpsEseguite += $Operazione }
        $script:Sess = New-TestSessioneReset
        Mock -ModuleName VMClearCheck Get-CCSessions { @($script:Sess) }
        $m = Invoke-CCAfterRebootMeasure -Secondi 1 -AttesaSecondi 0 -TaskPath $script:TaskPath -TaskName $script:TaskName
        $m.processi | Should -Be 10
        $script:Sess.verifica_ip.esito | Should -Be 'ripristinato'
        $script:Sess.misura_dopo.processi | Should -Be 10
        $script:Sess.misura_dopo_attesa | Should -BeFalse
    }
}

Describe 'CLI misure' {
    It 'misura restituisce la busta con i campi, dopo le righe di progresso' {
        $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Cli -Comando misura -Secondi 5 2>$null
        $letto = Read-TestBustaConProgresso $out
        $j = $letto.busta
        $j.ok | Should -BeTrue
        $j.dati.PSObject.Properties.Name | Should -Contain 'ram_usata_pct'
        # Progresso reale su stdout: aree rapide chiuse prima del sistema.
        @($letto.progresso | Where-Object { $_.stato -eq 'fatta' } | ForEach-Object { $_.area }) |
            Should -Be @('dischi', 'avvio', 'rete', 'sistema')
        @($letto.progresso | Where-Object { $_.area -eq 'sistema' -and $_.stato -eq 'fatta' })[0].valori.ram_usata_pct |
            Should -Be $j.dati.ram_usata_pct
    }
    It 'punteggio restituisce misura e punteggio' {
        $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Cli -Comando punteggio -Secondi 5 2>$null
        $j = (Read-TestBustaConProgresso $out).busta
        $j.ok | Should -BeTrue
        $j.dati.punteggio | Should -BeLessOrEqual 100
        $j.dati.misura.PSObject.Properties.Name | Should -Contain 'processi'
    }
    It 'misura e punteggio senza amministratore: JSON valido, nessun avviso e nessuna cartella dati creata' {
        $dir = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-nosalva-' + [guid]::NewGuid().ToString('N'))
        $vecchioData = $env:VMCC_DATA
        $vecchioAdmin = $env:VMCC_FORCE_NONADMIN
        try {
            $env:VMCC_DATA = $dir
            $env:VMCC_FORCE_NONADMIN = '1'
            foreach ($c in 'misura', 'punteggio') {
                $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Cli -Comando $c -Secondi 5 2>$null
                $testo = (($out | ForEach-Object { "$_" }) -join "`n")
                $testo | Should -Not -Match '(?m)^WARNING'
                $j = (Read-TestBustaConProgresso $out).busta
                $j.ok | Should -BeTrue
                $mis = $j.dati
                if ($c -eq 'punteggio') { $mis = $j.dati.misura }
                $mis.salvata | Should -BeFalse
                ($j.avvisi -join ' ') | Should -Not -Match 'Misura non salvata'
                Test-Path -LiteralPath $dir | Should -BeFalse -Because $c
            }
        }
        finally {
            $env:VMCC_DATA = $vecchioData
            $env:VMCC_FORCE_NONADMIN = $vecchioAdmin
            if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
    It 'consigli restituisce un elenco' {
        $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Cli -Comando consigli 2>$null
        $j = (($out | ForEach-Object { "$_" }) -join "`n") | ConvertFrom-Json
        $j.ok | Should -BeTrue
    }
}
