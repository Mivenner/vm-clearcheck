BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    Import-Module $script:Psm -Force -DisableNameChecking

    function New-TestDisco {
        param([hashtable]$Valori = @{})
        $d = [ordered]@{
            numero = 0; modello = 'Disco di prova'; tipo = 'SSD'; bus = 'SATA'; dimensione_gb = 465.8; dimensione_byte = [int64]500GB
            sistema = $true; stato_windows = 'Healthy'; usura_pct = $null; temperatura_c = $null; errori_lettura = $null; ore_accensione = $null
        }
        foreach ($k in $Valori.Keys) { $d[$k] = $Valori[$k] }
        [pscustomobject]$d
    }
    function New-TestDatiMigrazione {
        param([object[]]$Dischi, [hashtable]$Valori = @{})
        $d = [ordered]@{
            dischi = $Dischi; partizioni = @(); usato_byte = [int64]100GB; stile = 'GPT'
            bitlocker = $false; ibernazione = $false; produttore = 'HP'; trim = $true; ottimizzazione = $true
        }
        foreach ($k in $Valori.Keys) { $d[$k] = $Valori[$k] }
        [pscustomobject]$d
    }
}

Describe 'Get-CCDiscoGiudizio' {
    It 'Unhealthy da un CRIT' {
        $r = @(Get-CCDiscoGiudizio -Disco (New-TestDisco @{ stato_windows = 'Unhealthy'; usura_pct = 3 }))
        @($r | Where-Object { $_.stato -eq 'CRIT' }).Count | Should -BeGreaterThan 0
        ($r | Where-Object { $_.stato -eq 'CRIT' })[0].messaggio | Should -Be 'Il disco si sta guastando: copia subito i dati'
        $r[0].categoria | Should -Be 'Dischi'
    }
    It 'usura 85 da WARN' {
        $r = @(Get-CCDiscoGiudizio -Disco (New-TestDisco @{ usura_pct = 85 }))
        @($r | Where-Object { $_.stato -eq 'WARN' }).Count | Should -Be 1
        @($r | Where-Object { $_.stato -eq 'CRIT' }).Count | Should -Be 0
    }
    It 'usura 96 da CRIT' {
        $r = @(Get-CCDiscoGiudizio -Disco (New-TestDisco @{ usura_pct = 96 }))
        @($r | Where-Object { $_.stato -eq 'CRIT' }).Count | Should -Be 1
    }
    It 'HDD a 61 gradi da WARN' {
        $r = @(Get-CCDiscoGiudizio -Disco (New-TestDisco @{ tipo = 'HDD'; temperatura_c = 61 }))
        @($r | Where-Object { $_.stato -eq 'WARN' }).Count | Should -Be 1
    }
    It 'SSD a 65 gradi non da WARN' {
        $r = @(Get-CCDiscoGiudizio -Disco (New-TestDisco @{ tipo = 'SSD'; temperatura_c = 65 }))
        @($r | Where-Object { $_.stato -eq 'WARN' }).Count | Should -Be 0
    }
    It 'errori di lettura non corretti danno WARN' {
        $r = @(Get-CCDiscoGiudizio -Disco (New-TestDisco @{ errori_lettura = 4 }))
        @($r | Where-Object { $_.stato -eq 'WARN' }).Count | Should -Be 1
    }
    It 'senza contatori e Healthy: un solo INFO e nessun OK' {
        $r = @(Get-CCDiscoGiudizio -Disco (New-TestDisco))
        $r.Count | Should -Be 1
        $r[0].stato | Should -Be 'INFO'
        $r[0].messaggio | Should -Be 'Il disco non comunica il suo stato di salute'
        @($r | Where-Object { $_.stato -eq 'OK' }).Count | Should -Be 0
    }
    It 'contatori tutti a zero valgono come non comunicati: INFO e nessun OK' {
        $r = @(Get-CCDiscoGiudizio -Disco (New-TestDisco @{ usura_pct = 0; temperatura_c = 0; errori_lettura = 0; ore_accensione = 0 }))
        $r.Count | Should -Be 1
        $r[0].stato | Should -Be 'INFO'
    }
    It 'stato Warning da WARN' {
        $r = @(Get-CCDiscoGiudizio -Disco (New-TestDisco @{ stato_windows = 'Warning'; usura_pct = 3; temperatura_c = 35 }))
        @($r | Where-Object { $_.stato -eq 'WARN' }).Count | Should -Be 1
        @($r | Where-Object { $_.stato -eq 'OK' }).Count | Should -Be 0
    }
    It 'Healthy con usura 3 e 35 gradi: un solo OK' {
        $r = @(Get-CCDiscoGiudizio -Disco (New-TestDisco @{ usura_pct = 3; temperatura_c = 35 }))
        $r.Count | Should -Be 1
        $r[0].stato | Should -Be 'OK'
    }
}

