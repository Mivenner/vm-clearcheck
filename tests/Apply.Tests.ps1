BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:VecchioData = $env:VMCC_DATA
    $env:VMCC_DATA = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-apply-' + [guid]::NewGuid().ToString('N'))
    $script:Chiave = 'HKCU:\Software\VMClearCheckTest'

    function New-TestAzione {
        param([string]$Id, [string]$Valore = '1', [string]$Tipo = 'registro', [string]$Nome = 'Prova')
        [pscustomobject]@{
            id = $Id; titolo = ('Azione ' + $Id); tipo = $Tipo; riavvio = $false
            parametri = [pscustomobject]@{ chiave = $script:Chiave; nome = $Nome; valore = [int]$Valore; tipo = 'DWord' }
        }
    }
    function Get-TestValore {
        param([string]$Nome = 'Prova')
        $p = Get-ItemProperty -LiteralPath $script:Chiave -ErrorAction SilentlyContinue
        if ($null -eq $p) { return $null }
        $q = $p.PSObject.Properties[$Nome]
        if ($null -eq $q) { return $null }
        $q.Value
    }
    function Set-TestValore {
        param($Valore, [string]$Nome = 'Prova')
        if (-not (Test-Path -LiteralPath $script:Chiave)) { $null = New-Item -Path $script:Chiave -Force }
        $null = Set-ItemProperty -LiteralPath $script:Chiave -Name $Nome -Value $Valore -Type DWord
    }

    # Esecutori finti, registrati solo per questo file.
    Register-CCExecutor -Tipo 'test-lancia' -Reversibile $true `
        -GetState { param($Azione) $null } `
        -Apply { param($Azione) throw 'errore di prova' } `
        -Restore { param($Azione, $Stato) }
    $script:Fisso = 0
    Register-CCExecutor -Tipo 'test-fisso' -Reversibile $false `
        -GetState { param($Azione) 1 } `
        -Apply { param($Azione) } `
        -Restore { param($Azione, $Stato) throw 'non dovrebbe essere chiamato' }
}

AfterAll {
    Unregister-CCExecutor -Tipo 'test-lancia'
    Unregister-CCExecutor -Tipo 'test-fisso'
    if (Test-Path -LiteralPath $script:Chiave) { Remove-Item -LiteralPath $script:Chiave -Recurse -Force }
    if ($env:VMCC_DATA -and (Test-Path -LiteralPath $env:VMCC_DATA)) { Remove-Item -LiteralPath $env:VMCC_DATA -Recurse -Force }
    $env:VMCC_DATA = $script:VecchioData
}

