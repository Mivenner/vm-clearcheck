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
    (Get-Date).ToString('yyyyMMdd-HHmmss') + '-' + $suffisso
}

# Le azioni che scrivono in HKCU vanno nell'hive dell'utente che esegue, non di chi sta davanti al PC.
function Test-CCAzioneHkcu {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Azione)
    $par = $Azione.parametri
    if ($null -eq $par) { return $false }
    switch ([string]$Azione.tipo) {
        'registro' { return [bool]([string]$par.chiave -match '(?i)^(HKCU|HKEY_CURRENT_USER)(:|\\|$)') }
        'avvio-run' { return ([string]$par.radice -eq 'HKCU') }
        'registro-elimina' { return ([string]$par.radice -eq 'HKCU') }
        # Anche le app dello Store e la pulizia dei file dell'utente valgono per chi esegue.
        'appx' { return $true }
        'pulizia' { return (@('temp-utente', 'miniature', 'dump', 'cestino') -contains [string]$par.bersaglio) }
        default { return $false }
    }
}

# Proprietario di explorer.exe nella sessione attiva (l'utente davanti al PC), oppure $null se non si sa.
function Get-CCUtenteInterattivo {
    [CmdletBinding()]
    param()
    $console = $null
    try { $console = [string](Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).UserName } catch { $console = $null }
    $proprietari = @()
    try {
        foreach ($p in @(Get-CimInstance -ClassName Win32_Process -Filter "Name='explorer.exe'" -ErrorAction Stop)) {
            $o = Invoke-CimMethod -InputObject $p -MethodName GetOwner -ErrorAction Stop
            if ($o -and $o.User) { $proprietari += ([string]$o.Domain + '\' + [string]$o.User) }
        }
    }
    catch { $proprietari = @() }
    if ($proprietari.Count -eq 0) { return $console }
    if ($proprietari.Count -gt 1 -and $console) {
        foreach ($x in $proprietari) { if ($x -ieq $console) { return $x } }
    }
    $proprietari[0]
}

function Get-CCAvvisoUtente {
    [CmdletBinding()]
    param()
    $attivo = $null
    try { $attivo = Get-CCUtenteInterattivo } catch { $attivo = $null }
    if ([string]::IsNullOrWhiteSpace([string]$attivo)) { return $null }
    $io = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    if ([string]$attivo -ieq $io) { return $null }
    Get-CCTesto -Chiave 'apply.avvisoUtente' -Valori @{ io = $io; attivo = [string]$attivo }
}

$script:CCLimitePuntoRipristinoMs = 180000

# Lancia un programma con un limite di tempo. Uscita e errori sono letti in modo asincrono, cosi' un figlio
# che scrive tanto non resta bloccato. Scaduto il tempo il processo viene chiuso e le righe sono scartate.
function Invoke-CCProcessoConLimite {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$File,
        [string]$Argomenti = '',
        [Parameter(Mandatory)][int]$Millisecondi
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $File
    $psi.Arguments = $Argomenti
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $psi.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false)
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    $null = $p.Start()
    $tOut = $p.StandardOutput.ReadToEndAsync()
    $tErr = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($Millisecondi)) {
        try { $p.Kill() } catch { $null = $_ }
        try { $null = $p.WaitForExit(2000) } catch { $null = $_ }
        try { $p.Dispose() } catch { $null = $_ }
        return [pscustomobject]@{ scaduto = $true; righe = @() }
    }
    # Fine del processo: si aspetta anche la fine dei flussi (con un tetto, se un nipote tiene aperta la pipe).
    try { $null = [System.Threading.Tasks.Task]::WaitAll(@($tOut, $tErr), 5000) } catch { $null = $_ }
    $testo = ''
    if ($tOut.IsCompleted -and -not $tOut.IsFaulted) { $testo += $tOut.Result }
    if ($tErr.IsCompleted -and -not $tErr.IsFaulted) { $testo += "`n" + $tErr.Result }
    try { $p.Dispose() } catch { $null = $_ }
    $righe = @(($testo -split "[\r\n]+") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    [pscustomobject]@{ scaduto = $false; righe = $righe }
}

# Punto di ripristino di Windows. Checkpoint-Computer non esiste in PowerShell 7: si passa sempre da Windows PowerShell.
function New-CCRestorePoint {
    [CmdletBinding()]
    param([int]$Millisecondi = $script:CCLimitePuntoRipristinoMs)
    if (-not (Test-CCAdmin)) { return [pscustomobject]@{ ok = $false; motivo = (Get-CCTesto -Chiave 'apply.puntoRipristino.serveAdmin') } }
    $copione = @'
$w = $null
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { $null = $_ }
try {
    Checkpoint-Computer -Description 'VM ClearCheck' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningVariable w -WarningAction SilentlyContinue
    if ($w) { 'ERR:' + (($w | ForEach-Object { [string]$_ }) -join ' ') } else { 'OK' }
}
catch { 'ERR:' + $_.Exception.Message }
'@
    $cod = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($copione))
    $exe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $exe)) { $exe = 'powershell.exe' }
    $r = Invoke-CCProcessoConLimite -File $exe -Argomenti "-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $cod" -Millisecondi $Millisecondi
    if ($r.scaduto) { return [pscustomobject]@{ ok = $false; motivo = (Get-CCTesto -Chiave 'apply.puntoRipristino.scaduto') } }
    # Solo le righe del copione (OK / ERR:): stderr di powershell.exe puo' aggiungere righe CLIXML in coda.
    $righe = @(@($r.righe) | Where-Object { $_ -match '^(OK|ERR:)' })
    if ($righe.Count -eq 0) { return [pscustomobject]@{ ok = $false; motivo = (Get-CCTesto -Chiave 'apply.puntoRipristino.senzaRisposta') } }
    $ultima = $righe[$righe.Count - 1]
    if ($ultima -eq 'OK') { return [pscustomobject]@{ ok = $true; motivo = '' } }
    $motivo = $ultima -replace '^ERR:', ''
    # Caso frequente e atteso: testo proprio localizzato, non il messaggio grezzo di Windows.
    if ($motivo -match '1440|24 ore|24 hours|SystemRestorePointCreationFrequency') {
        return [pscustomobject]@{ ok = $false; motivo = (Get-CCTesto -Chiave 'apply.puntoRipristino.giaCreato') }
    }
    if ($motivo -match '(?i)protezione.*(disattiv|disabilit)|system restore.*(disabled|turned off)|restore.*disabled|0x80070422|servizio.*disabilit|service.*disabled') {
        return [pscustomobject]@{ ok = $false; motivo = (Get-CCTesto -Chiave 'apply.puntoRipristino.protezioneDisattivata') }
    }
    if ($motivo -match '(?i)accesso negato|access.*denied|privilegi|administrator') {
        return [pscustomobject]@{ ok = $false; motivo = (Get-CCTesto -Chiave 'apply.puntoRipristino.serveAdmin') }
    }
    if ($motivo.Length -gt 300) { $motivo = $motivo.Substring(0, 300) }
    [pscustomobject]@{ ok = $false; motivo = $motivo }
}

