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
    "Attenzione: il programma e' eseguito dall'utente '$io' ma sul PC e' collegato '$attivo'. Le impostazioni, le app e i file dell'utente (azioni con hkcu) verrebbero cambiati per '$io' e non per '$attivo': per applicarle all'utente giusto, avviare il programma come amministratore da quell'utente."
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
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    $null = $p.Start()
    $tOut = $p.StandardOutput.ReadToEndAsync()
    $tErr = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($Millisecondi)) {
        try { $p.Kill() } catch { $null = $_ }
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
    if (-not (Test-CCAdmin)) { return [pscustomobject]@{ ok = $false; motivo = 'servono i diritti di amministratore' } }
    $copione = @'
$w = $null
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
    if ($r.scaduto) { return [pscustomobject]@{ ok = $false; motivo = 'Windows non ha creato il punto di ripristino entro 3 minuti' } }
    $righe = @($r.righe)
    if ($righe.Count -eq 0) { return [pscustomobject]@{ ok = $false; motivo = 'Windows non ha risposto' } }
    $ultima = $righe[$righe.Count - 1]
    if ($ultima -eq 'OK') { return [pscustomobject]@{ ok = $true; motivo = '' } }
    $motivo = $ultima -replace '^ERR:', ''
    if ($motivo.Length -gt 300) { $motivo = $motivo.Substring(0, 300) }
    [pscustomobject]@{ ok = $false; motivo = $motivo }
}

# Gli id delle azioni da un file JSON scritto dall'app (-AzioniFile): un elenco di testi. Serve perche' con
# l'UAC la riga di comando ha un limite e un piano Tecnico completo lo supera. Dati non fidati: solo testi brevi.
function Read-CCElencoAzioni {
    [CmdletBinding()]
    param([string]$Percorso)
    if ($Percorso -notmatch '^[A-Za-z]:\\') { throw 'serve il percorso completo di un file su disco' }
    if (-not (Test-Path -LiteralPath $Percorso -PathType Leaf)) { throw "file non trovato: $Percorso" }
    if (Test-CCReparsePoint -Path $Percorso) { throw "il file e' un collegamento: $Percorso" }
    if ((Get-Item -LiteralPath $Percorso).Length -gt 65536) { throw 'file troppo grande (massimo 65536 byte)' }
    $testo = ([System.IO.File]::ReadAllText($Percorso, (New-Object System.Text.UTF8Encoding($false, $true)))).TrimStart([char]0xFEFF)
    if (-not $testo.TrimStart().StartsWith('[')) { throw "l'elenco delle azioni non e' un elenco" }
    try { $letto = ConvertFrom-Json -InputObject $testo }
    catch { throw "il file non e' JSON" }
    $ids = New-Object System.Collections.ArrayList
    foreach ($x in @($letto | ForEach-Object { $_ })) {
        if ($x -isnot [string] -or $x.Length -eq 0 -or $x.Length -gt 200) { throw "l'elenco delle azioni deve contenere solo testi" }
        $null = $ids.Add($x.Trim())
    }
    @($ids)
}

function Invoke-CCApply {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Azioni,
        [string]$Descrizione = '',
        [switch]$PuntoRipristino,
        $MisuraPrima = $null
    )
    $id = New-CCSessionId
    $voci = New-Object System.Collections.ArrayList
    $sessione = [pscustomobject][ordered]@{
        id          = $id
        creata      = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss.fff')
        descrizione = $Descrizione
        voci        = $voci
        punto_ripristino        = $false
        punto_ripristino_motivo = 'non richiesto'
        misura_prima            = $MisuraPrima
    }
    Save-CCSession -Sessione $sessione

    # Prima della prima azione; un rifiuto di Windows (protezione spenta, limite di uno ogni 24 ore) non ferma nulla.
    if ($PuntoRipristino) {
        if (@($Azioni).Count -eq 0) { $sessione.punto_ripristino_motivo = 'nessuna azione da applicare' }
        else {
            try {
                $pr = New-CCRestorePoint
                $sessione.punto_ripristino = [bool]$pr.ok
                if ($pr.ok) { $sessione.punto_ripristino_motivo = '' } else { $sessione.punto_ripristino_motivo = [string]$pr.motivo }
            }
            catch {
                $sessione.punto_ripristino = $false
                $sessione.punto_ripristino_motivo = 'Punto di ripristino non creato: ' + [string]$_.Exception.Message
            }
        }
        Save-CCSession -Sessione $sessione
    }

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
            dettaglio   = $null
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
    if ($null -eq $azione) { throw "l'azione manca nella sessione" }
    $statica = @($Catalogo | Where-Object { [string]$_.id -ieq [string]$Voce.id_azione })
    if ($statica.Count -gt 0) { $azione = $statica[0] }
    if ([string]$azione.tipo -ne [string]$Voce.tipo) { throw "il tipo della voce non corrisponde all'azione" }
    $par = $azione.parametri
    switch ([string]$azione.tipo) {
        'registro' {
            $ammesse = @(Get-CCRegistroAmmesso | Where-Object { [string]$_.chiave -ieq [string]$par.chiave -and [string]$_.nome -ieq [string]$par.nome })
            if ($ammesse.Count -eq 0) { throw ("chiave di registro non ammessa al ripristino: " + [string]$par.chiave + ' ' + [string]$par.nome) }
            $azione = [pscustomobject]@{ id = [string]$azione.id; tipo = 'registro'; parametri = $ammesse[0] }
        }
        'servizio' {
            $nome = [string]$par.nome
            if (-not $nome -or $nome -match '[\\/]') { throw "nome di servizio non valido: $nome" }
            if ($script:CCServiziProtetti -contains $nome) { throw "il servizio '$nome' e' protetto e non si puo' toccare" }
        }
        'avvio-run' {
            if (@('HKCU', 'HKLM') -notcontains [string]$par.radice) { throw "radice non ammessa per l'avvio: $($par.radice)" }
            if (@('Run', 'Run32', 'StartupFolder') -notcontains [string]$par.approvato) { throw "chiave StartupApproved non ammessa: $($par.approvato)" }
        }
        'attivita' {
            if ((Format-CCTaskPath ([string]$par.percorso)) -like '\Microsoft\*') { throw "le attivita' di Windows non si toccano: $($par.percorso)" }
        }
        'rete' { Assert-CCNetRipristinoAmmesso -Azione $azione -Stato $Voce.stato_prima }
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
    if ($null -eq $sess) { throw ('Sessione non trovata: ' + $Sessione) }
    $esiti = @()
    $voci = @($sess.voci)
    if ($Voce) { $voci = @($voci | Where-Object { $_.id_azione -eq $Voce }) }
    if ($Voce -and $voci.Count -eq 0) { throw ('Voce non trovata nella sessione: ' + $Voce) }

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
                $errore = 'Esecutore non disponibile: ' + [string]$v.tipo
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
