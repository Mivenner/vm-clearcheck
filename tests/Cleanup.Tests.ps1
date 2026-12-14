BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    $script:Cli = Join-Path $script:Root 'engine\clearcheck.ps1'
    if ($PSVersionTable.PSEdition -eq 'Core') { $script:Exe = (Get-Process -Id $PID).Path } else { $script:Exe = 'powershell.exe' }
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:VecchioTemp = $env:TEMP
    $script:VecchioWinDir = $env:VMCC_WINDIR
    $script:VecchioLocal = $env:LOCALAPPDATA
    $script:VecchioData = $env:VMCC_DATA
    . (Join-Path $PSScriptRoot 'Supporto.ps1')
    $script:BaseFidata = New-TestBaseFidata
    $script:VecchioProfilo = $env:USERPROFILE
    $script:O = [string][char]0x00D2

    function New-TestFile {
        param([string]$Percorso, [int]$Byte = 10, [int]$Ore = 48)
        $dir = Split-Path -Parent $Percorso
        if (-not (Test-Path -LiteralPath $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
        [System.IO.File]::WriteAllBytes($Percorso, (New-Object byte[] $Byte))
        [System.IO.File]::SetLastWriteTime($Percorso, (Get-Date).AddHours(-$Ore))
    }
    function New-TestAzione {
        param([string]$Bersaglio)
        [pscustomobject]@{
            id = ('pulizia-' + $Bersaglio); modulo = 'pulizia'; titolo = ('Pulizia ' + $Bersaglio); spiegazione = 'prova'
            livello = 'sicura'; tipo = 'pulizia'
            parametri = [pscustomobject]@{ bersaglio = $Bersaglio }
            bloccata_da = @(); sintomi = @('spazio'); riavvio = $false
        }
    }
    function Invoke-TestFase {
        param([string]$Fase, $Azione)
        $ex = Get-CCExecutor -Tipo 'pulizia'
        $sb = $ex.$Fase
        & $sb $Azione
    }
    function Get-TestBersaglio {
        param([string]$Id)
        @(Get-CCCleanupTargets) | Where-Object { $_.id -eq $Id } | Select-Object -First 1
    }
}

AfterAll {
    $env:TEMP = $script:VecchioTemp
    $env:VMCC_WINDIR = $script:VecchioWinDir
    $env:LOCALAPPDATA = $script:VecchioLocal
    Remove-TestBaseFidata $script:BaseFidata
    $env:VMCC_DATA = $script:VecchioData
    $env:USERPROFILE = $script:VecchioProfilo
}

Describe 'Pulizia' {
    BeforeEach {
        $script:Base = Join-Path $TestDrive ('t' + [guid]::NewGuid().ToString('N'))
        $script:Temp = Join-Path $script:Base ('Utente ' + $script:O + '\Temp')
        $script:Win = Join-Path $script:Base 'Win'
        $script:Local = Join-Path $script:Base ('Utente ' + $script:O + '\Local')
        $null = New-Item -ItemType Directory -Path $script:Temp, $script:Win, $script:Local -Force
        $env:TEMP = $script:Temp
        $env:VMCC_WINDIR = $script:Win
        $env:LOCALAPPDATA = $script:Local
        $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-pul-'
    }

    It 'elenca i sette bersagli' {
        $ids = @(Get-CCCleanupTargets | ForEach-Object { $_.id })
        $ids | Should -Be @('temp-utente', 'temp-sistema', 'wu-cache', 'do-cache', 'dump', 'miniature', 'cestino')
    }

    It 'conta file e byte' {
        New-TestFile -Percorso (Join-Path $script:Temp 'a.tmp') -Byte 100 -Ore 48
        New-TestFile -Percorso (Join-Path $script:Temp 'sotto\b.tmp') -Byte 50 -Ore 72
        New-TestFile -Percorso (Join-Path $script:Temp 'nuovo.tmp') -Byte 10 -Ore 1
        $t = Get-TestBersaglio -Id 'temp-utente'
        $t.file | Should -Be 2
        $t.byte | Should -Be 150
        $t.percorso | Should -Be $script:Temp
        $st = Invoke-TestFase -Fase 'GetState' -Azione (New-TestAzione 'temp-utente')
        $st.file | Should -Be 2
        $st.byte | Should -Be 150
    }

    It 'cancella solo i file vecchi di oltre 24 ore' {
        New-TestFile -Percorso (Join-Path $script:Temp 'vecchio.tmp') -Byte 100 -Ore 48
        New-TestFile -Percorso (Join-Path $script:Temp 'sotto\vecchio2.tmp') -Byte 50 -Ore 30
        New-TestFile -Percorso (Join-Path $script:Temp 'nuovo.tmp') -Byte 10 -Ore 1
        $ris = Invoke-TestFase -Fase 'Apply' -Azione (New-TestAzione 'temp-utente')
        $ris.liberati_byte | Should -Be 150
        $ris.saltati | Should -Be 0
        Test-Path -LiteralPath (Join-Path $script:Temp 'vecchio.tmp') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:Temp 'sotto\vecchio2.tmp') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:Temp 'nuovo.tmp') | Should -BeTrue
        Test-Path -LiteralPath $script:Temp | Should -BeTrue
        $ex = Get-CCExecutor -Tipo 'pulizia'
        $st = Invoke-TestFase -Fase 'GetState' -Azione (New-TestAzione 'temp-utente')
        (& $ex.IsDone (New-TestAzione 'temp-utente') $st) | Should -BeTrue
    }

    It 'file bloccato viene saltato e contato' {
        $bloccato = Join-Path $script:Temp 'bloccato.tmp'
        New-TestFile -Percorso $bloccato -Byte 40 -Ore 48
        New-TestFile -Percorso (Join-Path $script:Temp 'libero.tmp') -Byte 60 -Ore 48
        $fs = [System.IO.File]::Open($bloccato, 'Open', 'Read', 'None')
        try {
            $ris = Invoke-TestFase -Fase 'Apply' -Azione (New-TestAzione 'temp-utente')
        }
        finally { $fs.Dispose() }
        $ris.saltati | Should -Be 1
        $ris.liberati_byte | Should -Be 60
        Test-Path -LiteralPath $bloccato | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:Temp 'libero.tmp') | Should -BeFalse
    }

    It 'junction verso una cartella esterna non viene seguita' {
        $fuori = Join-Path $script:Base 'fuori'
        New-TestFile -Percorso (Join-Path $fuori 'importante.txt') -Byte 20 -Ore 500
        $link = Join-Path $script:Temp 'link'
        $null = New-Item -ItemType Junction -Path $link -Target $fuori
        New-TestFile -Percorso (Join-Path $script:Temp 'vecchio.tmp') -Byte 30 -Ore 48
        try {
            $st = Invoke-TestFase -Fase 'GetState' -Azione (New-TestAzione 'temp-utente')
            $st.file | Should -Be 1
            $ris = Invoke-TestFase -Fase 'Apply' -Azione (New-TestAzione 'temp-utente')
            $ris.liberati_byte | Should -Be 30
            Test-Path -LiteralPath (Join-Path $fuori 'importante.txt') | Should -BeTrue
            Test-Path -LiteralPath $link | Should -BeTrue
        }
        finally {
            if (Test-Path -LiteralPath $link) { [System.IO.Directory]::Delete($link) }
        }
    }

    It 'percorso con spazi e accenti' {
        $env:TEMP | Should -BeLike ('*Utente ' + $script:O + '*')
        New-TestFile -Percorso (Join-Path $script:Temp ('cartella con spazi ' + $script:O + '\file ' + $script:O + '.tmp')) -Byte 25 -Ore 48
        $t = Get-TestBersaglio -Id 'temp-utente'
        $t.file | Should -Be 1
        $t.byte | Should -Be 25
        $ris = Invoke-TestFase -Fase 'Apply' -Azione (New-TestAzione 'temp-utente')
        $ris.liberati_byte | Should -Be 25
        $ris.saltati | Should -Be 0
    }

    It 'miniature cancella solo thumbcache e dump ignora l''eta' {
        $expl = Join-Path $script:Local 'Microsoft\Windows\Explorer'
        New-TestFile -Percorso (Join-Path $expl 'thumbcache_32.db') -Byte 70 -Ore 1
        New-TestFile -Percorso (Join-Path $expl 'thumbcache_256.db') -Byte 30 -Ore 1
        New-TestFile -Percorso (Join-Path $expl 'altro.db') -Byte 5 -Ore 1
        $ris = Invoke-TestFase -Fase 'Apply' -Azione (New-TestAzione 'miniature')
        $ris.liberati_byte | Should -Be 100
        Test-Path -LiteralPath (Join-Path $expl 'altro.db') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $expl 'thumbcache_32.db') | Should -BeFalse

        New-TestFile -Percorso (Join-Path $script:Win 'Minidump\a.dmp') -Byte 11 -Ore 1
        New-TestFile -Percorso (Join-Path $script:Win 'MEMORY.DMP') -Byte 22 -Ore 1
        New-TestFile -Percorso (Join-Path $script:Local 'CrashDumps\b.dmp') -Byte 33 -Ore 1
        $t = Get-TestBersaglio -Id 'dump'
        $t.file | Should -Be 3
        $t.byte | Should -Be 66
        $null = Invoke-TestFase -Fase 'Apply' -Azione (New-TestAzione 'dump')
        Test-Path -LiteralPath (Join-Path $script:Win 'MEMORY.DMP') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:Win 'Minidump') | Should -BeTrue
    }

    It 'do-cache senza il comando di Windows pulisce la cartella' {
        Mock -ModuleName VMClearCheck Test-CCComandoRecapito { $false }
        $cache = Join-Path $script:Win 'ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache'
        New-TestFile -Percorso (Join-Path $cache 'x\pezzo.bin') -Byte 80 -Ore 1
        $ris = Invoke-TestFase -Fase 'Apply' -Azione (New-TestAzione 'do-cache')
        $ris.liberati_byte | Should -Be 80
        Test-Path -LiteralPath (Join-Path $cache 'x\pezzo.bin') | Should -BeFalse
        Test-Path -LiteralPath $cache | Should -BeTrue
    }

    It 'wu-cache riavvia i servizi anche se la cancellazione fallisce' {
        Mock -ModuleName VMClearCheck Get-Service { [pscustomobject]@{ Status = 'Running' } }
        Mock -ModuleName VMClearCheck Stop-Service { }
        Mock -ModuleName VMClearCheck Start-Service { }
        Mock -ModuleName VMClearCheck Remove-Item { throw 'cancellazione fallita' }
        New-TestFile -Percorso (Join-Path $script:Win 'SoftwareDistribution\Download\pacchetto.cab') -Byte 90 -Ore 1
        $ris = Invoke-TestFase -Fase 'Apply' -Azione (New-TestAzione 'wu-cache')
        Should -Invoke Stop-Service -ModuleName VMClearCheck -Times 2 -Exactly
        Should -Invoke Start-Service -ModuleName VMClearCheck -Times 2 -Exactly
        $ris.saltati | Should -Be 1
        $ris.liberati_byte | Should -Be 0
    }

    It 'wu-cache non riavvia i servizi che erano gia fermi' {
        Mock -ModuleName VMClearCheck Get-Service { [pscustomobject]@{ Status = 'Stopped' } }
        Mock -ModuleName VMClearCheck Stop-Service { }
        Mock -ModuleName VMClearCheck Start-Service { }
        New-TestFile -Percorso (Join-Path $script:Win 'SoftwareDistribution\Download\pacchetto.cab') -Byte 90 -Ore 1
        $ris = Invoke-TestFase -Fase 'Apply' -Azione (New-TestAzione 'wu-cache')
        Should -Invoke Stop-Service -ModuleName VMClearCheck -Times 0 -Exactly
        Should -Invoke Start-Service -ModuleName VMClearCheck -Times 0 -Exactly
        $ris.liberati_byte | Should -Be 90
    }

    It 'nel piano del cliente la pulizia dice che non si annulla, quanti file e quanto spazio' {
        New-TestFile -Percorso (Join-Path $script:Temp 'a.tmp') -Byte 100 -Ore 48
        New-TestFile -Percorso (Join-Path $script:Temp 'b.tmp') -Byte 23 -Ore 48
        $cat = @(Get-CCCatalog | Where-Object { $_.id -eq 'pulizia-temp-utente' })
        $p = Join-Path $script:Base 'catalogo.json'
        [System.IO.File]::WriteAllText($p, (ConvertTo-Json -InputObject $cat -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
        $voce = @(Get-CCPlan -Modalita cliente -Percorso $p | Where-Object { $_.id -eq 'pulizia-temp-utente' })
        $voce.Count | Should -Be 1
        $voce[0].annullabile | Should -BeFalse
        $voce[0].file | Should -Be 2
        $voce[0].byte | Should -Be 123
    }

    It 'passa da Invoke-CCApply come azione non reversibile' {
        $expl = Join-Path $script:Local 'Microsoft\Windows\Explorer'
        New-TestFile -Percorso (Join-Path $expl 'thumbcache_96.db') -Byte 15 -Ore 1
        $s = Invoke-CCApply -Azioni @(New-TestAzione 'miniature')
        $s.voci[0].esito | Should -Be 'fatto'
        $s.voci[0].reversibile | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $expl 'thumbcache_96.db') | Should -BeFalse
    }
}

