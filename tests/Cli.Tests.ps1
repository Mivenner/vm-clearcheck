BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Cli = Join-Path $script:Root 'engine\clearcheck.ps1'
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    if ($PSVersionTable.PSEdition -eq 'Core') { $script:Exe = (Get-Process -Id $PID).Path } else { $script:Exe = 'powershell.exe' }

    Import-Module $script:Psm -Force -DisableNameChecking

    function Invoke-CCCli {
        param([string[]]$Argomenti)
        $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Cli @Argomenti 2>$null
        [pscustomobject]@{ Codice = $LASTEXITCODE; Testo = (($out | ForEach-Object { "$_" }) -join "`n") }
    }
}

Describe 'CLI' {
    It 'versione restituisce JSON valido' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'versione')
        $r.Codice | Should -Be 0
        $j = $r.Testo | ConvertFrom-Json
        $j.ok | Should -BeTrue
        $j.dati.versione | Should -Be (Get-CCVersion)
        $j.strumento | Should -Be 'VM ClearCheck'
    }
    It 'comando sconosciuto esce con 3' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'boh')
        $r.Codice | Should -Be 3
        $j = $r.Testo | ConvertFrom-Json
        $j.ok | Should -BeFalse
        @($j.errori).Count | Should -BeGreaterThan 0
    }
}

Describe 'CLI errori dello strumento' {
    It 'senza -Comando esce con 3 e una busta' {
        $r = Invoke-CCCli -Argomenti @()
        $r.Codice | Should -Be 3
        $j = $r.Testo | ConvertFrom-Json
        $j.ok | Should -BeFalse
        @($j.errori).Count | Should -BeGreaterThan 0
    }
    It 'una modalita non valida esce con 3 e una busta' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Modalita', 'boh')
        $r.Codice | Should -Be 3
        $j = $r.Testo | ConvertFrom-Json
        $j.ok | Should -BeFalse
        @($j.errori).Count | Should -BeGreaterThan 0
    }
    It 'un parametro sconosciuto esce con 3 e una busta' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Boh', 'x')
        $r.Codice | Should -Be 3
        ($r.Testo | ConvertFrom-Json).ok | Should -BeFalse
    }
    It 'un id di sessione non valido esce con 3 (ripristina, report, misura-dopo)' {
        foreach ($c in 'ripristina', 'report', 'misura-dopo') {
            $r = Invoke-CCCli -Argomenti @('-Comando', $c, '-Sessione', '..\..\boh')
            $r.Codice | Should -Be 3
            $j = $r.Testo | ConvertFrom-Json
            $j.ok | Should -BeFalse
            ($j.errori -join ' ') | Should -Match 'non valido'
        }
    }
    It 'sessioni elenca anche i file danneggiati come avvisi' {
        $vecchio = $env:VMCC_DATA
        $dir = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-cli-' + [guid]::NewGuid().ToString('N'))
        try {
            $env:VMCC_DATA = $dir
            $rotta = Join-Path $dir 'sessioni\20261204-090000-zz99'
            $null = New-Item -ItemType Directory -Path $rotta -Force
            [System.IO.File]::WriteAllText((Join-Path $rotta 'sessione.json'), '{ non json')
            $r = Invoke-CCCli -Argomenti @('-Comando', 'sessioni')
            $r.Codice | Should -Be 0
            $j = $r.Testo | ConvertFrom-Json
            @($j.dati.avvisi).Count | Should -Be 1
            ($j.dati.avvisi -join ' ') | Should -Match '20261204-090000-zz99'
            @($j.dati.sessioni).Count | Should -Be 0
        }
        finally {
            $env:VMCC_DATA = $vecchio
            if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
}

Describe 'Versione' {
    It 'la versione del manifesto coincide con Get-CCVersion' {
        $m = Import-PowerShellDataFile -LiteralPath $script:Psm
        $m.ModuleVersion | Should -Be (Get-CCVersion)
    }
}

Describe 'Output' {
    It 'New-CCResult rifiuta uno stato non valido' {
        Import-Module $script:Psm -Force
        { New-CCResult -Categoria 'x' -Titolo 't' -Stato 'BOH' -Messaggio 'm' } | Should -Throw
    }
    It 'New-CCResult crea il risultato con i campi attesi' {
        Import-Module $script:Psm -Force
        $r = New-CCResult -Categoria 'x' -Titolo 't' -Stato 'OK' -Messaggio 'm'
        ($r.PSObject.Properties.Name -join ',') | Should -Be 'categoria,titolo,stato,messaggio,dettagli,azione'
    }
}

Describe 'File del motore' {
    It 'tutti i file del motore sono ASCII' {
        $bad = @()
        Get-ChildItem (Join-Path $script:Root 'engine') -Recurse -Include *.ps1, *.psm1, *.psd1 | ForEach-Object {
            if (([System.IO.File]::ReadAllBytes($_.FullName) | Where-Object { $_ -gt 127 } | Select-Object -First 1)) { $bad += $_.FullName }
        }
        $bad | Should -BeNullOrEmpty
    }
}