Describe 'Get-CCCandidatoGiudizio' {
    It 'disco vecchio 500 GB con 100 GB usati' {
        Get-CCCandidatoGiudizio -DimensioneVecchio 500GB -UsatoVecchio 100GB -DimensioneNuovo 512GB | Should -Be 'ok'
        Get-CCCandidatoGiudizio -DimensioneVecchio 500GB -UsatoVecchio 100GB -DimensioneNuovo 240GB | Should -Be 'riduci'
        Get-CCCandidatoGiudizio -DimensioneVecchio 500GB -UsatoVecchio 100GB -DimensioneNuovo 100GB | Should -Be 'piccolo'
    }
}

Describe 'Get-CCTastoAvvio' {
    It 'riconosce la marca e altrimenti elenca i tasti' {
        Get-CCTastoAvvio 'HP' | Should -Be 'F9'
        Get-CCTastoAvvio 'Hewlett-Packard' | Should -Be 'F9'
        Get-CCTastoAvvio 'Dell Inc.' | Should -Be 'F12'
        Get-CCTastoAvvio 'ASUSTeK COMPUTER INC.' | Should -Be 'F8 o Esc'
        Get-CCTastoAvvio 'Micro-Star International Co., Ltd.' | Should -Be 'F11'
        Get-CCTastoAvvio 'Gigabyte' | Should -Match 'dipende'
        Get-CCTastoAvvio '' | Should -Match 'dipende'
    }
}

Describe 'Tipo di disco e DISM CheckHealth' {
    It 'ConvertTo-CCDiscoTipo' {
        ConvertTo-CCDiscoTipo -MediaType 'SSD' -BusType 'NVMe' | Should -Be 'NVMe'
        ConvertTo-CCDiscoTipo -MediaType 'SSD' -BusType 'SATA' | Should -Be 'SSD'
        ConvertTo-CCDiscoTipo -MediaType 'HDD' -BusType 'SATA' | Should -Be 'HDD'
        ConvertTo-CCDiscoTipo -MediaType 'Unspecified' -BusType 'USB' | Should -Be 'sconosciuto'
    }
    It 'ConvertFrom-CCDismCheckHealth' {
        (ConvertFrom-CCDismCheckHealth -Codice 0 -Testo 'No component store corruption detected.').danneggiato | Should -BeFalse
        (ConvertFrom-CCDismCheckHealth -Codice 0 -Testo 'The component store is repairable.').danneggiato | Should -BeTrue
        (ConvertFrom-CCDismCheckHealth -Codice 0 -Testo "L'archivio componenti e' riparabile.").danneggiato | Should -BeTrue
        (ConvertFrom-CCDismCheckHealth -Codice 5 -Testo '').danneggiato | Should -BeTrue
        (ConvertFrom-CCDismCheckHealth -Codice $null).danneggiato | Should -BeNullOrEmpty
        (ConvertFrom-CCDismCheckHealth -Codice 740 -Testo '').danneggiato | Should -BeNullOrEmpty
    }
}

