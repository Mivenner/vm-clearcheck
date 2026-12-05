$script:CCRadiciProtette = @{}
$script:CCRadiciErrore = @{}
# Proprietari ammessi dentro la cartella dati: Amministratori e SYSTEM. Qualsiasi altro proprietario (per esempio
# un utente normale che ha creato misure\ o sessioni\ senza diritti) ha WRITE_DAC implicito e va sostituito.
$script:CCProprietariAmmessi = @('S-1-5-32-544', 'S-1-5-18')

# Sicurezza della cartella dati: proprietario Amministratori, nessuna ereditarieta', Amministratori e SYSTEM
# controllo completo, Utenti solo lettura. Si usano i SID, mai i nomi (cambiano con la lingua di Windows).
function New-CCSicurezzaDati {
    $sid = { param($t) New-Object System.Security.Principal.SecurityIdentifier($t) }
    $sistema = & $sid 'S-1-5-18'
    $admin = & $sid 'S-1-5-32-544'
    $utenti = & $sid 'S-1-5-32-545'
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner($admin)
    $ci = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
    $np = [System.Security.AccessControl.PropagationFlags]::None
    $allow = [System.Security.AccessControl.AccessControlType]::Allow
    $full = [System.Security.AccessControl.FileSystemRights]::FullControl
    $rx = [System.Security.AccessControl.FileSystemRights]::ReadAndExecute
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($sistema, $full, $ci, $np, $allow)))
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($admin, $full, $ci, $np, $allow)))
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($utenti, $rx, $ci, $np, $allow)))
    $acl
}

# Cartella accessibile in scrittura solo ad Amministratori e SYSTEM; gli utenti normali leggono soltanto.
function Protect-CCPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    Set-Acl -LiteralPath $Path -AclObject (New-CCSicurezzaDati) -ErrorAction Stop
}

# Vero se qualcosa esiste al percorso, anche un collegamento rotto (GetAttributes non segue i collegamenti).
function Test-CCEsisteVoce {
    param([Parameter(Mandatory)][string]$Path)
    try { $null = [System.IO.File]::GetAttributes($Path); $true } catch { $false }
}

# La cartella c'e', non e' un collegamento ed e' di Amministratori o SYSTEM; altrimenti throw.
function Assert-CCRadiceAffidabile {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-CCEsisteVoce -Path $Path)) { throw "la cartella dati non esiste: $Path" }
    if (Test-CCReparsePoint -Path $Path) { throw "la cartella dati e' un collegamento (junction o link): $Path" }
    $proprietario = [string](Get-Acl -LiteralPath $Path -ErrorAction Stop).GetOwner([System.Security.Principal.SecurityIdentifier]).Value
    if ($script:CCProprietariAmmessi -notcontains $proprietario) { throw "la cartella dati non e' degli Amministratori: $Path" }
}

# Crea la cartella gia' protetta (la sicurezza e' applicata nello stesso momento della creazione, non dopo):
# nessun momento in cui un altro utente possa sostituirla o scriverci. Si cerca l'API che esiste:
# FileSystemAclExtensions.Create (PowerShell 7) o Directory.CreateDirectory(percorso, sicurezza) (5.1).
function New-CCCartellaProtetta {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $sicurezza = New-CCSicurezzaDati
    $tipoSicurezza = [System.Security.AccessControl.DirectorySecurity]
    $metodo = $null
    $estensioni = 'System.IO.FileSystemAclExtensions' -as [type]
    if ($null -ne $estensioni) { $metodo = $estensioni.GetMethod('Create', [type[]]@([System.IO.DirectoryInfo], $tipoSicurezza)) }
    # Chiamata attraverso il binder di PowerShell (non MethodInfo.Invoke): gli argomenti arrivano come oggetti .NET.
    $cartella = New-Object System.IO.DirectoryInfo($Path)
    if ($null -ne $metodo) {
        $null = $estensioni::Create($cartella, $sicurezza)
    }
    else {
        $metodo = [System.IO.Directory].GetMethod('CreateDirectory', [type[]]@([string], $tipoSicurezza))
        if ($null -eq $metodo) { throw "nessuna funzione per creare una cartella gia' protetta" }
        $null = [System.IO.Directory]::CreateDirectory($Path, $sicurezza)
    }
    # Se nel frattempo qualcuno l'aveva creata (o ci aveva messo un collegamento), la creazione non l'ha toccata:
    # il controllo dopo lo scopre.
    Assert-CCRadiceAffidabile -Path $Path
}