# Gli id delle azioni da un file JSON scritto dall'app (-AzioniFile): un elenco di testi. Serve perche' con
# l'UAC la riga di comando ha un limite e un piano Tecnico completo lo supera. Dati non fidati: solo testi brevi.
function Read-CCElencoAzioni {
    [CmdletBinding()]
    param([string]$Percorso)
    if ($Percorso -notmatch '^[A-Za-z]:\\') { throw (Get-CCTesto -Chiave 'comune.file.percorsoCompleto') }
    if (-not (Test-Path -LiteralPath $Percorso -PathType Leaf)) { throw (Get-CCTesto -Chiave 'comune.file.nonTrovato' -Valori @{ percorso = $Percorso }) }
    if (Test-CCReparsePoint -Path $Percorso) { throw (Get-CCTesto -Chiave 'comune.file.collegamento' -Valori @{ percorso = $Percorso }) }
    if ((Get-Item -LiteralPath $Percorso).Length -gt 65536) { throw (Get-CCTesto -Chiave 'comune.file.troppoGrande' -Valori @{ massimo = 65536 }) }
    $testo = ([System.IO.File]::ReadAllText($Percorso, (New-Object System.Text.UTF8Encoding($false, $true)))).TrimStart([char]0xFEFF)
    if (-not $testo.TrimStart().StartsWith('[')) { throw (Get-CCTesto -Chiave 'apply.elenco.nonElenco') }
    try { $letto = ConvertFrom-Json -InputObject $testo }
    catch { throw (Get-CCTesto -Chiave 'comune.file.nonJson') }
    $ids = New-Object System.Collections.ArrayList
    foreach ($x in @($letto | ForEach-Object { $_ })) {
        if ($x -isnot [string] -or $x.Length -eq 0 -or $x.Length -gt 200) { throw (Get-CCTesto -Chiave 'apply.elenco.soloTesti') }
        $null = $ids.Add($x.Trim())
    }
    @($ids)
}

