BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Firma = Join-Path $script:Root 'scripts\firma.ps1'
    if ($PSVersionTable.PSEdition -eq 'Core') { $script:Exe = (Get-Process -Id $PID).Path } else { $script:Exe = 'powershell.exe' }
}

Describe 'firma.ps1' {
    It 'senza VMCC_FIRMA esce con 0 e lo dice' {
        $salvata = $env:VMCC_FIRMA
        try {
            $env:VMCC_FIRMA = ''
            $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Firma 'C:\prova\app.exe' 2>&1
            $LASTEXITCODE | Should -Be 0
            (($out | ForEach-Object { "$_" }) -join "`n") | Should -Match 'Firma non configurata: C:\\prova\\app\.exe non firmato\.'
        }
        finally { $env:VMCC_FIRMA = $salvata }
    }
    It 'con VMCC_FIRMA diverso da 1 non firma' {
        $salvata = $env:VMCC_FIRMA
        try {
            $env:VMCC_FIRMA = '0'
            $null = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Firma 'C:\prova\app.exe' 2>&1
            $LASTEXITCODE | Should -Be 0
        }
        finally { $env:VMCC_FIRMA = $salvata }
    }
}
