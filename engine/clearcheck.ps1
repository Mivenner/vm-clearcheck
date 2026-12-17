# CLI di VM ClearCheck: ogni comando risponde con una busta JSON.
# Codici d'uscita: 0 ok, 1 avvisi, 2 problemi, 3 errore dello strumento.
# Niente [CmdletBinding()] e niente parametri obbligatori o validati: ogni errore (anche un parametro
# mancante o sbagliato) deve finire nel try e uscire con 3 insieme alla busta.
param(
    [string]$Comando,
    [string]$Modalita = 'cliente',
    [string]$Profilo,
    [string]$MisuraPrima,
    [string[]]$Azioni,
    [string]$AzioniFile,
    [string]$Sessione,
    [string]$Voce,
    [string]$Out,
    [string]$Licenza,
    [switch]$Completa,
    [string]$Secondi = '30',
    [string]$Minuti = '5',
    [string]$Intervallo = '30',
    [string]$Cliente = '',
    [string]$Tecnico = '',
    [switch]$Semplice,
    [string]$Fase = '',
    [string]$Livello = 'tecnico',
    # Lingua dei testi del motore (lingue/<codice>.json): vuota o sconosciuta -> italiano.
    [string]$Lingua = 'it'
)

try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { $null = $_ }
$ErrorActionPreference = 'Stop'
# Con powershell.exe -File e l'uscita rediretta, avvisi e barre di avanzamento finirebbero su stdout insieme al
# JSON: si spengono (anche per le funzioni del modulo, che leggono le preferenze globali) e gli avvisi del
# motore arrivano comunque negli 'avvisi' della busta (Write-CCAvviso).
$WarningPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
$global:WarningPreference = 'SilentlyContinue'
$global:ProgressPreference = 'SilentlyContinue'

function ConvertTo-CCInteroCli {
    param([string]$Nome, [string]$Valore)
    $n = 0
    if (-not [int]::TryParse($Valore, [ref]$n) -or $n -lt 0) { throw (Get-CCTesto -Chiave 'cli.parametroIntero' -Valori @{ nome = $Nome; valore = $Valore }) }
    $n
}

# 2 con almeno un CRIT, 1 con almeno un WARN, altrimenti 0 (solo per gli elementi che hanno uno stato).
function Get-CCCodiceDiagnosi {
    param($Elementi)
    $con = @($Elementi | Where-Object { $null -ne $_ -and $null -ne $_.PSObject.Properties['stato'] })
    if (@($con | Where-Object { $_.stato -eq 'CRIT' }).Count -gt 0) { return 2 }
    if (@($con | Where-Object { $_.stato -eq 'WARN' }).Count -gt 0) { return 1 }
    0
}

function Get-CCCodiceRete {
    param($Misura)
    $rete = $null
    if ($null -ne $Misura -and $null -ne $Misura.PSObject.Properties['rete']) { $rete = $Misura.rete }
    if ($null -eq $rete) { return 0 }
    if ([int]$rete.critici -gt 0) { return 2 }
    if ([int]$rete.avvisi -gt 0) { return 1 }
    0
}

# Progresso reale della misura: una riga JSON compatta su stdout per ogni
# confine di area, prima della busta finale (che resta invariata). Il flush
# fa arrivare la riga subito a chi legge stdout riga per riga.
$progressoMisura = {
    param($Area, $Stato, $Valori)
    try {
        $riga = [ordered]@{ progresso = $true; area = [string]$Area; stato = [string]$Stato; valori = $Valori }
        [Console]::Out.WriteLine(($riga | ConvertTo-Json -Depth 5 -Compress))
        [Console]::Out.Flush()
    }
    catch { $null = $_ }
}

function Read-CCProfiloCli {
    param([string]$Percorso)
    $prof = [pscustomobject]@{ etichette = @(); sintomi = @() }
    if ($Percorso) { $prof = @(Read-CCJson -Percorso $Percorso)[0] }
    $prof
}