# Mette da parte (rinomina) una cartella predefinita non attendibile. Una rinomina sposta il collegamento stesso,
# mai la sua destinazione; il contenuto non si legge piu'.
function Move-CCRadiceNonAttendibile {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $padre = [System.IO.Path]::GetDirectoryName($Path.TrimEnd('\'))
    $nome = [System.IO.Path]::GetFileName($Path.TrimEnd('\'))
    $destinazione = Join-Path $padre ($nome + '.non-attendibile-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    if (Test-CCEsisteVoce -Path $destinazione) { $destinazione = $destinazione + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6) }
    [System.IO.Directory]::Move($Path, $destinazione)
    $destinazione
}

# Cartelle dell'utente da non toccare mai: profilo e cartelle note (Desktop, Documenti, Download, Immagini,
# Musica, Video, OneDrive). Si usano sia le cartelle di Windows sia le variabili d'ambiente.
function Get-CCCartelleUtente {
    $profilo = New-Object System.Collections.ArrayList
    foreach ($p in @([string]$env:USERPROFILE, [System.Environment]::GetFolderPath('UserProfile'))) { if ($p) { $null = $profilo.Add($p) } }
    $note = New-Object System.Collections.ArrayList
    foreach ($nome in 'Desktop', 'DesktopDirectory', 'MyDocuments', 'MyPictures', 'MyMusic', 'MyVideos', 'CommonDesktopDirectory', 'CommonDocuments') {
        try { $p = [System.Environment]::GetFolderPath($nome) } catch { $p = '' }
        if ($p) { $null = $note.Add($p) }
    }
    foreach ($base in @($profilo)) {
        foreach ($nome in 'Desktop', 'Documents', 'Downloads', 'Pictures', 'Music', 'Videos', 'OneDrive') { $null = $note.Add((Join-Path $base $nome)) }
    }
    try {
        # Download non ha una voce in GetFolderPath: si legge la cartella nota dal registro dell'utente.
        $v = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop
        $d = $v.PSObject.Properties['{374DE290-123F-4565-9164-39C4925E467B}']
        if ($null -ne $d -and $d.Value) { $null = $note.Add([System.Environment]::ExpandEnvironmentVariables([string]$d.Value)) }
    }
    catch { $null = $_ }
    foreach ($p in @($env:OneDrive, $env:OneDriveConsumer, $env:OneDriveCommercial)) { if ($p) { $null = $note.Add([string]$p) } }
    [pscustomobject]@{ Profilo = @($profilo); Note = @($note) }
}

# Percorso completo, senza barra finale e con i nomi corti 8.3 (RUNNER~1) espansi: il confronto con il profilo
# e le cartelle note deve valere anche se qualcuno scrive il percorso in un altro modo.
function ConvertTo-CCPercorsoPieno {
    param([AllowEmptyString()][string]$Percorso)
    if ([string]::IsNullOrWhiteSpace($Percorso)) { return $null }
    try {
        if (-not [System.IO.Path]::IsPathRooted($Percorso)) { return $null }
        $pieno = [System.IO.Path]::GetFullPath($Percorso)
        $radice = [System.IO.Path]::GetPathRoot($pieno)
        $corrente = $radice
        foreach ($parte in $pieno.Substring($radice.Length).Split([char[]]@('\'), [System.StringSplitOptions]::RemoveEmptyEntries)) {
            if ($parte -match '[*?]') { return $null }
            $lungo = @()
            if ($parte.Contains('~') -and [System.IO.Directory]::Exists($corrente)) {
                try { $lungo = @([System.IO.Directory]::GetFileSystemEntries($corrente, $parte)) } catch { $lungo = @() }
            }
            if ($lungo.Count -eq 1) { $corrente = [string]$lungo[0] } else { $corrente = [System.IO.Path]::Combine($corrente, $parte) }
        }
    }
    catch { return $null }
    $corrente.TrimEnd('\')
}

# Motivo per cui un percorso non si puo' usare come radice (pulizia o cartella dati), oppure '' se va bene.
# Vietati: radice di un disco o di una condivisione UNC, il profilo o una cartella che lo contiene, una cartella
# nota dell'utente, una che ne contiene una o una al suo interno. Con -Sistema anche Windows e Programmi
# (uguale, dentro o sopra).
function Get-CCMotivoPercorsoVietato {
    param([AllowEmptyString()][string]$Percorso, [switch]$Sistema)
    $pieno = ConvertTo-CCPercorsoPieno $Percorso
    if (-not $pieno) { return 'percorso non valido o non assoluto' }
    $disco = ([string][System.IO.Path]::GetPathRoot($pieno + '\')).TrimEnd('\')
    if (-not $disco -or $pieno -ieq $disco) { return "e' la radice di un disco o di una condivisione" }
    $sotto = { param($a, $b) $a.StartsWith($b + '\', [System.StringComparison]::OrdinalIgnoreCase) }
    $utente = Get-CCCartelleUtente
    foreach ($p in @($utente.Profilo)) {
        $pp = ConvertTo-CCPercorsoPieno $p
        if (-not $pp) { continue }
        if ($pieno -ieq $pp -or (& $sotto $pp $pieno)) { return "e' il profilo dell'utente o lo contiene" }
    }
    foreach ($n in @($utente.Note)) {
        $nn = ConvertTo-CCPercorsoPieno $n
        if (-not $nn) { continue }
        if ($pieno -ieq $nn -or (& $sotto $nn $pieno) -or (& $sotto $pieno $nn)) { return "tocca una cartella personale dell'utente ($nn)" }
    }
    if ($Sistema) {
        $diSistema = @($env:SystemRoot, $env:windir, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432)
        foreach ($x in $diSistema) {
            $xx = ConvertTo-CCPercorsoPieno ([string]$x)
            if (-not $xx) { continue }
            if ($pieno -ieq $xx -or (& $sotto $xx $pieno) -or (& $sotto $pieno $xx)) { return "tocca una cartella di sistema ($xx)" }
        }
    }
    ''
}

# Nomi che il motore crea nella cartella dati: solo queste sottocartelle (nessun file in cima).
$script:CCVociDatiNote = @('sessioni', 'misure', 'report', 'motore')

# Cartella dei dati predefinita (quella del programma in ProgramData).
# Solo per i test (da InModuleScope): un'altra cartella al posto di quella in ProgramData.
$script:CCDataDirPredefinitaTest = $null

function Get-CCDataDirPredefinita {
    if ($script:CCDataDirPredefinitaTest) { return [string]$script:CCDataDirPredefinitaTest }
    $pd = $env:ProgramData
    if (-not $pd) { $pd = [System.Environment]::GetFolderPath('CommonApplicationData') }
    Join-Path $pd 'VM ClearCheck'
}

# Numero di nomi (hard link) di un file, letto dal file system. L'apertura chiede solo FILE_READ_ATTRIBUTES,
# che non entra in conflitto con chi tiene il file aperto in esclusiva; se non riesce, errore (mai "non e' un link").
$script:CCSorgenteInfoFile = @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace VMClearCheck
{
    public static class InfoFile
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct InformazioniFile
        {
            public uint Attributi;
            public uint CreazioneBassa; public uint CreazioneAlta;
            public uint AccessoBasso; public uint AccessoAlto;
            public uint ScritturaBassa; public uint ScritturaAlta;
            public uint SerialeVolume;
            public uint DimensioneAlta; public uint DimensioneBassa;
            public uint NumeroCollegamenti;
            public uint IndiceAlto; public uint IndiceBasso;
        }

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern SafeFileHandle CreateFileW(string nome, uint accesso, uint condivisione, IntPtr sicurezza, uint creazione, uint flag, IntPtr modello);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle handle, out InformazioniFile info);

        public static uint NumeroCollegamenti(string percorso)
        {
            // 0x80 FILE_READ_ATTRIBUTES; 7 condivisione lettura|scrittura|cancellazione; 3 OPEN_EXISTING;
            // 0x00200000 FILE_FLAG_OPEN_REPARSE_POINT | 0x02000000 FILE_FLAG_BACKUP_SEMANTICS
            using (SafeFileHandle h = CreateFileW(percorso, 0x80, 7, IntPtr.Zero, 3, 0x00200000 | 0x02000000, IntPtr.Zero))
            {
                if (h.IsInvalid) { throw new InvalidOperationException("apertura non riuscita (errore " + Marshal.GetLastWin32Error() + "): " + percorso); }
                InformazioniFile info;
                if (!GetFileInformationByHandle(h, out info)) { throw new InvalidOperationException("lettura non riuscita (errore " + Marshal.GetLastWin32Error() + "): " + percorso); }
                return info.NumeroCollegamenti;
            }
        }
    }
}
'@

function Initialize-CCInfoFile {
    if (-not ('VMClearCheck.InfoFile' -as [type])) { Add-Type -TypeDefinition $script:CCSorgenteInfoFile -Language CSharp }
}

# Hard link: un file con piu' nomi. Cambiarne i permessi cambierebbe anche quelli dell'altro nome, fuori dalla
# cartella dati. Se il numero di nomi non si puo' leggere: throw (fail closed).
function Test-CCHardLink {
    param($Elemento)
    if ($null -eq $Elemento) { return $false }
    if ($Elemento -is [string]) { $percorso = $Elemento; $cartella = [System.IO.Directory]::Exists($percorso) }
    else { $percorso = [string]$Elemento.FullName; $cartella = [bool]$Elemento.PSIsContainer }
    if ($cartella) { return $false }
    Initialize-CCInfoFile
    try { $n = [VMClearCheck.InfoFile]::NumeroCollegamenti($percorso) }
    catch { throw "impossibile controllare se e' un hard link ($($_.Exception.Message))" }
    $n -gt 1
}

function Test-CCReparsePoint {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $attributi = [System.IO.File]::GetAttributes($Path)
    [bool]($attributi -band [System.IO.FileAttributes]::ReparsePoint)
}

# Collegamenti (junction, link simbolici; con -ConHardLink anche hard link) sotto una cartella, senza mai seguirli.
function Find-CCReparsePoint {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [switch]$ConHardLink)
    $trovati = New-Object System.Collections.ArrayList
    $pila = New-Object System.Collections.Generic.Stack[string]
    $pila.Push($Path)
    while ($pila.Count -gt 0) {
        $corrente = $pila.Pop()
        foreach ($figlio in @(Get-ChildItem -LiteralPath $corrente -Force -ErrorAction SilentlyContinue)) {
            if ($figlio.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { $null = $trovati.Add($figlio.FullName); continue }
            if ($ConHardLink -and (Test-CCHardLink $figlio)) { $null = $trovati.Add($figlio.FullName); continue }
            if ($figlio.PSIsContainer) { $pila.Push($figlio.FullName) }
        }
    }
    @($trovati)
}

# Vero se l'elemento ha un proprietario non ammesso, regole proprie o non eredita dalla cartella dati.
function Test-CCVoceDaSistemare {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    try { $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop } catch { return $true }
    $proprietario = [string]$acl.GetOwner([System.Security.Principal.SecurityIdentifier]).Value
    if ($script:CCProprietariAmmessi -notcontains $proprietario) { return $true }
    if ($acl.AreAccessRulesProtected) { return $true }
    @($acl.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier])).Count -gt 0
}

function Invoke-CCIcacls {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$Argomenti)
    $uscita = & icacls.exe $Path @Argomenti 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw ("icacls non riuscito su '" + $Path + "': " + ((@($uscita) | ForEach-Object { [string]$_ }) -join ' '))
    }
}

# La cartella dati si sistema in profondita' solo se e' davvero nostra: degli Amministratori (o di SYSTEM),
# non un collegamento, e con dentro al massimo le sottocartelle del motore. Una VMCC_DATA sbagliata (un disco,
# Programmi, una cartella dell'utente) non si tocca mai.
function Assert-CCRadiceDatiNostra {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $motivo = Get-CCMotivoPercorsoVietato -Percorso $Path -Sistema
    if ($motivo -and -not ($Path -ieq (Get-CCDataDirPredefinita))) { throw "cartella dati non ammessa ($motivo): $Path" }
    Assert-CCRadiceAffidabile -Path $Path
    $figli = @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop)
    $estranei = @($figli | Where-Object { $script:CCVociDatiNote -notcontains $_.Name } | ForEach-Object { $_.Name })
    if ($estranei.Count -gt 0) { throw ("la cartella dati contiene elementi che non sono del programma (" + ($estranei -join ', ') + "): non si tocca. Path: $Path") }
}

# Protegge la cartella dati e tutto quello che contiene (solo da amministratore).
# Rifiuta (throw) se la cartella non e' nostra (Assert-CCRadiceDatiNostra) o se contiene collegamenti
# (junction, link, hard link): non si seguono mai.
# Gli elementi vengono sistemati dall'alto verso il basso e una cartella si apre solo dopo averle tolto
# il proprietario utente: chi l'aveva creata non puo' piu' piantarci dentro collegamenti nel frattempo.
function Protect-CCDataRoot {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    Assert-CCRadiceDatiNostra -Path $Path
    $collegamenti = @(Find-CCReparsePoint -Path $Path -ConHardLink)
    if ($collegamenti.Count -gt 0) { throw ('la cartella dati contiene collegamenti (junction, link o hard link) non ammessi: ' + ($collegamenti -join ', ')) }
    Protect-CCPath -Path $Path
    $pila = New-Object System.Collections.Generic.Stack[string]
    $pila.Push($Path)
    while ($pila.Count -gt 0) {
        $corrente = $pila.Pop()
        foreach ($figlio in @(Get-ChildItem -LiteralPath $corrente -Force -ErrorAction Stop)) {
            $elemento = $figlio.FullName
            if (Test-CCReparsePoint -Path $elemento) { throw "collegamento non ammesso nella cartella dati: $elemento" }
            if (Test-CCHardLink $figlio) { throw "hard link non ammesso nella cartella dati: $elemento" }
            if (Test-CCVoceDaSistemare -Path $elemento) {
                # /L agisce sull'elemento stesso e mai sulla destinazione di un collegamento; niente /T.
                Invoke-CCIcacls -Path $elemento -Argomenti @('/setowner', '*S-1-5-32-544', '/L', '/C', '/Q')
                Invoke-CCIcacls -Path $elemento -Argomenti @('/reset', '/L', '/C', '/Q')
                if (Test-CCReparsePoint -Path $elemento) { throw "collegamento non ammesso nella cartella dati: $elemento" }
                if (Test-CCHardLink $figlio) { throw "hard link non ammesso nella cartella dati: $elemento" }
                if (Test-CCVoceDaSistemare -Path $elemento) { throw "permessi non sistemati nella cartella dati: $elemento" }
            }
            if ($figlio.PSIsContainer) { $pila.Push($elemento) }
        }
    }
}

# applica e ripristina non partono se, da amministratore, la cartella dati non e' protetta.
function Assert-CCDataDirProtetta {
    [CmdletBinding()]
    param()
    if (-not (Test-CCAdmin)) { return }
    $base = Get-CCDataDir -WarningAction SilentlyContinue
    if ($script:CCRadiciProtette.ContainsKey($base) -and $script:CCRadiciProtette[$base]) { return }
    $motivo = [string]$script:CCRadiciErrore[$base]
    throw ("Impossibile proteggere la cartella dati '" + $base + "': " + $motivo + '. Nessuna modifica fatta.')
}

# Da amministratore: prepara la cartella dati e la protegge, oppure throw (applica e ripristina si fermano).
# - Cartella predefinita (ProgramData): se c'e' ma e' un collegamento o non e' degli Amministratori, si mette da
#   parte senza leggerla e se ne crea una nuova gia' protetta.
# - Cartella scelta con VMCC_DATA: mai spostata; se non va bene si rifiuta e basta.
function Initialize-CCRadiceDati {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [switch]$Predefinita)
    if (-not $Predefinita) {
        $motivo = Get-CCMotivoPercorsoVietato -Percorso $Path -Sistema
        if ($motivo) { throw "cartella dati non ammessa ($motivo): $Path" }
    }
    if ($Predefinita -and (Test-CCEsisteVoce -Path $Path)) {
        $attendibile = $true
        try { Assert-CCRadiceAffidabile -Path $Path } catch { $attendibile = $false; $perche = $_.Exception.Message }
        if (-not $attendibile) {
            $messa = Move-CCRadiceNonAttendibile -Path $Path
            Write-CCAvviso ("La cartella dati non era attendibile (" + $perche + "): spostata in '" + $messa + "' senza leggerla; se ne usa una nuova.")
        }
    }
    if (-not (Test-CCEsisteVoce -Path $Path)) {
        New-CCCartellaProtetta -Path $Path
        return
    }
    Protect-CCDataRoot -Path $Path
}

function Get-CCDataDir {
    [CmdletBinding()]
    param([string]$Sub = '')
    $predefinita = Get-CCDataDirPredefinita
    if ($env:VMCC_DATA) {
        $base = $env:VMCC_DATA
    }
    else {
        $base = $predefinita
    }
    if ((Test-CCAdmin) -and -not $script:CCRadiciProtette.ContainsKey($base)) {
        try {
            Initialize-CCRadiceDati -Path $base -Predefinita:($base -ieq $predefinita)
            $script:CCRadiciProtette[$base] = $true
            $script:CCRadiciErrore.Remove($base)
        }
        catch {
            # Si prova una sola volta per processo; applica e ripristina si fermano (Assert-CCDataDirProtetta).
            $script:CCRadiciProtette[$base] = $false
            $script:CCRadiciErrore[$base] = [string]$_.Exception.Message
            Write-CCAvviso "Impossibile proteggere la cartella dati: $($_.Exception.Message)"
        }
    }
    if (-not (Test-Path -LiteralPath $base)) {
        $null = New-Item -ItemType Directory -Path $base -Force
    }
    $percorso = $base
    if ($Sub) { $percorso = Join-Path $base $Sub }
    if (-not (Test-Path -LiteralPath $percorso)) {
        $null = New-Item -ItemType Directory -Path $percorso -Force
    }
    $percorso
}

function Write-CCJsonFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)]$Oggetto
    )
    $json = ConvertTo-Json -InputObject $Oggetto -Depth 10
    $tmp = $Path + '.tmp'
    [System.IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Read-CCSessionFile {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $testo = [System.IO.File]::ReadAllText($Path)
    $s = ConvertFrom-Json -InputObject $testo
    if ($null -eq $s) { throw 'file di sessione vuoto' }
    # PowerShell 7 converte le date in DateTime: si riporta a testo stabile.
    if ($s.creata -is [datetime]) { $s.creata = $s.creata.ToString('yyyy-MM-ddTHH:mm:ss.fff') }
    $s
}

function Test-CCSessionId {
    [CmdletBinding()]
    param([string]$Id)
    # Formato esatto: l'id finisce in un percorso, quindi niente separatori ne' ".."
    [bool]($Id -cmatch '^\d{8}-\d{6}-[A-Za-z0-9]{4}\z')
}

function Assert-CCSessionId {
    [CmdletBinding()]
    param([string]$Id)
    if (-not (Test-CCSessionId -Id $Id)) { throw "Id di sessione non valido: $Id" }
}

function Save-CCSession {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Sessione)
    $dir = Get-CCDataDir -Sub (Join-Path 'sessioni' $Sessione.id)
    Write-CCJsonFile -Path (Join-Path $dir 'sessione.json') -Oggetto $Sessione
}

function Get-CCSession {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Id)
    Assert-CCSessionId -Id $Id
    $file = Join-Path (Join-Path (Get-CCDataDir -Sub 'sessioni') $Id) 'sessione.json'
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    Read-CCSessionFile -Path $file
}

function Get-CCSessions {
    [CmdletBinding()]
    param(
        # Riceve un avviso per ogni file di sessione illeggibile (altrimenti verrebbe saltato in silenzio).
        [System.Collections.IList]$Avvisi = $null
    )
    $radice = Get-CCDataDir -Sub 'sessioni'
    $elenco = @()
    foreach ($cartella in @(Get-ChildItem -LiteralPath $radice -Directory -ErrorAction SilentlyContinue)) {
        $file = Join-Path $cartella.FullName 'sessione.json'
        if (-not (Test-Path -LiteralPath $file)) { continue }
        try { $elenco += Read-CCSessionFile -Path $file }
        catch {
            if ($null -ne $Avvisi) { $null = $Avvisi.Add("Sessione illeggibile: $($cartella.Name) ($($_.Exception.Message))") }
        }
    }
    @($elenco | Sort-Object -Property @{ Expression = { [string]$_.creata }; Descending = $true }, @{ Expression = { [string]$_.id }; Descending = $true })
}
