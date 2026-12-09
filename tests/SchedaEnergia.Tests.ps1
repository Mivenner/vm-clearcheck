BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:VecchioData = $env:VMCC_DATA
    . (Join-Path $PSScriptRoot 'Supporto.ps1')
    $script:BaseFidata = New-TestBaseFidata
    $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-scheda-'

    function New-TestAzioneScheda {
        [pscustomobject]@{
            id = 'scheda-energia-rete'; modulo = 'rete'; titolo = 'Non spegnere le schede di rete'
            spiegazione = 'prova'; livello = 'sicura'; tipo = 'scheda-energia'
            parametri = [pscustomobject]@{ tutte_fisiche = $true }
            bloccata_da = @(); sintomi = @(); riavvio = $false
        }
    }
    # Una scheda fisica con DUE istanze WMI: e' il caso che faceva arrivare
    # $s.pnp come array a Set-CCSchedaEnergia (errore reale sul PC di prova:
    # "Impossibile convertire il valore nel tipo System.String").
    function New-TestSchedeDueIstanze {
        $schede = @([pscustomobject]@{ Name = 'Ethernet'; PnPDeviceID = 'PCI\VEN_8086&DEV_15B8\3&11583659&0&FE' })
        $istanze = @(
            [pscustomobject]@{ InstanceName = 'PCI\VEN_8086&DEV_15B8\3&11583659&0&FE_0'; Enable = $true }
            [pscustomobject]@{ InstanceName = 'PCI\VEN_8086&DEV_15B8\3&11583659&0&FE_1'; Enable = $false }
        )
        ConvertTo-CCSchedeEnergia -Schede $schede -Istanze $istanze
    }
}

AfterAll {
    Remove-TestBaseFidata $script:BaseFidata
    $env:VMCC_DATA = $script:VecchioData
}

Describe 'scheda-energia: pnp sempre scalare' {
    BeforeEach {
        $script:Chiamate = @()
    }

    It 'una voce per istanza WMI, pnp stringa scalare' {
        $elenco = @(New-TestSchedeDueIstanze)
        $elenco.Count | Should -Be 2
        foreach ($s in $elenco) {
            $s.pnp | Should -BeOfType [string]
            @($s.pnp).Count | Should -Be 1
        }
        $elenco[0].pnp | Should -Be 'PCI\VEN_8086&DEV_15B8\3&11583659&0&FE_0'
        $elenco[0].abilitato | Should -BeTrue
        $elenco[1].abilitato | Should -BeFalse
    }

    It 'istanze duplicate e schede senza istanza non producono voci' {
        $schede = @(
            [pscustomobject]@{ Name = 'Ethernet'; PnPDeviceID = 'PCI\A\1' }
            [pscustomobject]@{ Name = 'Wi-Fi'; PnPDeviceID = 'PCI\B\2' }
            [pscustomobject]@{ Name = 'Senza id'; PnPDeviceID = '' }
        )
        $istanze = @(
            [pscustomobject]@{ InstanceName = 'PCI\A\1_0'; Enable = $true }
            [pscustomobject]@{ InstanceName = 'PCI\A\1_0'; Enable = $true }
        )
        $elenco = @(ConvertTo-CCSchedeEnergia -Schede $schede -Istanze $istanze)
        $elenco.Count | Should -Be 1
        $elenco[0].nome | Should -Be 'Ethernet'
    }

    It 'Apply con due istanze: nessuna esplosione, disattiva solo quella attiva' {
        Mock -ModuleName VMClearCheck Get-CCSchedeEnergia { New-TestSchedeDueIstanze }
        Mock -ModuleName VMClearCheck Set-CCSchedaEnergia {
            param([Parameter(Mandatory)][string]$Pnp, [Parameter(Mandatory)][bool]$Abilitato)
            $script:Chiamate += [pscustomobject]@{ pnp = $Pnp; abilitato = $Abilitato }
        }
        $ex = Get-CCExecutor -Tipo 'scheda-energia'
        { & $ex.Apply (New-TestAzioneScheda) } | Should -Not -Throw
        $script:Chiamate.Count | Should -Be 1
        $script:Chiamate[0].pnp | Should -Be 'PCI\VEN_8086&DEV_15B8\3&11583659&0&FE_0'
        $script:Chiamate[0].abilitato | Should -BeFalse
    }

    It 'GetState restituisce un array piatto di voci con pnp stringa' {
        Mock -ModuleName VMClearCheck Get-CCSchedeEnergia { New-TestSchedeDueIstanze }
        $ex = Get-CCExecutor -Tipo 'scheda-energia'
        $stato = & $ex.GetState (New-TestAzioneScheda)
        @($stato).Count | Should -Be 2
        foreach ($s in @($stato)) { $s.pnp | Should -BeOfType [string] }
        # IsDone con lo stato appena letto: una istanza e' ancora attiva.
        & $ex.IsDone (New-TestAzioneScheda) $stato | Should -BeFalse
    }

    It 'Restore con stato vecchio formato (pnp = prefisso PnPDeviceID) continua a funzionare' {
        Mock -ModuleName VMClearCheck Set-CCSchedaEnergia {
            param([Parameter(Mandatory)][string]$Pnp, [Parameter(Mandatory)][bool]$Abilitato)
            $script:Chiamate += [pscustomobject]@{ pnp = $Pnp; abilitato = $Abilitato }
        }
        $ex = Get-CCExecutor -Tipo 'scheda-energia'
        $statoVecchio = @([pscustomobject]@{ nome = 'Ethernet'; pnp = 'PCI\VEN_8086&DEV_15B8\3&11583659&0&FE'; abilitato = $true })
        { & $ex.Restore (New-TestAzioneScheda) $statoVecchio } | Should -Not -Throw
        $script:Chiamate.Count | Should -Be 1
        $script:Chiamate[0].abilitato | Should -BeTrue
    }
}
