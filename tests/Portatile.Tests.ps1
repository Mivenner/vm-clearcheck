BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Portatile = Join-Path $script:Root 'scripts\portatile.ps1'
    if ($PSVersionTable.PSEdition -eq 'Core') { $script:Exe = (Get-Process -Id $PID).Path } else { $script:Exe = (Get-Command powershell.exe).Source }
}

Describe 'portatile.ps1' {
    BeforeEach {
        $script:Dir = Join-Path ([System.IO.Path]::GetTempPath()) ('portatile-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory $script:Dir | Out-Null
        $script:FintoExe = Join-Path $script:Dir 'vm-clearcheck.exe'
        Set-Content -Path $script:FintoExe -Value 'finto'
    }
    AfterEach {
        Remove-Item $script:Dir -Recurse -Force -ErrorAction SilentlyContinue
    }
    It 'mette exe, motore, portatile e LEGGIMI alla radice della cartella e dello zip' {
        $uscita = Join-Path $script:Dir 'uscita'
        $zip = Join-Path $script:Dir 'p.zip'
        $ErrorActionPreference = 'Continue'
        $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Portatile -Uscita $uscita -Zip $zip -Exe $script:FintoExe 2>&1
        $LASTEXITCODE | Should -Be 0 -Because (($out | ForEach-Object { "$_" }) -join "`n")
        foreach ($f in 'vm-clearcheck.exe', 'motore\clearcheck.ps1', 'motore\VMClearCheck.psd1', 'portatile', 'LEGGIMI.txt') {
            Join-Path $uscita $f | Should -Exist
        }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archivio = [System.IO.Compression.ZipFile]::OpenRead($zip)
        try { $voci = @($archivio.Entries | ForEach-Object { $_.FullName -replace '\\', '/' }) }
        finally { $archivio.Dispose() }
        foreach ($f in 'vm-clearcheck.exe', 'motore/clearcheck.ps1', 'portatile', 'LEGGIMI.txt') {
            $voci | Should -Contain $f
        }
        # Nessuna cartella in piu' sopra i file.
        @($voci | Where-Object { $_ -like 'uscita/*' }).Count | Should -Be 0
    }
    It 'senza l''eseguibile si ferma e lo dice' {
        $ErrorActionPreference = 'Continue'
        $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Portatile -Uscita (Join-Path $script:Dir 'u') -Exe (Join-Path $script:Dir 'manca.exe') 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        (($out | ForEach-Object { "$_" }) -join "`n") | Should -Match 'Portatile: manca'
    }
}
