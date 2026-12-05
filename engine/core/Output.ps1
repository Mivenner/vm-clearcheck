# Unica fonte della versione del motore: il manifesto VMClearCheck.psd1 deve coincidere (c'e' un test).
$script:CCVersione = '0.1.0'

function Get-CCVersion {
    [CmdletBinding()]
    param()
    $script:CCVersione
}

# Avvisi raccolti durante il comando: finiscono negli 'avvisi' della busta JSON. Write-Warning da solo non basta:
# con powershell.exe -File e l'uscita rediretta, gli avvisi finirebbero mescolati al JSON su stdout.
$script:CCAvvisiRaccolti = New-Object System.Collections.ArrayList

function Write-CCAvviso {
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Testo)
    if (-not $Testo) { return }
    if ($script:CCAvvisiRaccolti -notcontains $Testo) { $null = $script:CCAvvisiRaccolti.Add($Testo) }
    Write-Warning $Testo
}

function Get-CCAvvisiRaccolti {
    [CmdletBinding()]
    param()
    @($script:CCAvvisiRaccolti | ForEach-Object { [string]$_ })
}

function Clear-CCAvvisiRaccolti {
    [CmdletBinding()]
    param()
    $script:CCAvvisiRaccolti.Clear()
}

function New-CCResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Categoria,
        [Parameter(Mandatory)][string]$Titolo,
        [Parameter(Mandatory)][ValidateSet('OK', 'INFO', 'WARN', 'CRIT', 'NA')][string]$Stato,
        [Parameter(Mandatory)][string]$Messaggio,
        [string]$Dettagli = '',
        [string]$Azione = ''
    )
    [pscustomobject][ordered]@{
        categoria = $Categoria
        titolo    = $Titolo
        stato     = $Stato
        messaggio = $Messaggio
        dettagli  = $Dettagli
        azione    = $Azione
    }
}

function Write-CCEnvelope {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Comando,
        $Dati = $null,
        [string[]]$Errori = @(),
        [string[]]$Avvisi = @()
    )
    $errs = @($Errori | Where-Object { $_ })
    $avvs = New-Object System.Collections.ArrayList
    foreach ($a in @(@($Avvisi) + @(Get-CCAvvisiRaccolti))) {
        if ($a -and $avvs -notcontains [string]$a) { $null = $avvs.Add([string]$a) }
    }
    $avvs = @($avvs)
    $busta = [ordered]@{
        strumento = 'VM ClearCheck'
        versione  = $script:CCVersione
        comando   = $Comando
        ok        = ($errs.Count -eq 0)
        dati      = $Dati
        errori    = $errs
        avvisi    = $avvs
    }
    $json = ConvertTo-Json -InputObject $busta -Depth 10
    [Console]::Out.WriteLine($json)
}
