$script:CCVersione = '0.1.0'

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
        [string[]]$Errori = @()
    )
    $errs = @($Errori | Where-Object { $_ })
    $busta = [ordered]@{
        strumento = 'VM ClearCheck'
        versione  = $script:CCVersione
        comando   = $Comando
        ok        = ($errs.Count -eq 0)
        dati      = $Dati
        errori    = $errs
    }
    $json = ConvertTo-Json -InputObject $busta -Depth 10
    [Console]::Out.WriteLine($json)
}