Describe 'New-CCMigrazione' {
    It 'prima: giudica i candidati, da 5 passi e il tasto della marca' {
        $vecchio = New-TestDisco @{ tipo = 'HDD'; usura_pct = 0; temperatura_c = 35 }
        $grande = New-TestDisco @{ numero = 1; modello = 'SSD grande'; sistema = $false; dimensione_byte = [int64]512GB; dimensione_gb = 476.9 }
        $medio = New-TestDisco @{ numero = 2; modello = 'SSD medio'; sistema = $false; dimensione_byte = [int64]240GB; dimensione_gb = 223.6 }
        $m = New-CCMigrazione -Fase 'prima' -Dati (New-TestDatiMigrazione -Dischi @($vecchio, $grande, $medio) -Valori @{ bitlocker = $true; ibernazione = $true })
        $m.fase | Should -Be 'prima'
        @($m.candidati).Count | Should -Be 2
        ($m.candidati | Where-Object { $_.numero -eq 1 }).giudizio | Should -Be 'ok'
        ($m.candidati | Where-Object { $_.numero -eq 2 }).giudizio | Should -Be 'riduci'
        @($m.passi).Count | Should -Be 5
        $m.passi[0].link | Should -Be 'rescuezilla'
        $m.passi[1].link | Should -Be 'rufus'
        $m.passi[2].link | Should -BeNullOrEmpty
        $m.passi[2].testo | Should -Match 'F9'
        ($m.controlli | Where-Object { $_.titolo -eq 'BitLocker' }).stato | Should -Be 'WARN'
        ($m.controlli | Where-Object { $_.titolo -eq 'Ibernazione o avvio rapido' }).stato | Should -Be 'WARN'
    }
    It 'prima senza disco di sistema non giudica i candidati' {
        $a = New-TestDisco @{ numero = 0; sistema = $false; dimensione_byte = [int64]500GB }
        $b = New-TestDisco @{ numero = 1; sistema = $false; dimensione_byte = [int64]1TB }
        $m = New-CCMigrazione -Fase 'prima' -Dati (New-TestDatiMigrazione -Dischi @($a, $b))
        @($m.candidati).Count | Should -Be 2
        @($m.candidati | Where-Object { $null -ne $_.giudizio }).Count | Should -Be 0
        @($m.controlli | Where-Object { $_.messaggio -eq 'Non posso confrontare i dischi: disco di sistema non letto' -and $_.stato -eq 'INFO' }).Count | Should -Be 1
        @($m.controlli | Where-Object { $_.titolo -like 'Disco nuovo:*' }).Count | Should -Be 0
    }
    It 'prima: la salute del disco vecchio sta nella categoria Passaggio a SSD' {
        $m = New-CCMigrazione -Fase 'prima' -Dati (New-TestDatiMigrazione -Dischi @(New-TestDisco @{ usura_pct = 3; temperatura_c = 35 }))
        @($m.controlli | Where-Object { $_.categoria -ne 'Passaggio a SSD' }).Count | Should -Be 0
    }
    It 'dopo: ottimizzazione non letta da INFO' {
        $m = New-CCMigrazione -Fase 'dopo' -Dati (New-TestDatiMigrazione -Dischi @(New-TestDisco) -Valori @{ ottimizzazione = $null })
        ($m.controlli | Where-Object { $_.titolo -eq 'Ottimizzazione unita''' }).stato | Should -Be 'INFO'
    }
    It 'prima senza candidati chiede di collegare l SSD' {
        $m = New-CCMigrazione -Fase 'prima' -Dati (New-TestDatiMigrazione -Dischi @(New-TestDisco))
        @($m.candidati).Count | Should -Be 0
        ($m.controlli.messaggio -join ' ') | Should -Match 'Collega il nuovo SSD'
    }
    It 'prima con il disco vecchio guasto mostra il ramo con l immagine' {
        $m = New-CCMigrazione -Fase 'prima' -Dati (New-TestDatiMigrazione -Dischi @(New-TestDisco @{ stato_windows = 'Unhealthy' }))
        ($m.controlli.messaggio -join ' ') | Should -Match 'salva un''immagine'
        $m.passi[3].testo | Should -Match 'Backup'
    }
    It 'dopo: spazio libero subito dopo C: da WARN, partizione storta da WARN, nessun passo' {
        $disco = New-TestDisco @{ dimensione_byte = [int64]500GB }
        $parti = @(
            [pscustomobject]@{ DriveLetter = ''; Offset = [int64]1MB; Size = [int64]100MB },
            [pscustomobject]@{ DriveLetter = 'C'; Offset = [int64]101MB + 512; Size = [int64]200GB }
        )
        $m = New-CCMigrazione -Fase 'dopo' -Dati (New-TestDatiMigrazione -Dischi @($disco) -Valori @{ partizioni = $parti; trim = $false })
        @($m.passi).Count | Should -Be 0
        ($m.controlli | Where-Object { $_.messaggio -eq 'C: non usa tutto l''SSD' }).stato | Should -Be 'WARN'
        ($m.controlli | Where-Object { $_.titolo -eq 'Allineamento delle partizioni' }).stato | Should -Be 'WARN'
        ($m.controlli | Where-Object { $_.titolo -eq 'TRIM' }).stato | Should -Be 'WARN'
        @($m.correzioni.id) | Should -Be @('ssd-trim', 'ssd-estendi-c')
        $m.correzioni[0].titolo | Should -Not -BeNullOrEmpty
    }
    It 'dopo: TRIM attivo e C: che usa tutto il disco non danno correzioni' {
        $disco = New-TestDisco @{ dimensione_byte = [int64]500GB }
        $parti = @([pscustomobject]@{ DriveLetter = 'C'; Offset = [int64]1MB; Size = [int64]500GB - [int64]1MB })
        $m = New-CCMigrazione -Fase 'dopo' -Dati (New-TestDatiMigrazione -Dischi @($disco) -Valori @{ partizioni = $parti; trim = $true })
        @($m.correzioni).Count | Should -Be 0
    }
    It 'dopo: TRIM spento su un disco non SSD non propone ssd-trim' {
        $disco = New-TestDisco @{ tipo = 'HDD' }
        $m = New-CCMigrazione -Fase 'dopo' -Dati (New-TestDatiMigrazione -Dischi @($disco) -Valori @{ trim = $false })
        @($m.correzioni | Where-Object { $_.id -eq 'ssd-trim' }).Count | Should -Be 0
    }
    It 'prima: nessuna correzione' {
        $m = New-CCMigrazione -Fase 'prima' -Dati (New-TestDatiMigrazione -Dischi @(New-TestDisco))
        @($m.correzioni).Count | Should -Be 0
    }
    It 'dopo: spazio libero solo dopo il ripristino da INFO' {
        $disco = New-TestDisco @{ dimensione_byte = [int64]500GB }
        $parti = @(
            [pscustomobject]@{ DriveLetter = 'C'; Offset = [int64]1MB; Size = [int64]200GB },
            [pscustomobject]@{ DriveLetter = ''; Offset = [int64]1MB + [int64]200GB; Size = [int64]1GB }
        )
        $m = New-CCMigrazione -Fase 'dopo' -Dati (New-TestDatiMigrazione -Dischi @($disco) -Valori @{ partizioni = $parti })
        @($m.controlli | Where-Object { $_.titolo -eq 'Spazio non usato' -and $_.stato -eq 'WARN' }).Count | Should -Be 0
        @($m.controlli | Where-Object { $_.titolo -eq 'Spazio non usato' -and $_.stato -eq 'INFO' }).Count | Should -Be 1
        ($m.controlli | Where-Object { $_.titolo -eq 'Allineamento delle partizioni' }).stato | Should -Be 'OK'
    }
    It 'Get-CCMigrazione rifiuta una fase sconosciuta' {
        { Get-CCMigrazione -Fase 'boh' } | Should -Throw '*Fase non valida*'
    }
}
