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

# Maniglie aperte sulle cartelle dati controllate: restano aperte per tutta la vita del processo, cosi' la
# cartella controllata non si puo' rinominare ne' sostituire con un collegamento.
$script:CCRadiciManiglie = @{}
$script:CCSidTrustedInstaller = 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464'

# Apre la cartella (senza seguire collegamenti) e controlla sulla maniglia: cartella vera, non collegamento,
# proprietario tra quelli ammessi. Restituisce la maniglia aperta; se qualcosa non va la chiude e throw.
function Open-CCCartellaControllata {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [string[]]$Ammessi = $script:CCProprietariAmmessi)
    Initialize-CCInfoFile
    try { $maniglia = [VMClearCheck.InfoFile]::ApriCartella($Path) }
    catch { throw "cartella non apribile in modo sicuro ($($_.Exception.Message))" }
    try {
        $attributi = [System.IO.FileAttributes][int][VMClearCheck.InfoFile]::Attributi($maniglia)
        if ($attributi -band [System.IO.FileAttributes]::ReparsePoint) { throw "e' un collegamento (junction o link): $Path" }
        if (-not ($attributi -band [System.IO.FileAttributes]::Directory)) { throw "non e' una cartella: $Path" }
        $proprietario = [string][VMClearCheck.InfoFile]::Proprietario($maniglia)
        if ($Ammessi -notcontains $proprietario) { throw "non e' degli Amministratori (proprietario $proprietario): $Path" }
    }
    catch {
        $maniglia.Dispose()
        throw
    }
    $maniglia
}

# La cartella dati e' attendibile: la si blocca con una maniglia tenuta aperta. Altrimenti throw.
function Lock-CCRadiceDati {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if ($script:CCRadiciManiglie.ContainsKey($Path)) { return }
    $maniglia = Open-CCCartellaControllata -Path $Path
    try {
        # La maniglia deve indicare proprio la cartella attesa (nessun collegamento lungo il percorso).
        $finale = Get-CCPercorsoNormale ([string][VMClearCheck.InfoFile]::PercorsoFinale($maniglia))
        $atteso = ConvertTo-CCPercorsoPieno $Path
        if (-not $atteso -or -not ($finale -ieq $atteso)) { throw "la cartella aperta e' '$finale' invece di '$atteso'" }
    }
    catch {
        $maniglia.Dispose()
        throw
    }
    $script:CCRadiciManiglie[$Path] = $maniglia
}

# Per i test: chiude le maniglie e dimentica l'esito della protezione.
function Clear-CCRadiciBloccate {
    foreach ($m in @($script:CCRadiciManiglie.Values)) { try { $m.Dispose() } catch { $null = $_ } }
    $script:CCRadiciManiglie.Clear()
    $script:CCRadiciProtette.Clear()
    $script:CCRadiciErrore.Clear()
}

