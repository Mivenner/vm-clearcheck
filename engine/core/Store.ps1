$script:CCRadiciProtette = @{}
$script:CCRadiciErrore = @{}
# Proprietari ammessi dentro la cartella dati: Amministratori e SYSTEM. Qualsiasi altro proprietario (per esempio
# un utente normale che ha creato misure\ o sessioni\ senza diritti) ha WRITE_DAC implicito e va sostituito.
$script:CCProprietariAmmessi = @('S-1-5-32-544', 'S-1-5-18')

# Cartella accessibile in scrittura solo ad Amministratori e SYSTEM; gli utenti normali leggono soltanto.
# Si usano i SID, mai i nomi (cambiano con la lingua di Windows).
function Protect-CCPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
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
    Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
}

function Test-CCReparsePoint {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $attributi = [System.IO.File]::GetAttributes($Path)
    [bool]($attributi -band [System.IO.FileAttributes]::ReparsePoint)
}

# Collegamenti (junction, link simbolici) sotto una cartella, senza mai seguirli.
function Find-CCReparsePoint {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $trovati = New-Object System.Collections.ArrayList
    $pila = New-Object System.Collections.Generic.Stack[string]
    $pila.Push($Path)
    while ($pila.Count -gt 0) {
        $corrente = $pila.Pop()
        foreach ($figlio in @(Get-ChildItem -LiteralPath $corrente -Force -ErrorAction SilentlyContinue)) {
            if ($figlio.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { $null = $trovati.Add($figlio.FullName); continue }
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

# Protegge la cartella dati e tutto quello che contiene (solo da amministratore).
# Rifiuta (throw) se la cartella o un elemento al suo interno e' un collegamento: non si segue mai.
# Gli elementi vengono sistemati dall'alto verso il basso e una cartella si apre solo dopo averle tolto
# il proprietario utente: chi l'aveva creata non puo' piu' piantarci dentro collegamenti nel frattempo.
function Protect-CCDataRoot {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if (Test-CCReparsePoint -Path $Path) { throw "la cartella dati e' un collegamento (junction o link): $Path" }
    $collegamenti = @(Find-CCReparsePoint -Path $Path)
    if ($collegamenti.Count -gt 0) { throw ('la cartella dati contiene collegamenti (junction o link) non ammessi: ' + ($collegamenti -join ', ')) }
    Protect-CCPath -Path $Path
    $pila = New-Object System.Collections.Generic.Stack[string]
    $pila.Push($Path)
    while ($pila.Count -gt 0) {
        $corrente = $pila.Pop()
        foreach ($figlio in @(Get-ChildItem -LiteralPath $corrente -Force -ErrorAction Stop)) {
            $elemento = $figlio.FullName
            if (Test-CCReparsePoint -Path $elemento) { throw "collegamento non ammesso nella cartella dati: $elemento" }
            if (Test-CCVoceDaSistemare -Path $elemento) {
                # /L agisce sull'elemento stesso e mai sulla destinazione di un collegamento; niente /T.
                Invoke-CCIcacls -Path $elemento -Argomenti @('/setowner', '*S-1-5-32-544', '/L', '/C', '/Q')
                Invoke-CCIcacls -Path $elemento -Argomenti @('/reset', '/L', '/C', '/Q')
                if (Test-CCReparsePoint -Path $elemento) { throw "collegamento non ammesso nella cartella dati: $elemento" }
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

function Get-CCDataDir {
    [CmdletBinding()]
    param([string]$Sub = '')
    if ($env:VMCC_DATA) {
        $base = $env:VMCC_DATA
    }
    else {
        $pd = $env:ProgramData
        if (-not $pd) { $pd = [System.Environment]::GetFolderPath('CommonApplicationData') }
        $base = Join-Path $pd 'VM ClearCheck'
    }
    if (-not (Test-Path -LiteralPath $base)) {
        $null = New-Item -ItemType Directory -Path $base -Force
    }
    if ((Test-CCAdmin) -and -not $script:CCRadiciProtette.ContainsKey($base)) {
        try {
            Protect-CCDataRoot -Path $base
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
