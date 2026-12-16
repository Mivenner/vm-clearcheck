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
}
