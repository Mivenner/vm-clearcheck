BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Cli = Join-Path $script:Root 'engine\clearcheck.ps1'
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    if ($PSVersionTable.PSEdition -eq 'Core') { $script:Exe = (Get-Process -Id $PID).Path } else { $script:Exe = 'powershell.exe' }

    Import-Module $script:Psm -Force -DisableNameChecking

    function Invoke-CCCli {
        param([string[]]$Argomenti)
        $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Cli @Argomenti 2>$null
        [pscustomobject]@{ Codice = $LASTEXITCODE; Testo = (($out | ForEach-Object { "$_" }) -join "`n") }
    }
}

Describe 'CLI' {
    It 'versione restituisce JSON valido' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'versione')
        $r.Codice | Should -Be 0
        $j = $r.Testo | ConvertFrom-Json
        $j.ok | Should -BeTrue
        $j.dati.versione | Should -Be (Get-CCVersion)
        $j.strumento | Should -Be 'VM ClearCheck'
    }
    It 'comando sconosciuto esce con 3' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'boh')
        $r.Codice | Should -Be 3
        $j = $r.Testo | ConvertFrom-Json
        $j.ok | Should -BeFalse
        @($j.errori).Count | Should -BeGreaterThan 0
    }
}

Describe 'CLI errori dello strumento' {
    It 'senza -Comando esce con 3 e una busta' {
        $r = Invoke-CCCli -Argomenti @()
        $r.Codice | Should -Be 3
        $j = $r.Testo | ConvertFrom-Json
        $j.ok | Should -BeFalse
        @($j.errori).Count | Should -BeGreaterThan 0
    }
    It 'una modalita non valida esce con 3 e una busta' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Modalita', 'boh')
        $r.Codice | Should -Be 3
        $j = $r.Testo | ConvertFrom-Json
        $j.ok | Should -BeFalse
        @($j.errori).Count | Should -BeGreaterThan 0
    }
    It 'un parametro sconosciuto esce con 3 e una busta' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Boh', 'x')
        $r.Codice | Should -Be 3
        ($r.Testo | ConvertFrom-Json).ok | Should -BeFalse
    }
    It 'salute e migrazione sono comandi riconosciuti' {
        . (Join-Path $PSScriptRoot 'Supporto.ps1')
        foreach ($c in 'salute', 'migrazione') {
            $r = Invoke-CCCli -Argomenti @('-Comando', $c)
            $j = $r.Testo | ConvertFrom-Json
            ($j.errori -join ' ') | Should -Not -Match 'Comando sconosciuto'
            if (Test-SupportoAdmin) { $r.Codice | Should -BeIn 0, 1, 2 -Because $r.Testo }
            else {
                $r.Codice | Should -Be 3
                ($j.errori -join ' ') | Should -Match 'diritti di amministratore'
            }
        }
    }
    It '-Fase non valida esce con 3 e una busta' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'migrazione', '-Fase', 'boh')
        $r.Codice | Should -Be 3
        $j = $r.Testo | ConvertFrom-Json
        $j.ok | Should -BeFalse
        ($j.errori -join ' ') | Should -Match '-Fase non valido'
    }
    It '-Modalita casa e'' accettata' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Modalita', 'casa')
        $r.Codice | Should -Be 0
        ($r.Testo | ConvertFrom-Json).ok | Should -BeTrue
    }
    It '-Modalita non valida esce con 3' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Modalita', 'boh')
        $r.Codice | Should -Be 3
        ($r.Testo | ConvertFrom-Json).ok | Should -BeFalse
    }
    It 'importa-licenza con -Livello non valido esce con 3 e il messaggio in italiano' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'importa-licenza', '-Licenza', (Join-Path $script:Root 'tests\fixtures\tecnico-prova.lic'), '-Livello', 'pippo')
        $r.Codice | Should -Be 3
        $j = $r.Testo | ConvertFrom-Json
        $j.ok | Should -BeFalse
        ($j.errori -join ' ') | Should -Match "Livello non valido: 'pippo' \(usare casa o tecnico\)\."
    }
    It 'un id di sessione non valido esce con 3 (ripristina, report, misura-dopo)' {
        foreach ($c in 'ripristina', 'report', 'misura-dopo') {
            $r = Invoke-CCCli -Argomenti @('-Comando', $c, '-Sessione', '..\..\boh')
            $r.Codice | Should -Be 3
            $j = $r.Testo | ConvertFrom-Json
            $j.ok | Should -BeFalse
            ($j.errori -join ' ') | Should -Match 'non valido'
        }
    }
    It 'sessioni elenca anche i file danneggiati come avvisi' {
        $vecchio = $env:VMCC_DATA
        $dir = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-cli-' + [guid]::NewGuid().ToString('N'))
        try {
            $env:VMCC_DATA = $dir
            $rotta = Join-Path $dir 'sessioni\20261204-090000-zz99'
            $null = New-Item -ItemType Directory -Path $rotta -Force
            [System.IO.File]::WriteAllText((Join-Path $rotta 'sessione.json'), '{ non json')
            $r = Invoke-CCCli -Argomenti @('-Comando', 'sessioni')
            $r.Codice | Should -Be 0
            $j = $r.Testo | ConvertFrom-Json
            @($j.dati.avvisi).Count | Should -Be 1
            ($j.dati.avvisi -join ' ') | Should -Match '20261204-090000-zz99'
            @($j.dati.sessioni).Count | Should -Be 0
        }
        finally {
            $env:VMCC_DATA = $vecchio
            if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
}

Describe 'CLI uscita su file e importa-licenza' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'Supporto.ps1')
        $script:BaseFidata = New-TestBaseFidata
        $script:VecchioDati = $env:VMCC_DATA
        $script:Dati = New-TestPercorsoDati
        $env:VMCC_DATA = $script:Dati
        $script:Lavoro = Join-Path $script:BaseFidata 'lavoro'
        $null = New-Item -ItemType Directory -Path $script:Lavoro -Force
        # Una licenza vera di nuova-licenza (firmata con una chiave di prova usa e getta): "formato" e' il numero 1.
        $script:LicenzaProva = Join-Path $PSScriptRoot 'fixtures\tecnico-prova.lic'
    }
    AfterAll {
        $env:VMCC_DATA = $script:VecchioDati
        Remove-TestBaseFidata $script:BaseFidata
    }

    It '-Out con guid valido scrive la busta anche in uscite' {
        $guid = [guid]::NewGuid().ToString()
        $r = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Out', $guid)
        $r.Codice | Should -Be 0
        $file = Join-Path (Join-Path $script:Dati 'uscite') ($guid + '.json')
        Test-Path -LiteralPath $file | Should -BeTrue
        $bytes = [System.IO.File]::ReadAllBytes($file)
        ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) | Should -BeFalse
        $daFile = [System.Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
        $daOut = $r.Testo | ConvertFrom-Json
        $daFile.comando | Should -Be 'versione'
        $daFile.comando | Should -Be $daOut.comando
        $daFile.versione | Should -Be $daOut.versione
        $daFile.dati.versione | Should -Be $daOut.dati.versione
        $daFile.ok | Should -BeTrue
    }
    It '-Out scrive anche la busta d''errore' {
        $guid = [guid]::NewGuid().ToString()
        $r = Invoke-CCCli -Argomenti @('-Comando', 'boh', '-Out', $guid)
        $r.Codice | Should -Be 3
        $file = Join-Path (Join-Path $script:Dati 'uscite') ($guid + '.json')
        Test-Path -LiteralPath $file | Should -BeTrue
        ([System.IO.File]::ReadAllText($file) | ConvertFrom-Json).ok | Should -BeFalse
    }
    It '-Out non valido esce con 3' {
        foreach ($male in '..\x', 'non-un-guid', ([guid]::NewGuid().ToString() + '.json'), ('..\..\' + [guid]::NewGuid().ToString())) {
            $prima = @(Get-ChildItem -LiteralPath $script:Dati -Recurse -File -ErrorAction SilentlyContinue).Count
            $r = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Out', $male)
            $r.Codice | Should -Be 3
            $j = $r.Testo | ConvertFrom-Json
            $j.ok | Should -BeFalse
            $j.errori[0] | Should -Match 'Parametro -Out non valido'
            @(Get-ChildItem -LiteralPath $script:Dati -Recurse -File -ErrorAction SilentlyContinue).Count | Should -Be $prima
        }
    }
    It '-Out elimina le uscite vecchie' {
        $primo = [guid]::NewGuid().ToString()
        $null = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Out', $primo)
        $cartella = Join-Path $script:Dati 'uscite'
        $vecchio = Join-Path $cartella ([guid]::NewGuid().ToString() + '.json')
        $recente = Join-Path $cartella ([guid]::NewGuid().ToString() + '.json')
        [System.IO.File]::WriteAllText($vecchio, '{}')
        [System.IO.File]::WriteAllText($recente, '{}')
        (Get-Item -LiteralPath $vecchio).LastWriteTime = (Get-Date).AddHours(-2)
        $r = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Out', [guid]::NewGuid().ToString())
        $r.Codice | Should -Be 0
        Test-Path -LiteralPath $vecchio | Should -BeFalse
        Test-Path -LiteralPath $recente | Should -BeTrue
    }
    It '-Out tiene i file continua recenti e toglie quelli di oltre 24 ore' {
        $null = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Out', [guid]::NewGuid().ToString())
        $cartella = Join-Path $script:Dati 'uscite'
        $recente = Join-Path $cartella ([guid]::NewGuid().ToString() + '.continua')
        $vecchio = Join-Path $cartella ([guid]::NewGuid().ToString() + '.continua')
        [System.IO.File]::WriteAllText($recente, '')
        [System.IO.File]::WriteAllText($vecchio, '')
        (Get-Item -LiteralPath $recente).LastWriteTime = (Get-Date).AddHours(-2)
        (Get-Item -LiteralPath $vecchio).LastWriteTime = (Get-Date).AddHours(-25)
        $r = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Out', [guid]::NewGuid().ToString())
        $r.Codice | Should -Be 0
        Test-Path -LiteralPath $recente | Should -BeTrue
        Test-Path -LiteralPath $vecchio | Should -BeFalse
        Remove-Item -LiteralPath $recente -Force
    }
    It 'importa-licenza senza admin esce con 3' {
        if (Test-SupportoAdmin) { Set-ItResult -Skipped -Because 'il test gira da amministratore'; return }
        $r = Invoke-CCCli -Argomenti @('-Comando', 'importa-licenza', '-Licenza', $script:LicenzaProva)
        $r.Codice | Should -Be 3
        ($r.Testo | ConvertFrom-Json).ok | Should -BeFalse
    }
    It 'importa-licenza rifiuta file troppo grande o non JSON' {
        if (-not (Test-SupportoAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $grande = Join-Path $script:Lavoro 'grande.lic'
        $corpo = '{"formato":1,"licenza":"a","firma":"b","x":"'
        $riempi = 'y' * (16385 - $corpo.Length - 2)
        [System.IO.File]::WriteAllText($grande, $corpo + $riempi + '"}')
        (Get-Item -LiteralPath $grande).Length | Should -Be 16385
        $r = Invoke-CCCli -Argomenti @('-Comando', 'importa-licenza', '-Licenza', $grande)
        $r.Codice | Should -Be 3
        (($r.Testo | ConvertFrom-Json).errori -join ' ') | Should -Match 'troppo grande'
        $manca = Join-Path $script:Lavoro 'manca.lic'
        [System.IO.File]::WriteAllText($manca, '{"x":1}')
        $r = Invoke-CCCli -Argomenti @('-Comando', 'importa-licenza', '-Licenza', $manca)
        $r.Codice | Should -Be 3
        $nonJson = Join-Path $script:Lavoro 'rotto.lic'
        [System.IO.File]::WriteAllText($nonJson, 'non json')
        $r = Invoke-CCCli -Argomenti @('-Comando', 'importa-licenza', '-Licenza', $nonJson)
        $r.Codice | Should -Be 3
        Test-Path -LiteralPath (Join-Path (Join-Path $script:Dati 'licenze') 'tecnico.lic') | Should -BeFalse
    }
    It 'importa-licenza rifiuta un formato che non e il numero 1' {
        if (-not (Test-SupportoAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $dest = Join-Path (Join-Path $script:Dati 'licenze') 'tecnico.lic'
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Force }
        foreach ($testo in '{"formato":"1","licenza":"a","firma":"b"}', '{"formato":2,"licenza":"a","firma":"b"}', '{"formato":1.5,"licenza":"a","firma":"b"}',
            '{"formato":true,"licenza":"a","firma":"b"}', '{"formato":null,"licenza":"a","firma":"b"}', '{"licenza":"a","firma":"b"}',
            '{"formato":1,"licenza":5,"firma":"b"}', '{"formato":1,"licenza":"a"}', '[{"formato":1,"licenza":"a","firma":"b"}]', '"testo"') {
            $f = Join-Path $script:Lavoro 'formato.lic'
            [System.IO.File]::WriteAllText($f, $testo)
            $r = Invoke-CCCli -Argomenti @('-Comando', 'importa-licenza', '-Licenza', $f)
            $r.Codice | Should -Be 3 -Because $testo
            (($r.Testo | ConvertFrom-Json).errori -join ' ') | Should -Match 'File di licenza non valido' -Because $testo
            Test-Path -LiteralPath $dest | Should -BeFalse -Because $testo
        }
    }
    It 'importa-licenza copia in licenze\tecnico.lic' {
        if (-not (Test-SupportoAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $dest = Join-Path (Join-Path $script:Dati 'licenze') 'tecnico.lic'
        $vera = [System.IO.File]::ReadAllText($script:LicenzaProva)
        foreach ($testo in $vera, '{"formato":1,"licenza":"CCCC","firma":"DDDD"}') {
            $f = Join-Path $script:Lavoro 'buona.lic'
            [System.IO.File]::WriteAllText($f, $testo, (New-Object System.Text.UTF8Encoding($false)))
            $r = Invoke-CCCli -Argomenti @('-Comando', 'importa-licenza', '-Licenza', $f)
            $r.Codice | Should -Be 0 -Because $r.Testo
            $j = $r.Testo | ConvertFrom-Json
            $j.ok | Should -BeTrue
            $j.dati.percorso | Should -Be $dest
            [System.IO.File]::ReadAllText($dest) | Should -Be $testo
            (Get-FileHash -LiteralPath $dest).Hash | Should -Be (Get-FileHash -LiteralPath $f).Hash
        }
    }
    It 'importa-licenza -Livello casa copia in licenze\casa.lic e lascia tecnico.lic' {
        if (-not (Test-SupportoAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $dir = Join-Path $script:Dati 'licenze'
        $f = Join-Path $script:Lavoro 'casa-cli.lic'
        [System.IO.File]::WriteAllText($f, '{"formato":1,"licenza":"EEEE","firma":"FFFF"}', (New-Object System.Text.UTF8Encoding($false)))
        $r = Invoke-CCCli -Argomenti @('-Comando', 'importa-licenza', '-Licenza', $f, '-Livello', 'casa')
        $r.Codice | Should -Be 0 -Because $r.Testo
        ($r.Testo | ConvertFrom-Json).dati.percorso | Should -Be (Join-Path $dir 'casa.lic')
        Test-Path -LiteralPath (Join-Path $dir 'casa.lic') | Should -BeTrue
    }
    It 'report-diagnosi senza admin esce con 3' {
        if (Test-SupportoAdmin) { Set-ItResult -Skipped -Because 'il test gira da amministratore'; return }
        $r = Invoke-CCCli -Argomenti @('-Comando', 'report-diagnosi', '-Secondi', '1')
        $r.Codice | Should -Be 3
        $j = $r.Testo | ConvertFrom-Json
        $j.ok | Should -BeFalse
        ($j.errori -join ' ') | Should -Match 'diritti di amministratore'
    }
    It 'report-diagnosi crea una sessione senza voci e il report' {
        if (-not (Test-SupportoAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $r = Invoke-CCCli -Argomenti @('-Comando', 'report-diagnosi', '-Secondi', '1', '-Cliente', 'Mario Rossi', '-Semplice')
        $r.Codice | Should -BeIn 0, 1, 2 -Because $r.Testo
        $j = $r.Testo | ConvertFrom-Json
        $j.ok | Should -BeTrue
        $script:DiagId = [string]$j.dati.sessione
        Test-CCSessionId -Id $script:DiagId | Should -BeTrue
        Test-Path -LiteralPath $j.dati.html | Should -BeTrue
        Test-Path -LiteralPath $j.dati.json | Should -BeTrue
        $sess = Get-Content -LiteralPath (Join-Path $script:Dati "sessioni\$($script:DiagId)\sessione.json") -Raw -Encoding UTF8 | ConvertFrom-Json
        @($sess.voci).Count | Should -Be 0
        $sess.descrizione | Should -Be 'diagnosi senza modifiche'
        $sess.misura_prima | Should -Not -BeNullOrEmpty
        @($sess.diagnosi).Count | Should -BeGreaterThan 0
    }
    It 'report-diagnosi compare nello storico con zero voci' {
        if (-not (Test-SupportoAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $script:DiagId | Should -Not -BeNullOrEmpty
        $r = Invoke-CCCli -Argomenti @('-Comando', 'sessioni')
        $r.Codice | Should -Be 0
        $j = $r.Testo | ConvertFrom-Json
        @($j.dati.avvisi).Count | Should -Be 0
        $x = @($j.dati.sessioni | Where-Object { $_.id -eq $script:DiagId })
        $x.Count | Should -Be 1
        $x[0].azioni | Should -Be 0
        @($x[0].voci).Count | Should -Be 0
    }
    It 'Write-CCUscitaFile non scrive ne cancella se la radice dati non e protetta' {
        if (-not (Test-SupportoAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $radice = New-TestPercorsoDati 'nonprot-'
        $uscite = Join-Path $radice 'uscite'
        $null = New-Item -ItemType Directory -Path $uscite -Force
        $vecchio = Join-Path $uscite ([guid]::NewGuid().ToString() + '.json')
        [System.IO.File]::WriteAllText($vecchio, '{}')
        (Get-Item -LiteralPath $vecchio).LastWriteTime = (Get-Date).AddHours(-2)
        $guid = [guid]::NewGuid().ToString()
        $prima = $env:VMCC_DATA
        try {
            $env:VMCC_DATA = $radice
            { InModuleScope VMClearCheck -Parameters @{ R = $radice; G = $guid } {
                    $script:CCRadiciProtette[$R] = $false
                    Write-CCUscitaFile -Id $G -Json '{}'
                } } | Should -Throw '*non protetta*'
        }
        finally { $env:VMCC_DATA = $prima }
        Test-Path -LiteralPath $vecchio | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $uscite ($guid + '.json')) | Should -BeFalse
    }
    It 'uscite e licenze ereditano la lettura per gli Utenti' {
        if (-not (Test-SupportoAdmin)) { Set-ItResult -Skipped -Because 'serve un amministratore'; return }
        $guid = [guid]::NewGuid().ToString()
        $null = Invoke-CCCli -Argomenti @('-Comando', 'versione', '-Out', $guid)
        $file = Join-Path (Join-Path $script:Dati 'uscite') ($guid + '.json')
        $utenti = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-545')
        $regole = @((Get-Acl -LiteralPath $file).Access | Where-Object { $_.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]) -eq $utenti -and $_.AccessControlType -eq 'Allow' })
        $regole.Count | Should -BeGreaterThan 0
        (@($regole | Where-Object { ($_.FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::Read) -eq [System.Security.AccessControl.FileSystemRights]::Read }).Count) | Should -BeGreaterThan 0
        @((Get-Acl -LiteralPath $file).Access | Where-Object { $_.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]) -eq $utenti -and ($_.FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::Write) -ne 0 }).Count | Should -Be 0
    }
}

Describe 'Versione' {
    It 'la versione del manifesto coincide con Get-CCVersion' {
        $m = Import-PowerShellDataFile -LiteralPath $script:Psm
        $m.ModuleVersion | Should -Be (Get-CCVersion)
    }
}

Describe 'Output' {
    It 'New-CCResult rifiuta uno stato non valido' {
        Import-Module $script:Psm -Force
        { New-CCResult -Categoria 'x' -Titolo 't' -Stato 'BOH' -Messaggio 'm' } | Should -Throw
    }
    It 'New-CCResult crea il risultato con i campi attesi' {
        Import-Module $script:Psm -Force
        $r = New-CCResult -Categoria 'x' -Titolo 't' -Stato 'OK' -Messaggio 'm'
        ($r.PSObject.Properties.Name -join ',') | Should -Be 'categoria,titolo,stato,messaggio,dettagli,azione'
    }
}

Describe 'File del motore' {
    It 'tutti i file del motore sono ASCII' {
        $bad = @()
        Get-ChildItem (Join-Path $script:Root 'engine') -Recurse -Include *.ps1, *.psm1, *.psd1 | ForEach-Object {
            if (([System.IO.File]::ReadAllBytes($_.FullName) | Where-Object { $_ -gt 127 } | Select-Object -First 1)) { $bad += $_.FullName }
        }
        $bad | Should -BeNullOrEmpty
    }
}

Describe 'Percorso dei moduli per Windows PowerShell' {
    It 'toglie le cartelle dei moduli di PowerShell 7 e tiene le altre' {
        $in = 'C:\Users\a\Documents\PowerShell\Modules;C:\Program Files\PowerShell\Modules;c:\program files\powershell\7\Modules;C:\Users\a\Documents\WindowsPowerShell\Modules;C:\Program Files\WindowsPowerShell\Modules;C:\Windows\system32\WindowsPowerShell\v1.0\Modules;D:\Moduli'
        Get-CCPercorsoModuliDesktop -Percorso $in |
            Should -Be 'C:\Users\a\Documents\WindowsPowerShell\Modules;C:\Program Files\WindowsPowerShell\Modules;C:\Windows\system32\WindowsPowerShell\v1.0\Modules;D:\Moduli'
    }
    It 'toglie anche la cartella che finisce con PowerShell e le voci vuote' {
        Get-CCPercorsoModuliDesktop -Percorso 'C:\Program Files\PowerShell\;;C:\Program Files\PowerShell;D:\X' | Should -Be 'D:\X'
    }
    It 'lascia stare un percorso vuoto' {
        Get-CCPercorsoModuliDesktop -Percorso '' | Should -Be ''
    }
}

Describe 'CLI -AzioniFile' {
    It 'un elenco non valido esce con 3 prima di toccare il PC' {
        $f = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-azioni-' + [guid]::NewGuid().ToString() + '.json')
        [System.IO.File]::WriteAllText($f, '{"non":"un elenco"}', (New-Object System.Text.UTF8Encoding($false)))
        try {
            $r = Invoke-CCCli -Argomenti @('-Comando', 'applica', '-AzioniFile', $f)
            $r.Codice | Should -Be 3
            $j = $r.Testo | ConvertFrom-Json
            ($j.errori -join ' ') | Should -BeLike '*Elenco delle azioni non valido*'
        }
        finally { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
    }
    It '-Azioni e -AzioniFile insieme sono rifiutati' {
        $r = Invoke-CCCli -Argomenti @('-Comando', 'applica', '-Azioni', 'a', '-AzioniFile', 'C:\x.json')
        $r.Codice | Should -Be 3
        (($r.Testo | ConvertFrom-Json).errori -join ' ') | Should -BeLike '*non tutti e due*'
    }
}

Describe 'Import-CCLicenza per livello' {
    BeforeAll {
        $script:LavoroLic = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-lic-' + [guid]::NewGuid().ToString('N'))
        $script:DirLic = Join-Path $script:LavoroLic 'licenze'
        $null = New-Item -ItemType Directory -Path $script:DirLic -Force
        $script:FileLic = Join-Path $script:LavoroLic 'in.lic'
        [System.IO.File]::WriteAllText($script:FileLic, '{"formato":1,"licenza":"AAAA","firma":"BBBB"}', (New-Object System.Text.UTF8Encoding($false)))
    }
    AfterAll { Remove-Item -LiteralPath $script:LavoroLic -Recurse -Force -ErrorAction SilentlyContinue }

    It 'Import-CCLicenza -Nome casa.lic scrive casa.lic e lascia tecnico.lic' {
        InModuleScope VMClearCheck -Parameters @{ Dir = $script:DirLic; F = $script:FileLic } {
            param($Dir, $F)
            Mock Assert-CCDataDirProtetta { }
            Mock Get-CCCartellaLicenze { $Dir }
            $tec = Join-Path $Dir 'tecnico.lic'
            [System.IO.File]::WriteAllText($tec, 'originale')
            $dest = Import-CCLicenza -Percorso $F -Nome 'casa.lic'
            $dest | Should -Be (Join-Path $Dir 'casa.lic')
            Test-Path -LiteralPath (Join-Path $Dir 'casa.lic') | Should -BeTrue
            [System.IO.File]::ReadAllText($tec) | Should -Be 'originale'
        }
    }
    It 'Import-CCLicenza senza -Nome scrive tecnico.lic' {
        InModuleScope VMClearCheck -Parameters @{ Dir = $script:DirLic; F = $script:FileLic } {
            param($Dir, $F)
            Mock Assert-CCDataDirProtetta { }
            Mock Get-CCCartellaLicenze { $Dir }
            Import-CCLicenza -Percorso $F | Should -Be (Join-Path $Dir 'tecnico.lic')
        }
    }
    It 'Import-CCLicenza -Nome altro.lic lancia' {
        InModuleScope VMClearCheck -Parameters @{ Dir = $script:DirLic; F = $script:FileLic } {
            param($Dir, $F)
            Mock Assert-CCDataDirProtetta { }
            Mock Get-CCCartellaLicenze { $Dir }
            { Import-CCLicenza -Percorso $F -Nome 'altro.lic' } | Should -Throw
            Test-Path -LiteralPath (Join-Path $Dir 'altro.lic') | Should -BeFalse
        }
    }
}
