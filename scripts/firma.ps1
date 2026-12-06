# Firma di un file per Tauri (bundle.windows.signCommand). Parametro: il percorso del file.
# Di base non firma e non fallisce: la prima versione esce non firmata. Per attivare la firma
# imposta i segreti VMCC_FIRMA=1, VMCC_FIRMA_TIMESTAMP e VMCC_FIRMA_ARGOMENTI (vedi README).
# Con VMCC_FIRMA=1 ogni problema e' un errore (codice diverso da 0): mai una build non firmata per sbaglio.
# VMCC_FIRMA_ARGOMENTI si divide sugli spazi: gli argomenti non possono contenere spazi.
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$File
)

if ($env:VMCC_FIRMA -ne '1') {
    Write-Host "Firma non configurata: $File non firmato."
    exit 0
}

if (-not (Get-Command signtool -ErrorAction SilentlyContinue)) {
    [Console]::Error.WriteLine('Firma attiva ma signtool non si trova nel PATH: impossibile firmare ' + $File + '.')
    exit 1
}
if (-not $env:VMCC_FIRMA_TIMESTAMP) {
    [Console]::Error.WriteLine('Firma attiva ma VMCC_FIRMA_TIMESTAMP e'' vuoto: impossibile firmare ' + $File + '.')
    exit 1
}

$argomenti = @()
if ($env:VMCC_FIRMA_ARGOMENTI) {
    $argomenti = @($env:VMCC_FIRMA_ARGOMENTI -split '\s+' | Where-Object { $_ })
}
$global:LASTEXITCODE = $null
try {
    & signtool sign /fd sha256 /tr $env:VMCC_FIRMA_TIMESTAMP /td sha256 @argomenti $File
}
catch {
    [Console]::Error.WriteLine('signtool non e'' riuscito a partire: ' + $_.Exception.Message)
    exit 1
}
if ($null -eq $LASTEXITCODE -or $LASTEXITCODE -ne 0) {
    [Console]::Error.WriteLine("Firma di $File non riuscita (codice di signtool: $LASTEXITCODE).")
    if ($null -eq $LASTEXITCODE) { exit 1 }
    exit $LASTEXITCODE
}
exit 0
