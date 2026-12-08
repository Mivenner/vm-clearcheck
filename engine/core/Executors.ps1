$script:CCExecutors = @{}

function Register-CCExecutor {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Tipo,
        [Parameter(Mandatory)][scriptblock]$GetState,
        [Parameter(Mandatory)][scriptblock]$Apply,
        [Parameter(Mandatory)][scriptblock]$Restore,
        [Parameter(Mandatory)][bool]$Reversibile,
        [scriptblock]$IsDone = $null,
        [scriptblock]$Esiste = $null
    )
    $script:CCExecutors[$Tipo] = [pscustomobject]@{
        Tipo        = $Tipo
        GetState    = $GetState
        Apply       = $Apply
        Restore     = $Restore
        Reversibile = $Reversibile
        IsDone      = $IsDone
        Esiste      = $Esiste
    }
}

function Unregister-CCExecutor {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tipo)
    $script:CCExecutors.Remove($Tipo)
}

function Get-CCExecutor {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tipo)
    if ($script:CCExecutors.ContainsKey($Tipo)) { return $script:CCExecutors[$Tipo] }
    $null
}

function ConvertTo-CCDword {
    param($Valore)
    $n = [int64]$Valore
    if ($n -gt 2147483647) { $n = $n - 4294967296 }
    [int]$n
}

# Numero di build di Windows; nei test si forza con $script:CCBuildFinta.
function Get-CCBuildWindows {
    if ($null -ne $script:CCBuildFinta) { return [int]$script:CCBuildFinta }
    [int][Environment]::OSVersion.Version.Build
}

# Esecutore 'registro': parametri { chiave, nome, valore, tipo: 'DWord'|'String', build_minima? }.
# Stato = valore attuale oppure $null se il valore non esiste; ripristino di $null = rimozione.
Register-CCExecutor -Tipo 'registro' -Reversibile $true `
    -GetState {
        param($Azione)
        $p = $Azione.parametri
        if (-not (Test-Path -LiteralPath $p.chiave)) { return $null }
        $voce = Get-ItemProperty -LiteralPath $p.chiave -ErrorAction SilentlyContinue
        if ($null -eq $voce) { return $null }
        $prop = $voce.PSObject.Properties[[string]$p.nome]
        if ($null -eq $prop) { return $null }
        $prop.Value
    } `
    -Apply {
        param($Azione)
        $p = $Azione.parametri
        if (-not (Test-Path -LiteralPath $p.chiave)) { $null = New-Item -Path $p.chiave -Force -ErrorAction Stop }
        if ($p.tipo -eq 'String') { $val = [string]$p.valore } else { $val = ConvertTo-CCDword $p.valore }
        try {
            $null = Set-ItemProperty -LiteralPath $p.chiave -Name $p.nome -Value $val -Type $p.tipo -ErrorAction Stop
        }
        catch [System.UnauthorizedAccessException], [System.Security.SecurityException] {
            # Alcune versioni di Windows proteggono il valore (per esempio TaskbarDa dei widget).
            throw "Windows non permette di cambiare questa impostazione su questa versione"
        }
    } `
    -Restore {
        param($Azione, $Stato)
        $p = $Azione.parametri
        if ($null -eq $Stato) {
            if (Test-Path -LiteralPath $p.chiave) {
                Remove-ItemProperty -LiteralPath $p.chiave -Name $p.nome -ErrorAction SilentlyContinue
            }
            return
        }
        if (-not (Test-Path -LiteralPath $p.chiave)) { $null = New-Item -Path $p.chiave -Force -ErrorAction Stop }
        if ($p.tipo -eq 'String') { $val = [string]$Stato } else { $val = ConvertTo-CCDword $Stato }
        $null = Set-ItemProperty -LiteralPath $p.chiave -Name $p.nome -Value $val -Type $p.tipo -ErrorAction Stop
    } `
    -Esiste {
        param($Azione)
        $par = $Azione.parametri
        if ($null -ne $par -and $par.PSObject.Properties['build_minima']) {
            if ((Get-CCBuildWindows) -lt [int]$par.build_minima) { return $false }
        }
        $true
    } `
    -IsDone {
        param($Azione, $Stato)
        if ($null -eq $Stato) { return $false }
        if ($Azione.parametri.tipo -eq 'String') { return ([string]$Stato -eq [string]$Azione.parametri.valore) }
        (ConvertTo-CCDword $Stato) -eq (ConvertTo-CCDword $Azione.parametri.valore)
    }