# File di lavoro di un applica, in uscite e con il nome del GUID di -Out (gia' controllato):
# - <id>.avanzamento.json: a che punto siamo (lo legge l'app);
# - <id>.continua: il permesso di proseguire. L'app (senza diritti) puo' solo cancellarlo, con "Ferma".
function Get-CCFileLavoro {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][ValidateSet('avanzamento', 'continua')][string]$Tipo
    )
    if (-not (Test-CCUscitaId -Id $Id)) { throw (Get-CCTesto -Chiave 'comune.outNonValido') }
    $nome = $Id + '.continua'
    if ($Tipo -eq 'avanzamento') { $nome = $Id + '.avanzamento.json' }
    Join-Path (Get-CCCartellaUscite) $nome
}

# Crea il file vuoto <id>.continua e concede agli Utenti solo di cancellarlo (oltre ai permessi ereditati,
# che per gli Utenti sono di sola lettura). Se qualcosa non va, "Ferma" non c'e' e l'applica va avanti.
function New-CCConsensoLavoro {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Id)
    $file = $null
    $creato = $false
    try {
        $file = Get-CCFileLavoro -Id $Id -Tipo 'continua'
        Assert-CCUsciteScrivibili
        $dir = Get-CCCartellaUscite
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) { throw (Get-CCTesto -Chiave 'comune.usciteNonDisponibile' -Valori @{ percorso = $dir }) }
        # CreateNew: se al percorso c'e' gia' qualcosa (anche un collegamento) la creazione fallisce.
        $fs = New-Object System.IO.FileStream($file, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        $fs.Dispose()
        $creato = $true
        $utenti = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-545')
        $regola = New-Object System.Security.AccessControl.FileSystemAccessRule($utenti,
            [System.Security.AccessControl.FileSystemRights]::Delete, [System.Security.AccessControl.AccessControlType]::Allow)
        # Si legge e si scrive solo la DACL (mai il proprietario): FileInfo in Windows PowerShell 5.1,
        # FileSystemAclExtensions in PowerShell 7.
        $info = New-Object System.IO.FileInfo($file)
        $sezioni = [System.Security.AccessControl.AccessControlSections]::Access
        $estensioni = 'System.IO.FileSystemAclExtensions' -as [type]
        if ($null -ne $estensioni) {
            $acl = $estensioni::GetAccessControl($info, $sezioni)
            $acl.AddAccessRule($regola)
            $estensioni::SetAccessControl($info, $acl)
        }
        else {
            $acl = $info.GetAccessControl($sezioni)
            $acl.AddAccessRule($regola)
            $info.SetAccessControl($acl)
        }
        return $true
    }
    catch {
        $motivo = [string]$_.Exception.Message
        if ($creato) { try { Remove-Item -LiteralPath $file -Force -ErrorAction Stop } catch { $null = $_ } }
        Write-CCAvviso (Get-CCTesto -Chiave 'apply.fermaNonDisponibile' -Valori @{ motivo = $motivo })
        return $false
    }
}

# Vero se l'app ha cancellato il file .continua. Conta solo se c'e' o no: il contenuto non si legge mai.
function Test-CCLavoroFermato {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Id)
    -not (Test-CCEsisteVoce -Path (Get-CCFileLavoro -Id $Id -Tipo 'continua'))
}

