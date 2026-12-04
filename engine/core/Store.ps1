$script:CCRadiciProtette = @{}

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
            Protect-CCPath -Path $base
            $script:CCRadiciProtette[$base] = $true
        }
        catch { Write-Warning "Impossibile proteggere la cartella dati: $($_.Exception.Message)" }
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
