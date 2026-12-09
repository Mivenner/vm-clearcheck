# Unica fonte della versione del motore: il manifesto VMClearCheck.psd1 deve coincidere (c'e' un test).
$script:CCVersione = '0.5.3'

function Get-CCVersion {
    [CmdletBinding()]
    param()
    $script:CCVersione
}

# Se powershell.exe (5.1) parte da un processo di PowerShell 7, eredita un PSModulePath con le cartelle dei
# moduli di PowerShell 7: il caricamento automatico prende quelle versioni (per esempio Set-Acl da
# Microsoft.PowerShell.Security) e fallisce. Si tolgono le voci sotto una cartella '\PowerShell\'
# (quelle di Windows PowerShell stanno sotto '\WindowsPowerShell\' e restano).
function Get-CCPercorsoModuliDesktop {
    param([string]$Percorso)
    if ([string]::IsNullOrEmpty($Percorso)) { return $Percorso }
    $voci = @($Percorso -split ';' | Where-Object {
            $v = $_.TrimEnd('\') + '\'
            $_ -ne '' -and $v -notmatch '\\PowerShell\\'
        })
    $voci -join ';'
}

# Avvisi raccolti durante il comando: finiscono negli 'avvisi' della busta JSON. Write-Warning da solo non basta:
# con powershell.exe -File e l'uscita rediretta, gli avvisi finirebbero mescolati al JSON su stdout.
$script:CCAvvisiRaccolti = New-Object System.Collections.ArrayList

# GUID di -Out: se impostato, Write-CCEnvelope scrive la busta anche in uscite\<guid>.json.
$script:CCUscitaId = ''

function Set-CCUscita {
    [CmdletBinding()]
    param([string]$Id = '')
    if ($Id -and -not (Test-CCUscitaId -Id $Id)) { throw (Get-CCTesto -Chiave 'comune.outNonValido') }
    $script:CCUscitaId = $Id
}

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
        [string]$Azione = '',
        # Codice stabile per l'app (es. 'disco_quasi_pieno'): la proprieta' compare solo se valorizzato.
        [string]$Codice = ''
    )
    $voce = [pscustomobject][ordered]@{
        categoria = $Categoria
        titolo    = $Titolo
        stato     = $Stato
        messaggio = $Messaggio
        dettagli  = $Dettagli
        azione    = $Azione
    }
    if ($Codice) { $voce | Add-Member -NotePropertyName codice -NotePropertyValue $Codice }
    $voce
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
    # Prima la busta su stdout, poi (se richiesto con -Out) su file; un errore di scrittura non rovina l'uscita.
    if ($script:CCUscitaId) {
        try { Write-CCUscitaFile -Id $script:CCUscitaId -Json $json }
        catch { [Console]::Error.WriteLine((Get-CCTesto -Chiave 'output.bustaNonScritta' -Valori @{ errore = [string]$_.Exception.Message })) }
    }
}
