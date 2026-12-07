BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $script:Root 'engine\VMClearCheck.psd1') -Force -DisableNameChecking
    $script:Run = 'Software\Microsoft\Windows\CurrentVersion\Run'
    $script:AppPaths = 'Software\Microsoft\Windows\CurrentVersion\App Paths'
}

Describe 'Test-CCRegistroEliminabile' {
    It 'ammette solo i valori di Run e le sottochiavi dirette di Uninstall e App Paths' {
        Test-CCRegistroEliminabile -Radice 'HKCU' -Percorso $script:Run -Valore 'X' | Should -BeTrue
        Test-CCRegistroEliminabile -Radice 'HKLM' -Percorso 'Software\Microsoft\Windows\CurrentVersion\Uninstall\App' | Should -BeTrue
        Test-CCRegistroEliminabile -Radice 'HKLM' -Percorso ($script:AppPaths + '\x.exe') | Should -BeTrue
    }
    It 'rifiuta tutto il resto' {
        Test-CCRegistroEliminabile -Radice 'HKCU' -Percorso $script:Run -Valore '' | Should -BeFalse
        Test-CCRegistroEliminabile -Radice 'HKLM' -Percorso 'Software\Microsoft\Windows\CurrentVersion\Uninstall' | Should -BeFalse
        Test-CCRegistroEliminabile -Radice 'HKLM' -Percorso 'Software\Microsoft\Windows\CurrentVersion\Uninstall\A\B' | Should -BeFalse
        Test-CCRegistroEliminabile -Radice 'HKLM' -Percorso 'Software\Microsoft\Windows\CurrentVersion\Uninstall\..' | Should -BeFalse
        Test-CCRegistroEliminabile -Radice 'HKLM' -Percorso 'System\CurrentControlSet\Services\X' | Should -BeFalse
        Test-CCRegistroEliminabile -Radice 'HKCR' -Percorso $script:Run -Valore 'X' | Should -BeFalse
    }
}

Describe 'Get-CCRegistroSegnalazioni' {
    BeforeAll {
        $script:Mancante = { param($p) $p -like 'C:\Sparito*' }
        function New-TestVoce {
            param([string]$Categoria, [string]$Percorso, [string]$Valore = '', [string]$Comando = '', [string]$Cartella = '', [string]$Dis = '', [string]$Radice = 'HKLM')
            [pscustomobject]@{ categoria = $Categoria; radice = $Radice; percorso = $Percorso; valore = $Valore; nome = $(if ($Valore) { $Valore } else { ($Percorso -split '\\')[-1] }); comando = $Comando; cartella = $Cartella; disinstalla = $Dis }
        }
    }
    It 'segnala le voci orfane e quelle sospette, non le altre' {
        $voci = @(
            New-TestVoce 'avvio' $script:Run 'Vecchio' '"C:\Sparito\v.exe" /min'
            New-TestVoce 'avvio' $script:Run 'Buono' 'C:\Prog\ok.exe'
            New-TestVoce 'avvio' $script:Run 'Brutto' 'powershell -w hidden -enc AAAA'
            New-TestVoce 'disinstalla' 'Software\Microsoft\Windows\CurrentVersion\Uninstall\App1' -Cartella 'C:\Sparito\App1\' -Dis '"C:\Sparito\App1\unins000.exe"'
            New-TestVoce 'disinstalla' 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{GUID}' -Cartella 'C:\Sparito\Msi' -Dis 'MsiExec.exe /X{GUID}'
            New-TestVoce 'disinstalla' 'Software\Microsoft\Windows\CurrentVersion\Uninstall\App2' -Cartella 'C:\Prog\App2' -Dis 'C:\Sparito\u.exe'
            New-TestVoce 'percorsi-app' ($script:AppPaths + '\x.exe') -Comando 'C:\Sparito\x.exe'
        )
        $s = @(Get-CCRegistroSegnalazioni -Voci $voci -FileMancante $script:Mancante)
        @($s | ForEach-Object { $_.nome }) | Should -Be @('Vecchio', 'Brutto', 'App1', 'x.exe')
        ($s | Where-Object { $_.nome -eq 'Brutto' }).sospetta | Should -BeTrue
        ($s | Where-Object { $_.nome -eq 'Vecchio' }).sospetta | Should -BeFalse
        foreach ($x in $s) { $x.id | Should -Match '^registro-[a-z0-9-]+$'; $x.id.Length | Should -BeLessThan 128 }
    }
    It 'le azioni generate sono valide, avanzate e del modulo registro' {
        $s = @(Get-CCRegistroSegnalazioni -Voci @(New-TestVoce 'avvio' $script:Run 'Vecchio' 'C:\Sparito\v.exe') -FileMancante $script:Mancante)
        $a = @(New-CCRegistroAzioni -Segnalazioni $s)
        $a.Count | Should -Be 1
        { Assert-CCAzione -Azione $a[0] } | Should -Not -Throw
        $a[0].livello | Should -Be 'avanzata'
        $a[0].modulo | Should -Be 'registro'
        $a[0].parametri.valore | Should -Be 'Vecchio'
    }
    It 'un file su un disco non fisso o in Windows non risulta mancante' {
        Test-CCFileMancante -Percorso 'Z:\x.exe' -DiscoFisso { $false } -Esiste { $false } | Should -BeFalse
        Test-CCFileMancante -Percorso 'relativo.exe' -Esiste { $false } | Should -BeFalse
        Test-CCFileMancante -Percorso (Join-Path $env:SystemRoot 'System32\manca.exe') -DiscoFisso { $true } -Esiste { $false } | Should -BeFalse
        Test-CCFileMancante -Percorso 'D:\x.exe' -DiscoFisso { $true } -Esiste { $false } | Should -BeTrue
    }
}