# Scrive a che punto e' l'applica (file temporaneo e poi spostamento). Solo dati dell'azione del piano.
# Un errore qui non ferma mai l'applica.
function Write-CCAvanzamento {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][ValidateSet('ripristino', 'modifica')][string]$Fase,
        [int]$Indice = 0,
        [int]$Totale = 0,
        [AllowEmptyString()][string]$Titolo = '',
        [AllowEmptyString()][string]$Tipo = '',
        # Nome del programma per le disinstallazioni: l'app lo mostra senza doverlo ricavare dal titolo.
        [AllowEmptyString()][string]$Nome = ''
    )
    try {
        $file = Get-CCFileLavoro -Id $Id -Tipo 'avanzamento'
        Assert-CCUsciteScrivibili
        $t = [string]$Titolo
        if ($t.Length -gt 200) { $t = $t.Substring(0, 200) }
        $dati = [ordered]@{ fase = $Fase; indice = $Indice; totale = $Totale; titolo = $t; tipo = [string]$Tipo }
        if ([string]$Tipo -eq 'disinstalla' -or $Nome) {
            $n = [string]$Nome
            if ($n.Length -gt 200) { $n = $n.Substring(0, 200) }
            $dati['nome'] = $n
        }
        Write-CCJsonFile -Path $file -Oggetto $dati
    }
    catch { $null = $_ }
}

# Toglie i due file del lavoro; gli errori si ignorano.
function Remove-CCFileLavoro {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Id)
    foreach ($tipo in 'avanzamento', 'continua') {
        try {
            $f = Get-CCFileLavoro -Id $Id -Tipo $tipo
            if (Test-CCEsisteVoce -Path $f) { Remove-Item -LiteralPath $f -Force -ErrorAction Stop }
        }
        catch { $null = $_ }
    }
    try {
        $tmp = (Get-CCFileLavoro -Id $Id -Tipo 'avanzamento') + '.tmp'
        if (Test-CCEsisteVoce -Path $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction Stop }
    }
    catch { $null = $_ }
}