Describe 'Apply e Restore' {
    BeforeEach {
        if (Test-Path -LiteralPath $script:Chiave) { Remove-Item -LiteralPath $script:Chiave -Recurse -Force }
    }

    It 'applica e ripristina un valore di registro' {
        Set-TestValore 5
        $s = Invoke-CCApply -Azioni @(New-TestAzione 'a1' 1)
        $s.voci[0].esito | Should -Be 'fatto'
        Get-TestValore | Should -Be 1
        $r = @(Invoke-CCRestore -Sessione $s.id)
        $r[0].esito | Should -Be 'ripristinata'
        Get-TestValore | Should -Be 5
    }

    It 'ripristino di un valore che non esisteva lo rimuove' {
        $null = New-Item -Path $script:Chiave -Force
        Get-TestValore | Should -BeNullOrEmpty
        $s = Invoke-CCApply -Azioni @(New-TestAzione 'a2' 1)
        Get-TestValore | Should -Be 1
        $null = Invoke-CCRestore -Sessione $s.id
        (Get-ItemProperty -LiteralPath $script:Chiave).PSObject.Properties['Prova'] | Should -BeNullOrEmpty
    }

    It 'secondo ripristino non fa nulla e non fallisce' {
        Set-TestValore 5
        $s = Invoke-CCApply -Azioni @(New-TestAzione 'a3' 1)
        $null = Invoke-CCRestore -Sessione $s.id
        Set-TestValore 9
        $r = @(Invoke-CCRestore -Sessione $s.id)
        $r[0].esito | Should -Be 'gia-ripristinata'
        Get-TestValore | Should -Be 9
    }

    It 'ripristino dopo una modifica dell''utente rimette lo stato salvato' {
        Set-TestValore 5
        $s = Invoke-CCApply -Azioni @(New-TestAzione 'a4' 1)
        Set-TestValore 7
        $null = Invoke-CCRestore -Sessione $s.id
        Get-TestValore | Should -Be 5
    }

    It 'un errore non blocca le altre azioni' {
        Set-TestValore 5
        $cattiva = New-TestAzione 'a5' 1 'test-lancia'
        $cattiva.parametri.chiave = 'HKLM:\NonEsiste\VMClearCheckTest'
        $s = Invoke-CCApply -Azioni @($cattiva, (New-TestAzione 'a6' 1))
        $s.voci[0].esito | Should -Be 'errore'
        $s.voci[0].errore | Should -Match 'errore di prova'
        $s.voci[1].esito | Should -Be 'fatto'
        Get-TestValore | Should -Be 1
    }

    It 'voce non reversibile' {
        $s = Invoke-CCApply -Azioni @(New-TestAzione 'a7' 1 'test-fisso')
        $s.voci[0].reversibile | Should -BeFalse
        $r = @(Invoke-CCRestore -Sessione $s.id)
        $r[0].esito | Should -Be 'non-annullabile'
    }

    It 'ripristino di una sola voce' {
        Set-TestValore 5 'Uno'
        Set-TestValore 6 'Due'
        $s = Invoke-CCApply -Azioni @((New-TestAzione 'v1' 1 'registro' 'Uno'), (New-TestAzione 'v2' 1 'registro' 'Due'))
        $r = @(Invoke-CCRestore -Sessione $s.id -Voce 'v2')
        $r.Count | Should -Be 1
        $r[0].esito | Should -Be 'ripristinata'
        Get-TestValore 'Uno' | Should -Be 1
        Get-TestValore 'Due' | Should -Be 6
        $dopo = @(Invoke-CCRestore -Sessione $s.id)
        ($dopo | Where-Object { $_.id_azione -eq 'v1' }).esito | Should -Be 'ripristinata'
        ($dopo | Where-Object { $_.id_azione -eq 'v2' }).esito | Should -Be 'gia-ripristinata'
        Get-TestValore 'Uno' | Should -Be 5
    }
}

Describe 'Sessioni e archivio' {
    It 'la sessione e'' su disco, in UTF-8 senza BOM, con id nel formato atteso' {
        $s = Invoke-CCApply -Azioni @((New-TestAzione 'f1' 1 'test-fisso')) -Descrizione 'prova'
        $s.id | Should -Match '^\d{8}-\d{6}-[a-z0-9]{4}$'
        $file = Join-Path (Join-Path (Get-CCDataDir -Sub 'sessioni') $s.id) 'sessione.json'
        Test-Path -LiteralPath $file | Should -BeTrue
        $b = [System.IO.File]::ReadAllBytes($file)
        ($b[0] -eq 0xEF -and $b[1] -eq 0xBB) | Should -BeFalse
        $j = [System.IO.File]::ReadAllText($file) | ConvertFrom-Json
        $j.id | Should -Be $s.id
        @($j.voci).Count | Should -Be 1
        $j.voci[0].esito | Should -Be 'fatto'
    }

    It 'Get-CCSessions ordina dalla piu'' recente' {
        $a = Invoke-CCApply -Azioni @((New-TestAzione 'o1' 1 'test-fisso'))
        Start-Sleep -Milliseconds 50
        $b = Invoke-CCApply -Azioni @((New-TestAzione 'o2' 1 'test-fisso'))
        $elenco = @(Get-CCSessions)
        $elenco.Count | Should -BeGreaterOrEqual 2
        $elenco[0].id | Should -Be $b.id
        ($elenco | Where-Object { $_.id -eq $a.id }) | Should -Not -BeNullOrEmpty
    }

    It 'sessione inesistente: errore chiaro' {
        { Invoke-CCRestore -Sessione 'non-esiste' } | Should -Throw
    }

    It 'tipo sconosciuto: voce saltata, le altre proseguono' {
        $x = New-TestAzione 's1' 1 'tipo-che-non-c-e'
        $s = Invoke-CCApply -Azioni @($x, (New-TestAzione 's2' 1 'test-fisso'))
        $s.voci[0].esito | Should -Be 'saltato'
        $s.voci[1].esito | Should -Be 'fatto'
    }
}

