# Flusso completo dalla CLI. Serve un amministratore: sulle macchine senza diritti i test vengono saltati.
$script:EAAdmin = $false
try {
    $idCorrente = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $script:EAAdmin = (New-Object System.Security.Principal.WindowsPrincipal($idCorrente)).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}
catch { $script:EAAdmin = $false }

BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Cli = Join-Path $script:Root 'engine\clearcheck.ps1'
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    if ($PSVersionTable.PSEdition -eq 'Core') { $script:Exe = (Get-Process -Id $PID).Path } else { $script:Exe = 'powershell.exe' }
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:VecchioData = $env:VMCC_DATA
    $script:VecchioNonAdmin = $env:VMCC_FORCE_NONADMIN
    . (Join-Path $PSScriptRoot 'Supporto.ps1')
    $script:BaseFidata = New-TestBaseFidata
    $script:DatiE2E = New-TestPercorsoDati 'vmcc-e2e-'
    $env:VMCC_DATA = $script:DatiE2E
    $env:VMCC_FORCE_NONADMIN = $null

    function Invoke-CCCliE2E {
        param([string[]]$Argomenti)
        $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Cli @Argomenti 2>$null
        $testo = (($out | ForEach-Object { "$_" }) -join "`n")
        $json = $null
        try { $json = $testo | ConvertFrom-Json } catch { $json = $null }
        [pscustomobject]@{ Codice = $LASTEXITCODE; Testo = $testo; Json = $json }
    }
    function Get-CCNumeroSessioni {
        $d = Join-Path $script:DatiE2E 'sessioni'
        if (-not (Test-Path -LiteralPath $d)) { return 0 }
        @(Get-ChildItem -LiteralPath $d -Directory).Count
    }
    function ConvertTo-CCStatoTesto {
        param($Stato)
        ConvertTo-Json -InputObject $Stato -Depth 6 -Compress
    }
}

AfterAll {
    # Se applica ha programmato la misura dopo il riavvio, non deve restare nulla sul computer.
    try { Unregister-CCAfterReboot } catch { $null = $_ }
    $env:VMCC_DATA = $script:VecchioData
    $env:VMCC_FORCE_NONADMIN = $script:VecchioNonAdmin
    Remove-TestBaseFidata $script:BaseFidata
}