function Invoke-CCApply {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Azioni,
        [string]$Descrizione = '',
        [switch]$PuntoRipristino,
        $MisuraPrima = $null,
        # GUID di -Out: con questo l'applica scrive l'avanzamento e si puo' fermare tra una modifica e l'altra.
        [string]$Lavoro = ''
    )
    if ($Lavoro -and -not (Test-CCUscitaId -Id $Lavoro)) { throw (Get-CCTesto -Chiave 'comune.outNonValido') }
    $id = New-CCSessionId
    $voci = New-Object System.Collections.ArrayList
    $sessione = [pscustomobject][ordered]@{
        id          = $id
        creata      = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss.fff')
        descrizione = $Descrizione
        voci        = $voci
        punto_ripristino        = $false
        punto_ripristino_motivo = (Get-CCTesto -Chiave 'apply.puntoRipristino.nonRichiesto')
        misura_prima            = $MisuraPrima
    }
    Save-CCSession -Sessione $sessione

    $totale = @($Azioni).Count
    $conFerma = $false
    if ($Lavoro) { $conFerma = [bool](New-CCConsensoLavoro -Id $Lavoro) }
    try {
        # Prima della prima azione; un rifiuto di Windows (protezione spenta, limite di uno ogni 24 ore) non ferma nulla.
        if ($PuntoRipristino) {
            if ($totale -eq 0) { $sessione.punto_ripristino_motivo = Get-CCTesto -Chiave 'apply.puntoRipristino.nessunaAzione' }
            else {
                if ($Lavoro) { Write-CCAvanzamento -Id $Lavoro -Fase 'ripristino' -Indice 0 -Totale $totale }
                try {
                    $pr = New-CCRestorePoint
                    $sessione.punto_ripristino = [bool]$pr.ok
                    if ($pr.ok) { $sessione.punto_ripristino_motivo = '' } else { $sessione.punto_ripristino_motivo = [string]$pr.motivo }
                }
                catch {
                    $sessione.punto_ripristino = $false
                    $sessione.punto_ripristino_motivo = Get-CCTesto -Chiave 'apply.puntoRipristino.nonCreato' -Valori @{ errore = [string]$_.Exception.Message }
                }
            }
            Save-CCSession -Sessione $sessione
        }

        $indice = 0
        $fermato = $false
        foreach ($azione in @($Azioni)) {
            $indice++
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
                dettaglio   = $null
            }
            $null = $voci.Add($voce)
            # "Ferma": l'app ha cancellato il file .continua. Questa modifica e le successive non partono.
            if (-not $fermato -and $conFerma -and (Test-CCLavoroFermato -Id $Lavoro)) { $fermato = $true }
            if ($fermato) {
                $voce.esito = 'saltato'
                $voce.errore = Get-CCTesto -Chiave 'apply.fermatoDaTe'
                # Codice stabile: l'app riconosce la voce fermata da questo, non dal testo tradotto.
                $voce | Add-Member -NotePropertyName codice -NotePropertyValue 'fermato_da_te' -Force
                Save-CCSession -Sessione $sessione
                continue
            }
            if ($Lavoro) {
                $nomeProgramma = ''
                if ([string]$azione.tipo -eq 'disinstalla' -and $null -ne $azione.parametri -and $azione.parametri.PSObject.Properties['nome']) { $nomeProgramma = [string]$azione.parametri.nome }
                Write-CCAvanzamento -Id $Lavoro -Fase 'modifica' -Indice $indice -Totale $totale -Titolo ([string]$azione.titolo) -Tipo ([string]$azione.tipo) -Nome $nomeProgramma
            }
            if ($null -eq $ex) {
                $voce.esito = 'saltato'
                $voce.errore = Get-CCTesto -Chiave 'apply.tipoSconosciuto' -Valori @{ tipo = [string]$azione.tipo }
                Save-CCSession -Sessione $sessione
                continue
            }
            try {
                $voce.stato_prima = & $ex.GetState $azione
                # Lo stato di partenza va su disco prima di toccare il sistema.
                Save-CCSession -Sessione $sessione
                # Quello che l'esecutore restituisce (es. byte liberati dalla pulizia) resta nella voce.
                $voce.dettaglio = & $ex.Apply $azione
                $voce.esito = 'fatto'
            }
            catch {
                $voce.esito = 'errore'
                $voce.errore = [string]$_.Exception.Message
            }
            Save-CCSession -Sessione $sessione
        }
    }
    finally {
        if ($Lavoro) { Remove-CCFileLavoro -Id $Lavoro }
    }
    $sessione.voci = @($voci)
    $sessione
}

# Azioni di registro ammesse al ripristino: solo le coppie chiave/nome del catalogo.
function Get-CCRegistroAmmesso {
    [CmdletBinding()]
    param()
    @(Get-CCCatalog | Where-Object { [string]$_.tipo -eq 'registro' } | ForEach-Object { $_.parametri })
}

