# Loader: dot-source di core, poi modules, poi report (le cartelle possono essere vuote o mancare).
$script:CCRoot = $PSScriptRoot
foreach ($cartella in @('core', 'modules', 'report')) {
    $percorso = Join-Path $script:CCRoot $cartella
    if (-not (Test-Path -LiteralPath $percorso)) { continue }
    foreach ($file in @(Get-ChildItem -LiteralPath $percorso -Filter '*.ps1' -File | Sort-Object Name)) {
        . $file.FullName
    }
}