Describe 'flusso completo' -Skip:(-not $script:EAAdmin) {
    It 'profilo-auto, piano, applica, sessioni, report, ripristina' {
        # 1. profilo automatico
        $pa = Invoke-CCCliE2E -Argomenti @('-Comando', 'profilo-auto')
        $pa.Codice | Should -Be 0
        $pa.Json.ok | Should -BeTrue
        $pa.Json.dati.PSObject.Properties.Name | Should -Contain 'stampa'

        # 2. profilo con il sintomo "avvio" e piano per il cliente
        # Il profilo sta fuori dalla cartella dati: un file estraneo li' dentro la renderebbe "non nostra".
        $fileProfilo = $script:DatiE2E + '-profilo.json'
        [System.IO.File]::WriteAllText($fileProfilo, '{"etichette":[],"sintomi":["avvio"]}')
        $pi = Invoke-CCCliE2E -Argomenti @('-Comando', 'piano', '-Modalita', 'cliente', '-Profilo', $fileProfilo)
        $pi.Codice | Should -Be 0
        $piano = @($pi.Json.dati)
        $piano.Count | Should -BeGreaterThan 0

        # 3. le prime 3 azioni reversibili: niente rete, scheda di rete, DNS
        $scelte = @($piano | Where-Object {
                $ex = Get-CCExecutor -Tipo ([string]$_.tipo)
                $null -ne $ex -and $ex.Reversibile -and
                @('rete', 'rete-reset', 'scheda-energia') -notcontains [string]$_.tipo -and
                ([string]$_.id + ' ' + [string]$_.titolo) -notmatch '(?i)dns'
            } | Select-Object -First 3)
        if ($scelte.Count -lt 1) { throw 'Nessuna azione reversibile adatta nel piano del cliente: il test non puo'' procedere.' }
        $ids = @($scelte | ForEach-Object { [string]$_.id })

        # La misura "prima" che l'app ha mostrato: applica la usa al posto di rifarla (solo i numeri, ricostruiti).
        $fileMisura = $script:DatiE2E + '-misura prima.json'
        $misuraApp = [ordered]@{
            data = (Get-Date).AddMinutes(-5).ToString('yyyy-MM-ddTHH:mm:ss'); avvio_s = 55.5; avvio_principale_s = 30.1; ram_usata_pct = 71.5
            ram_totale_gb = 8; processi = 4242; avvio_attivi = 13; servizi_automatici_attivi = 90; spazio_libero_gb = 50.5
            spazio_libero_pct = 20.5; rete = [ordered]@{ critici = 0; avvisi = 0 }; salvata = $false; intruso = 'C:\Windows'
        }
        [System.IO.File]::WriteAllText($fileMisura, (ConvertTo-Json -InputObject $misuraApp -Depth 4))
        $ap = Invoke-CCCliE2E -Argomenti @('-Comando', 'applica', '-Modalita', 'cliente', '-Profilo', $fileProfilo, '-MisuraPrima', $fileMisura, '-Azioni', ($ids -join ','), '-Secondi', '5')
        $ap.Json | Should -Not -BeNullOrEmpty
        $ap.Json.ok | Should -BeTrue -Because ($ap.Json.errori -join ' ')
        $ap.Codice | Should -BeIn @(0, 1)
        $sess = $ap.Json.dati
        $sess.id | Should -Match '^\d{8}-\d{6}-[A-Za-z0-9]{4}$'
        @($sess.voci).Count | Should -Be $ids.Count
        foreach ($v in @($sess.voci)) { $v.esito | Should -Be 'fatto' }
        $sess.misura_prima | Should -Not -BeNullOrEmpty
        $sess.misura_prima.processi | Should -Be 4242
        $sess.misura_prima.ram_usata_pct | Should -Be 71.5
        $sess.misura_prima.PSObject.Properties.Name | Should -Not -Contain 'intruso'
        ($ap.Json.avvisi -join ' ') | Should -Not -Match 'misura iniziale'
        # Il file dell'app si legge e basta.
        Test-Path -LiteralPath $fileMisura | Should -BeTrue
        $sess.profilo | Should -Not -BeNullOrEmpty
        # Misura dopo: subito, oppure in attesa del riavvio (mai nessuna delle due).
        (($null -ne $sess.misura_dopo) -or [bool]$sess.misura_dopo_attesa) | Should -BeTrue
        $script:IdE2E = [string]$sess.id

        # 4. lo storico contiene la sessione
        $se = Invoke-CCCliE2E -Argomenti @('-Comando', 'sessioni')
        $se.Codice | Should -Be 0
        @($se.Json.dati.sessioni | Where-Object { $_.id -eq $script:IdE2E }).Count | Should -Be 1

        # 5. report HTML e JSON validi
        $re = Invoke-CCCliE2E -Argomenti @('-Comando', 'report', '-Sessione', $script:IdE2E, '-Cliente', 'Mario Rossi', '-Tecnico', 'Mike')
        $re.Codice | Should -Be 0
        Test-Path -LiteralPath $re.Json.dati.html | Should -BeTrue
        Test-Path -LiteralPath $re.Json.dati.json | Should -BeTrue
        $rj = Get-Content -LiteralPath $re.Json.dati.json -Raw -Encoding UTF8 | ConvertFrom-Json
        $rj.sessione | Should -Be $script:IdE2E
        $html = Get-Content -LiteralPath $re.Json.dati.html -Raw -Encoding UTF8
        $html | Should -Match 'Come annullare'
        $html | Should -Match 'Mario Rossi'

        # 6. ripristina: lo stato di ogni azione torna a stato_prima
        $ri = Invoke-CCCliE2E -Argomenti @('-Comando', 'ripristina', '-Sessione', $script:IdE2E)
        $ri.Codice | Should -Be 0
        foreach ($e in @($ri.Json.dati)) { $e.esito | Should -Be 'ripristinata' }
        $salvata = Get-CCSession -Id $script:IdE2E
        foreach ($v in @($salvata.voci)) {
            $ex = Get-CCExecutor -Tipo ([string]$v.tipo)
            $ora = & $ex.GetState $v.azione
            ConvertTo-CCStatoTesto $ora | Should -Be (ConvertTo-CCStatoTesto $v.stato_prima)
        }
    }

    It 'la sessione registra l esito del punto di ripristino' {
        $script:IdE2E | Should -Not -BeNullOrEmpty
        $s = Get-CCSession -Id $script:IdE2E
        $s.PSObject.Properties.Name | Should -Contain 'punto_ripristino'
        $s.punto_ripristino | Should -BeOfType [bool]
        if (-not $s.punto_ripristino) { [string]$s.punto_ripristino_motivo | Should -Not -BeNullOrEmpty }
    }

    It 'il report HTML contiene il punteggio e la sezione Come annullare' {
        $r = New-CCReport -Sessione $script:IdE2E
        $h = Get-Content -LiteralPath $r.html -Raw -Encoding UTF8
        $h | Should -Match 'Come annullare'
        $h | Should -Match '(?i)punteggio'
    }

    It 'applica e ripristina escono con 3 se la cartella dati non si puo proteggere; le letture avvisano' {
        $radice = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-e2e-link-' + [guid]::NewGuid().ToString('N'))
        $fuori = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-e2e-fuori-' + [guid]::NewGuid().ToString('N'))
        $link = Join-Path $radice 'report'
        $vecchio = $env:VMCC_DATA
        try {
            $null = New-Item -ItemType Directory -Path $radice, $fuori -Force
            $null = New-Item -ItemType Junction -Path $link -Target $fuori
            $env:VMCC_DATA = $radice
            $a = Invoke-CCCliE2E -Argomenti @('-Comando', 'applica', '-Azioni', 'popup-cdm-338389', '-Secondi', '5')
            $a.Codice | Should -Be 3
            $a.Json.ok | Should -BeFalse
            ($a.Json.errori -join ' ') | Should -Match 'proteggere'
            Test-Path -LiteralPath (Join-Path $radice 'sessioni') | Should -BeFalse
            $r = Invoke-CCCliE2E -Argomenti @('-Comando', 'ripristina', '-Sessione', '20261204-101500-ab12')
            $r.Codice | Should -Be 3
            ($r.Json.errori -join ' ') | Should -Match 'proteggere'
            $l = Invoke-CCCliE2E -Argomenti @('-Comando', 'sessioni')
            $l.Codice | Should -Be 0
            ($l.Json.avvisi -join ' ') | Should -Match 'proteggere'
        }
        finally {
            $env:VMCC_DATA = $vecchio
            if (Test-Path -LiteralPath $link) { [System.IO.Directory]::Delete($link, $false) }
            foreach ($d in @($radice, $fuori)) { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue } }
        }
    }

    It 'applica con un id inesistente esce con 3 e non crea sessioni' {
        $prima = Get-CCNumeroSessioni
        $r = Invoke-CCCliE2E -Argomenti @('-Comando', 'applica', '-Azioni', 'id-che-non-esiste', '-Secondi', '5')
        $r.Codice | Should -Be 3
        $r.Json.ok | Should -BeFalse
        Get-CCNumeroSessioni | Should -Be $prima
    }
}

