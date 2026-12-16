# Modulo Programmi all'avvio: inventario, esecutori 'avvio-run' e 'attivita', azioni generate.

# Copiata alla lettera da vm-netcheck-win.ps1.
$script:CCAvvioSospettaRx = '(?i)(powershell[^|]*(-enc|-e\s|hidden|bypass|downloadstring|iex|invoke-webrequest)|mshta|wscript|cscript|\.vbs\b|\.js\b|\.hta\b|rundll32[^|]*(http|javascript)|regsvr32[^|]*/i:|netsh[^|]*(proxy|winsock|interface)|route\s+(add|-p)|\\AppData\\Local\\Temp\\|\\Users\\Public\\|bitsadmin|certutil[^|]*-urlcache)'
$script:CCApprovatoBase = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'

function Get-CCAvvioNoti {
    [CmdletBinding()]
    param([string]$Percorso)
    if (-not $Percorso) { $Percorso = Join-Path $script:CCRoot 'catalog\avvio-noti.json' }
    $noti = @(Read-CCJson -Percorso $Percorso)
    # La nota sta in catalog/testi.<lingua>.json (sezione avvio, per id): si fonde qui, con ripiego
    # italiano; una nota gia' presente nella voce (cataloghi di prova) resta se nei testi non c'e'.
    $cartella = Split-Path -Parent $Percorso
    foreach ($n in $noti) {
        if ($null -eq $n -or -not $n.id) { continue }
        $nota = Get-CCTestoCatalogo -Cartella $cartella -Sezione 'avvio' -Id ([string]$n.id) -Campo 'nota'
        if ($null -ne $nota) { $n | Add-Member -NotePropertyName nota -NotePropertyValue $nota -Force }
    }
    $noti
}

function ConvertTo-CCIdAscii {
    param([AllowEmptyString()][string]$Testo)
    $scomposto = $Testo.Normalize([System.Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $scomposto.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) { $null = $sb.Append($c) }
    }
    # -creplace (sensibile alle maiuscole): con -replace .NET 7+ lascerebbe passare lettere come U+017F e U+212A,
    # equivalenti a s e k senza distinzione di maiuscole. L'id deve restare [a-z0-9-] (l'app lo controlla).
    $s = ($sb.ToString().ToLowerInvariant() -creplace '[^a-z0-9]+', '-').Trim('-')
    $troncato = $false
    if ($s.Length -gt 60) { $s = $s.Substring(0, 60).Trim('-'); $troncato = $true }
    if ($s.Length -eq 0) { $s = 'x' }
    # Con caratteri non ASCII il nome pulito puo' coincidere con un altro: si aggiunge un'impronta stabile.
    if ($troncato -or $Testo -match '[^\x20-\x7E]') {
        $sha = [System.Security.Cryptography.SHA1]::Create()
        $h = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Testo))
        $s = $s + '-' + ((($h | Select-Object -First 3) | ForEach-Object { $_.ToString('x2') }) -join '')
    }
    $s
}

function Get-CCAvvioId {
    param([string]$Origine, [string]$Approvato, [string]$Nome, [string]$PercorsoTask)
    $base = 'avvio-' + $Origine
    if ($Approvato -eq 'Run32') { $base += '-32' }
    $base + '-' + (ConvertTo-CCIdAscii -Testo ($PercorsoTask + $Nome))
}

