BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:VecchioData = $env:VMCC_DATA
    . (Join-Path $PSScriptRoot 'Supporto.ps1')
    $script:BaseFidata = New-TestBaseFidata
    $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-apply-'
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

    # Il ripristino accetta solo le chiavi di registro del catalogo: qui si aggiunge quella di prova.
    Mock -ModuleName VMClearCheck Get-CCRegistroAmmesso {
        foreach ($n in 'Prova', 'Uno', 'Due') { [pscustomobject]@{ chiave = 'HKCU:\Software\VMClearCheckTest'; nome = $n; valore = 1; tipo = 'DWord' } }
    }

    # Esecutori finti, registrati solo per questo file.
    Register-CCExecutor -Tipo 'test-lancia' -Reversibile $true `
        -GetState { param($Azione) $null } `
        -Apply { param($Azione) throw 'errore di prova' } `
        -Restore { param($Azione, $Stato) }
    # Cambia il valore e poi fallisce: un'azione rimasta a meta'.
    Register-CCExecutor -Tipo 'test-meta' -Reversibile $true `
        -GetState { param($Azione) $p = Get-ItemProperty -LiteralPath 'HKCU:\Software\VMClearCheckTest' -ErrorAction SilentlyContinue; if ($p) { $p.Meta } else { $null } } `
        -Apply { param($Azione) $null = Set-ItemProperty -LiteralPath 'HKCU:\Software\VMClearCheckTest' -Name 'Meta' -Value 99 -Type DWord; throw 'fallita a meta' } `
        -Restore { param($Azione, $Stato) $null = Set-ItemProperty -LiteralPath 'HKCU:\Software\VMClearCheckTest' -Name 'Meta' -Value $Stato -Type DWord }
    $script:Fisso = 0
    Register-CCExecutor -Tipo 'test-fisso' -Reversibile $false `
        -GetState { param($Azione) 1 } `
        -Apply { param($Azione) } `
        -Restore { param($Azione, $Stato) throw 'non dovrebbe essere chiamato' }
}

AfterAll {
    if (Test-Path -LiteralPath 'HKCU:\Software\VMCCTestPianta') { Remove-Item -LiteralPath 'HKCU:\Software\VMCCTestPianta' -Recurse -Force }
    Unregister-CCExecutor -Tipo 'test-lancia'
    Unregister-CCExecutor -Tipo 'test-meta'
    Unregister-CCExecutor -Tipo 'test-fisso'
    if (Test-Path -LiteralPath $script:Chiave) { Remove-Item -LiteralPath $script:Chiave -Recurse -Force }
    Remove-TestBaseFidata $script:BaseFidata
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

    It 'un azione fallita a meta viene ripristinata se lo stato di partenza c e' {
        Set-TestValore 5 'Meta'
        $s = Invoke-CCApply -Azioni @(New-TestAzione 'm1' 1 'test-meta')
        $s.voci[0].esito | Should -Be 'errore'
        Get-TestValore 'Meta' | Should -Be 99
        $r = @(Invoke-CCRestore -Sessione $s.id)
        $r[0].esito | Should -Be 'ripristinata'
        Get-TestValore 'Meta' | Should -Be 5
    }

    It 'un azione fallita senza stato di partenza resta non applicata' {
        $s = Invoke-CCApply -Azioni @(New-TestAzione 'm2' 1 'test-lancia')
        $s.voci[0].esito | Should -Be 'errore'
        $s.voci[0].stato_prima | Should -BeNullOrEmpty
        $r = @(Invoke-CCRestore -Sessione $s.id)
        $r[0].esito | Should -Be 'non-applicata'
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

Describe 'Punto di ripristino con limite di tempo' {
    BeforeAll {
        $script:PsExe = if ($PSVersionTable.PSEdition -eq 'Core') { (Get-Process -Id $PID).Path } else { 'powershell.exe' }
        $script:PsWin = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        if (-not (Test-Path -LiteralPath $script:PsWin)) { $script:PsWin = $script:PsExe }
    }
    It 'Invoke-CCProcessoConLimite chiude un processo che non finisce' {
        $inizio = Get-Date
        $r = $null
        $t = Measure-Command {
            $r = InModuleScope VMClearCheck -Parameters @{ Exe = $script:PsWin } {
                param($Exe)
                Invoke-CCProcessoConLimite -File $Exe -Argomenti '-NoProfile -Command Start-Sleep -Seconds 60' -Millisecondi 1000
            }
        }
        $r.scaduto | Should -BeTrue
        @($r.righe).Count | Should -Be 0
        $t.TotalSeconds | Should -BeLessThan 15
        Start-Sleep -Milliseconds 500
        $rimasti = @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe' OR Name = 'pwsh.exe'" -ErrorAction SilentlyContinue |
            Where-Object { $_.CommandLine -like '*Start-Sleep -Seconds 60*' -and $_.CreationDate -gt $inizio })
        $rimasti.Count | Should -Be 0
    }
    It 'Invoke-CCProcessoConLimite restituisce le righe' {
        $r = InModuleScope VMClearCheck -Parameters @{ Exe = $script:PsWin } {
            param($Exe)
            Invoke-CCProcessoConLimite -File $Exe -Argomenti '-NoProfile -Command "''OK''"' -Millisecondi 60000
        }
        $r.scaduto | Should -BeFalse
        $r.righe | Should -Contain 'OK'
    }
    It 'Invoke-CCProcessoConLimite non si blocca con tanta uscita' {
        $r = InModuleScope VMClearCheck -Parameters @{ Exe = $script:PsWin } {
            param($Exe)
            Invoke-CCProcessoConLimite -File $Exe -Argomenti '-NoProfile -Command "''x'' * 2MB; ''FINE''"' -Millisecondi 60000
        }
        $r.scaduto | Should -BeFalse
        @($r.righe)[-1] | Should -Be 'FINE'
    }
    It 'New-CCRestorePoint oltre il limite' {
        Mock -ModuleName VMClearCheck Test-CCAdmin { $true }
        Mock -ModuleName VMClearCheck Invoke-CCProcessoConLimite { [pscustomobject]@{ scaduto = $true; righe = @() } }
        $r = InModuleScope VMClearCheck { New-CCRestorePoint }
        $r.ok | Should -BeFalse
        $r.motivo | Should -Be 'Windows non ha creato il punto di ripristino entro 3 minuti'
    }
    It 'New-CCRestorePoint usa 3 minuti' {
        Mock -ModuleName VMClearCheck Test-CCAdmin { $true }
        Mock -ModuleName VMClearCheck Invoke-CCProcessoConLimite { [pscustomobject]@{ scaduto = $false; righe = @('OK') } }
        $null = InModuleScope VMClearCheck { New-CCRestorePoint }
        Should -Invoke Invoke-CCProcessoConLimite -ModuleName VMClearCheck -Times 1 -Exactly -ParameterFilter { $Millisecondi -eq 180000 }
    }
    It 'New-CCRestorePoint OK e ERR come prima' {
        Mock -ModuleName VMClearCheck Test-CCAdmin { $true }
        Mock -ModuleName VMClearCheck Invoke-CCProcessoConLimite { [pscustomobject]@{ scaduto = $false; righe = @('OK') } }
        (InModuleScope VMClearCheck { New-CCRestorePoint }).ok | Should -BeTrue
        Mock -ModuleName VMClearCheck Invoke-CCProcessoConLimite { [pscustomobject]@{ scaduto = $false; righe = @('ERR:limite') } }
        $r = InModuleScope VMClearCheck { New-CCRestorePoint }
        $r.ok | Should -BeFalse
        $r.motivo | Should -Be 'limite'
    }
    It 'New-CCRestorePoint ignora le righe CLIXML dopo il risultato' {
        Mock -ModuleName VMClearCheck Test-CCAdmin { $true }
        Mock -ModuleName VMClearCheck Invoke-CCProcessoConLimite { [pscustomobject]@{ scaduto = $false; righe = @('OK', '<Objs Version="1.1.0.1">') } }
        (InModuleScope VMClearCheck { New-CCRestorePoint }).ok | Should -BeTrue
        Mock -ModuleName VMClearCheck Invoke-CCProcessoConLimite { [pscustomobject]@{ scaduto = $false; righe = @('ERR:accesso negato', '#< CLIXML') } }
        $r = InModuleScope VMClearCheck { New-CCRestorePoint }
        $r.ok | Should -BeFalse
        $r.motivo | Should -Be 'servono i diritti di amministratore'
    }
    It 'applica prosegue dopo il limite del punto di ripristino' {
        if (Test-Path -LiteralPath $script:Chiave) { Remove-Item -LiteralPath $script:Chiave -Recurse -Force }
        Mock -ModuleName VMClearCheck New-CCRestorePoint { [pscustomobject]@{ ok = $false; motivo = 'Windows non ha creato il punto di ripristino entro 3 minuti' } }
        $s = Invoke-CCApply -Azioni @((New-TestAzione 'pr6' 1)) -PuntoRipristino
        $s.punto_ripristino_motivo | Should -Be 'Windows non ha creato il punto di ripristino entro 3 minuti'
        $s.voci[0].esito | Should -Be 'fatto'
    }
}

Describe 'Avanzamento e Ferma' {
    BeforeAll {
        # Esecutore spia: lo stato condiviso viaggia nei parametri dell'azione (elenchi), cosi' non dipende dagli scope.
        Register-CCExecutor -Tipo 'test-spia' -Reversibile $true `
            -GetState { param($Azione) $null = $Azione.parametri.stati.Add(1); $null } `
            -Apply {
                param($Azione)
                $p = $Azione.parametri
                if ($p.lavoro) {
                    $f = Get-CCFileLavoro -Id $p.lavoro -Tipo 'avanzamento'
                    if (Test-Path -LiteralPath $f) { $null = $p.visti.Add(([System.IO.File]::ReadAllText($f) | ConvertFrom-Json)) }
                    else { $null = $p.visti.Add('nessun file') }
                    $c = Get-CCFileLavoro -Id $p.lavoro -Tipo 'continua'
                    if ($p.spazzatura) { [System.IO.File]::WriteAllText($c, 'ferma subito, stop, 0') }
                    if ($p.ferma) { Remove-Item -LiteralPath $c -Force }
                }
                if ($p.lancia) { throw 'spia lancia' }
            } `
            -Restore { param($Azione, $Stato) }

        function New-TestSpia {
            param([string]$Id, [string]$Lavoro = '', $Visti, $Stati, [switch]$Ferma, [switch]$Lancia, [switch]$Spazzatura)
            [pscustomobject]@{
                id = $Id; titolo = ('Azione ' + $Id); tipo = 'test-spia'; riavvio = $false
                parametri = [pscustomobject]@{
                    lavoro = $Lavoro; visti = $Visti; stati = $Stati
                    ferma = [bool]$Ferma; lancia = [bool]$Lancia; spazzatura = [bool]$Spazzatura
                }
            }
        }
        function Get-TestFileUscite {
            @(Get-ChildItem -LiteralPath (Get-CCCartellaUscite) -File -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
        }
    }
    AfterAll { Unregister-CCExecutor -Tipo 'test-spia' }

    It 'con -Lavoro scrive l''avanzamento prima di ogni modifica' {
        $id = [guid]::NewGuid().ToString()
        $visti = New-Object System.Collections.ArrayList
        $stati = New-Object System.Collections.ArrayList
        $s = Invoke-CCApply -Azioni @((New-TestSpia 'a' $id $visti $stati), (New-TestSpia 'b' $id $visti $stati)) -Lavoro $id
        @($s.voci | ForEach-Object { $_.esito }) | Should -Be @('fatto', 'fatto')
        $visti.Count | Should -Be 2
        foreach ($i in 0, 1) {
            $visti[$i].fase | Should -Be 'modifica'
            $visti[$i].indice | Should -Be ($i + 1)
            $visti[$i].totale | Should -Be 2
            $visti[$i].tipo | Should -Be 'test-spia'
            @($visti[$i].PSObject.Properties.Name) | Sort-Object | Should -Be @('fase', 'indice', 'tipo', 'titolo', 'totale')
        }
        $visti[0].titolo | Should -Be 'Azione a'
        $visti[1].titolo | Should -Be 'Azione b'
    }

    It 'con -Lavoro la prima fase e'' il punto di ripristino' {
        $id = [guid]::NewGuid().ToString()
        $env:VMCC_TEST_LAVORO = $id
        try {
            # Il mock restituisce nel motivo quello che ha letto nel file di avanzamento.
            Mock -ModuleName VMClearCheck New-CCRestorePoint {
                $f = Get-CCFileLavoro -Id $env:VMCC_TEST_LAVORO -Tipo 'avanzamento'
                [pscustomobject]@{ ok = $false; motivo = [System.IO.File]::ReadAllText($f) }
            }
            $visti = New-Object System.Collections.ArrayList
            $stati = New-Object System.Collections.ArrayList
            $s = Invoke-CCApply -Azioni @((New-TestSpia 'a' $id $visti $stati), (New-TestSpia 'b' $id $visti $stati)) -Lavoro $id -PuntoRipristino
        }
        finally { Remove-Item Env:\VMCC_TEST_LAVORO -ErrorAction SilentlyContinue }
        $letto = $s.punto_ripristino_motivo | ConvertFrom-Json
        $letto.fase | Should -Be 'ripristino'
        $letto.indice | Should -Be 0
        $letto.totale | Should -Be 2
        $letto.titolo | Should -Be ''
        $letto.tipo | Should -Be ''
        $visti[0].fase | Should -Be 'modifica'
    }

    It 'alla fine i file del lavoro non ci sono piu''' {
        $id = [guid]::NewGuid().ToString()
        $visti = New-Object System.Collections.ArrayList
        $stati = New-Object System.Collections.ArrayList
        $null = Invoke-CCApply -Azioni @((New-TestSpia 'a' $id $visti $stati)) -Lavoro $id
        Test-CCEsisteVoce -Path (Get-CCFileLavoro -Id $id -Tipo 'avanzamento') | Should -BeFalse
        Test-CCEsisteVoce -Path (Get-CCFileLavoro -Id $id -Tipo 'continua') | Should -BeFalse
        $id2 = [guid]::NewGuid().ToString()
        $s = Invoke-CCApply -Azioni @((New-TestSpia 'a' $id2 $visti $stati -Lancia)) -Lavoro $id2
        $s.voci[0].esito | Should -Be 'errore'
        Test-CCEsisteVoce -Path (Get-CCFileLavoro -Id $id2 -Tipo 'avanzamento') | Should -BeFalse
        Test-CCEsisteVoce -Path (Get-CCFileLavoro -Id $id2 -Tipo 'continua') | Should -BeFalse
        @(Get-TestFileUscite | Where-Object { $_ -like "$id*" -or $_ -like "$id2*" }).Count | Should -Be 0
    }

    It 'Ferma: senza il file continua le modifiche dopo sono saltate' {
        $id = [guid]::NewGuid().ToString()
        $visti = New-Object System.Collections.ArrayList
        $stati = New-Object System.Collections.ArrayList
        $s = Invoke-CCApply -Azioni @(
            (New-TestSpia 'a' $id $visti $stati -Ferma), (New-TestSpia 'b' $id $visti $stati), (New-TestSpia 'c' $id $visti $stati)
        ) -Lavoro $id
        @($s.voci | ForEach-Object { $_.esito }) | Should -Be @('fatto', 'saltato', 'saltato')
        $s.voci[1].errore | Should -Be 'Fermato da te'
        $s.voci[2].errore | Should -Be 'Fermato da te'
        $s.voci[1].codice | Should -Be 'fermato_da_te'
        $s.voci[2].codice | Should -Be 'fermato_da_te'
        $s.voci[0].PSObject.Properties.Name | Should -Not -Contain 'codice'
        $s.voci[1].stato_prima | Should -BeNullOrEmpty
        $stati.Count | Should -Be 1
        $visti.Count | Should -Be 1
        $letta = Get-CCSession -Id $s.id
        @($letta.voci | ForEach-Object { $_.esito }) | Should -Be @('fatto', 'saltato', 'saltato')
        $letta.voci[0].errore | Should -BeNullOrEmpty
        $letta.voci[1].errore | Should -Be 'Fermato da te'
        $letta.voci[2].errore | Should -Be 'Fermato da te'
        $letta.voci[1].codice | Should -Be 'fermato_da_te'
        $letta.voci[2].codice | Should -Be 'fermato_da_te'
        $letta.voci[2].stato_prima | Should -BeNullOrEmpty
    }

    It 'il file continua concede agli Utenti solo l''eliminazione' {
        $id = [guid]::NewGuid().ToString()
        try {
            New-CCConsensoLavoro -Id $id | Should -BeTrue
            $f = Get-CCFileLavoro -Id $id -Tipo 'continua'
            (Get-Item -LiteralPath $f -Force).Length | Should -Be 0
            $regole = @((Get-Acl -LiteralPath $f).Access | Where-Object {
                    $_.AccessControlType -eq 'Allow' -and
                    $_.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]).Value -eq 'S-1-5-32-545'
                })
            $regole.Count | Should -BeGreaterThan 0
            $diritti = 0
            foreach ($regola in $regole) { $diritti = $diritti -bor [long]$regola.FileSystemRights }
            $fsr = [System.Security.AccessControl.FileSystemRights]
            ($diritti -band [long]$fsr::Delete) | Should -Not -Be 0
            foreach ($vietato in 'WriteData', 'AppendData', 'ChangePermissions', 'TakeOwnership') {
                ($diritti -band [long]($fsr::$vietato)) | Should -Be 0 -Because $vietato
            }
            @($regole | Where-Object { -not $_.IsInherited }).Count | Should -Be 1
        }
        finally { Remove-CCFileLavoro -Id $id }
        Test-CCEsisteVoce -Path (Get-CCFileLavoro -Id $id -Tipo 'continua') | Should -BeFalse
    }

    It 'la protezione della cartella dati lascia la regola Delete del file continua' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $id = [guid]::NewGuid().ToString()
        try {
            New-CCConsensoLavoro -Id $id | Should -BeTrue
            $f = Get-CCFileLavoro -Id $id -Tipo 'continua'
            # Ogni esecuzione elevata del motore ripassa la cartella dati (Get-CCDataDir -> Protect-CCDataRoot).
            Protect-CCDataRoot -Path $env:VMCC_DATA
            Test-CCEsisteVoce -Path $f | Should -BeTrue
            $proprie = @((Get-Acl -LiteralPath $f).GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier]))
            $proprie.Count | Should -Be 1
            $proprie[0].IdentityReference.Value | Should -Be 'S-1-5-32-545'
            ([long]$proprie[0].FileSystemRights -band [long][System.Security.AccessControl.FileSystemRights]::Delete) | Should -Not -Be 0
        }
        finally { Remove-CCFileLavoro -Id $id }
    }

    It 'la protezione della cartella dati toglie le altre regole proprie, anche da un file continua' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $utenti = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-545')
        $id = [guid]::NewGuid().ToString()
        $altro = Join-Path (Get-CCCartellaUscite) ([guid]::NewGuid().ToString() + '.json')
        try {
            # Un file continua con una regola in piu' (Utenti: scrittura).
            New-CCConsensoLavoro -Id $id | Should -BeTrue
            $f = Get-CCFileLavoro -Id $id -Tipo 'continua'
            $acl = Get-Acl -LiteralPath $f
            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($utenti, 'Write', 'Allow')))
            Set-Acl -LiteralPath $f -AclObject $acl
            # Un file con un altro nome e la stessa regola Delete del file continua.
            [System.IO.File]::WriteAllText($altro, '{}')
            $acl = Get-Acl -LiteralPath $altro
            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($utenti, 'Delete', 'Allow')))
            Set-Acl -LiteralPath $altro -AclObject $acl
            Protect-CCDataRoot -Path $env:VMCC_DATA
            foreach ($x in $f, $altro) {
                @((Get-Acl -LiteralPath $x).GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier])).Count | Should -Be 0 -Because $x
            }
        }
        finally {
            Remove-CCFileLavoro -Id $id
            Remove-Item -LiteralPath $altro -Force -ErrorAction SilentlyContinue
        }
    }

    It 'il contenuto del file continua non conta' {
        $id = [guid]::NewGuid().ToString()
        $visti = New-Object System.Collections.ArrayList
        $stati = New-Object System.Collections.ArrayList
        $s = Invoke-CCApply -Azioni @((New-TestSpia 'a' $id $visti $stati -Spazzatura), (New-TestSpia 'b' $id $visti $stati)) -Lavoro $id
        @($s.voci | ForEach-Object { $_.esito }) | Should -Be @('fatto', 'fatto')
        $stati.Count | Should -Be 2
    }

    It 'senza -Lavoro nessun file nuovo in uscite' {
        # La cartella deve esserci, altrimenti il confronto tra due elenchi vuoti non dice nulla.
        Test-Path -LiteralPath (Get-CCCartellaUscite) -PathType Container | Should -BeTrue
        $prima = @(Get-TestFileUscite)
        $visti = New-Object System.Collections.ArrayList
        $stati = New-Object System.Collections.ArrayList
        Mock -ModuleName VMClearCheck New-CCRestorePoint { [pscustomobject]@{ ok = $true; motivo = '' } }
        $s = Invoke-CCApply -Azioni @((New-TestSpia 'a' '' $visti $stati), (New-TestSpia 'b' '' $visti $stati)) -PuntoRipristino
        @($s.voci | ForEach-Object { $_.esito }) | Should -Be @('fatto', 'fatto')
        (@(Get-TestFileUscite) -join '|') | Should -Be (@($prima) -join '|')
    }

    It '-Lavoro non valido lancia' {
        $prima = @(Get-CCSessions).Count
        $visti = New-Object System.Collections.ArrayList
        $stati = New-Object System.Collections.ArrayList
        { Invoke-CCApply -Azioni @((New-TestSpia 'a' '' $visti $stati)) -Lavoro '..\x' } | Should -Throw 'Parametro -Out non valido.'
        @(Get-CCSessions).Count | Should -Be $prima
        $stati.Count | Should -Be 0
        { Get-CCFileLavoro -Id '..\x' -Tipo 'continua' } | Should -Throw 'Parametro -Out non valido.'
    }

    It 'Ferma prima del punto di ripristino' {
        $id = [guid]::NewGuid().ToString()
        $env:VMCC_TEST_LAVORO = $id
        try {
            Mock -ModuleName VMClearCheck New-CCRestorePoint {
                Remove-Item -LiteralPath (Get-CCFileLavoro -Id $env:VMCC_TEST_LAVORO -Tipo 'continua') -Force
                [pscustomobject]@{ ok = $true; motivo = '' }
            }
            $visti = New-Object System.Collections.ArrayList
            $stati = New-Object System.Collections.ArrayList
            $s = Invoke-CCApply -Azioni @((New-TestSpia 'a' $id $visti $stati), (New-TestSpia 'b' $id $visti $stati)) -Lavoro $id -PuntoRipristino
        }
        finally { Remove-Item Env:\VMCC_TEST_LAVORO -ErrorAction SilentlyContinue }
        $s.punto_ripristino | Should -BeTrue
        @($s.voci | ForEach-Object { $_.esito }) | Should -Be @('saltato', 'saltato')
        @($s.voci | ForEach-Object { $_.errore }) | Should -Be @('Fermato da te', 'Fermato da te')
        $stati.Count | Should -Be 0
        $visti.Count | Should -Be 0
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
        Test-CCAzioneHkcu -Azione ([pscustomobject]@{ tipo = 'appx'; parametri = [pscustomobject]@{ pacchetto = 'X.Y' } }) | Should -BeTrue
        Test-CCAzioneHkcu -Azione ([pscustomobject]@{ tipo = 'pulizia'; parametri = [pscustomobject]@{ bersaglio = 'temp-utente' } }) | Should -BeTrue
        Test-CCAzioneHkcu -Azione ([pscustomobject]@{ tipo = 'pulizia'; parametri = [pscustomobject]@{ bersaglio = 'cestino' } }) | Should -BeTrue
        Test-CCAzioneHkcu -Azione ([pscustomobject]@{ tipo = 'pulizia'; parametri = [pscustomobject]@{ bersaglio = 'temp-sistema' } }) | Should -BeFalse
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

Describe 'Ripristino da una sessione manomessa' {
    BeforeAll {
        function Save-TestSessionePiantata {
            param([string]$Id, [string]$IdAzione, [string]$Tipo, $Parametri, $StatoPrima)
            $voce = [pscustomobject][ordered]@{
                id_azione = $IdAzione; titolo = 'piantata'; tipo = $Tipo; reversibile = $true
                azione = [pscustomobject]@{ id = $IdAzione; tipo = $Tipo; parametri = $Parametri }
                stato_prima = $StatoPrima; esito = 'fatto'; errore = $null; ripristinata = $false; riavvio = $false; dettaglio = $null
            }
            Save-CCSession -Sessione ([pscustomobject][ordered]@{ id = $Id; creata = '2026-12-04T09:00:00.000'; descrizione = 'piantata'; voci = @($voce) })
        }
    }

    It 'un servizio protetto viene rifiutato' {
        Mock -ModuleName VMClearCheck Set-CCServizioAvvio { }
        # Lo stato piantato coincide con quello attuale: anche se il controllo mancasse, non cambierebbe nulla.
        $attuale = Get-CCServizioStato -Nome 'Schedule'
        Save-TestSessionePiantata -Id '20261204-090000-aa01' -IdAzione 'avvio-servizio-terzi-schedule' -Tipo 'servizio' `
            -Parametri ([pscustomobject]@{ nome = 'Schedule'; avvio = 'Manual' }) -StatoPrima $attuale
        $r = @(Invoke-CCRestore -Sessione '20261204-090000-aa01')
        $r[0].esito | Should -Be 'errore'
        $r[0].errore | Should -Match 'protett'
        Should -Invoke Set-CCServizioAvvio -ModuleName VMClearCheck -Times 0 -Exactly
    }

    It 'il ripristino del file hosts verso un altro percorso viene rifiutato' {
        $altro = Join-Path $TestDrive 'non-hosts.txt'
        $base64 = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes('piantato'))
        Save-TestSessionePiantata -Id '20261204-090000-aa02' -IdAzione 'rete-hosts-pulisci' -Tipo 'rete' `
            -Parametri ([pscustomobject]@{ operazione = 'hosts-pulisci'; percorso = $altro; righe = @() }) `
            -StatoPrima ([pscustomobject]@{ operazione = 'hosts-pulisci'; percorso = $altro; esiste = $true; base64 = $base64 })
        $r = @(Invoke-CCRestore -Sessione '20261204-090000-aa02')
        $r[0].esito | Should -Be 'errore'
        $r[0].errore | Should -Match 'hosts'
        Test-Path -LiteralPath $altro | Should -BeFalse
    }

    It 'una chiave di registro fuori catalogo viene rifiutata' {
        Save-TestSessionePiantata -Id '20261204-090000-aa03' -IdAzione 'impostazione-piantata' -Tipo 'registro' `
            -Parametri ([pscustomobject]@{ chiave = 'HKCU:\Software\VMCCTestPianta'; nome = 'Valore'; valore = 1; tipo = 'DWord' }) -StatoPrima 7
        $r = @(Invoke-CCRestore -Sessione '20261204-090000-aa03')
        $r[0].esito | Should -Be 'errore'
        Test-Path -LiteralPath 'HKCU:\Software\VMCCTestPianta' | Should -BeFalse
    }

    It 'un azione del catalogo usa i parametri del catalogo, non quelli della sessione' {
        $cat = @(Get-CCCatalog | Where-Object { $_.id -eq 'servizio-fax' })[0]
        $cat | Should -Not -BeNullOrEmpty
        Mock -ModuleName VMClearCheck Set-CCServizioAvvio { }
        Save-TestSessionePiantata -Id '20261204-090000-aa04' -IdAzione 'servizio-fax' -Tipo 'servizio' `
            -Parametri ([pscustomobject]@{ nome = 'WinDefend'; avvio = 'Manual' }) -StatoPrima ([pscustomobject]@{ avvio = 'Manual'; ritardato = $false })
        $r = @(Invoke-CCRestore -Sessione '20261204-090000-aa04')
        $r[0].esito | Should -Be 'ripristinata'
        Should -Invoke Set-CCServizioAvvio -ModuleName VMClearCheck -Times 1 -Exactly -ParameterFilter { $Nome -eq 'Fax' }
        Should -Invoke Set-CCServizioAvvio -ModuleName VMClearCheck -Times 0 -Exactly -ParameterFilter { $Nome -eq 'WinDefend' }
    }

    It 'una voce segnata annullabile ma con esecutore non reversibile non si ripristina' {
        Save-TestSessionePiantata -Id '20261204-090000-aa05' -IdAzione 'x-fisso' -Tipo 'test-fisso' -Parametri ([pscustomobject]@{}) -StatoPrima 1
        $r = @(Invoke-CCRestore -Sessione '20261204-090000-aa05')
        $r[0].esito | Should -Be 'non-annullabile'
    }
}

Describe 'Cartella dati protetta' {
    BeforeAll {
        function Set-TestProprietario {
            param([string]$Percorso, [string]$Sid)
            $acl = Get-Acl -LiteralPath $Percorso
            $acl.SetOwner((New-Object System.Security.Principal.SecurityIdentifier($Sid)))
            Set-Acl -LiteralPath $Percorso -AclObject $acl
        }
        function Get-TestProprietario {
            param([string]$Percorso)
            (Get-Acl -LiteralPath $Percorso).GetOwner([System.Security.Principal.SecurityIdentifier]).Value
        }
        function Clear-TestCacheRadici {
            Clear-CCRadiciBloccate
        }
        $script:VecchioProgramFiles = $env:ProgramFiles
    }
    AfterAll {
        $env:ProgramFiles = $script:VecchioProgramFiles
        Clear-TestCacheRadici
    }

    It 'VMCC_DATA sulla radice di un disco: rifiutata, nessun permesso cambiato, applica si ferma' {
        $finta = Join-Path $TestDrive ('disco-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path (Join-Path $finta 'Progetti') -Force
        [System.IO.File]::WriteAllText((Join-Path $finta 'Progetti\dato.txt'), 'x')
        $prima = Get-TestProprietario (Join-Path $finta 'Progetti\dato.txt')
        $regolePrima = @((Get-Acl -LiteralPath (Join-Path $finta 'Progetti')).Access).Count
        $lettera = $null
        foreach ($l in 'Z', 'Y', 'X', 'W', 'V', 'U', 'T', 'S', 'R', 'Q') { if (-not (Test-Path -LiteralPath ($l + ':\'))) { $lettera = $l; break } }
        if (-not $lettera) { Set-ItResult -Skipped -Because 'nessuna lettera di unita'' libera'; return }
        $vecchio = $env:VMCC_DATA
        $null = & subst.exe ($lettera + ':') $finta
        try {
            Mock -ModuleName VMClearCheck Test-CCAdmin { $true }
            Clear-TestCacheRadici
            $env:VMCC_DATA = $lettera + ':\'
            $null = Get-CCDataDir -WarningAction SilentlyContinue
            { Assert-CCDataDirProtetta } | Should -Throw '*non ammessa*'
        }
        finally {
            $env:VMCC_DATA = $vecchio
            $null = & subst.exe ($lettera + ':') /D
            Clear-TestCacheRadici
        }
        Get-TestProprietario (Join-Path $finta 'Progetti\dato.txt') | Should -Be $prima
        @((Get-Acl -LiteralPath (Join-Path $finta 'Progetti')).Access).Count | Should -Be $regolePrima
    }

    It 'VMCC_DATA dentro Programmi: rifiutata e nessun permesso cambiato' {
        $pf = Join-Path $TestDrive ('PF-' + [guid]::NewGuid().ToString('N'))
        $app = Join-Path $pf 'Contoso'
        $null = New-Item -ItemType Directory -Path (Join-Path $app 'sessioni') -Force
        [System.IO.File]::WriteAllText((Join-Path $app 'sessioni\licenza.txt'), 'x')
        $prima = Get-TestProprietario (Join-Path $app 'sessioni\licenza.txt')
        $vecchio = $env:VMCC_DATA
        try {
            Mock -ModuleName VMClearCheck Test-CCAdmin { $true }
            $env:ProgramFiles = $pf
            $env:VMCC_DATA = $app
            $null = Get-CCDataDir -WarningAction SilentlyContinue
            { Assert-CCDataDirProtetta } | Should -Throw '*non ammessa*'
            { Protect-CCDataRoot -Path $app } | Should -Throw '*cartella di sistema*'
        }
        finally {
            $env:VMCC_DATA = $vecchio
            $env:ProgramFiles = $script:VecchioProgramFiles
        }
        Get-TestProprietario (Join-Path $app 'sessioni\licenza.txt') | Should -Be $prima
        Get-CCMotivoPercorsoVietato -Percorso $app | Should -BeNullOrEmpty
    }

    It 'cartella dati con un elemento estraneo o di un altro proprietario: non si tocca' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $radice = New-TestPercorsoDati 'estranea-'
        $null = New-Item -ItemType Directory -Path (Join-Path $radice 'sessioni'), (Join-Path $radice 'Fatture') -Force
        [System.IO.File]::WriteAllText((Join-Path $radice 'Fatture\f1.txt'), 'x')
        Set-TestProprietario -Percorso $radice -Sid 'S-1-5-32-544'
        $prima = Get-TestProprietario (Join-Path $radice 'Fatture\f1.txt')
        $vecchio = $env:VMCC_DATA
        try {
            Mock -ModuleName VMClearCheck Test-CCAdmin { $true }
            $env:VMCC_DATA = $radice
            $null = Get-CCDataDir -WarningAction SilentlyContinue
            { Assert-CCDataDirProtetta } | Should -Throw '*non sono del programma*'
        }
        finally { $env:VMCC_DATA = $vecchio }
        Get-TestProprietario (Join-Path $radice 'Fatture\f1.txt') | Should -Be $prima
        # Solo sottocartelle note ma proprietario non amministratore: rifiutata lo stesso.
        $altra = New-TestPercorsoDati 'altrui-'
        $null = New-Item -ItemType Directory -Path (Join-Path $altra 'misure') -Force
        $f = Join-Path $altra 'misure\m.json'
        [System.IO.File]::WriteAllText($f, '{}')
        $io = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        Set-TestProprietario -Percorso $f -Sid $io
        Set-TestProprietario -Percorso $altra -Sid $io
        { Protect-CCDataRoot -Path $altra } | Should -Throw '*non e'' degli Amministratori*'
        Get-TestProprietario $f | Should -Be $io
    }

    It 'cartella predefinita di un utente normale: messa da parte senza leggerla, nuova cartella gia protetta' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $padre = Join-Path $TestDrive ('pd-' + [guid]::NewGuid().ToString('N'))
        $pred = Join-Path $padre 'VM ClearCheck'
        $piantata = Join-Path $pred 'sessioni\20261204-090000-qq01'
        $null = New-Item -ItemType Directory -Path $piantata -Force
        $sessione = [pscustomobject]@{ id = '20261204-090000-qq01'; creata = '2026-12-04T09:00:00.000'; voci = @() }
        [System.IO.File]::WriteAllText((Join-Path $piantata 'sessione.json'), (ConvertTo-Json -InputObject $sessione -Depth 5))
        $io = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        Set-TestProprietario -Percorso $pred -Sid $io
        $vecchio = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = $null
            & (Get-Module VMClearCheck) { param($x) $script:CCDataDirPredefinitaTest = $x } $pred
            Clear-TestCacheRadici
            Clear-CCAvvisiRaccolti
            $d = Get-CCDataDir
            $d | Should -Be $pred
            { Assert-CCDataDirProtetta } | Should -Not -Throw
            $messe = @(Get-ChildItem -LiteralPath $padre -Directory -Force | Where-Object { $_.Name -like 'VM ClearCheck.non-attendibile-*' })
            $messe.Count | Should -Be 1
            Test-Path -LiteralPath (Join-Path $messe[0].FullName 'sessioni\20261204-090000-qq01\sessione.json') | Should -BeTrue
            $acl = Get-Acl -LiteralPath $pred
            $acl.GetOwner([System.Security.Principal.SecurityIdentifier]).Value | Should -Be 'S-1-5-32-544'
            $acl.AreAccessRulesProtected | Should -BeTrue
            $regole = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))
            @($regole | ForEach-Object { $_.IdentityReference.Value } | Sort-Object) | Should -Be @('S-1-5-18', 'S-1-5-32-544', 'S-1-5-32-545')
            @($regole | Where-Object { $_.IdentityReference.Value -eq 'S-1-5-32-545' -and ($_.FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::Write) }).Count | Should -Be 0
            @(Get-CCSessions | Where-Object { $_.id -eq '20261204-090000-qq01' }).Count | Should -Be 0
            (@(Get-CCAvvisiRaccolti) -join ' ') | Should -Match 'non era attendibile'
            # Le sottocartelle nascono dentro la cartella protetta e ne ereditano la sicurezza.
            (Get-Acl -LiteralPath (Join-Path $pred 'sessioni')).GetOwner([System.Security.Principal.SecurityIdentifier]).Value | Should -BeIn @('S-1-5-32-544', 'S-1-5-18', $io)
            (Get-Acl -LiteralPath (Join-Path $pred 'sessioni')).AreAccessRulesProtected | Should -BeFalse
        }
        finally {
            $env:VMCC_DATA = $vecchio
            & (Get-Module VMClearCheck) { $script:CCDataDirPredefinitaTest = $null }
            Clear-TestCacheRadici
        }
    }

    It 'junction al posto della cartella predefinita: rinominata, la destinazione non cambia' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $padre = Join-Path $TestDrive ('pdj-' + [guid]::NewGuid().ToString('N'))
        $pred = Join-Path $padre 'VM ClearCheck'
        $fuori = Join-Path $TestDrive ('pdj-fuori-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $padre, (Join-Path $fuori 'misure') -Force
        [System.IO.File]::WriteAllText((Join-Path $fuori 'misure\importante.txt'), 'x')
        $sddlPrima = @($fuori, (Join-Path $fuori 'misure'), (Join-Path $fuori 'misure\importante.txt') | ForEach-Object { (Get-Acl -LiteralPath $_).Sddl })
        $null = New-Item -ItemType Junction -Path $pred -Target $fuori
        $vecchio = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = $null
            & (Get-Module VMClearCheck) { param($x) $script:CCDataDirPredefinitaTest = $x } $pred
            Clear-TestCacheRadici
            $null = Get-CCDataDir -WarningAction SilentlyContinue
            { Assert-CCDataDirProtetta } | Should -Not -Throw
            Test-CCReparsePoint -Path $pred | Should -BeFalse
            $messe = @(Get-ChildItem -LiteralPath $padre -Force | Where-Object { $_.Name -like 'VM ClearCheck.non-attendibile-*' })
            $messe.Count | Should -Be 1
            Test-CCReparsePoint -Path $messe[0].FullName | Should -BeTrue
            $sddlDopo = @($fuori, (Join-Path $fuori 'misure'), (Join-Path $fuori 'misure\importante.txt') | ForEach-Object { (Get-Acl -LiteralPath $_).Sddl })
            $sddlDopo | Should -Be $sddlPrima
            Test-Path -LiteralPath (Join-Path $fuori 'misure\importante.txt') | Should -BeTrue
            (Get-Acl -LiteralPath $pred).GetOwner([System.Security.Principal.SecurityIdentifier]).Value | Should -Be 'S-1-5-32-544'
        }
        finally {
            $env:VMCC_DATA = $vecchio
            & (Get-Module VMClearCheck) { $script:CCDataDirPredefinitaTest = $null }
            Clear-TestCacheRadici
            foreach ($l in @(Get-ChildItem -LiteralPath $padre -Force -ErrorAction SilentlyContinue | Where-Object { $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint })) { [System.IO.Directory]::Delete($l.FullName, $false) }
        }
    }

    It 'R4 (a): una cartella che ricompare al posto della predefinita rende fatale la creazione' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $padre = Join-Path $TestDrive ('pda-' + [guid]::NewGuid().ToString('N'))
        $pred = Join-Path $padre 'VM ClearCheck'
        $null = New-Item -ItemType Directory -Path $pred -Force
        $io = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        Set-TestProprietario -Percorso $pred -Sid $io
        # Chi ha creato la cartella la ricrea subito dopo che il motore l'ha messa da parte.
        Mock -ModuleName VMClearCheck Move-CCRadiceNonAttendibile {
            $dest = $Path + '.non-attendibile-prova'
            [System.IO.Directory]::Move($Path, $dest)
            $null = New-Item -ItemType Directory -Path $Path
            $dest
        }
        $vecchio = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = $null
            & (Get-Module VMClearCheck) { param($x) $script:CCDataDirPredefinitaTest = $x } $pred
            Clear-TestCacheRadici
            $d = Get-CCDataDir -Sub 'sessioni' -WarningAction SilentlyContinue
            { Assert-CCDataDirProtetta } | Should -Throw '*errore 183*'
            Test-Path -LiteralPath $d | Should -BeFalse
            # Anche la funzione di creazione, da sola: una cartella che esiste gia' non si riusa mai.
            { New-CCCartellaProtetta -Path $pred } | Should -Throw '*errore 183*'
        }
        finally {
            $env:VMCC_DATA = $vecchio
            & (Get-Module VMClearCheck) { $script:CCDataDirPredefinitaTest = $null }
            Clear-TestCacheRadici
        }
    }

    It 'R4 (b): finche il motore tiene la maniglia, la cartella dati non si puo rinominare' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $radice = New-TestPercorsoDati 'vmcc-pin-'
        $vecchio = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = $radice
            $null = Get-CCDataDir
            { Assert-CCDataDirProtetta } | Should -Not -Throw
            { [System.IO.Directory]::Move($radice, $radice + '-spostata') } | Should -Throw
            Test-Path -LiteralPath $radice | Should -BeTrue
            Clear-CCRadiciBloccate
            # Chiusa la maniglia, la stessa rinomina riesce: era la maniglia a impedirla.
            [System.IO.Directory]::Move($radice, $radice + '-spostata')
            Test-Path -LiteralPath ($radice + '-spostata') | Should -BeTrue
        }
        finally {
            $env:VMCC_DATA = $vecchio
            Clear-CCRadiciBloccate
        }
    }

    It 'R4 (c): una junction verso una cartella degli Amministratori viene rifiutata dal controllo sulla maniglia' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $vera = New-TestPercorsoDati 'vmcc-vera-'
        $null = New-Item -ItemType Directory -Path (Join-Path $vera 'sessioni') -Force
        Set-TestProprietario -Percorso $vera -Sid 'S-1-5-32-544'
        $sddlPrima = @($vera, (Join-Path $vera 'sessioni') | ForEach-Object { (Get-Acl -LiteralPath $_).Sddl })
        $link = New-TestPercorsoDati 'vmcc-finta-'
        $null = New-Item -ItemType Junction -Path $link -Target $vera
        $vecchio = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = $link
            $null = Get-CCDataDir -WarningAction SilentlyContinue
            { Assert-CCDataDirProtetta } | Should -Throw '*collegamento*'
            { $m = Open-CCCartellaControllata -Path $link; $m.Dispose() } | Should -Throw '*collegamento*'
            @($vera, (Join-Path $vera 'sessioni') | ForEach-Object { (Get-Acl -LiteralPath $_).Sddl }) | Should -Be $sddlPrima
        }
        finally {
            $env:VMCC_DATA = $vecchio
            Clear-CCRadiciBloccate
            if (Test-Path -LiteralPath $link) { [System.IO.Directory]::Delete($link, $false) }
        }
    }

    It 'R4 (d): una VMCC_DATA sotto una cartella di un utente normale viene rifiutata e non si crea' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $genitore = New-TestPercorsoDati 'vmcc-genitore-'
        $null = New-Item -ItemType Directory -Path $genitore -Force
        $radice = Join-Path $genitore 'dati'
        $vecchio = $env:VMCC_DATA
        $null = & icacls.exe $genitore /setowner '*S-1-5-32-545' /Q
        try {
            (Get-Acl -LiteralPath $genitore).GetOwner([System.Security.Principal.SecurityIdentifier]).Value | Should -Be 'S-1-5-32-545'
            $env:VMCC_DATA = $radice
            $null = Get-CCDataDir -WarningAction SilentlyContinue
            { Assert-CCDataDirProtetta } | Should -Throw '*non attendibile*'
            Test-Path -LiteralPath $radice | Should -BeFalse
        }
        finally {
            $env:VMCC_DATA = $vecchio
            Clear-CCRadiciBloccate
            $null = & icacls.exe $genitore /setowner '*S-1-5-32-544' /Q
        }
    }

    It 'R5 (a): una VMCC_DATA sotto una cartella che gli utenti autenticati possono modificare viene rifiutata' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $aperta = New-TestPercorsoDati 'vmcc-aperta-'
        $null = New-Item -ItemType Directory -Path $aperta -Force
        Set-TestProprietario -Percorso $aperta -Sid 'S-1-5-32-544'
        $acl = Get-Acl -LiteralPath $aperta
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule((New-Object System.Security.Principal.SecurityIdentifier('S-1-5-11')), 'Modify', 'ContainerInherit, ObjectInherit', 'None', 'Allow')))
        Set-Acl -LiteralPath $aperta -AclObject $acl
        $radice = Join-Path $aperta 'dati'
        $vecchio = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = $radice
            $null = Get-CCDataDir -WarningAction SilentlyContinue
            { Assert-CCDataDirProtetta } | Should -Throw '*S-1-5-11*'
            Test-Path -LiteralPath $radice | Should -BeFalse
        }
        finally {
            $env:VMCC_DATA = $vecchio
            Clear-CCRadiciBloccate
        }
        # Le regole "solo per gli elementi contenuti" non contano per la cartella stessa.
        $soloFigli = New-TestPercorsoDati 'vmcc-solofigli-'
        $null = New-Item -ItemType Directory -Path $soloFigli -Force
        Set-TestProprietario -Percorso $soloFigli -Sid 'S-1-5-32-544'
        $acl = Get-Acl -LiteralPath $soloFigli
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule((New-Object System.Security.Principal.SecurityIdentifier('S-1-5-11')), 'Modify', 'ContainerInherit, ObjectInherit', 'InheritOnly', 'Allow')))
        Set-Acl -LiteralPath $soloFigli -AclObject $acl
        { Assert-CCAntenatiAffidabili -Path (Join-Path $soloFigli 'dati') } | Should -Not -Throw
    }

    It 'R5 (c): la cartella predefinita non dipende da ProgramData nell ambiente' {
        $vecchioPd = $env:ProgramData
        $atteso = Join-Path ([System.Environment]::GetFolderPath('CommonApplicationData')) 'VM ClearCheck'
        try {
            & (Get-Module VMClearCheck) { $script:CCDataDirPredefinitaTest = $null }
            $env:ProgramData = Join-Path $TestDrive 'ProgramDataFinta'
            Get-CCDataDirPredefinita | Should -Be $atteso
            Get-CCDataDirPredefinita | Should -Not -BeLike ($env:ProgramData + '*')
        }
        finally { $env:ProgramData = $vecchioPd }
    }

    It 'R5 (d): una junction tra le cartelle sopra la VMCC_DATA viene rifiutata' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $vera = New-TestPercorsoDati 'vmcc-veraant-'
        $null = New-Item -ItemType Directory -Path $vera -Force
        Set-TestProprietario -Percorso $vera -Sid 'S-1-5-32-544'
        $ponte = New-TestPercorsoDati 'vmcc-ponte-'
        $null = New-Item -ItemType Junction -Path $ponte -Target $vera
        $vecchio = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = Join-Path $ponte 'dati'
            $null = Get-CCDataDir -WarningAction SilentlyContinue
            { Assert-CCDataDirProtetta } | Should -Throw '*collegamento*'
            Test-Path -LiteralPath (Join-Path $vera 'dati') | Should -BeFalse
        }
        finally {
            $env:VMCC_DATA = $vecchio
            Clear-CCRadiciBloccate
            if (Test-Path -LiteralPath $ponte) { [System.IO.Directory]::Delete($ponte, $false) }
        }
    }

    It 'un hard link nella cartella dati la rende non protetta e il file collegato non cambia' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $vecchio = $env:VMCC_DATA
        $radice = New-TestPercorsoDati 'vmcc-hl-'
        $fuori = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-hlfuori-' + [guid]::NewGuid().ToString('N'))
        try {
            $null = New-Item -ItemType Directory -Path (Join-Path $radice 'sessioni'), $fuori -Force
            $bersaglio = Join-Path $fuori 'importante.txt'
            [System.IO.File]::WriteAllText($bersaglio, 'x')
            $io = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
            Set-TestProprietario -Percorso $bersaglio -Sid $io
            $null = New-Item -ItemType HardLink -Path (Join-Path $radice 'sessioni\collegato.txt') -Target $bersaglio
            Set-TestProprietario -Percorso $radice -Sid 'S-1-5-32-544'
            Test-CCHardLink (Get-Item -LiteralPath (Join-Path $radice 'sessioni\collegato.txt') -Force) | Should -BeTrue
            $env:VMCC_DATA = $radice
            $null = Get-CCDataDir -WarningAction SilentlyContinue
            { Assert-CCDataDirProtetta } | Should -Throw '*hard link*'
            { Protect-CCDataRoot -Path $radice } | Should -Throw '*hard link*'
            Get-TestProprietario $bersaglio | Should -Be $io
            # Anche con il file aperto in esclusiva da un altro programma il link si riconosce (mai "non e' un link").
            $aperto = [System.IO.File]::Open($bersaglio, 'Open', 'ReadWrite', 'None')
            try {
                Test-CCHardLink (Join-Path $radice 'sessioni\collegato.txt') | Should -BeTrue
                { Protect-CCDataRoot -Path $radice } | Should -Throw '*hard link*'
            }
            finally { $aperto.Dispose() }
            Get-TestProprietario $bersaglio | Should -Be $io
            # Un file che non c'e' non si puo' controllare: errore, non "falso".
            { Test-CCHardLink (Join-Path $radice 'sessioni\non-esiste.txt') } | Should -Throw '*hard link*'
        }
        finally {
            $env:VMCC_DATA = $vecchio
            Clear-CCRadiciBloccate
            foreach ($d in @($radice, $fuori)) { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue } }
        }
    }

    It 'una sottocartella di un altro proprietario torna agli Amministratori, senza regole proprie' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $vecchio = $env:VMCC_DATA
        $radice = New-TestPercorsoDati 'vmcc-prop-'
        try {
            $figlia = Join-Path $radice 'sessioni'
            $null = New-Item -ItemType Directory -Path $figlia -Force
            [System.IO.File]::WriteAllText((Join-Path $figlia 'dentro.txt'), 'x')
            # La radice e' gia' degli Amministratori (come dopo una prima esecuzione): si sistema in profondita'.
            Set-TestProprietario -Percorso $radice -Sid 'S-1-5-32-544'
            $io = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
            $tutti = New-Object System.Security.Principal.SecurityIdentifier('S-1-1-0')
            $acl = Get-Acl -LiteralPath $figlia
            $acl.SetOwner($io)
            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($tutti, 'FullControl', 'ContainerInherit, ObjectInherit', 'None', 'Allow')))
            Set-Acl -LiteralPath $figlia -AclObject $acl
            (Get-Acl -LiteralPath $figlia).GetOwner([System.Security.Principal.SecurityIdentifier]).Value | Should -Be $io.Value

            $env:VMCC_DATA = $radice
            $null = Get-CCDataDir
            { Assert-CCDataDirProtetta } | Should -Not -Throw
            foreach ($p in @($figlia, (Join-Path $figlia 'dentro.txt'))) {
                $dopo = Get-Acl -LiteralPath $p
                $dopo.GetOwner([System.Security.Principal.SecurityIdentifier]).Value | Should -Be 'S-1-5-32-544' -Because $p
                @($dopo.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier])).Count | Should -Be 0 -Because $p
                @($dopo.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]) | Where-Object { $_.IdentityReference.Value -eq 'S-1-1-0' }).Count | Should -Be 0 -Because $p
            }
        }
        finally {
            $env:VMCC_DATA = $vecchio
            Clear-CCRadiciBloccate
            if (Test-Path -LiteralPath $radice) { Remove-Item -LiteralPath $radice -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }

    It 'un collegamento dentro la cartella dati la rende non protetta e applica si ferma' {
        if (-not (Test-CCAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $vecchio = $env:VMCC_DATA
        $radice = New-TestPercorsoDati 'vmcc-link-'
        $fuori = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-fuori-' + [guid]::NewGuid().ToString('N'))
        $link = Join-Path $radice 'sessioni'
        try {
            $null = New-Item -ItemType Directory -Path $radice, $fuori -Force
            [System.IO.File]::WriteAllText((Join-Path $fuori 'importante.txt'), 'x')
            # Radice gia' degli Amministratori: si arriva al controllo dei collegamenti.
            Set-TestProprietario -Percorso $radice -Sid 'S-1-5-32-544'
            $null = New-Item -ItemType Junction -Path $link -Target $fuori
            $env:VMCC_DATA = $radice
            $null = Get-CCDataDir -WarningAction SilentlyContinue
            { Assert-CCDataDirProtetta } | Should -Throw '*collegament*'
            Test-Path -LiteralPath (Join-Path $fuori 'importante.txt') | Should -BeTrue
        }
        finally {
            $env:VMCC_DATA = $vecchio
            Clear-CCRadiciBloccate
            if (Test-Path -LiteralPath $link) { [System.IO.Directory]::Delete($link, $false) }
            foreach ($d in @($radice, $fuori)) { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue } }
        }
    }
}

Describe 'Read-CCElencoAzioni' {
    BeforeAll {
        $script:CartellaEA = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-ea-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $script:CartellaEA -Force
        function Write-TestElenco {
            param([string]$Testo)
            $f = Join-Path $script:CartellaEA ('azioni-' + [guid]::NewGuid().ToString() + '.json')
            [System.IO.File]::WriteAllText($f, $Testo, (New-Object System.Text.UTF8Encoding($false)))
            $f
        }
    }
    AfterAll { Remove-Item -LiteralPath $script:CartellaEA -Recurse -Force -ErrorAction SilentlyContinue }

    It 'legge un elenco di id, anche lungo' {
        $ids = @(1..120 | ForEach-Object { "pulizia-voce-numero-$_" })
        $letti = @(Read-CCElencoAzioni -Percorso (Write-TestElenco (ConvertTo-Json -InputObject $ids)))
        $letti.Count | Should -Be 120
        $letti[0] | Should -Be 'pulizia-voce-numero-1'
    }
    It 'un elenco di un solo id resta un elenco' {
        $letti = @(Read-CCElencoAzioni -Percorso (Write-TestElenco '["rete-flush-dns"]'))
        $letti | Should -Be @('rete-flush-dns')
    }
    It 'rifiuta cio'' che non e'' un elenco di testi' {
        foreach ($t in @('{"a":1}', '[1,2]', '["a",{"b":1}]', 'non json', '"solo-un-testo"')) {
            { Read-CCElencoAzioni -Percorso (Write-TestElenco $t) } | Should -Throw
        }
    }
    It 'rifiuta un percorso relativo o inesistente' {
        { Read-CCElencoAzioni -Percorso 'azioni.json' } | Should -Throw '*percorso completo*'
        { Read-CCElencoAzioni -Percorso (Join-Path $script:CartellaEA 'manca.json') } | Should -Throw '*non trovato*'
    }
}
