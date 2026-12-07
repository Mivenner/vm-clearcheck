# Prepara la versione portatile: la stessa per l'artefatto della CI (workflow App) e per lo zip del rilascio.
# Nella cartella -Uscita (nuova o vuota) mette, tutti alla radice:
#   vm-clearcheck.exe, motore\ (copia di engine\), portatile (file vuoto), LEGGIMI.txt
# Con -Zip crea anche lo zip, con gli stessi file alla radice (nessuna cartella in piu').
# -Radice e' la radice del repository (di base la cartella sopra scripts\); -Exe l'eseguibile costruito
# (di base <radice>\target\release\vm-clearcheck.exe).
param(
    [Parameter(Mandatory = $true)]
    [string]$Uscita,
    [string]$Zip,
    [string]$Radice,
    [string]$Exe
)

$ErrorActionPreference = 'Stop'
# In Windows PowerShell 5.1 $PSScriptRoot e' vuoto nei valori di base dei parametri: si calcola qui.
if (-not $Radice) { $Radice = Split-Path -Parent $PSScriptRoot }
$Contenuto = @('vm-clearcheck.exe', 'motore/clearcheck.ps1', 'portatile', 'LEGGIMI.txt')

if (-not $Exe) { $Exe = Join-Path $Radice 'target/release/vm-clearcheck.exe' }
$origini = @(
    $Exe,
    (Join-Path $Radice 'engine/clearcheck.ps1'),
    (Join-Path $Radice 'packaging/portatile/portatile'),
    (Join-Path $Radice 'packaging/portatile/LEGGIMI.txt')
)
foreach ($o in $origini) {
    if (-not (Test-Path -LiteralPath $o -PathType Leaf)) { throw "Portatile: manca $o" }
}
if ((Test-Path -LiteralPath $Uscita) -and @(Get-ChildItem -LiteralPath $Uscita -Force).Count -gt 0) {
    throw "Portatile: la cartella $Uscita non e' vuota"
}

New-Item -ItemType Directory -Force -Path $Uscita | Out-Null
Copy-Item -LiteralPath $Exe -Destination (Join-Path $Uscita 'vm-clearcheck.exe')
Copy-Item -LiteralPath (Join-Path $Radice 'engine') -Destination (Join-Path $Uscita 'motore') -Recurse
Copy-Item -LiteralPath (Join-Path $Radice 'packaging/portatile/portatile') -Destination $Uscita
Copy-Item -LiteralPath (Join-Path $Radice 'packaging/portatile/LEGGIMI.txt') -Destination $Uscita
foreach ($f in $Contenuto) {
    if (-not (Test-Path -LiteralPath (Join-Path $Uscita $f))) { throw "Portatile: $f mancante in $Uscita" }
}
Write-Host "Portatile pronto in $Uscita"

if ($Zip) {
    if (Test-Path -LiteralPath $Zip) { Remove-Item -LiteralPath $Zip -Force }
    # Il contenuto della cartella, non la cartella: i file stanno alla radice dello zip.
    Compress-Archive -Path (Join-Path $Uscita '*') -DestinationPath $Zip
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archivio = [System.IO.Compression.ZipFile]::OpenRead($Zip)
    try {
        # Windows PowerShell 5.1 scrive i percorsi con la barra rovesciata: si confrontano con la barra.
        $voci = @($archivio.Entries | ForEach-Object { $_.FullName -replace '\\', '/' })
    }
    finally { $archivio.Dispose() }
    foreach ($f in $Contenuto) {
        if ($voci -notcontains $f) { throw "Portatile: $f mancante alla radice dello zip $Zip" }
    }
    Write-Host "Zip portatile creato: $Zip ($((Get-Item -LiteralPath $Zip).Length) byte)"
}