Describe 'Pulizia: cartelle non ammesse' {
    BeforeEach {
        $script:Base = Join-Path $TestDrive ('r' + [guid]::NewGuid().ToString('N'))
        $script:Temp = Join-Path $script:Base 'Temp'
        $script:Win = Join-Path $script:Base 'Win'
        $script:Local = Join-Path $script:Base 'Local'
        $null = New-Item -ItemType Directory -Path $script:Temp, $script:Win, $script:Local -Force
        $env:TEMP = $script:Temp
        $env:VMCC_WINDIR = $script:Win
        $env:LOCALAPPDATA = $script:Local
        $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-pul-'
    }
    AfterEach {
        $env:USERPROFILE = $script:VecchioProfilo
    }

    It 'TEMP sulla radice di un disco: non proposto e Apply rifiuta' {
        $finta = Join-Path $script:Base 'disco'
        New-TestFile -Percorso (Join-Path $finta 'vecchio.txt') -Byte 10 -Ore 48
        $lettera = $null
        foreach ($l in 'Z', 'Y', 'X', 'W', 'V', 'U', 'T', 'S', 'R', 'Q') { if (-not (Test-Path -LiteralPath ($l + ':\'))) { $lettera = $l; break } }
        if (-not $lettera) { Set-ItResult -Skipped -Because 'nessuna lettera di unita'' libera'; return }
        $null = & subst.exe ($lettera + ':') $finta
        try {
            Test-Path -LiteralPath ($lettera + ':\vecchio.txt') | Should -BeTrue
            $env:TEMP = $lettera + ':\'
            (Get-TestBersaglio -Id 'temp-utente').file | Should -Be 0
            [bool](Invoke-TestFase -Fase 'Esiste' -Azione (New-TestAzione 'temp-utente')) | Should -BeFalse
            { Invoke-TestFase -Fase 'Apply' -Azione (New-TestAzione 'temp-utente') } | Should -Throw '*non ammessa*'
            Test-Path -LiteralPath (Join-Path $finta 'vecchio.txt') | Should -BeTrue
        }
        finally {
            $env:TEMP = $script:Temp
            $null = & subst.exe ($lettera + ':') /D
        }
    }

    It 'TEMP uguale al profilo: non proposto e Apply rifiuta' {
        # Il profilo finto si chiama Temp: conta solo la regola del profilo, non quella del nome.
        $profilo = Join-Path $script:Base 'Profilo\Temp'
        New-TestFile -Percorso (Join-Path $profilo 'Documents\lettera.txt') -Byte 10 -Ore 48
        New-TestFile -Percorso (Join-Path $profilo 'vecchio.txt') -Byte 10 -Ore 48
        $env:USERPROFILE = $profilo
        $env:TEMP = $profilo
        (Get-TestBersaglio -Id 'temp-utente').file | Should -Be 0
        [bool](Invoke-TestFase -Fase 'Esiste' -Azione (New-TestAzione 'temp-utente')) | Should -BeFalse
        { Invoke-TestFase -Fase 'Apply' -Azione (New-TestAzione 'temp-utente') } | Should -Throw '*non ammessa*'
        Test-Path -LiteralPath (Join-Path $profilo 'Documents\lettera.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $profilo 'vecchio.txt') | Should -BeTrue
    }

    It 'TEMP dentro Documenti o sopra il profilo viene rifiutato' {
        $profilo = Join-Path $script:Base 'Utenti\mario'
        $null = New-Item -ItemType Directory -Path (Join-Path $profilo 'Documents\Temp') -Force
        $env:USERPROFILE = $profilo
        Test-CCRadicePulizia -Percorso (Join-Path $profilo 'Documents\Temp') -Bersaglio 'temp-utente' | Should -BeFalse
        Test-CCRadicePulizia -Percorso (Join-Path $script:Base 'Utenti') -Bersaglio 'temp-sistema' | Should -BeFalse
        Test-CCRadicePulizia -Percorso (Join-Path $profilo 'AppData\Local\Temp') -Bersaglio 'temp-utente' | Should -BeTrue
        Test-CCRadicePulizia -Percorso (Join-Path $profilo 'AppData\Local\Altro') -Bersaglio 'temp-utente' | Should -BeFalse
        Test-CCRadicePulizia -Percorso 'C:\' -Bersaglio 'temp-sistema' | Should -BeFalse
        Test-CCRadicePulizia -Percorso '' -Bersaglio 'temp-sistema' | Should -BeFalse
    }

    It 'una radice da VMCC_WINDIR dentro Documenti non viene proposta' {
        $profilo = Join-Path $script:Base 'Utenti\anna'
        $win = Join-Path $profilo 'Documents'
        New-TestFile -Percorso (Join-Path $win 'Temp\vecchio.txt') -Byte 10 -Ore 48
        $env:USERPROFILE = $profilo
        $env:VMCC_WINDIR = $win
        (Get-TestBersaglio -Id 'temp-sistema').file | Should -Be 0
        { Invoke-TestFase -Fase 'Apply' -Azione (New-TestAzione 'temp-sistema') } | Should -Throw '*non ammessa*'
        Test-Path -LiteralPath (Join-Path $win 'Temp\vecchio.txt') | Should -BeTrue
    }
}

Describe 'Pulizia: catalogo e CLI' {
    It 'il catalogo ha una azione sicura per bersaglio, con sintomo spazio' {
        $az = @(Get-CCCatalog | Where-Object { $_.tipo -eq 'pulizia' })
        $az.Count | Should -Be 7
        $bers = @($az | ForEach-Object { [string]$_.parametri.bersaglio } | Sort-Object)
        $bers | Should -Be @('cestino', 'do-cache', 'dump', 'miniature', 'temp-sistema', 'temp-utente', 'wu-cache')
        foreach ($a in $az) {
            $a.livello | Should -Be 'sicura'
            $a.modulo | Should -Be 'pulizia'
            @($a.sintomi) | Should -Contain 'spazio'
        }
    }

    It 'la spiegazione del cestino dice che i file non si recuperano' {
        $a = @(Get-CCCatalog | Where-Object { $_.tipo -eq 'pulizia' -and $_.parametri.bersaglio -eq 'cestino' })[0]
        $a.spiegazione | Should -Match 'definitivamente'
        $a.spiegazione | Should -Match 'recuper'
    }

    It 'il comando pulizia elenca i bersagli senza cancellare' {
        $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Cli -Comando pulizia 2>$null
        $j = (($out | ForEach-Object { "$_" }) -join "`n") | ConvertFrom-Json
        $j.ok | Should -BeTrue
        @($j.dati).Count | Should -Be 7
        @($j.dati | ForEach-Object { $_.id }) | Should -Contain 'cestino'
    }

    It 'liberati oltre 2 GB non esplode in Int32 (cestino grande)' {
        # Il calcolo deve usare l'overload Int64 di Math.Max in entrambi i rami.
        $src = Get-Content -LiteralPath (Join-Path $script:Root 'engine\modules\Cleanup.ps1') -Raw
        ([regex]::Matches($src, [regex]::Escape('[Math]::Max([long]0'))).Count | Should -Be 2
        $src | Should -Not -Match [regex]::Escape('[Math]::Max(0,')
        [Math]::Max([long]0, [long](2508044145 - 0)) | Should -Be 2508044145
    }
}