Describe 'senza amministratore' {
    It 'applica senza amministratore esce con 3 e non crea sessioni' {
        $prima = Get-CCNumeroSessioni
        $env:VMCC_FORCE_NONADMIN = '1'
        try {
            $r = Invoke-CCCliE2E -Argomenti @('-Comando', 'applica', '-Azioni', 'popup-cdm-338389', '-Secondi', '5')
        }
        finally { $env:VMCC_FORCE_NONADMIN = $null }
        $r.Codice | Should -Be 3
        $r.Json.ok | Should -BeFalse
        ($r.Json.errori -join ' ') | Should -Match '(?i)amministrator'
        Get-CCNumeroSessioni | Should -Be $prima
    }
    It 'report senza amministratore esce con 3 e non scrive niente' {
        $env:VMCC_FORCE_NONADMIN = '1'
        try {
            $r = Invoke-CCCliE2E -Argomenti @('-Comando', 'report', '-Sessione', '20261204-101500-ab12')
        }
        finally { $env:VMCC_FORCE_NONADMIN = $null }
        $r.Codice | Should -Be 3
        $r.Json.ok | Should -BeFalse
        ($r.Json.errori -join ' ') | Should -Match '(?i)amministrator'
    }
    It 'ripristina senza amministratore esce con 3' {
        $env:VMCC_FORCE_NONADMIN = '1'
        try {
            $r = Invoke-CCCliE2E -Argomenti @('-Comando', 'ripristina', '-Sessione', '20261204-101500-ab12')
        }
        finally { $env:VMCC_FORCE_NONADMIN = $null }
        $r.Codice | Should -Be 3
        $r.Json.ok | Should -BeFalse
    }
}
