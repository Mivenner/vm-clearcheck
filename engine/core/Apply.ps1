function Test-CCAdmin {
    [CmdletBinding()]
    param()
    if ($env:VMCC_FORCE_NONADMIN -eq '1') { return $false }
    try {
        $id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $pr = New-Object System.Security.Principal.WindowsPrincipal($id)
        return [bool]$pr.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    catch { return $false }
}

function New-CCSessionId {
    $caratteri = 'abcdefghijklmnopqrstuvwxyz0123456789'.ToCharArray()
    $suffisso = -join (1..4 | ForEach-Object { $caratteri[(Get-Random -Maximum $caratteri.Length)] })
    (Get-Date).ToString('yyyyMMdd-HHmmss') + $suffisso
}

function Invoke-CCApply {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Azioni,
        [string]$Descrizione = ''
    )
    $id = New-CCSessionId
    $voci = New-Object System.Collections.ArrayList
    $sessione = [pscustomobject][ordered]@{
        id          = $id
        creata      = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss.fff')
        descrizione = $Descrizione
        voci        = $voci
    }
    Save-CCSession -Sessione $sessione

    foreach ($azione in @($Azioni)) {
        $riavvio = $false
        if ($azione.PSObject.Properties['riavvio']) { $riavvio = [bool]$azione.riavvio }
        $ex = Get-CCExecutor -Tipo ([string]$azione.tipo)
        $voce = [pscustomobject][ordered]@{
            id_azione   = [string]$azione.id
            titolo      = [string]$azione.titolo
            tipo        = [string]$azione.tipo
            reversibile = $(if ($ex) { [bool]$ex.Reversibile } else { $false })
            azione      = $azione
            stato_prima = $null
            esito       = 'in-corso'
            errore      = $null
            ripristinata = $false
            riavvio     = $riavvio
        }
        $null = $voci.Add($voce)
        if ($null -eq $ex) {
            $voce.esito = 'saltato'
            $voce.errore = 'Tipo di azione sconosciuto: ' + [string]$azione.tipo
            Save-CCSession -Sessione $sessione
            continue
        }
        try {
            $voce.stato_prima = & $ex.GetState $azione
            # Lo stato di partenza va su disco prima di toccare il sistema.
            Save-CCSession -Sessione $sessione
            $null = & $ex.Apply $azione
            $voce.esito = 'fatto'
        }
        catch {
            $voce.esito = 'errore'
            $voce.errore = [string]$_.Exception.Message
        }
        Save-CCSession -Sessione $sessione
    }
    $sessione.voci = @($voci)
    $sessione
}

function Invoke-CCRestore {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Sessione,
        [string]$Voce = ''
    )
    $sess = Get-CCSession -Id $Sessione
    if ($null -eq $sess) { throw ('Sessione non trovata: ' + $Sessione) }
    $esiti = @()
    $voci = @($sess.voci)
    if ($Voce) { $voci = @($voci | Where-Object { $_.id_azione -eq $Voce }) }
    if ($Voce -and $voci.Count -eq 0) { throw ('Voce non trovata nella sessione: ' + $Voce) }

    foreach ($v in $voci) {
        $esito = ''
        $errore = $null
        if (-not $v.reversibile) { $esito = 'non-annullabile' }
        elseif ($v.ripristinata) { $esito = 'gia-ripristinata' }
        elseif ($v.esito -ne 'fatto' -and $v.esito -ne 'in-corso') { $esito = 'non-applicata' }
        else {
            $ex = Get-CCExecutor -Tipo ([string]$v.tipo)
            if ($null -eq $ex) {
                $esito = 'errore'
                $errore = 'Esecutore non disponibile: ' + [string]$v.tipo
            }
            else {
                try {
                    $null = & $ex.Restore $v.azione $v.stato_prima
                    $v.ripristinata = $true
                    $esito = 'ripristinata'
                    Save-CCSession -Sessione $sess
                }
                catch {
                    $esito = 'errore'
                    $errore = [string]$_.Exception.Message
                }
            }
        }
        $esiti += [pscustomobject][ordered]@{
            id_azione = $v.id_azione
            titolo    = $v.titolo
            esito     = $esito
            errore    = $errore
        }
    }
    $esiti
}
