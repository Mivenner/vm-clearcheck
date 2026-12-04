[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Comando,
    [ValidateSet('cliente', 'tecnico')][string]$Modalita = 'cliente',
    [string]$Profilo,
    [string[]]$Azioni,
    [string]$Sessione,
    [string]$Voce,
    [string]$Out,
    [switch]$Completa,
    [int]$Secondi = 30,
    [int]$Minuti = 5,
    [int]$Intervallo = 30
)

try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { $null = $_ }
$ErrorActionPreference = 'Stop'

# Liste separate da virgola (come lo script rete): -Azioni a,b  ->  @('a','b')
if ($Azioni) { $Azioni = @($Azioni | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }

$codice = 0
try {
    Import-Module (Join-Path $PSScriptRoot 'VMClearCheck.psd1') -Force -DisableNameChecking
    switch ($Comando) {
        'versione' {
            $win = ''
            try { $win = [string][System.Environment]::OSVersion.Version } catch { $win = '' }
            Write-CCEnvelope -Comando $Comando -Dati ([ordered]@{
                    versione   = '0.1.0'
                    powershell = [string]$PSVersionTable.PSVersion
                    windows    = $win
                })
        }
        'domande' { Write-CCEnvelope -Comando $Comando -Dati @(Get-CCQuestions) }
        'profilo-auto' { Write-CCEnvelope -Comando $Comando -Dati (Get-CCAutoProfile) }
        'programmi' { Write-CCEnvelope -Comando $Comando -Dati @(Get-CCInstalledApps) }
        'avvio' { Write-CCEnvelope -Comando $Comando -Dati @(Get-CCStartupItems) }
        'pulizia' { Write-CCEnvelope -Comando $Comando -Dati @(Get-CCCleanupTargets) }
        'misura' { Write-CCEnvelope -Comando $Comando -Dati (Get-CCMeasure -Secondi $Secondi) }
        'punteggio' {
            $mis = Get-CCMeasure -Secondi $Secondi
            $pun = Get-CCScore -Misura $mis
            Write-CCEnvelope -Comando $Comando -Dati ([ordered]@{ misura = $mis; punteggio = $pun.punteggio; penalita = @($pun.penalita) })
        }
        'consigli' { Write-CCEnvelope -Comando $Comando -Dati @(Get-CCOldPcAdvice) }
        'misura-dopo' {
            if (-not $Sessione) { throw 'Manca -Sessione.' }
            Write-CCEnvelope -Comando $Comando -Dati (Invoke-CCAfterRebootMeasure -Sessione $Sessione -Secondi $Secondi)
        }
        'rete' {
            $diag = Invoke-CCNetDiagnosi -Completa:$Completa
            $crit = @($diag.risultati | Where-Object { $_.stato -eq 'CRIT' }).Count
            $avv = @($diag.risultati | Where-Object { $_.stato -eq 'WARN' }).Count
            Write-CCEnvelope -Comando $Comando -Dati $diag
            if ($crit -gt 0) { $codice = 2 } elseif ($avv -gt 0) { $codice = 1 }
        }
        'monitora' {
            $mon = Invoke-CCNetMonitor -Minuti $Minuti -Intervallo $Intervallo
            $crit = @($mon.risultati | Where-Object { $_.stato -eq 'CRIT' }).Count
            $avv = @($mon.risultati | Where-Object { $_.stato -eq 'WARN' }).Count
            Write-CCEnvelope -Comando $Comando -Dati $mon
            if ($crit -gt 0) { $codice = 2 } elseif ($avv -gt 0) { $codice = 1 }
        }
        'piano' {
            $prof = [pscustomobject]@{ etichette = @(); sintomi = @() }
            if ($Profilo) { $prof = @(Read-CCJson -Percorso $Profilo)[0] }
            Write-CCEnvelope -Comando $Comando -Dati @(Get-CCPlan -Profilo $prof -Modalita $Modalita)
        }
        default {
            Write-CCEnvelope -Comando $Comando -Dati $null -Errori @("Comando sconosciuto: $Comando")
            $codice = 3
        }
    }
}
catch {
    $msg = [string]$_.Exception.Message
    try { Write-CCEnvelope -Comando $Comando -Dati $null -Errori @("Errore dello strumento: $msg") }
    catch { [Console]::Out.WriteLine('{"strumento":"VM ClearCheck","ok":false,"errori":["errore dello strumento"]}') }
    $codice = 3
}
exit $codice
