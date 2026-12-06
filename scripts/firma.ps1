# Firma di un file per Tauri (bundle.windows.signCommand). Parametro: il percorso del file.
# Di base non firma e non fallisce: la prima versione esce non firmata. Per attivare la firma
# imposta i segreti VMCC_FIRMA=1, VMCC_FIRMA_TIMESTAMP e VMCC_FIRMA_ARGOMENTI (vedi README).
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$File
)

if ($env:VMCC_FIRMA -ne '1') {
    Write-Host "Firma non configurata: $File non firmato."
    exit 0
}

$argomenti = @()
if ($env:VMCC_FIRMA_ARGOMENTI) {
    # Gli argomenti del certificato o di Azure Artifact Signing, separati da spazi.
    $argomenti = @($env:VMCC_FIRMA_ARGOMENTI -split '\s+' | Where-Object { $_ })
}
& signtool sign /fd sha256 /tr $env:VMCC_FIRMA_TIMESTAMP /td sha256 @argomenti $File
exit $LASTEXITCODE
