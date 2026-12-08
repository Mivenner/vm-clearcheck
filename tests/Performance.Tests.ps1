BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    Import-Module $script:Psm -Force -DisableNameChecking
}

Describe 'Prestazioni: lettura di powercfg e TRIM' {
    InModuleScope VMClearCheck {
        It 'trova il GUID attivo anche in italiano' {
            ConvertFrom-CCPowercfgAttivo 'GUID combinazione per il risparmio di energia: 381b4222-f694-41f0-9685-ff5bb260df2e  (Bilanciato)' |
                Should -Be '381b4222-f694-41f0-9685-ff5bb260df2e'
            ConvertFrom-CCPowercfgAttivo '' | Should -BeNullOrEmpty
        }
        It 'elenca tutti i GUID' {
            $t = "Combinazioni per il risparmio di energia esistenti\n" -replace '\\n', "`n"
            $t += "GUID combinazione per il risparmio di energia: 381B4222-F694-41F0-9685-FF5BB260DF2E  (Bilanciato) *`n"
            $t += 'GUID combinazione per il risparmio di energia: a1841308-3541-4fab-bc81-f71556f20b4a  (Risparmio energia)'
            $g = @(ConvertFrom-CCPowercfgElenco $t)
            $g.Count | Should -Be 2
            $g[0] | Should -Be '381b4222-f694-41f0-9685-ff5bb260df2e'
        }
        It 'legge TRIM dal valore del registro' {
            ConvertFrom-CCTrimRegistro 0 | Should -BeTrue
            ConvertFrom-CCTrimRegistro 1 | Should -BeFalse
            ConvertFrom-CCTrimRegistro $null | Should -BeNullOrEmpty
            ConvertFrom-CCTrimRegistro 2 | Should -BeNullOrEmpty
            ConvertFrom-CCTrimRegistro 'boh' | Should -BeNullOrEmpty
        }
        It 'riconosce il piano Prestazioni elevate e la sua copia con GUID fisso' {
            Test-CCPianoPrestazioni '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' | Should -BeTrue
            Test-CCPianoPrestazioni '6C3F2B4A-7D1E-4C9B-9A0F-5E8D2C1B7A30' | Should -BeTrue
            Test-CCPianoPrestazioni '381b4222-f694-41f0-9685-ff5bb260df2e' | Should -BeFalse
            Test-CCPianoPrestazioni '' | Should -BeFalse
        }
        It 'IsDone del piano energia vale anche per la copia' {
            $e = Get-CCExecutor -Tipo 'piano-energia'
            (& $e.IsDone $null '6c3f2b4a-7d1e-4c9b-9a0f-5e8d2c1b7a30') | Should -BeTrue
            (& $e.IsDone $null '381b4222-f694-41f0-9685-ff5bb260df2e') | Should -BeFalse
        }
    }
}

Describe 'Prestazioni: esecutori' {
    It 'gli esecutori nuovi sono registrati e reversibili' {
        foreach ($t in @('piano-energia', 'ibernazione', 'trim')) {
            (Get-CCExecutor -Tipo $t).Reversibile | Should -BeTrue
        }
    }
    It 'Get-CCAzioneRipristino accetta i tipi nuovi' {
        foreach ($t in @('piano-energia', 'ibernazione', 'trim')) {
            $a = [pscustomobject]@{ id = 'x-' + $t; tipo = $t; parametri = [pscustomobject]@{} }
            $v = [pscustomobject]@{ id_azione = 'x-' + $t; tipo = $t; azione = $a }
            { Get-CCAzioneRipristino -Voce $v -Catalogo @() } | Should -Not -Throw
        }
    }
    It 'le azioni del catalogo usano esecutori reversibili' {
        foreach ($id in @('prestazioni-piano-energia', 'prestazioni-ibernazione', 'ssd-trim')) {
            $a = @(Get-CCCatalog | Where-Object { $_.id -eq $id })
            $a.Count | Should -Be 1
            (Get-CCExecutor -Tipo $a[0].tipo).Reversibile | Should -BeTrue
        }
    }
}
