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
        $s.id | Should -Match '^\d{8}-\d{6}[a-z0-9]{4}$'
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
