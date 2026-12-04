BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Cli = Join-Path $script:Root 'engine\clearcheck.ps1'
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    if ($PSVersionTable.PSEdition -eq 'Core') { $script:Exe = (Get-Process -Id $PID).Path } else { $script:Exe = 'powershell.exe' }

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
        $j.dati.versione | Should -Be '0.1.0'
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