Describe 'Esecutori' {
    It 'Get-CCExecutor espone i campi attesi e IsDone' {
        $e = Get-CCExecutor -Tipo 'registro'
        ($e.PSObject.Properties.Name -join ',') | Should -Be 'Tipo,GetState,Apply,Restore,Reversibile,IsDone,Esiste'
        $e.Reversibile | Should -BeTrue
        (Get-CCExecutor -Tipo 'test-fisso').IsDone | Should -BeNullOrEmpty
        Get-CCExecutor -Tipo 'non-esiste' | Should -BeNullOrEmpty
    }
    It 'IsDone del registro confronta lo stato col valore voluto' {
        $e = Get-CCExecutor -Tipo 'registro'
        $a = New-TestAzione 'd1' 1
        (& $e.IsDone $a 1) | Should -BeTrue
        (& $e.IsDone $a 0) | Should -BeFalse
        (& $e.IsDone $a $null) | Should -BeFalse
    }
    It 'Test-CCAdmin rispetta VMCC_FORCE_NONADMIN' {
        $vecchio = $env:VMCC_FORCE_NONADMIN
        try {
            $env:VMCC_FORCE_NONADMIN = '1'
            Test-CCAdmin | Should -BeFalse
        }
        finally { $env:VMCC_FORCE_NONADMIN = $vecchio }
    }
    It 'Get-CCDataDir crea la cartella' {
        $d = Get-CCDataDir -Sub 'misure'
        Test-Path -LiteralPath $d | Should -BeTrue
        $d | Should -BeLike ($env:VMCC_DATA + '*')
    }
}

