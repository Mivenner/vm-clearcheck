BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Firma = Join-Path $script:Root 'scripts\firma.ps1'
    if ($PSVersionTable.PSEdition -eq 'Core') { $script:Exe = (Get-Process -Id $PID).Path } else { $script:Exe = (Get-Command powershell.exe).Source }
}

Describe 'firma.ps1' {
    It 'senza VMCC_FIRMA esce con 0 e lo dice' {
        $salvata = $env:VMCC_FIRMA
        try {
            $env:VMCC_FIRMA = ''
            $ErrorActionPreference = 'Continue'
            $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Firma 'C:\prova\app.exe' 2>&1
            $LASTEXITCODE | Should -Be 0
            (($out | ForEach-Object { "$_" }) -join "`n") | Should -Match 'Firma non configurata: C:\\prova\\app\.exe non firmato\.'
        }
        finally { $env:VMCC_FIRMA = $salvata }
    }
    Context 'con VMCC_FIRMA=1' {
        BeforeEach {
            $script:Salvate = @{}
            foreach ($n in 'VMCC_FIRMA', 'VMCC_FIRMA_TIMESTAMP', 'VMCC_FIRMA_ARGOMENTI', 'PATH') { $script:Salvate[$n] = [Environment]::GetEnvironmentVariable($n) }
            $script:VuotaDir = Join-Path ([System.IO.Path]::GetTempPath()) ('firma-' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory $script:VuotaDir | Out-Null
            $env:VMCC_FIRMA = '1'
        }
        AfterEach {
            foreach ($n in $script:Salvate.Keys) { [Environment]::SetEnvironmentVariable($n, $script:Salvate[$n]) }
            Remove-Item $script:VuotaDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        It 'senza signtool nel PATH esce con errore e lo dice' {
            $env:VMCC_FIRMA_TIMESTAMP = 'http://timestamp.example.test'
            # Il PATH e' una cartella vuota: l'eseguibile di PowerShell si lancia col percorso intero.
            $env:PATH = $script:VuotaDir
            $ErrorActionPreference = 'Continue'
            $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Firma 'C:\prova\app.exe' 2>&1
            $codice = $LASTEXITCODE
            $codice | Should -Not -Be 0
            (($out | ForEach-Object { "$_" }) -join "`n") | Should -Match 'signtool'
        }
        It 'con timestamp vuoto esce con errore e lo dice' {
            $env:VMCC_FIRMA_TIMESTAMP = ''
            # Finto signtool nel PATH: l'errore deve venire dal timestamp, non dalla sua assenza.
            Set-Content -Path (Join-Path $script:VuotaDir 'signtool.cmd') -Value '@exit /b 0'
            $env:PATH = $script:VuotaDir
            $ErrorActionPreference = 'Continue'
            $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Firma 'C:\prova\app.exe' 2>&1
            $codice = $LASTEXITCODE
            $codice | Should -Not -Be 0
            (($out | ForEach-Object { "$_" }) -join "`n") | Should -Match 'VMCC_FIRMA_TIMESTAMP'
        }
    }
}