# Percorso senza il prefisso \\?\ (o \\?\UNC\) e senza barra finale.
function Get-CCPercorsoNormale {
    param([AllowEmptyString()][string]$Percorso)
    if ($Percorso.StartsWith('\\?\UNC\')) { $Percorso = '\\' + $Percorso.Substring(8) }
    elseif ($Percorso.StartsWith('\\?\')) { $Percorso = $Percorso.Substring(4) }
    $Percorso.TrimEnd('\')
}

# Diritti che permettono a qualcuno di spostare, cancellare o riassegnare una cartella o il suo contenuto:
# DELETE, WRITE_DAC, WRITE_OWNER, FILE_DELETE_CHILD, GENERIC_ALL, GENERIC_WRITE.
$script:CCDirittiPericolosi = 0x00010000 -bor 0x00040000 -bor 0x00080000 -bor 0x40 -bor 0x10000000 -bor 0x40000000

# Motivo per cui le regole (DACL) di una cartella la rendono modificabile da altri, oppure ''. Contano solo le
# regole che valgono per la cartella stessa (non quelle "solo per gli elementi contenuti"); fidati sono
# Amministratori, SYSTEM, TrustedInstaller e CREATOR OWNER.
function Get-CCMotivoDaclAperta {
    param([Parameter(Mandatory)][byte[]]$Descrittore)
    $fidati = @('S-1-5-32-544', 'S-1-5-18', $script:CCSidTrustedInstaller, 'S-1-3-0')
    $sd = New-Object System.Security.AccessControl.RawSecurityDescriptor($Descrittore, 0)
    if ($null -eq $sd.DiscretionaryAcl) { return 'nessuna regola di accesso (tutti possono tutto)' }
    foreach ($ace in @($sd.DiscretionaryAcl)) {
        if (-not ($ace -is [System.Security.AccessControl.QualifiedAce])) { return 'regola di accesso sconosciuta' }
        if ($ace.AceQualifier -ne [System.Security.AccessControl.AceQualifier]::AccessAllowed) { continue }
        # 0x08 = INHERIT_ONLY_ACE. AceFlags e' un enum su byte: in PowerShell 5.1 -band sull'enum fallisce, quindi [int].
        if (([int]$ace.AceFlags) -band 0x08) { continue }
        $sid = [string]$ace.SecurityIdentifier.Value
        if ($fidati -contains $sid) { continue }
        if (([int]$ace.AccessMask) -band $script:CCDirittiPericolosi) { return "$sid puo' spostarla o modificarne i permessi" }
    }
    ''
}

# Una VMCC_DATA si accetta solo se ogni cartella sopra di lei, fino alla radice del disco: non e' un
# collegamento, e' di Amministratori, SYSTEM o TrustedInstaller, e le sue regole non permettono ad altri di
# cancellarla, rinominarla, cancellarne il contenuto o cambiarne i permessi. Tutto letto su una maniglia aperta
# senza seguire collegamenti.
function Assert-CCAntenatiAffidabili {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $ammessi = @($script:CCProprietariAmmessi) + $script:CCSidTrustedInstaller
    $corrente = [System.IO.Path]::GetDirectoryName([System.IO.Path]::GetFullPath($Path).TrimEnd('\'))
    while ($corrente) {
        try {
            $m = Open-CCCartellaControllata -Path $corrente -Ammessi $ammessi
            try {
                # 4 = DACL_SECURITY_INFORMATION
                $motivo = Get-CCMotivoDaclAperta -Descrittore ([VMClearCheck.InfoFile]::Descrittore($m, 4))
                if ($motivo) { throw "$motivo ($corrente)" }
            }
            finally { $m.Dispose() }
        }
        catch { throw "cartella dati sotto una cartella non attendibile ($($_.Exception.Message))" }
        $corrente = [System.IO.Path]::GetDirectoryName($corrente)
    }
}

# Crea la cartella con la sicurezza applicata nello stesso momento della creazione (CreateDirectoryW con il
# descrittore protetto). Se esiste gia' (anche creata un attimo prima da altri) e' un errore: mai riusarla.
function New-CCCartellaProtetta {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    Initialize-CCInfoFile
    [byte[]]$descrittore = (New-CCSicurezzaDati).GetSecurityDescriptorBinaryForm()
    try { [VMClearCheck.InfoFile]::CreaCartella($Path, $descrittore) }
    catch { throw "impossibile creare la cartella dati protetta ($($_.Exception.Message))" }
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
$script:CCVociDatiNote = @('sessioni', 'misure', 'report', 'motore', 'uscite', 'licenze')

# Cartella dei dati predefinita (quella del programma in ProgramData).
# Solo per i test (da InModuleScope): un'altra cartella al posto di quella in ProgramData.
$script:CCDataDirPredefinitaTest = $null

function Get-CCDataDirPredefinita {
    if ($script:CCDataDirPredefinitaTest) { return [string]$script:CCDataDirPredefinitaTest }
    # Mai da $env:ProgramData: una variabile d'ambiente la puo' cambiare chiunque abbia aperto la sessione.
    Join-Path ([System.Environment]::GetFolderPath('CommonApplicationData')) 'VM ClearCheck'
}

# Numero di nomi (hard link) di un file, letto dal file system. L'apertura chiede solo FILE_READ_ATTRIBUTES,
# che non entra in conflitto con chi tiene il file aperto in esclusiva; se non riesce, errore (mai "non e' un link").
$script:CCSorgenteInfoFile = @'
using System;
using System.Runtime.InteropServices;
using System.Text;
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

        [DllImport("advapi32.dll", SetLastError = true)]
        private static extern uint GetSecurityInfo(SafeFileHandle handle, int tipo, int informazioni, out IntPtr proprietario, IntPtr gruppo, IntPtr dacl, IntPtr sacl, out IntPtr descrittore);

        [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool ConvertSidToStringSidW(IntPtr sid, out IntPtr testo);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr LocalFree(IntPtr memoria);

        [StructLayout(LayoutKind.Sequential)]
        private struct AttributiSicurezza
        {
            public int Lunghezza;
            public IntPtr Descrittore;
            public int Ereditabile;
        }

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool CreateDirectoryW(string nome, ref AttributiSicurezza sicurezza);

        // Apre la cartella senza seguire collegamenti e SENZA condividere la cancellazione: finche' la maniglia
        // resta aperta nessuno puo' rinominarla o cancellarla.
        // 0x1 FILE_LIST_DIRECTORY | 0x80 FILE_READ_ATTRIBUTES | 0x20000 READ_CONTROL; 3 condivisione lettura|scrittura;
        // 3 OPEN_EXISTING. FILE_LIST_DIRECTORY serve: una maniglia con soli attributi non fa valere la condivisione,
        // e senza di essa la cartella si potrebbe rinominare lo stesso.
        public static SafeFileHandle ApriCartella(string percorso)
        {
            SafeFileHandle h = CreateFileW(percorso, 0x1 | 0x80 | 0x20000, 3, IntPtr.Zero, 3, 0x00200000 | 0x02000000, IntPtr.Zero);
            if (h.IsInvalid)
            {
                int errore = Marshal.GetLastWin32Error();
                h.Dispose();
                throw new InvalidOperationException("apertura non riuscita (errore " + errore + "): " + percorso);
            }
            return h;
        }

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern uint GetFinalPathNameByHandleW(SafeFileHandle handle, StringBuilder percorso, uint lunghezza, uint flag);

        [DllImport("advapi32.dll", SetLastError = true)]
        private static extern uint GetSecurityDescriptorLength(IntPtr descrittore);

        // Percorso reale della maniglia (0 = FILE_NAME_NORMALIZED | VOLUME_NAME_DOS), con il prefisso \\?\.
        public static string PercorsoFinale(SafeFileHandle h)
        {
            StringBuilder testo = new StringBuilder(1024);
            uint n = GetFinalPathNameByHandleW(h, testo, (uint)testo.Capacity, 0);
            if (n == 0) { throw new InvalidOperationException("percorso reale non leggibile (errore " + Marshal.GetLastWin32Error() + ")"); }
            if (n >= testo.Capacity)
            {
                testo = new StringBuilder((int)n + 1);
                n = GetFinalPathNameByHandleW(h, testo, (uint)testo.Capacity, 0);
                if (n == 0 || n >= testo.Capacity) { throw new InvalidOperationException("percorso reale non leggibile (errore " + Marshal.GetLastWin32Error() + ")"); }
            }
            return testo.ToString();
        }

        // Descrittore di sicurezza (forma binaria) letto dalla maniglia; informazioni: 1 proprietario, 4 DACL.
        public static byte[] Descrittore(SafeFileHandle h, int informazioni)
        {
            IntPtr proprietario;
            IntPtr descrittore;
            uint esito = GetSecurityInfo(h, 1, informazioni, out proprietario, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, out descrittore);
            if (esito != 0) { throw new InvalidOperationException("lettura della sicurezza non riuscita (errore " + esito + ")"); }
            try
            {
                int lunghezza = (int)GetSecurityDescriptorLength(descrittore);
                byte[] dati = new byte[lunghezza];
                Marshal.Copy(descrittore, dati, 0, lunghezza);
                return dati;
            }
            finally { LocalFree(descrittore); }
        }

        public static uint Attributi(SafeFileHandle h)
        {
            InformazioniFile info;
            if (!GetFileInformationByHandle(h, out info)) { throw new InvalidOperationException("lettura degli attributi non riuscita (errore " + Marshal.GetLastWin32Error() + ")"); }
            return info.Attributi;
        }

        // SID del proprietario letto dalla maniglia (SE_FILE_OBJECT = 1, OWNER_SECURITY_INFORMATION = 1).
        public static string Proprietario(SafeFileHandle h)
        {
            IntPtr proprietario;
            IntPtr descrittore;
            uint esito = GetSecurityInfo(h, 1, 1, out proprietario, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, out descrittore);
            if (esito != 0) { throw new InvalidOperationException("lettura del proprietario non riuscita (errore " + esito + ")"); }
            try
            {
                IntPtr testo;
                if (!ConvertSidToStringSidW(proprietario, out testo)) { throw new InvalidOperationException("SID del proprietario illeggibile (errore " + Marshal.GetLastWin32Error() + ")"); }
                try { return Marshal.PtrToStringUni(testo); }
                finally { LocalFree(testo); }
            }
            finally { LocalFree(descrittore); }
        }

        // Crea la cartella con la sicurezza gia' applicata. Se esiste gia' (errore 183) o qualsiasi altro errore: eccezione.
        public static void CreaCartella(string percorso, byte[] descrittore)
        {
            GCHandle fisso = GCHandle.Alloc(descrittore, GCHandleType.Pinned);
            try
            {
                AttributiSicurezza sa = new AttributiSicurezza();
                sa.Lunghezza = Marshal.SizeOf(typeof(AttributiSicurezza));
                sa.Descrittore = fisso.AddrOfPinnedObject();
                sa.Ereditabile = 0;
                if (!CreateDirectoryW(percorso, ref sa)) { throw new InvalidOperationException("creazione non riuscita (errore " + Marshal.GetLastWin32Error() + "): " + percorso); }
            }
            finally { fisso.Free(); }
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
# Con -Consenso (il file uscite\<guid>.continua di un applica in corso) e' ammessa una sola regola propria:
# Utenti (S-1-5-32-545), Allow, solo Delete (con Synchronize, che .NET aggiunge da se'). Senza quella regola
# l'app non potrebbe piu' premere "Ferma"; qualsiasi altra regola si toglie come sempre.
function Test-CCVoceDaSistemare {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [switch]$Consenso)
    try { $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop } catch { return $true }
    $proprietario = [string]$acl.GetOwner([System.Security.Principal.SecurityIdentifier]).Value
    if ($script:CCProprietariAmmessi -notcontains $proprietario) { return $true }
    if ($acl.AreAccessRulesProtected) { return $true }
    $proprie = @($acl.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier]))
    if ($proprie.Count -eq 0) { return $false }
    if (-not $Consenso -or $proprie.Count -ne 1) { return $true }
    $r = $proprie[0]
    $diritti = [System.Security.AccessControl.FileSystemRights]
    $soloDelete = [long]$diritti::Delete
    $conSync = [long]($diritti::Delete -bor $diritti::Synchronize)
    $ok = ([string]$r.IdentityReference.Value -eq 'S-1-5-32-545') -and
        ($r.AccessControlType -eq [System.Security.AccessControl.AccessControlType]::Allow) -and
        (@($soloDelete, $conSync) -contains [long]$r.FileSystemRights) -and
        ($r.InheritanceFlags -eq [System.Security.AccessControl.InheritanceFlags]::None) -and
        ($r.PropagationFlags -eq [System.Security.AccessControl.PropagationFlags]::None)
    -not $ok
}

# Vero se l'elemento e' il file del permesso di proseguire di un applica: un file (non una cartella)
# direttamente in <radice>\uscite, con nome <GUID>.continua.
function Test-CCFileConsenso {
    param([Parameter(Mandatory)]$Elemento, [Parameter(Mandatory)][string]$Radice)
    if ($Elemento.PSIsContainer) { return $false }
    $nome = [string]$Elemento.Name
    $suffisso = '.continua'
    if (-not $nome.EndsWith($suffisso, [System.StringComparison]::Ordinal)) { return $false }
    if (-not (Test-CCUscitaId -Id $nome.Substring(0, $nome.Length - $suffisso.Length))) { return $false }
    $cartella = [string][System.IO.Path]::GetDirectoryName([string]$Elemento.FullName)
    $uscite = (Join-Path $Radice 'uscite').TrimEnd('\')
    [bool]($cartella.TrimEnd('\') -ieq $uscite)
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
    Lock-CCRadiceDati -Path $Path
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
            # Il file .continua di un applica in corso tiene la sua regola Delete per gli Utenti (il pulsante Ferma).
            $consenso = Test-CCFileConsenso -Elemento $figlio -Radice $Path
            if (Test-CCVoceDaSistemare -Path $elemento -Consenso:$consenso) {
                # /L agisce sull'elemento stesso e mai sulla destinazione di un collegamento; niente /T.
                Invoke-CCIcacls -Path $elemento -Argomenti @('/setowner', '*S-1-5-32-544', '/L', '/C', '/Q')
                Invoke-CCIcacls -Path $elemento -Argomenti @('/reset', '/L', '/C', '/Q')
                if (Test-CCReparsePoint -Path $elemento) { throw "collegamento non ammesso nella cartella dati: $elemento" }
                if (Test-CCHardLink $figlio) { throw "hard link non ammesso nella cartella dati: $elemento" }
                if (Test-CCVoceDaSistemare -Path $elemento -Consenso:$consenso) { throw "permessi non sistemati nella cartella dati: $elemento" }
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
        Assert-CCAntenatiAffidabili -Path $Path
    }
    if ($Predefinita -and (Test-CCEsisteVoce -Path $Path)) {
        $attendibile = $true
        try { Lock-CCRadiceDati -Path $Path } catch { $attendibile = $false; $perche = $_.Exception.Message }
        if ($attendibile) {
            Protect-CCDataRoot -Path $Path
            return
        }
        $messa = Move-CCRadiceNonAttendibile -Path $Path
        Write-CCAvviso ("La cartella dati non era attendibile (" + $perche + "): spostata in '" + $messa + "' senza leggerla; se ne usa una nuova.")
        # Subito una cartella nuova: se nel frattempo qualcuno ne ha creata un'altra, la creazione fallisce.
        New-CCCartellaProtetta -Path $Path
        Lock-CCRadiceDati -Path $Path
        return
    }
    if (-not (Test-CCEsisteVoce -Path $Path)) {
        New-CCCartellaProtetta -Path $Path
        Lock-CCRadiceDati -Path $Path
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
    $percorso = $base
    if ($Sub) { $percorso = Join-Path $base $Sub }
    # Senza diritti di amministratore la cartella dati non si crea e non si scrive mai: nasce solo dal motore
    # elevato, gia' protetta (altrimenti sarebbe dell'utente e al primo applica verrebbe messa da parte). Si
    # restituisce il percorso: le letture trovano una cartella vuota o assente.
    if (-not (Test-CCAdmin)) { return $percorso }
    # Da amministratore, se la cartella non e' protetta non si crea niente: si restituisce il percorso e basta
    # (le letture trovano una cartella vuota o assente; applica e ripristina si sono gia' fermati).
    if ($script:CCRadiciProtette.ContainsKey($base) -and -not $script:CCRadiciProtette[$base]) { return $percorso }
    if (-not (Test-Path -LiteralPath $base)) {
        $null = New-Item -ItemType Directory -Path $base -Force
    }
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

# Sottocartelle della cartella dati per l'app: nascono con lo stesso percorso sicuro delle altre (Get-CCDataDir -Sub)
# e ereditano l'ACL della radice (Utenti: sola lettura).
function Get-CCCartellaUscite {
    [CmdletBinding()]
    param()
    Get-CCDataDir -Sub 'uscite'
}

function Get-CCCartellaLicenze {
    [CmdletBinding()]
    param()
    Get-CCDataDir -Sub 'licenze'
}

# -Out: l'identificatore della busta su file e' un GUID, mai un percorso.
function Test-CCUscitaId {
    [CmdletBinding()]
    param([string]$Id)
    [bool]($Id -match '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}\z')
}

# Da amministratore non si scrive ne' si cancella in una radice dati non protetta: uscite potrebbe essere
# un collegamento o una cartella messa li' da un utente.
function Assert-CCUsciteScrivibili {
    [CmdletBinding()]
    param()
    if (Test-CCAdmin) {
        $base = Get-CCDataDir -WarningAction SilentlyContinue
        if (-not ($script:CCRadiciProtette.ContainsKey($base) -and $script:CCRadiciProtette[$base])) {
            throw "cartella dati non protetta: nessuna uscita scritta ($base)"
        }
    }
}

# Scrive la busta (UTF-8 senza BOM) in uscite\<guid>.json e toglie le uscite vecchie di oltre un'ora.
# I file .continua (il permesso di proseguire di un applica) restano 24 ore: una modifica lunga (DISM) puo'
# durare piu' di un'ora e un'altra esecuzione con -Out non deve cancellarlo, fingendo un "Ferma".
function Write-CCUscitaFile {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Id, [Parameter(Mandatory)][string]$Json)
    if (-not (Test-CCUscitaId -Id $Id)) { throw 'Parametro -Out non valido.' }
    Assert-CCUsciteScrivibili
    $dir = Get-CCCartellaUscite
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { throw "cartella uscite non disponibile: $dir" }
    $limite = (Get-Date).AddHours(-1)
    $limiteContinua = (Get-Date).AddHours(-24)
    foreach ($vecchio in @(Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue)) {
        $soglia = $limite
        if ($vecchio.Name -like '*.continua') { $soglia = $limiteContinua }
        if ($vecchio.LastWriteTime -lt $soglia) { Remove-Item -LiteralPath $vecchio.FullName -Force -ErrorAction SilentlyContinue }
    }
    $file = Join-Path $dir ($Id + '.json')
    $tmp = $file + '.tmp'
    [System.IO.File]::WriteAllText($tmp, $Json, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $file -Force
}

# Importa la licenza (tecnico.lic o casa.lic, a scelta con -Nome): file di al massimo 16384 byte, JSON con formato (il numero intero 1, come lo scrive
# nuova-licenza) e le chiavi di testo licenza e firma. La firma NON si verifica qui (la verifica l'app prima di
# chiedere l'UAC e a ogni lettura). Restituisce il percorso di destinazione.
function Import-CCLicenza {
    [CmdletBinding()]
    param([string]$Percorso, [string]$Nome = 'tecnico.lic')
    if (@('tecnico.lic', 'casa.lic') -cnotcontains $Nome) { throw "Nome di licenza non valido: '$Nome' (usare tecnico.lic o casa.lic)." }
    if ([string]::IsNullOrWhiteSpace($Percorso)) { throw 'Manca -Licenza.' }
    if (-not (Test-Path -LiteralPath $Percorso -PathType Leaf)) { throw "File di licenza non trovato: $Percorso" }
    $massimo = 16384
    $byte = New-Object byte[] ($massimo + 1)
    $letti = 0
    $flusso = [System.IO.File]::Open($Percorso, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
    try {
        while ($letti -lt $byte.Length) {
            $n = $flusso.Read($byte, $letti, $byte.Length - $letti)
            if ($n -le 0) { break }
            $letti += $n
        }
    }
    finally { $flusso.Dispose() }
    if ($letti -gt $massimo) { throw "File di licenza troppo grande (massimo $massimo byte)." }
    $contenuto = New-Object byte[] $letti
    [System.Array]::Copy($byte, $contenuto, $letti)
    $json = $null
    try {
        $testo = (New-Object System.Text.UTF8Encoding($false, $true)).GetString($contenuto).TrimStart([char]0xFEFF)
        $json = ConvertFrom-Json -InputObject $testo
    }
    catch { throw 'File di licenza non valido: non e'' JSON.' }
    # Solo un oggetto: PowerShell 7 scompone un array di un elemento nell'elemento stesso.
    if (-not $testo.TrimStart().StartsWith('{')) { throw 'File di licenza non valido: non e'' un oggetto JSON.' }
    if ($null -eq $json -or $json -isnot [System.Management.Automation.PSCustomObject]) { throw 'File di licenza non valido: non e'' un oggetto JSON.' }
    # formato: un intero (Int32 in PowerShell 5.1, Int64 in 7) uguale a 1; mai testo, decimali o booleani.
    $f = $json.PSObject.Properties['formato']
    $intero = ($null -ne $f) -and (($f.Value -is [int]) -or ($f.Value -is [long]))
    if (-not $intero -or [long]$f.Value -ne 1) { throw 'File di licenza non valido: il formato deve essere il numero 1.' }
    foreach ($chiave in 'licenza', 'firma') {
        $p = $json.PSObject.Properties[$chiave]
        if ($null -eq $p -or $p.Value -isnot [string]) { throw "File di licenza non valido: manca la chiave di testo '$chiave'." }
    }
    Assert-CCDataDirProtetta
    $dir = Get-CCCartellaLicenze
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { throw "cartella licenze non disponibile: $dir" }
    $destinazione = Join-Path $dir $Nome
    $tmp = $destinazione + '.tmp'
    [System.IO.File]::WriteAllBytes($tmp, $contenuto)
    Move-Item -LiteralPath $tmp -Destination $destinazione -Force
    $destinazione
}