# Difesa al ripristino: la sessione su disco non decide cosa si tocca da amministratore.
# Le azioni del catalogo si rileggono dal catalogo (per id); le altre (generate: avvio-*, app-*, rete-*)
# si controllano per tipo con le stesse regole. Restituisce l'azione da usare, oppure lancia un errore.
function Get-CCAzioneRipristino {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Voce, [object[]]$Catalogo = $null)
    if ($null -eq $Catalogo) { $Catalogo = @(Get-CCCatalog) }
    $azione = $Voce.azione
    if ($null -eq $azione) { throw (Get-CCTesto -Chiave 'apply.ripristino.azioneMancante') }
    $statica = @($Catalogo | Where-Object { [string]$_.id -ieq [string]$Voce.id_azione })
    if ($statica.Count -gt 0) { $azione = $statica[0] }
    if ([string]$azione.tipo -ne [string]$Voce.tipo) { throw (Get-CCTesto -Chiave 'apply.ripristino.tipoDiverso') }
    $par = $azione.parametri
    switch ([string]$azione.tipo) {
        'registro' {
            $ammesse = @(Get-CCRegistroAmmesso | Where-Object { [string]$_.chiave -ieq [string]$par.chiave -and [string]$_.nome -ieq [string]$par.nome })
            if ($ammesse.Count -eq 0) { throw (Get-CCTesto -Chiave 'apply.ripristino.chiaveNonAmmessa' -Valori @{ chiave = [string]$par.chiave; nome = [string]$par.nome }) }
            $azione = [pscustomobject]@{ id = [string]$azione.id; tipo = 'registro'; parametri = $ammesse[0] }
        }
        'servizio' {
            $nome = [string]$par.nome
            if (-not $nome -or $nome -match '[\\/]') { throw (Get-CCTesto -Chiave 'apply.ripristino.servizioNomeNonValido' -Valori @{ nome = $nome }) }
            if ($script:CCServiziProtetti -contains $nome) { throw (Get-CCTesto -Chiave 'apply.ripristino.servizioProtetto' -Valori @{ nome = $nome }) }
        }
        'avvio-run' {
            if (@('HKCU', 'HKLM') -notcontains [string]$par.radice) { throw (Get-CCTesto -Chiave 'apply.ripristino.radiceNonAmmessa' -Valori @{ radice = [string]$par.radice }) }
            if (@('Run', 'Run32', 'StartupFolder') -notcontains [string]$par.approvato) { throw (Get-CCTesto -Chiave 'apply.ripristino.approvatoNonAmmesso' -Valori @{ approvato = [string]$par.approvato }) }
        }
        'attivita' {
            if ((Format-CCTaskPath ([string]$par.percorso)) -like '\Microsoft\*') { throw (Get-CCTesto -Chiave 'apply.ripristino.attivitaWindows' -Valori @{ percorso = [string]$par.percorso }) }
        }
        'rete' { Assert-CCNetRipristinoAmmesso -Azione $azione -Stato $Voce.stato_prima }
        'rete-reset' { Assert-CCNetRipristinoAmmesso -Azione $azione -Stato $Voce.stato_prima }
        'registro-elimina' { Assert-CCRegistroEliminabile -Parametri $par }
        # Senza parametri: nulla da validare, l'esecutore agisce solo su powercfg/fsutil con valori fissi.
        'piano-energia' { }
        'ibernazione' { }
        'trim' { }
        default { }
    }
    $azione
}

function Invoke-CCRestore {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Sessione,
        [string]$Voce = ''
    )
    Assert-CCSessionId -Id $Sessione
    $sess = Get-CCSession -Id $Sessione
    if ($null -eq $sess) { throw (Get-CCTesto -Chiave 'comune.sessioneNonTrovata' -Valori @{ id = $Sessione }) }
    $esiti = @()
    $voci = @($sess.voci)
    if ($Voce) { $voci = @($voci | Where-Object { $_.id_azione -eq $Voce }) }
    if ($Voce -and $voci.Count -eq 0) { throw (Get-CCTesto -Chiave 'apply.voceNonTrovata' -Valori @{ voce = $Voce }) }

    $catalogo = $null
    foreach ($v in $voci) {
        $esito = ''
        $errore = $null
        $ex = Get-CCExecutor -Tipo ([string]$v.tipo)
        # Conta l'esecutore, non il campo nella sessione: un file modificato non rende annullabile cio' che non lo e'.
        if (-not $v.reversibile -or ($null -ne $ex -and -not $ex.Reversibile)) { $esito = 'non-annullabile' }
        elseif ($v.ripristinata) { $esito = 'gia-ripristinata' }
        # Un'azione fallita a meta' puo' aver gia' cambiato qualcosa: se lo stato di partenza c'e', si ripristina.
        elseif ($v.esito -eq 'errore' -and $null -eq $v.stato_prima) { $esito = 'non-applicata' }
        elseif (@('fatto', 'in-corso', 'errore') -notcontains [string]$v.esito) { $esito = 'non-applicata' }
        else {
            if ($null -eq $ex) {
                $esito = 'errore'
                $errore = Get-CCTesto -Chiave 'apply.esecutoreNonDisponibile' -Valori @{ tipo = [string]$v.tipo }
            }
            else {
                try {
                    if ($null -eq $catalogo) { $catalogo = @(Get-CCCatalog) }
                    $azione = Get-CCAzioneRipristino -Voce $v -Catalogo $catalogo
                    $null = & $ex.Restore $azione $v.stato_prima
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
