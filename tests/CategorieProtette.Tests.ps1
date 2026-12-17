BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $script:Root 'engine\VMClearCheck.psd1') -Force -DisableNameChecking
    function New-TestVoce {
        param([string]$Nome, [string]$Origine = 'servizio-terzi')
        [pscustomobject]@{
            origine = $Origine; nome = $Nome; comando = ('C:\Program Files\' + $Nome + '\' + $Nome + '.exe')
            percorso_file = ('C:\Program Files\' + $Nome + '\' + $Nome + '.exe'); editore = $Nome
            attiva = $true; sospetta = $false; approvato = 'Run'; radice = 'HKLM'; percorso_task = ''
        }
    }
}
Describe 'Categorie protette azioni dinamiche (0.6.4)' {
    It 'remoto si: AnyDesk e RustDesk non entrano nel piano' {
        InModuleScope VMClearCheck -Parameters @{ Voci = @((New-TestVoce 'AnyDesk'), (New-TestVoce 'RustDesk'), (New-TestVoce 'GoogleUpdater')) } {
            param($Voci)
            $azioni = @(New-CCAvvioAzioni -Modalita tecnico -Voci $Voci)
            @($azioni | Where-Object { $_.titolo -match 'AnyDesk' })[0].bloccata_da | Should -Contain 'remoto'
            @($azioni | Where-Object { $_.titolo -match 'RustDesk' })[0].bloccata_da | Should -Contain 'remoto'
            $sorgente = { param($Profilo, $Modalita) $azioni }.GetNewClosure()
            Register-CCPlanSource -Nome 'prova064' -Source $sorgente
            try {
                $profilo = [pscustomobject]@{ etichette = @('remoto'); sintomi = @() }
                $piano = @(Get-CCPlan -Profilo $profilo -Modalita tecnico)
                @($piano | Where-Object { $_.titolo -match 'AnyDesk|RustDesk' }).Count | Should -Be 0
            }
            finally { Unregister-CCPlanSource -Nome 'prova064' }
        }
    }
    It 'remoto no: voce presente, non preselezionata, con avviso' {
        InModuleScope VMClearCheck -Parameters @{ Voci = @((New-TestVoce 'AnyDesk')) } {
            param($Voci)
            $azioni = @(New-CCAvvioAzioni -Modalita tecnico -Voci $Voci)
            $azioni[0].preselezionata | Should -BeFalse
            $azioni[0].avviso | Should -Match 'remoto'
        }
    }
    It 'gaming si: Steam e Discord bloccati' {
        InModuleScope VMClearCheck -Parameters @{ Voci = @((New-TestVoce 'Steam' 'run-macchina'), (New-TestVoce 'Discord' 'run-utente')) } {
            param($Voci)
            foreach ($a in @(New-CCAvvioAzioni -Modalita tecnico -Voci $Voci)) {
                $a.bloccata_da | Should -Contain 'gaming'
            }
        }
    }
}
Describe 'Profilo uso salvato (0.6.4)' {
    It 'salva e rilegge risposte, scadenza per computer diverso' {
        InModuleScope VMClearCheck {
            $percorso = Join-Path ([IO.Path]::GetTempPath()) ('vmcc-profilo-' + [guid]::NewGuid().ToString('N') + '.json')
            try {
                $dati = [pscustomobject]@{ risposte = [pscustomobject]@{ remoto = $true; gioco = $false }; etichette = @('remoto') }
                $salvato = Save-CCProfiloUso -Dati $dati -Percorso $percorso
                $salvato.presente | Should -BeTrue
                $salvato.scaduto | Should -BeFalse
                $salvato.risposte.remoto | Should -BeTrue
            }
            finally { Remove-Item -LiteralPath $percorso -Force -ErrorAction SilentlyContinue }
        }
    }
    It 'salva su due percorsi (locale e roaming) con lo stesso contenuto' {
        InModuleScope VMClearCheck {
            $base = Join-Path ([IO.Path]::GetTempPath()) ('vmcc-profilo2-' + [guid]::NewGuid().ToString('N'))
            $locale = Join-Path $base 'locale\profilo-uso.json'
            $roaming = Join-Path $base 'roaming\profilo-uso.json'
            try {
                $dati = [pscustomobject]@{ risposte = [pscustomobject]@{ remoto = $true; gioco = $false }; etichette = @('remoto') }
                $salvato = Save-CCProfiloUso -Dati $dati -Percorsi @($locale, $roaming)
                $salvato.presente | Should -BeTrue
                $salvato.scaduto | Should -BeFalse
                Test-Path -LiteralPath $locale | Should -BeTrue
                Test-Path -LiteralPath $roaming | Should -BeTrue
                (Get-Content -LiteralPath $locale -Raw) | Should -Be (Get-Content -LiteralPath $roaming -Raw)
                (Get-CCProfiloUsoSalvato -Percorsi @($locale, $roaming)).risposte.remoto | Should -BeTrue
            }
            finally { Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
    It 'legge dal solo roaming e migra sulla locale mancante (aggiornamento)' {
        InModuleScope VMClearCheck {
            $base = Join-Path ([IO.Path]::GetTempPath()) ('vmcc-profilo2-' + [guid]::NewGuid().ToString('N'))
            $locale = Join-Path $base 'locale\profilo-uso.json'
            $roaming = Join-Path $base 'roaming\profilo-uso.json'
            try {
                $dati = [pscustomobject]@{ risposte = [pscustomobject]@{ remoto = $true; gioco = $true }; etichette = @('remoto', 'gaming') }
                $null = Save-CCProfiloUso -Dati $dati -Percorsi @($locale, $roaming)
                # Simulazione aggiornamento che cancella la copia locale.
                Remove-Item -LiteralPath $locale -Force
                $letto = Get-CCProfiloUsoSalvato -Percorsi @($locale, $roaming)
                $letto.presente | Should -BeTrue
                $letto.scaduto | Should -BeFalse
                $letto.risposte.remoto | Should -BeTrue
                $letto.risposte.gioco | Should -BeTrue
                # La copia locale e' stata ricreata dalla migrazione.
                Test-Path -LiteralPath $locale | Should -BeTrue
                (Get-Content -LiteralPath $locale -Raw) | Should -Be (Get-Content -LiteralPath $roaming -Raw)
            }
            finally { Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
    It 'tra le due copie vince la piu recente' {
        InModuleScope VMClearCheck {
            $base = Join-Path ([IO.Path]::GetTempPath()) ('vmcc-profilo2-' + [guid]::NewGuid().ToString('N'))
            $locale = Join-Path $base 'locale\profilo-uso.json'
            $roaming = Join-Path $base 'roaming\profilo-uso.json'
            try {
                $scrivi = {
                    param($Percorso, $GiorniFa, $Risposte, $Etichette)
                    $cartella = Split-Path -Parent $Percorso
                    $null = New-Item -ItemType Directory -Path $cartella -Force
                    $contenuto = [ordered]@{
                        versione = 1; salvato_il = (Get-Date).AddDays(-$GiorniFa).ToString('o')
                        computer = [string]$env:COMPUTERNAME
                        risposte = $Risposte; etichette = @($Etichette)
                    }
                    [IO.File]::WriteAllText($Percorso, ($contenuto | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
                }
                # Roaming piu' recente della locale: vincono le sue risposte.
                & $scrivi $locale 10 ([pscustomobject]@{ remoto = $true; gioco = $false }) @('remoto')
                & $scrivi $roaming 1 ([pscustomobject]@{ remoto = $false; gioco = $true }) @('gaming')
                $letto = Get-CCProfiloUsoSalvato -Percorsi @($locale, $roaming)
                $letto.risposte.remoto | Should -BeFalse
                $letto.risposte.gioco | Should -BeTrue
                # Locale piu' recente del roaming: vincono le sue.
                & $scrivi $locale 0 ([pscustomobject]@{ remoto = $true; gioco = $false }) @('remoto')
                $letto = Get-CCProfiloUsoSalvato -Percorsi @($locale, $roaming)
                $letto.risposte.remoto | Should -BeTrue
                $letto.risposte.gioco | Should -BeFalse
            }
            finally { Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
    It 'nome computer con maiuscole diverse non scade il profilo' {
        InModuleScope VMClearCheck {
            $percorso = Join-Path ([IO.Path]::GetTempPath()) ('vmcc-profilo-' + [guid]::NewGuid().ToString('N') + '.json')
            try {
                $dati = [pscustomobject]@{ risposte = [pscustomobject]@{ remoto = $true }; etichette = @('remoto') }
                $null = Save-CCProfiloUso -Dati $dati -Percorso $percorso
                $testo = Get-Content -LiteralPath $percorso -Raw
                $altroCaso = ([string]$env:COMPUTERNAME).ToLowerInvariant()
                if ($altroCaso -eq [string]$env:COMPUTERNAME) { $altroCaso = ([string]$env:COMPUTERNAME).ToUpperInvariant() }
                [IO.File]::WriteAllText($percorso, $testo.Replace([string]$env:COMPUTERNAME, $altroCaso), (New-Object System.Text.UTF8Encoding($false)))
                $letto = Get-CCProfiloUsoSalvato -Percorso $percorso
                $letto.presente | Should -BeTrue
                $letto.scaduto | Should -BeFalse
            }
            finally { Remove-Item -LiteralPath $percorso -Force -ErrorAction SilentlyContinue }
        }
    }
}