Describe "Esecutore 'registro-elimina' (HKCU)" {
    BeforeAll {
        $script:Ex = Get-CCExecutor -Tipo 'registro-elimina'
        $script:NomeValore = 'VMClearCheckTestOrfano'
        $script:Chiave = $script:AppPaths + '\vmcc-test-orfano.exe'
    }
    AfterAll {
        Remove-ItemProperty -LiteralPath ('HKCU:\' + $script:Run) -Name $script:NomeValore -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath ('HKCU:\' + $script:Chiave) -Recurse -Force -ErrorAction SilentlyContinue
    }
    It 'elimina un valore di Run e lo rimette identico' {
        $null = New-ItemProperty -LiteralPath ('HKCU:\' + $script:Run) -Name $script:NomeValore -Value '%ProgramFiles%\manca.exe /x' -PropertyType ExpandString -Force
        $a = [pscustomobject]@{ id = 'x'; tipo = 'registro-elimina'; parametri = [pscustomobject]@{ radice = 'HKCU'; percorso = $script:Run; valore = $script:NomeValore } }
        $stato = & $script:Ex.GetState $a
        $stato.tipo | Should -Be 'ExpandString'
        $stato.dati | Should -Be '%ProgramFiles%\manca.exe /x'
        # Lo stato passa dal file della sessione (JSON): il ripristino deve funzionare anche dopo.
        $stato = $stato | ConvertTo-Json -Depth 10 | ConvertFrom-Json
        & $script:Ex.Apply $a
        (Get-Item -LiteralPath ('HKCU:\' + $script:Run)).GetValueNames() | Should -Not -Contain $script:NomeValore
        & $script:Ex.IsDone $a (& $script:Ex.GetState $a) | Should -BeTrue
        & $script:Ex.Restore $a $stato
        $k = Get-Item -LiteralPath ('HKCU:\' + $script:Run)
        $k.GetValueKind($script:NomeValore) | Should -Be 'ExpandString'
        $k.GetValue($script:NomeValore, $null, 'DoNotExpandEnvironmentNames') | Should -Be '%ProgramFiles%\manca.exe /x'
        # Una seconda volta non sovrascrive il valore che c'e'.
        { & $script:Ex.Restore $a $stato } | Should -Throw '*di nuovo*'
    }
    It 'elimina una chiave con sottochiavi e tipi diversi e la rimette' {
        $p = 'HKCU:\' + $script:Chiave
        $null = New-Item -Path $p -Force
        Set-ItemProperty -LiteralPath $p -Name '(default)' -Value 'C:\Sparito\x.exe'
        $null = New-ItemProperty -LiteralPath $p -Name 'D' -Value 7 -PropertyType DWord
        $null = New-ItemProperty -LiteralPath $p -Name 'Q' -Value ([long]5000000000) -PropertyType QWord
        $null = New-ItemProperty -LiteralPath $p -Name 'M' -Value @('a', 'b') -PropertyType MultiString
        $null = New-ItemProperty -LiteralPath $p -Name 'B' -Value ([byte[]](1, 2, 255)) -PropertyType Binary
        $null = New-Item -Path ($p + '\Sotto\Ancora') -Force
        $null = New-ItemProperty -LiteralPath ($p + '\Sotto\Ancora') -Name 'S' -Value 'z' -PropertyType String
        $a = [pscustomobject]@{ id = 'y'; tipo = 'registro-elimina'; parametri = [pscustomobject]@{ radice = 'HKCU'; percorso = $script:Chiave; valore = '' } }
        $stato = (& $script:Ex.GetState $a) | ConvertTo-Json -Depth 10 | ConvertFrom-Json
        & $script:Ex.Apply $a
        Test-Path -LiteralPath $p | Should -BeFalse
        & $script:Ex.Restore $a $stato
        $k = Get-Item -LiteralPath $p
        $k.GetValue('') | Should -Be 'C:\Sparito\x.exe'
        $k.GetValue('D') | Should -Be 7
        $k.GetValue('Q') | Should -Be 5000000000
        @($k.GetValue('M')) | Should -Be @('a', 'b')
        @($k.GetValue('B')) | Should -Be @(1, 2, 255)
        (Get-ItemProperty -LiteralPath ($p + '\Sotto\Ancora')).S | Should -Be 'z'
    }
    It 'rifiuta parametri fuori dalle zone ammesse' {
        $a = [pscustomobject]@{ id = 'z'; tipo = 'registro-elimina'; parametri = [pscustomobject]@{ radice = 'HKCU'; percorso = 'Software\Classes'; valore = '' } }
        { & $script:Ex.Apply $a } | Should -Throw '*non ammessa*'
        { Get-CCAzioneRipristino -Voce ([pscustomobject]@{ id_azione = 'z'; tipo = 'registro-elimina'; azione = $a }) -Catalogo @() } | Should -Throw '*non ammessa*'
    }
}

Describe 'Piano e registro' {
    It 'in Cliente la fonte registro non propone nulla' {
        Mock -ModuleName VMClearCheck New-CCRegistroAzioni { throw 'non doveva essere chiamata' }
        $avvisi = New-Object System.Collections.ArrayList
        $piano = @(Get-CCPlan -Modalita cliente -Avvisi $avvisi)
        @($piano | Where-Object { $_.modulo -eq 'registro' }).Count | Should -Be 0
        @($avvisi | Where-Object { $_ -like '*registro*' }).Count | Should -Be 0
    }
}