$codice = 0
$nomeComando = $Comando
if ([string]::IsNullOrWhiteSpace($nomeComando)) { $nomeComando = '(nessuno)' }
try {
    Import-Module (Join-Path $PSScriptRoot 'VMClearCheck.psd1') -Force -DisableNameChecking
    $null = Set-CCLingua -Codice $Lingua
    if ([string]::IsNullOrWhiteSpace($Comando)) { $nomeComando = Get-CCTesto -Chiave 'cli.nessunComando' }
    if ($PSVersionTable.PSEdition -ne 'Core') { $env:PSModulePath = Get-CCPercorsoModuliDesktop -Percorso $env:PSModulePath }
    if ($args.Count -gt 0) { throw (Get-CCTesto -Chiave 'cli.parametroNonRiconosciuto' -Valori @{ parametri = ($args -join ' ') }) }
    # -Out va controllato per primo: un valore non valido ferma tutto e non crea nessun file.
    if ($PSBoundParameters.ContainsKey('Out')) {
        Set-CCUscita -Id $Out
    }
    if ([string]::IsNullOrWhiteSpace($Comando)) { throw (Get-CCTesto -Chiave 'cli.mancaComando') }
    $Modalita = $Modalita.ToLowerInvariant()
    if (@('cliente', 'casa', 'tecnico') -notcontains $Modalita) { throw (Get-CCTesto -Chiave 'cli.modalitaNonValida' -Valori @{ modalita = $Modalita }) }
    # -Fase ammette solo prima o dopo (vuoto = riconoscimento automatico); controllata qui per uscire con 3 e la busta.
    $Fase = ([string]$Fase).ToLowerInvariant()
    if (@('', 'prima', 'dopo') -notcontains $Fase) { throw (Get-CCTesto -Chiave 'cli.faseNonValida' -Valori @{ fase = $Fase }) }
    # -Livello (importa-licenza): casa o tecnico; controllato qui per uscire con 3 e la busta.
    $Livello = ([string]$Livello).ToLowerInvariant()
    if (@('casa', 'tecnico') -notcontains $Livello) { throw (Get-CCTesto -Chiave 'cli.livelloNonValido' -Valori @{ livello = $Livello }) }
    $nSecondi = ConvertTo-CCInteroCli -Nome 'Secondi' -Valore $Secondi
    $nMinuti = ConvertTo-CCInteroCli -Nome 'Minuti' -Valore $Minuti
    $nIntervallo = ConvertTo-CCInteroCli -Nome 'Intervallo' -Valore $Intervallo
    # Liste separate da virgola (come lo script rete): -Azioni a,b  ->  @('a','b')
    if ($Azioni) { $Azioni = @($Azioni | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
    # Oppure da un file (l'app lo usa sempre: con l'UAC la riga di comando ha un limite).
    if ($PSBoundParameters.ContainsKey('AzioniFile')) {
        if ($Azioni) { throw (Get-CCTesto -Chiave 'cli.azioniEFile') }
        try { $Azioni = @(Read-CCElencoAzioni -Percorso $AzioniFile) }
        catch { throw (Get-CCTesto -Chiave 'cli.elencoAzioniNonValido' -Valori @{ errore = [string]$_.Exception.Message }) }
    }

    switch ($Comando) {
        'versione' {
            $win = ''
            try { $win = [string][System.Environment]::OSVersion.Version } catch { $win = '' }
            Write-CCEnvelope -Comando $Comando -Dati ([ordered]@{
                    versione   = (Get-CCVersion)
                    powershell = [string]$PSVersionTable.PSVersion
                    windows    = $win
                })
        }
        'domande' { Write-CCEnvelope -Comando $Comando -Dati @(Get-CCQuestions) }
        'profilo-auto' { Write-CCEnvelope -Comando $Comando -Dati (Get-CCAutoProfile) }
        'profilo-salvato' { Write-CCEnvelope -Comando $Comando -Dati (Get-CCProfiloUsoSalvato) }
        'profilo-salva' {
            $datiProfilo = Read-CCProfiloCli -Percorso $Profilo
            Write-CCEnvelope -Comando $Comando -Dati (Save-CCProfiloUso -Dati $datiProfilo)
        }
        'programmi' {
            $el = @(Get-CCInstalledApps)
            Write-CCEnvelope -Comando $Comando -Dati $el
            $codice = Get-CCCodiceDiagnosi -Elementi $el
        }
        'avvio' {
            $el = @(Get-CCStartupItems)
            Write-CCEnvelope -Comando $Comando -Dati $el
            $codice = Get-CCCodiceDiagnosi -Elementi $el
        }
        'registro' {
            $el = @(Get-CCRegistroSegnalazioni)
            Write-CCEnvelope -Comando $Comando -Dati $el
            $codice = Get-CCCodiceDiagnosi -Elementi $el
        }
        'pulizia' {
            $el = @(Get-CCCleanupTargets)
            Write-CCEnvelope -Comando $Comando -Dati $el
            $codice = Get-CCCodiceDiagnosi -Elementi $el
        }
        'misura' {
            $mis = Get-CCMeasure -Secondi $nSecondi -Progresso $progressoMisura
            Write-CCEnvelope -Comando $Comando -Dati $mis
            $codice = Get-CCCodiceRete -Misura $mis
        }
        'punteggio' {
            $mis = Get-CCMeasure -Secondi $nSecondi -Progresso $progressoMisura
            $pun = Get-CCScore -Misura $mis
            Write-CCEnvelope -Comando $Comando -Dati ([ordered]@{ misura = $mis; punteggio = $pun.punteggio; penalita = @($pun.penalita) })
            $codice = Get-CCCodiceRete -Misura $mis
        }
        'consigli' {
            $el = @(Get-CCOldPcAdvice)
            Write-CCEnvelope -Comando $Comando -Dati $el
            $codice = Get-CCCodiceDiagnosi -Elementi $el
        }
        'salute' {
            if (-not (Test-CCAdmin)) { throw (Get-CCTesto -Chiave 'cli.saluteServeAdmin') }
            $sal = Get-CCSaluteDischi
            Write-CCEnvelope -Comando $Comando -Dati $sal
            $codice = Get-CCCodiceDiagnosi -Elementi @($sal.dischi | ForEach-Object { @($_.risultati) })
        }
        'migrazione' {
            if (-not (Test-CCAdmin)) { throw (Get-CCTesto -Chiave 'cli.saluteServeAdmin') }
            $mig = Get-CCMigrazione -Fase $Fase
            Write-CCEnvelope -Comando $Comando -Dati $mig
            $codice = Get-CCCodiceDiagnosi -Elementi @($mig.controlli)
        }
        'misura-dopo' {
            # Senza -Sessione misura tutte le sessioni in attesa (e' come la lancia l'attivita' programmata).
            if ($Sessione) { Assert-CCSessionId -Id $Sessione }
            Write-CCEnvelope -Comando $Comando -Dati (Invoke-CCAfterRebootMeasure -Sessione $Sessione -Secondi $nSecondi)
        }
        'rete' {
            $diag = Invoke-CCNetDiagnosi -Completa:$Completa
            Write-CCEnvelope -Comando $Comando -Dati $diag
            $codice = Get-CCCodiceDiagnosi -Elementi @($diag.risultati)
        }
        'monitora' {
            $mon = Invoke-CCNetMonitor -Minuti $nMinuti -Intervallo $nIntervallo
            Write-CCEnvelope -Comando $Comando -Dati $mon
            $codice = Get-CCCodiceDiagnosi -Elementi @($mon.risultati)
        }
        'piano' {
            $prof = Read-CCProfiloCli -Percorso $Profilo
            $avvisiPiano = New-Object System.Collections.ArrayList
            $piano = @(Get-CCPlan -Profilo $prof -Modalita $Modalita -Avvisi $avvisiPiano)
            $avvisi = @($avvisiPiano | ForEach-Object { [string]$_ })
            if (@($piano | Where-Object { $_.hkcu }).Count -gt 0) {
                $a = Get-CCAvvisoUtente
                if ($a) { $avvisi += $a }
            }
            Write-CCEnvelope -Comando $Comando -Dati $piano -Avvisi $avvisi
        }
        'applica' {
            if (-not (Test-CCAdmin)) { throw (Get-CCTesto -Chiave 'cli.applicaServeAdmin') }
            if (-not $Azioni -or @($Azioni).Count -eq 0) { throw (Get-CCTesto -Chiave 'cli.mancanoAzioni') }
            # Da amministratore la cartella dati (sessioni e stato di ripristino) deve essere protetta.
            Assert-CCDataDirProtetta
            $prof = Read-CCProfiloCli -Percorso $Profilo
            $avvisiPiano = New-Object System.Collections.ArrayList
            $escluse = New-Object System.Collections.ArrayList
            $piano = @(Get-CCPlan -Profilo $prof -Modalita $Modalita -ConAzione -Avvisi $avvisiPiano -Escluse $escluse)
            $scelte = @()
            $sconosciute = @()
            $saltate = @()
            $visti = @{}
            foreach ($idAzione in @($Azioni)) {
                $chiave = $idAzione.ToLowerInvariant()
                if ($visti.ContainsKey($chiave)) { continue }
                $visti[$chiave] = $true
                $trovate = @($piano | Where-Object { $_.id -eq $idAzione })
                if ($trovate.Count -gt 0) { $scelte += $trovate[0]; continue }
                # Nota ma gia' a posto/non applicabile in questo contesto (es. hive
                # amministratore diverso): si salta e si dichiara col titolo.
                # Sconosciuta: errore duro, nessuna modifica (richiesta manomessa).
                $nota = @($escluse | Where-Object { $_.id -eq $idAzione })
                if ($nota.Count -gt 0) { $saltate += $nota[0] } else { $sconosciute += $idAzione }
            }
            if ($sconosciute.Count -gt 0) { throw (Get-CCTesto -Chiave 'cli.azioniSconosciute') }
            $avvisi = @($avvisiPiano | ForEach-Object { [string]$_ })
            # Avviso utente diverso PRIMA di applicare qualsiasi modifica.
            $a = Get-CCAvvisoUtente
            if ($a -and (@($scelte | Where-Object { $_.hkcu }).Count -gt 0 -or $saltate.Count -gt 0)) { $avvisi += $a }
            if ($saltate.Count -gt 0) {
                $avvisi += (Get-CCTesto -Chiave 'cli.azioniSaltate' -Valori @{ titoli = (@($saltate | ForEach-Object { $_.titolo }) -join '; ') })
            }
            # Misura "prima": quella che l'app ha mostrato (-MisuraPrima, dati non fidati: Read-CCMisuraPrima la
            # ricostruisce solo con numeri), altrimenti quella salvata nelle ultime 2 ore, altrimenti se ne fa una.
            $mis = $null
            if ($PSBoundParameters.ContainsKey('MisuraPrima')) {
                try { $mis = Read-CCMisuraPrima -Percorso $MisuraPrima -Ore 2 }
                catch { $avvisi += (Get-CCTesto -Chiave 'cli.misuraPrimaNonValida' -Valori @{ errore = [string]$_.Exception.Message }) }
            }
            if ($null -eq $mis) { $mis = Get-CCMisuraRecente -Ore 2 }
            if ($null -eq $mis) { $mis = Get-CCMeasure -Secondi $nSecondi }
            $descrizione = Get-CCTesto -Chiave 'cli.descrizioneApplica' -Valori @{ azioni = (@($scelte | ForEach-Object { $_.id }) -join ', ') }
            # Con -Out (GUID gia' controllato) l'app segue l'avanzamento e puo' fermare tra una modifica e l'altra.
            $sess = Invoke-CCApply -Azioni @($scelte | ForEach-Object { $_.azione }) -Descrizione $descrizione -PuntoRipristino -MisuraPrima $mis -Lavoro ([string]$Out)
            # Il profilo usato per il piano resta nella sessione; senza -Profilo lo si dice.
            $sess | Add-Member -NotePropertyName profilo -NotePropertyValue $prof -Force
            $sess | Add-Member -NotePropertyName saltate -NotePropertyValue @($saltate | ForEach-Object { [ordered]@{ id = $_.id; titolo = $_.titolo; motivo = 'gia-a-posto' } }) -Force
            if (-not $Profilo) { $avvisi += (Get-CCTesto -Chiave 'cli.nessunProfilo') }
            # Misura "dopo": al prossimo accesso se serve il riavvio (o e' cambiato un servizio o l'avvio), altrimenti subito.
            $avvisi += @(Complete-CCMisuraDopo -Sessione $sess -Secondi ([math]::Min($nSecondi, 5)))
            Write-CCEnvelope -Comando $Comando -Dati $sess -Avvisi $avvisi
            if (@($sess.voci | Where-Object { $_.esito -ne 'fatto' }).Count -gt 0) { $codice = 1 }
        }
        'ripristina' {
            if (-not $Sessione) { throw (Get-CCTesto -Chiave 'cli.mancaSessione') }
            Assert-CCSessionId -Id $Sessione
            if (-not (Test-CCAdmin)) { throw (Get-CCTesto -Chiave 'cli.ripristinaServeAdmin') }
            Assert-CCDataDirProtetta
            $esiti = @(Invoke-CCRestore -Sessione $Sessione -Voce $Voce)
            Write-CCEnvelope -Comando $Comando -Dati $esiti
            if (@($esiti | Where-Object { $_.esito -eq 'errore' }).Count -gt 0) { $codice = 1 }
        }
        'importa-licenza' {
            if (-not (Test-CCAdmin)) { throw (Get-CCTesto -Chiave 'cli.licenzaServeAdmin') }
            $dest = Import-CCLicenza -Percorso $Licenza -Nome "$Livello.lic"
            Write-CCEnvelope -Comando $Comando -Dati ([ordered]@{ percorso = $dest })
        }
        'sessioni' {
            $elencoAvvisi = New-Object System.Collections.ArrayList
            $storico = @(Get-CCStorico -Avvisi $elencoAvvisi)
            $testi = @($elencoAvvisi | ForEach-Object { [string]$_ })
            Write-CCEnvelope -Comando $Comando -Dati ([ordered]@{ sessioni = $storico; avvisi = $testi }) -Avvisi $testi
        }
        'report' {
            if (-not $Sessione) { throw (Get-CCTesto -Chiave 'cli.mancaSessione') }
            Assert-CCSessionId -Id $Sessione
            # Il report si salva nella cartella dati, che senza amministratore non si crea e non si scrive.
            if (-not (Test-CCAdmin)) { throw (Get-CCTesto -Chiave 'cli.reportServeAdmin') }
            Assert-CCDataDirProtetta
            Write-CCEnvelope -Comando $Comando -Dati (New-CCReport -Sessione $Sessione -Cliente $Cliente -Tecnico $Tecnico -Semplice:$Semplice)
        }
        'report-diagnosi' {
            # Stesso controllo e stesso messaggio di 'report': la sessione e il report vanno nella cartella dati.
            if (-not (Test-CCAdmin)) { throw (Get-CCTesto -Chiave 'cli.reportServeAdmin') }
            Assert-CCDataDirProtetta
            Write-CCEnvelope -Comando $Comando -Dati (Invoke-CCReportDiagnosi -Cliente $Cliente -Tecnico $Tecnico -Semplice:$Semplice -Secondi $nSecondi)
        }
        default {
            Write-CCEnvelope -Comando $Comando -Dati $null -Errori @((Get-CCTesto -Chiave 'cli.comandoSconosciuto' -Valori @{ comando = $Comando }))
            $codice = 3
        }
    }
}
catch {
    $msg = [string]$_.Exception.Message
    try { Write-CCEnvelope -Comando $nomeComando -Dati $null -Errori @((Get-CCTesto -Chiave 'cli.erroreStrumento' -Valori @{ errore = $msg })) }
    catch { [Console]::Out.WriteLine('{"strumento":"VM ClearCheck","ok":false,"errori":["errore dello strumento"]}') }
    $codice = 3
}
exit $codice
