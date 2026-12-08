BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:Fix = Join-Path $PSScriptRoot 'fixtures'
}

Describe 'Manutenzione: esito di SFC dal CBS.log' {
    It 'conta le righe riparate dopo l''avvio e ignora le vecchie' {
        $e = InModuleScope VMClearCheck -Parameters @{ F = (Join-Path $script:Fix 'cbs-riparati.log') } {
            Get-CCSfcEsito -Righe (Get-Content -LiteralPath $F) -Dopo ([datetime]'2026-12-08 10:00:00')
        }
        $e.letto | Should -BeTrue
        $e.riparati | Should -Be 2
        $e.non_riparabili | Should -Be 0
        $e.testo | Should -Match '2 file di Windows riparati'
    }
    It 'segnala i file non riparabili' {
        $e = InModuleScope VMClearCheck -Parameters @{ F = (Join-Path $script:Fix 'cbs-nonriparabili.log') } {
            Get-CCSfcEsito -Righe (Get-Content -LiteralPath $F) -Dopo ([datetime]'2026-12-08 10:00:00')
        }
        $e.non_riparabili | Should -Be 1
        $e.testo | Should -Match 'non riparabili'
    }
    It 'con un log vecchio non dice che e'' tutto a posto' {
        $e = InModuleScope VMClearCheck -Parameters @{ F = (Join-Path $script:Fix 'cbs-vecchio.log') } {
            Get-CCSfcEsito -Righe (Get-Content -LiteralPath $F) -Dopo ([datetime]'2026-12-08 10:00:00')
        }
        $e.letto | Should -BeFalse
        $e.testo | Should -Not -Match 'Nessun file'
    }
    It 'riparati e non riparabili insieme: il testo ha entrambi i numeri' {
        $e = InModuleScope VMClearCheck -Parameters @{ F = (Join-Path $script:Fix 'cbs-misto.log') } {
            Get-CCSfcEsito -Righe (Get-Content -LiteralPath $F) -Dopo ([datetime]'2026-12-08 10:00:00')
        }
        $e.riparati | Should -Be 1
        $e.non_riparabili | Should -Be 1
        $e.testo | Should -Match '1 file riparati'
        $e.testo | Should -Match '1 file non riparabili'
    }
    It 'righe [SR] senza riparazioni: letto e nessun file danneggiato' {
        $e = InModuleScope VMClearCheck -Parameters @{ F = (Join-Path $script:Fix 'cbs-sano.log') } {
            Get-CCSfcEsito -Righe (Get-Content -LiteralPath $F) -Dopo ([datetime]'2026-12-08 10:00:00')
        }
        $e.letto | Should -BeTrue
        $e.testo | Should -Be 'Nessun file di Windows danneggiato'
    }
    It 'conta le righe [SR] scritte nello stesso secondo dell''avvio' {
        $e = InModuleScope VMClearCheck {
            $righe = @('2026-12-08 10:00:05, Info                  CSI    00000001 [SR] Repairing corrupted file \??\C:\Windows\System32\x.dll')
            Get-CCSfcEsito -Righe $righe -Dopo ([datetime]'2026-12-08 10:00:05.700')
        }
        $e.letto | Should -BeTrue
        $e.riparati | Should -Be 1
    }
    It 'senza righe [SR] nuove la voce fallisce, non risulta fatta' {
        InModuleScope VMClearCheck {
            $e = Get-CCSfcEsito -Righe @() -Dopo ([datetime]'2026-12-08 10:00:00')
            { Resolve-CCSfcEsito -Esito $e -Codice 1 } | Should -Throw '*non ha lasciato un esito leggibile (codice 1)*'
        }
    }
    It 'con righe [SR] nuove restituisce il testo dell''esito' {
        InModuleScope VMClearCheck {
            $righe = @('2026-12-08 10:00:05, Info                  CSI    00000001 [SR] Repairing corrupted file \??\C:\Windows\System32\x.dll')
            $e = Get-CCSfcEsito -Righe $righe -Dopo ([datetime]'2026-12-08 10:00:00')
            Resolve-CCSfcEsito -Esito $e -Codice 0 | Should -Match '1 file di Windows riparati'
        }
    }
}

Describe 'Manutenzione: messaggi DISM' {
    InModuleScope VMClearCheck {
        It 'traduce i codici noti' {
            foreach ($c in @(-2146498298, -2146498297, -2146498224, -2146498529)) {
                Get-CCDismMessaggio $c | Should -Be 'Windows Update non raggiungibile: collega Internet e riprova'
            }
            Get-CCDismMessaggio -2146498530 | Should -Match '0x800f081e'
            Get-CCDismMessaggio 0 | Should -Match 'sana'
            Get-CCDismMessaggio 740 | Should -Match 'amministratore'
            Get-CCDismMessaggio 3010 | Should -Match 'riavvia'
            Get-CCDismMessaggio 5 | Should -Match '0x5'
        }
    }
}

Describe 'Manutenzione: spazio dopo C:' {
    InModuleScope VMClearCheck {
        It 'calcola lo spazio libero dopo C:' {
            $p = @([pscustomobject]@{ DriveLetter = 'C'; Offset = 1MB; Size = 100GB })
            $s = Get-CCSpazioDopoC -Partizioni $p -DimensioneDisco 500GB -LetteraC 'C'
            $s | Should -Be (500GB - 1MB - 100GB)
        }
        It 'e'' zero se subito dopo C: c''e'' un''altra partizione' {
            $p = @(
                [pscustomobject]@{ DriveLetter = 'C'; Offset = 1MB; Size = 100GB },
                [pscustomobject]@{ DriveLetter = ''; Offset = (1MB + 100GB); Size = 1GB })
            Get-CCSpazioDopoC -Partizioni $p -DimensioneDisco 500GB -LetteraC 'C' | Should -Be 0
        }
        It 'e'' zero senza C:' {
            $p = @([pscustomobject]@{ DriveLetter = 'D'; Offset = 1MB; Size = 100GB })
            Get-CCSpazioDopoC -Partizioni $p -DimensioneDisco 500GB -LetteraC 'C' | Should -Be 0
        }
    }
}

Describe 'Manutenzione: esecutori' {
    It 'sono registrati e non reversibili' {
        (Get-CCExecutor -Tipo 'manutenzione').Reversibile | Should -BeFalse
        (Get-CCExecutor -Tipo 'estendi-partizione').Reversibile | Should -BeFalse
    }
    It 'un''operazione non ammessa fa errore' {
        $a = [pscustomobject]@{ id = 'x'; tipo = 'manutenzione'; parametri = [pscustomobject]@{ operazione = 'format' } }
        $ex = Get-CCExecutor -Tipo 'manutenzione'
        { & $ex.Apply $a } | Should -Throw '*operazione non ammessa*'
        (& $ex.Esiste $a) | Should -BeFalse
    }
    It 'le azioni del catalogo sono avanzate' {
        foreach ($id in @('pulizia-componenti', 'riparazione-dism', 'riparazione-sfc', 'ssd-estendi-c')) {
            $a = @(Get-CCCatalog | Where-Object { $_.id -eq $id })
            $a.Count | Should -Be 1
            $a[0].livello | Should -Be 'avanzata'
        }
    }
}
