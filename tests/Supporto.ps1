# Funzioni comuni ai test (si carica con un punto nel BeforeAll di ogni file).
# Da amministratore il motore accetta una VMCC_DATA solo sotto cartelle di Amministratori, SYSTEM o
# TrustedInstaller: la base dei test sta quindi in ProgramData, con proprietario Amministratori, e si toglie
# nell'AfterAll. Senza diritti di amministratore basta la cartella temporanea.

function Test-SupportoAdmin {
    # Su Linux (prove locali del motore) non c'e' un principale Windows: mai amministratore.
    if ($PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows) { return $false }
    $id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object System.Security.Principal.WindowsPrincipal($id)).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function New-TestBaseFidata {
    if (Test-SupportoAdmin) {
        $base = Join-Path $env:ProgramData ('VMCCTest-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $base -Force
        # Regole strette e non ereditate da ProgramData (che concede agli utenti di creare e al creatore tutto):
        # Amministratori e SYSTEM controllo completo, Utenti solo lettura, proprietario Amministratori.
        $sid = { param($t) New-Object System.Security.Principal.SecurityIdentifier($t) }
        $acl = New-Object System.Security.AccessControl.DirectorySecurity
        $acl.SetAccessRuleProtection($true, $false)
        $acl.SetOwner((& $sid 'S-1-5-32-544'))
        foreach ($r in @(@('S-1-5-18', 'FullControl'), @('S-1-5-32-544', 'FullControl'), @('S-1-5-32-545', 'ReadAndExecute'))) {
            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule((& $sid $r[0]), $r[1], 'ContainerInherit, ObjectInherit', 'None', 'Allow')))
        }
        Set-Acl -LiteralPath $base -AclObject $acl
    }
    else {
        $base = Join-Path ([System.IO.Path]::GetTempPath()) ('VMCCTest-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $base -Force
    }
    $base
}

# Percorso (non creato) per una cartella dati di prova dentro la base del file di test.
function New-TestPercorsoDati {
    param([string]$Prefisso = 'dati-')
    Join-Path $script:BaseFidata ($Prefisso + [guid]::NewGuid().ToString('N'))
}

function Remove-TestBaseFidata {
    param([string]$Base)
    if (Get-Command Clear-CCRadiciBloccate -ErrorAction SilentlyContinue) { Clear-CCRadiciBloccate }
    if ($Base -and (Test-Path -LiteralPath $Base)) {
        # Prima i collegamenti (senza seguirli), poi il resto.
        foreach ($l in @(Get-ChildItem -LiteralPath $Base -Recurse -Force -Attributes ReparsePoint -ErrorAction SilentlyContinue)) {
            try { [System.IO.Directory]::Delete($l.FullName, $false) } catch { $null = $_ }
        }
        Remove-Item -LiteralPath $Base -Recurse -Force -ErrorAction SilentlyContinue
    }
}