Describe 'Esito dell esecutore nella sessione' {
    BeforeAll {
        Register-CCExecutor -Tipo 'test-dettaglio' -Reversibile $false `
            -GetState { param($Azione) 1 } `
            -Apply { param($Azione) [pscustomobject][ordered]@{ liberati_byte = [long]123456; saltati = 2 } } `
            -Restore { param($Azione, $Stato) }
    }
    AfterAll { Unregister-CCExecutor -Tipo 'test-dettaglio' }

    It 'il valore restituito da Apply finisce nella voce e su disco' {
        $s = Invoke-CCApply -Azioni @((New-TestAzione 'dt1' 1 'test-dettaglio'))
        $s.voci[0].dettaglio.liberati_byte | Should -Be 123456
        $letta = Get-CCSession -Id $s.id
        $letta.voci[0].dettaglio.liberati_byte | Should -Be 123456
        $letta.voci[0].dettaglio.saltati | Should -Be 2
    }
    It 'senza valore di ritorno il dettaglio e'' nullo' {
        $s = Invoke-CCApply -Azioni @((New-TestAzione 'dt2' 1 'test-fisso'))
        $s.voci[0].PSObject.Properties.Name | Should -Contain 'dettaglio'
        $s.voci[0].dettaglio | Should -BeNullOrEmpty
    }
}

Describe 'Punto di ripristino' {
    BeforeEach {
        if (Test-Path -LiteralPath $script:Chiave) { Remove-Item -LiteralPath $script:Chiave -Recurse -Force }
    }
    It 'se Windows lo rifiuta la sessione lo registra e si prosegue' {
        Mock -ModuleName VMClearCheck New-CCRestorePoint { [pscustomobject]@{ ok = $false; motivo = 'protezione del sistema disattivata' } }
        Set-TestValore 5
        $s = Invoke-CCApply -Azioni @((New-TestAzione 'pr1' 1)) -PuntoRipristino
        $s.punto_ripristino | Should -BeFalse
        $s.punto_ripristino_motivo | Should -Match 'disattivata'
        $s.voci[0].esito | Should -Be 'fatto'
        Get-TestValore | Should -Be 1
        $letta = Get-CCSession -Id $s.id
        $letta.punto_ripristino | Should -BeFalse
    }
    It 'un errore imprevisto nel punto di ripristino non ferma l applicazione' {
        Mock -ModuleName VMClearCheck New-CCRestorePoint { throw 'esploso' }
        Set-TestValore 5
        $s = Invoke-CCApply -Azioni @((New-TestAzione 'pr2' 1)) -PuntoRipristino
        $s.punto_ripristino | Should -BeFalse
        $s.punto_ripristino_motivo | Should -Match 'esploso'
        $s.voci[0].esito | Should -Be 'fatto'
    }
    It 'se riesce la sessione lo registra' {
        Mock -ModuleName VMClearCheck New-CCRestorePoint { [pscustomobject]@{ ok = $true; motivo = '' } }
        $s = Invoke-CCApply -Azioni @((New-TestAzione 'pr3' 1)) -PuntoRipristino
        $s.punto_ripristino | Should -BeTrue
    }
    It 'senza -PuntoRipristino non lo crea e lo dice' {
        Mock -ModuleName VMClearCheck New-CCRestorePoint { throw 'non dovrebbe essere chiamato' }
        $s = Invoke-CCApply -Azioni @((New-TestAzione 'pr4' 1))
        $s.punto_ripristino | Should -BeFalse
        $s.punto_ripristino_motivo | Should -Not -BeNullOrEmpty
    }
    It 'la misura prima passata finisce nella sessione' {
        $m = [pscustomobject]@{ data = '2026-12-04T10:00:00'; processi = 10 }
        $s = Invoke-CCApply -Azioni @((New-TestAzione 'pr5' 1)) -MisuraPrima $m
        (Get-CCSession -Id $s.id).misura_prima.processi | Should -Be 10
    }
}

Describe 'Id di sessione' {
    It 'Test-CCSessionId accetta solo il formato atteso' {
        Test-CCSessionId -Id '20261204-101500-ab12' | Should -BeTrue
        Test-CCSessionId -Id '20261204-101500-AB1z' | Should -BeTrue
        Test-CCSessionId -Id '..\..\x' | Should -BeFalse
        Test-CCSessionId -Id '20261204-101500-ab12\..' | Should -BeFalse
        Test-CCSessionId -Id '20261204-101500-ab123' | Should -BeFalse
        Test-CCSessionId -Id '' | Should -BeFalse
    }
    It 'Get-CCSession e Invoke-CCRestore rifiutano un id non valido' {
        { Get-CCSession -Id '..\..\Windows' } | Should -Throw '*non valido*'
        { Invoke-CCRestore -Sessione 'boh' } | Should -Throw '*non valido*'
    }
}

Describe 'Sessioni danneggiate' {
    It 'Get-CCSessions segnala i file illeggibili senza perdere gli altri' {
        $buona = Invoke-CCApply -Azioni @((New-TestAzione 'sd1' 1 'test-fisso'))
        $rotta = Join-Path (Get-CCDataDir -Sub 'sessioni') '20261204-080000-bb22'
        $null = New-Item -ItemType Directory -Path $rotta -Force
        [System.IO.File]::WriteAllText((Join-Path $rotta 'sessione.json'), '{ rotto')
        $avvisi = New-Object System.Collections.ArrayList
        $elenco = @(Get-CCSessions -Avvisi $avvisi)
        @($elenco | Where-Object { $_.id -eq $buona.id }).Count | Should -Be 1
        $avvisi.Count | Should -Be 1
        [string]$avvisi[0] | Should -Match '20261204-080000-bb22'
        Remove-Item -LiteralPath $rotta -Recurse -Force
    }
}

Describe 'Azioni sull hive dell utente' {
    It 'Test-CCAzioneHkcu riconosce le azioni che toccano HKCU' {
        $reg = { param($k) [pscustomobject]@{ tipo = 'registro'; parametri = [pscustomobject]@{ chiave = $k } } }
        Test-CCAzioneHkcu -Azione (& $reg 'HKCU:\Software\X') | Should -BeTrue
        Test-CCAzioneHkcu -Azione (& $reg 'HKEY_CURRENT_USER\Software\X') | Should -BeTrue
        Test-CCAzioneHkcu -Azione (& $reg 'HKLM:\SOFTWARE\X') | Should -BeFalse
        Test-CCAzioneHkcu -Azione ([pscustomobject]@{ tipo = 'avvio-run'; parametri = [pscustomobject]@{ radice = 'HKCU' } }) | Should -BeTrue
        Test-CCAzioneHkcu -Azione ([pscustomobject]@{ tipo = 'avvio-run'; parametri = [pscustomobject]@{ radice = 'HKLM' } }) | Should -BeFalse
        Test-CCAzioneHkcu -Azione ([pscustomobject]@{ tipo = 'servizio'; parametri = [pscustomobject]@{ nome = 'Spooler' } }) | Should -BeFalse
    }
    It 'avvisa se l utente interattivo e'' diverso da chi esegue' {
        Mock -ModuleName VMClearCheck Get-CCUtenteInterattivo { 'PC-ALTRO\maria' }
        Get-CCAvvisoUtente | Should -Match 'maria'
    }
    It 'non avvisa se e'' lo stesso utente o se non si riesce a saperlo' {
        Mock -ModuleName VMClearCheck Get-CCUtenteInterattivo { [System.Security.Principal.WindowsIdentity]::GetCurrent().Name }
        Get-CCAvvisoUtente | Should -BeNullOrEmpty
        Mock -ModuleName VMClearCheck Get-CCUtenteInterattivo { $null }
        Get-CCAvvisoUtente | Should -BeNullOrEmpty
    }
}