function Get-CCAvvioRunChiave {
    param([string]$Radice, [string]$Approvato)
    if ($Radice -eq 'HKCU') { return 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' }
    if ($Approvato -eq 'Run32') { return 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run' }
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
}

function Get-CCAvvioCartella {
    param([string]$Radice)
    if ($Radice -eq 'HKCU') { return [System.Environment]::GetFolderPath('Startup') }
    [System.Environment]::GetFolderPath('CommonStartup')
}

function Get-CCAvvioApprovatoChiave {
    param([string]$Radice, [string]$Approvato)
    $Radice + ':\' + $script:CCApprovatoBase + '\' + $Approvato
}

# Byte di StartupApproved per la voce, oppure $null se il valore non esiste.
function Get-CCAvvioApprovatoByte {
    param([string]$Radice, [string]$Approvato, [string]$Nome)
    $k = Get-CCAvvioApprovatoChiave -Radice $Radice -Approvato $Approvato
    if (-not (Test-Path -LiteralPath $k)) { return $null }
    $voce = Get-ItemProperty -LiteralPath $k -ErrorAction SilentlyContinue
    if ($null -eq $voce) { return $null }
    $p = $voce.PSObject.Properties[$Nome]
    if ($null -eq $p) { return $null }
    [byte[]]$p.Value
}

function Test-CCAvvioDisattivata {
    param($Byte)
    if ($null -eq $Byte) { return $false }
    $b = @($Byte)
    if ($b.Count -eq 0) { return $false }
    (([int]$b[0]) -band 1) -eq 1
}

function Test-CCAvvioVoceEsiste {
    param([string]$Radice, [string]$Approvato, [string]$Nome)
    if ($Approvato -eq 'StartupFolder') {
        $dir = Get-CCAvvioCartella -Radice $Radice
        if (-not $dir) { return $false }
        return (Test-Path -LiteralPath (Join-Path $dir $Nome))
    }
    $k = Get-CCAvvioRunChiave -Radice $Radice -Approvato $Approvato
    if (-not (Test-Path -LiteralPath $k)) { return $false }
    $voce = Get-ItemProperty -LiteralPath $k -ErrorAction SilentlyContinue
    if ($null -eq $voce) { return $false }
    $null -ne $voce.PSObject.Properties[$Nome]
}

function Get-CCPercorsoDaComando {
    param([AllowEmptyString()][string]$Comando)
    $c = [System.Environment]::ExpandEnvironmentVariables(([string]$Comando).Trim())
    if (-not $c) { return '' }
    $m = [regex]::Match($c, '^"([^"]+)"')
    if ($m.Success) { return $m.Groups[1].Value }
    $m = [regex]::Match($c, '(?i)^(.+?\.(exe|bat|cmd|com|ps1|vbs|js|hta|msi|lnk|dll))(\s|$)')
    if ($m.Success) { return $m.Groups[1].Value }
    ($c -split '\s+')[0]
}

function Get-CCFirmaFile {
    param([AllowEmptyString()][string]$Percorso)
    $ris = [pscustomobject]@{ editore = ''; firma = 'n/d' }
    try {
        if (-not $Percorso -or -not (Test-Path -LiteralPath $Percorso -PathType Leaf)) { return $ris }
        $sig = Get-AuthenticodeSignature -LiteralPath $Percorso -ErrorAction Stop
        $ris.firma = [string]$sig.Status
        if ($null -ne $sig.SignerCertificate) {
            $m = [regex]::Match([string]$sig.SignerCertificate.Subject, 'CN=(?:"([^"]+)"|([^,]+))')
            if ($m.Success) { $ris.editore = ($m.Groups[1].Value + $m.Groups[2].Value).Trim() }
        }
        if (-not $ris.editore) {
            $ris.editore = [string](Get-Item -LiteralPath $Percorso -ErrorAction Stop).VersionInfo.CompanyName
        }
    }
    catch { $null = $_ }
    $ris
}

function Find-CCAvvioNota {
    param($Voce, $Noti)
    foreach ($n in @($Noti)) {
        if ($null -eq $n -or -not $n.modello) { continue }
        try {
            if (([string]$Voce.nome -match [string]$n.modello) -or ([string]$Voce.percorso_file -match [string]$n.modello)) { return $n }
        }
        catch { $null = $_ }
    }
    $null
}


# Categorie protette dalle risposte d'uso: una voce di avvio/servizio/attivita'
# che appartiene a una categoria dichiarata dall'utente (remoto, gaming, stampa...)
# non si propone mai. Riconoscimento per nome, comando, percorso ed editore,
# piu' il campo bloccata_da delle voci note (avvio-noti.json).
$script:CCCategorieProtette = [ordered]@{
    remoto       = '(?i)anydesk|rustdesk|teamviewer|splashtop|logmein|gotomypc|chrome ?remote ?desktop|remoting_host|chromoting|parsec|screenconnect|connectwise|bomgar|beyondtrust|dwagent|meshcentral|ultraviewer|supremo|ammyy|aeroadmin|getscreen'
    gaming       = '(?i)steam|discord|epic ?games|battle\.?net|blizzard|riot|league ?of ?legends|valorant|\bea ?app\b|origin\.exe|ubisoft|uplay|gog ?galaxy|twitch|overwolf|nvidia ?(geforce|app)|amd ?software|razer|logitech ?g ?hub|steelseries|icue|corsair'
    stampa       = '(?i)spooler|print|stampant|epson|canon|brother|hp ?(smart|support|print)|lexmark|xerox|kyocera|ricoh'
    bluetooth    = '(?i)bluetooth'
    condivisione = '(?i)lanman|smb|condivision|file ?sharing|syncthing|resilio'
    touch        = '(?i)touch ?screen|pen ?service|wacom|huion'
    aziendale    = '(?i)intune|company ?portal|endpoint|edr|sentinel|crowdstrike|carbon ?black|tanium|landesk|ivanti|sccm|configmgr'
}
function Get-CCCategorieProtette {
    param($Voce, $Nota)
    $categorie = New-Object System.Collections.ArrayList
    if ($null -ne $Nota -and $Nota.PSObject.Properties['bloccata_da']) {
        foreach ($c in @(ConvertTo-CCList $Nota.bloccata_da)) { if (-not $categorie.Contains($c)) { $null = $categorie.Add($c) } }
    }
    $testo = (@([string]$Voce.nome, [string]$Voce.comando, [string]$Voce.percorso_file, [string]$Voce.editore) -join ' ')
    foreach ($nome in $script:CCCategorieProtette.Keys) {
        if ($testo -match $script:CCCategorieProtette[$nome] -and -not $categorie.Contains($nome)) { $null = $categorie.Add($nome) }
    }
    @($categorie)
}
function Test-CCAccessoRemoto {
    param($Voce, $Nota)
    @(Get-CCCategorieProtette -Voce $Voce -Nota $Nota) -contains 'remoto'
}

function New-CCVoceAvvio {
    param(
        [string]$Origine, [string]$Nome, [AllowEmptyString()][string]$Comando, [AllowEmptyString()][string]$PercorsoFile,
        [bool]$Attiva, [string]$Approvato = '', [string]$Radice = '', [string]$PercorsoTask = '', $Noti = @(),
        $Firma = $null
    )
    if ($null -eq $Firma) { $Firma = Get-CCFirmaFile -Percorso $PercorsoFile }
    $sospetta = ([string]$Comando -match $script:CCAvvioSospettaRx)
    $voce = [pscustomobject][ordered]@{
        id            = Get-CCAvvioId -Origine $Origine -Approvato $Approvato -Nome $Nome -PercorsoTask $PercorsoTask
        origine       = $Origine
        nome          = $Nome
        comando       = $Comando
        percorso_file = $PercorsoFile
        editore       = [string]$Firma.editore
        firma         = [string]$Firma.firma
        attiva        = $Attiva
        nota          = ''
        sospetta      = $sospetta
        approvato     = $Approvato
        radice        = $Radice
        percorso_task = $PercorsoTask
    }
    $nota = Find-CCAvvioNota -Voce $voce -Noti $Noti
    if ($null -ne $nota) { $voce.nota = [string]$nota.nota }
    $voce
}

function Get-CCStartupItems {
    [CmdletBinding()]
    param([switch]$SenzaServizi)
    $noti = @()
    try { $noti = @(Get-CCAvvioNoti) } catch { $noti = @() }
    $voci = New-Object System.Collections.ArrayList

    # 1) Chiavi Run
    $sorgentiRun = @(
        @{ Radice = 'HKCU'; Approvato = 'Run'; Origine = 'run-utente' },
        @{ Radice = 'HKLM'; Approvato = 'Run'; Origine = 'run-macchina' },
        @{ Radice = 'HKLM'; Approvato = 'Run32'; Origine = 'run-macchina' }
    )
    foreach ($s in $sorgentiRun) {
        try {
            $k = Get-CCAvvioRunChiave -Radice $s.Radice -Approvato $s.Approvato
            if (-not (Test-Path -LiteralPath $k)) { continue }
            $item = Get-ItemProperty -LiteralPath $k -ErrorAction Stop
            foreach ($p in @($item.PSObject.Properties)) {
                if ($p.Name -match '^PS(Path|ParentPath|ChildName|Drive|Provider)$' -or $p.Name -eq '(default)') { continue }
                $cmd = [string]$p.Value
                $byte = Get-CCAvvioApprovatoByte -Radice $s.Radice -Approvato $s.Approvato -Nome $p.Name
                $null = $voci.Add((New-CCVoceAvvio -Origine $s.Origine -Nome $p.Name -Comando $cmd -PercorsoFile (Get-CCPercorsoDaComando $cmd) `
                            -Attiva (-not (Test-CCAvvioDisattivata $byte)) -Approvato $s.Approvato -Radice $s.Radice -Noti $noti))
            }
        }
        catch { Write-CCAvviso (Get-CCTesto -Chiave 'avvio.runNonLetta' -Valori @{ errore = [string]$_.Exception.Message }) }
    }

    # 2) Cartelle Esecuzione automatica
    foreach ($s in @(@{ Radice = 'HKCU'; Origine = 'cartella-utente' }, @{ Radice = 'HKLM'; Origine = 'cartella-comune' })) {
        try {
            $dir = Get-CCAvvioCartella -Radice $s.Radice
            if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { continue }
            foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' })) {
                $cmd = $f.FullName
                $file = $f.FullName
                if ($f.Extension -eq '.lnk') {
                    try {
                        $sh = New-Object -ComObject WScript.Shell
                        $lnk = $sh.CreateShortcut($f.FullName)
                        if ($lnk.TargetPath) { $file = [string]$lnk.TargetPath; $cmd = (([string]$lnk.TargetPath) + ' ' + ([string]$lnk.Arguments)).Trim() }
                    }
                    catch { $null = $_ }
                }
                $byte = Get-CCAvvioApprovatoByte -Radice $s.Radice -Approvato 'StartupFolder' -Nome $f.Name
                $v = New-CCVoceAvvio -Origine $s.Origine -Nome $f.Name -Comando $cmd -PercorsoFile $file `
                    -Attiva (-not (Test-CCAvvioDisattivata $byte)) -Approvato 'StartupFolder' -Radice $s.Radice -Noti $noti
                if ($f.Extension -match '(?i)^\.(vbs|js|hta|bat|cmd|ps1)$') { $v.sospetta = $true }
                $null = $voci.Add($v)
            }
        }
        catch { Write-CCAvviso (Get-CCTesto -Chiave 'avvio.cartellaNonLetta' -Valori @{ errore = [string]$_.Exception.Message }) }
    }

    # 3) Attivita' pianificate non Microsoft con trigger all'accesso o all'avvio
    try {
        foreach ($t in @(Get-ScheduledTask -ErrorAction Stop)) {
            if ([string]$t.TaskPath -like '\Microsoft\*') { continue }
            $trigger = @(@($t.Triggers) | Where-Object { $null -ne $_ -and $_.CimClass.CimClassName -match 'LogonTrigger|BootTrigger' })
            if ($trigger.Count -eq 0) { continue }
            $az = @($t.Actions | Where-Object { $null -ne $_ -and $_.PSObject.Properties['Execute'] })
            $cmd = ''
            $file = ''
            if ($az.Count -gt 0) {
                $cmd = (([string]$az[0].Execute) + ' ' + ([string]$az[0].Arguments)).Trim()
                $file = Get-CCPercorsoDaComando ([string]$az[0].Execute)
            }
            $null = $voci.Add((New-CCVoceAvvio -Origine 'attivita' -Nome ([string]$t.TaskName) -Comando $cmd -PercorsoFile $file `
                        -Attiva ([string]$t.State -ne 'Disabled') -PercorsoTask ([string]$t.TaskPath) -Noti $noti))
        }
    }
    catch { Write-CCAvviso (Get-CCTesto -Chiave 'avvio.attivitaNonLette' -Valori @{ errore = [string]$_.Exception.Message }) }

    # 4) Servizi di terzi con avvio automatico (mai quelli di Windows ne' quelli protetti)
    if (-not $SenzaServizi) {
        try {
            $win = [System.Environment]::GetEnvironmentVariable('SystemRoot')
            foreach ($sv in @(Get-CimInstance -ClassName Win32_Service -Filter "StartMode='Auto'" -ErrorAction Stop)) {
                if ($script:CCServiziProtetti -contains [string]$sv.Name) { continue }
                $cmd = [string]$sv.PathName
                if (-not $cmd) { continue }
                $file = Get-CCPercorsoDaComando $cmd
                if ($win -and $file -like ($win + '\*')) { continue }
                $firma = Get-CCFirmaFile -Percorso $file
                if ([string]$firma.editore -match 'Microsoft' -or $file -match '(?i)\\Microsoft[^\\]*\\') { continue }
                $v = New-CCVoceAvvio -Origine 'servizio-terzi' -Nome ([string]$sv.Name) -Comando $cmd -PercorsoFile $file -Attiva $true -Noti $noti -Firma $firma
                $null = $voci.Add($v)
            }
        }
        catch { Write-CCAvviso (Get-CCTesto -Chiave 'avvio.serviziNonLetti' -Valori @{ errore = [string]$_.Exception.Message }) }
    }
    foreach ($x in $voci) { $x }
}

# --- Esecutore 'avvio-run': disattiva come Gestione attivita' (StartupApproved), non cancella mai la voce ---

Register-CCExecutor -Tipo 'avvio-run' -Reversibile $true `
    -GetState {
        param($Azione)
        $p = $Azione.parametri
        $b = Get-CCAvvioApprovatoByte -Radice ([string]$p.radice) -Approvato ([string]$p.approvato) -Nome ([string]$p.nome)
        if ($null -eq $b) { return $null }
        , @($b | ForEach-Object { [int]$_ })
    } `
    -Apply {
        param($Azione)
        $p = $Azione.parametri
        $k = Get-CCAvvioApprovatoChiave -Radice ([string]$p.radice) -Approvato ([string]$p.approvato)
        if (-not (Test-Path -LiteralPath $k)) { $null = New-Item -Path $k -Force -ErrorAction Stop }
        $valore = [byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        $null = Set-ItemProperty -LiteralPath $k -Name ([string]$p.nome) -Value $valore -Type Binary -ErrorAction Stop
    } `
    -Restore {
        param($Azione, $Stato)
        $p = $Azione.parametri
        $k = Get-CCAvvioApprovatoChiave -Radice ([string]$p.radice) -Approvato ([string]$p.approvato)
        if ($null -eq $Stato) {
            if (Test-Path -LiteralPath $k) { Remove-ItemProperty -LiteralPath $k -Name ([string]$p.nome) -ErrorAction SilentlyContinue }
            return
        }
        if (-not (Test-Path -LiteralPath $k)) { $null = New-Item -Path $k -Force -ErrorAction Stop }
        $valore = [byte[]]@($Stato | ForEach-Object { [byte]$_ })
        $null = Set-ItemProperty -LiteralPath $k -Name ([string]$p.nome) -Value $valore -Type Binary -ErrorAction Stop
    } `
    -Esiste {
        param($Azione)
        $p = $Azione.parametri
        Test-CCAvvioVoceEsiste -Radice ([string]$p.radice) -Approvato ([string]$p.approvato) -Nome ([string]$p.nome)
    } `
    -IsDone {
        param($Azione, $Stato)
        Test-CCAvvioDisattivata $Stato
    }

# --- Esecutore 'attivita': Disable-/Enable-ScheduledTask ---

function Format-CCTaskPath {
    param([AllowEmptyString()][string]$Percorso)
    $p = ([string]$Percorso).Trim()
    if (-not $p.StartsWith('\')) { $p = '\' + $p }
    if (-not $p.EndsWith('\')) { $p = $p + '\' }
    $p
}

function Test-CCAttivitaPropria {
    param([AllowEmptyString()][string]$Percorso)
    if ([string]::IsNullOrWhiteSpace($Percorso)) { return $false }
    (Format-CCTaskPath $Percorso) -like '\VM ClearCheck\*'
}

function Get-CCAttivita {
    param($Azione)
    $p = $Azione.parametri
    Get-ScheduledTask -TaskPath (Format-CCTaskPath ([string]$p.percorso)) -TaskName ([string]$p.nome) -ErrorAction SilentlyContinue
}

Register-CCExecutor -Tipo 'attivita' -Reversibile $true `
    -GetState {
        param($Azione)
        $t = @(Get-CCAttivita -Azione $Azione)[0]
        if ($null -eq $t) { return $null }
        [pscustomobject][ordered]@{ abilitata = ([string]$t.State -ne 'Disabled') }
    } `
    -Apply {
        param($Azione)
        $p = $Azione.parametri
        if (Test-CCAttivitaPropria -Percorso ([string]$p.percorso)) { throw (Get-CCTesto -Chiave 'avvio.attivitaPropria') }
        $null = Disable-ScheduledTask -TaskPath (Format-CCTaskPath ([string]$p.percorso)) -TaskName ([string]$p.nome) -ErrorAction Stop
    } `
    -Restore {
        param($Azione, $Stato)
        if ($null -eq $Stato) { return }
        $p = $Azione.parametri
        $tp = Format-CCTaskPath ([string]$p.percorso)
        if ($Stato.abilitata) { $null = Enable-ScheduledTask -TaskPath $tp -TaskName ([string]$p.nome) -ErrorAction Stop }
        else { $null = Disable-ScheduledTask -TaskPath $tp -TaskName ([string]$p.nome) -ErrorAction Stop }
    } `
    -Esiste {
        param($Azione)
        $null -ne @(Get-CCAttivita -Azione $Azione)[0]
    } `
    -IsDone {
        param($Azione, $Stato)
        if ($null -eq $Stato) { return $false }
        -not [bool]$Stato.abilitata
    }

# --- Azioni generate dall'inventario (fonte registrata in Get-CCPlan) ---

function New-CCAvvioAzioni {
    [CmdletBinding()]
    param(
        [ValidateSet('cliente', 'casa', 'tecnico')][string]$Modalita = 'cliente',
        [object[]]$Voci,
        [object[]]$Noti
    )
    if (-not $PSBoundParameters.ContainsKey('Noti')) { $Noti = @(Get-CCAvvioNoti) }
    if (-not $PSBoundParameters.ContainsKey('Voci')) { $Voci = @(Get-CCStartupItems -SenzaServizi:($Modalita -eq 'cliente')) }
    $visti = @{}
    foreach ($v in @($Voci)) {
        if ($null -eq $v -or -not $v.attiva) { continue }
        # Le attivita' di VM ClearCheck (la misura dopo il riavvio) non si propongono mai.
        if (Test-CCAttivitaPropria -Percorso ([string]$v.percorso_task)) { continue }
        # I componenti di Windows e di Microsoft (per esempio l'icona della sicurezza) non si propongono mai.
        $win = [System.Environment]::GetEnvironmentVariable('SystemRoot')
        if ([string]$v.editore -match 'Microsoft') { continue }
        if ($win -and [string]$v.percorso_file -like ($win + '\*')) { continue }
        $nota = Find-CCAvvioNota -Voce $v -Noti $Noti
        $categorie = @(Get-CCCategorieProtette -Voce $v -Nota $nota)
        $remoto = $categorie -contains 'remoto'
        $livello = 'avanzata'
        if ($null -ne $nota -and [string]$nota.livello -eq 'sicura') { $livello = 'sicura' }
        # Servizi di terzi e comandi sospetti non sono mai proposti al cliente.
        if ([string]$v.origine -eq 'servizio-terzi' -or $v.sospetta) { $livello = 'avanzata' }
        if ($Modalita -eq 'cliente' -and $livello -ne 'sicura') { continue }

        $nome = [string]$v.nome
        # I servizi protetti non si propongono mai (scelta voluta, non un errore da segnalare).
        if ([string]$v.origine -eq 'servizio-terzi' -and $script:CCServiziProtetti -contains $nome) { continue }
        $id = Get-CCAvvioId -Origine ([string]$v.origine) -Approvato ([string]$v.approvato) -Nome $nome -PercorsoTask ([string]$v.percorso_task)
        $generica = Get-CCTesto -Chiave 'avvio.azione.spiegazioneGenerica'
        $spiegazione = $generica
        if ($null -ne $nota -and [string]$nota.nota) { $spiegazione = Get-CCTesto -Chiave 'avvio.azione.spiegazioneConNota' -Valori @{ nota = [string]$nota.nota; generica = $generica } }
        $azione = $null
        switch ([string]$v.origine) {
            'servizio-terzi' {
                $azione = [pscustomobject]@{
                    id = $id; modulo = 'avvio'; titolo = (Get-CCTesto -Chiave 'avvio.azione.servizioTitolo' -Valori @{ nome = $nome })
                    spiegazione = (Get-CCTesto -Chiave 'avvio.azione.servizioSpiegazione' -Valori @{ nota = $(if ($null -ne $nota) { [string]$nota.nota } else { '' }) })
                    livello = 'avanzata'; tipo = 'servizio'
                    parametri = [pscustomobject]@{ nome = $nome; avvio = 'Manual' }
                    bloccata_da = @($categorie); sintomi = @(); riavvio = $false; preselezionata = (-not $remoto); avviso = $(if ($remoto) { Get-CCTesto -Chiave 'avvio.avvisoRemoto' } else { '' })
                }
            }
            'attivita' {
                $azione = [pscustomobject]@{
                    id = $id; modulo = 'avvio'; titolo = (Get-CCTesto -Chiave 'avvio.azione.attivitaTitolo' -Valori @{ nome = $nome })
                    spiegazione = $spiegazione; livello = $livello; tipo = 'attivita'
                    parametri = [pscustomobject]@{ percorso = [string]$v.percorso_task; nome = $nome }
                    bloccata_da = @($categorie); sintomi = @(); riavvio = $false; preselezionata = (-not $remoto); avviso = $(if ($remoto) { Get-CCTesto -Chiave 'avvio.avvisoRemoto' } else { '' })
                }
            }
            default {
                if ($v.approvato -and $v.radice) {
                    $azione = [pscustomobject]@{
                        id = $id; modulo = 'avvio'; titolo = (Get-CCTesto -Chiave 'avvio.azione.titolo' -Valori @{ nome = $nome })
                        spiegazione = $spiegazione; livello = $livello; tipo = 'avvio-run'
                        parametri = [pscustomobject]@{ approvato = [string]$v.approvato; radice = [string]$v.radice; nome = $nome }
                        bloccata_da = @($categorie); sintomi = @(); riavvio = $false; preselezionata = (-not $remoto); avviso = $(if ($remoto) { Get-CCTesto -Chiave 'avvio.avvisoRemoto' } else { '' })
                    }
                }
            }
        }
        if ($null -eq $azione) { continue }
        $k = $id.ToLowerInvariant()
        if ($visti.ContainsKey($k)) { continue }
        $visti[$k] = $true
        $azione
    }
}

Register-CCPlanSource -Nome 'avvio' -Source { param($Profilo, $Modalita) New-CCAvvioAzioni -Modalita $Modalita }
