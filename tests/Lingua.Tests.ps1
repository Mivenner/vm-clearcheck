BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:Engine = Join-Path $script:Root 'engine'
    # ConvertFrom-Json -AsHashtable esiste solo in PowerShell 7+: il job Windows PowerShell 5.1
    # usa questa conversione ricorsiva da PSCustomObject a hashtable (stessa semantica per i test).
    function ConvertTo-TestHashtable {
        param($Valore)
        if ($null -eq $Valore) { return $null }
        if ($Valore -is [System.Management.Automation.PSCustomObject]) {
            $h = @{}
            foreach ($p in $Valore.PSObject.Properties) { $h[$p.Name] = ConvertTo-TestHashtable $p.Value }
            return $h
        }
        if ($Valore -is [System.Collections.IEnumerable] -and $Valore -isnot [string]) {
            # Accumulo con foreach come in ConvertFrom-TestJsonArray: enumera in entrambe le
            # versioni senza dipendere dall'enumerazione in pipeline.
            $elenco = @()
            foreach ($elemento in $Valore) { $elenco += ConvertTo-TestHashtable $elemento }
            return $elenco
        }
        $Valore
    }

    # In Windows PowerShell 5.1 ConvertFrom-Json emette l'array JSON come oggetto singolo nella
    # pipeline: @(Get-Content ... | ConvertFrom-Json) crea un array annidato di lunghezza 1 e gli
    # id arrivano come un'unica stringa (i job pwsh 7, che enumerano, passano). Qui si legge il
    # testo grezzo e si accumula con foreach sull'output di ConvertFrom-Json -InputObject: foreach
    # enumera tramite enumeratore in entrambe le versioni, quindi ogni elemento del catalogo entra
    # nell'elenco uno per uno, senza annidamenti. Il chiamante raccoglie con @(...) come prima.
    function ConvertFrom-TestJsonArray {
        param([Parameter(Mandatory)][string]$Percorso)
        $raw = Get-Content -LiteralPath $Percorso -Raw -Encoding UTF8
        $elenco = @()
        foreach ($elemento in (ConvertFrom-Json -InputObject $raw)) {
            if ($null -ne $elemento) { $elenco += $elemento }
        }
        $elenco
    }

    $script:TabellaIt = ConvertTo-TestHashtable (Get-Content -LiteralPath (Join-Path $script:Engine 'lingue\it.json') -Raw -Encoding UTF8 | ConvertFrom-Json)
    $script:TestiIt = ConvertTo-TestHashtable (Get-Content -LiteralPath (Join-Path $script:Engine 'catalog\testi.it.json') -Raw -Encoding UTF8 | ConvertFrom-Json)
    $script:Cartella = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-lingua-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $script:Cartella -Force
    $null = Set-CCLingua -Codice 'it'

    function Write-TestJson {
        param([string]$Nome, $Oggetto)
        $p = Join-Path $script:Cartella $Nome
        [System.IO.File]::WriteAllText($p, (ConvertTo-Json -InputObject $Oggetto -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
        $p
    }
}

AfterAll {
    $null = Set-CCLingua -Codice 'it'
    Remove-Item -LiteralPath $script:Cartella -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Parita delle chiavi dei messaggi' {
    It 'ogni chiave Get-CCTesto usata nel motore esiste in lingue/it.json (e viceversa)' {
        $usate = @{}
        foreach ($f in @(Get-ChildItem -LiteralPath $script:Engine -Recurse -Filter '*.ps1' -File)) {
            $testo = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8
            foreach ($m in [regex]::Matches($testo, "Get-CCTesto\s+-Chiave\s+'([^']+)'")) {
                $usate[$m.Groups[1].Value] = $true
            }
        }
        $usate.Count | Should -BeGreaterThan 100
        # Le chiavi si materializzano con @(...) prima della pipeline: in Windows PowerShell 5.1
        # la KeyCollection di un hashtable restituito da una funzione non viene enumerata dalla
        # pipeline come in PowerShell 7 (Sort-Object la riceve come oggetto singolo, lunghezza 1).
        # @($x.Keys) la trasforma in Object[] di stringhe, enumerato elemento per elemento in
        # entrambe le versioni: il confronto di parita resta identico in sostanza.
        $mancanti = @(@($usate.Keys) | Where-Object { -not $script:TabellaIt.ContainsKey($_) } | Sort-Object)
        $mancanti | Should -BeNullOrEmpty -Because ('chiavi usate senza testo: ' + ($mancanti -join ', '))
        $inutili = @(@($script:TabellaIt.Keys) | Where-Object { -not $usate.ContainsKey($_) } | Sort-Object)
        $inutili | Should -BeNullOrEmpty -Because ('testi mai usati: ' + ($inutili -join ', '))
    }

    It 'ogni valore di it.json e una stringa o un plurale {uno, altro}' {
        foreach ($k in $script:TabellaIt.Keys) {
            $v = $script:TabellaIt[$k]
            if ($v -is [string]) { $v | Should -Not -BeNullOrEmpty -Because $k }
            else {
                $v.ContainsKey('uno') | Should -BeTrue -Because $k
                $v.ContainsKey('altro') | Should -BeTrue -Because $k
            }
        }
    }
}

Describe 'Parita del catalogo' {
    It 'azioni: id di azioni.json e testi.it.json coincidono, con titolo e spiegazione' {
        $azioni = @(ConvertFrom-TestJsonArray -Percorso (Join-Path $script:Engine 'catalog\azioni.json'))
        $testi = $script:TestiIt.azioni
        @($azioni | ForEach-Object { [string]$_.id } | Sort-Object) | Should -Be @(@($testi.Keys) | Sort-Object)
        foreach ($a in $azioni) {
            $a.PSObject.Properties.Name | Should -Not -Contain 'titolo' -Because $a.id
            $a.PSObject.Properties.Name | Should -Not -Contain 'spiegazione' -Because $a.id
            [string]$testi[[string]$a.id].titolo | Should -Not -BeNullOrEmpty -Because $a.id
            [string]$testi[[string]$a.id].spiegazione | Should -Not -BeNullOrEmpty -Because $a.id
        }
    }

    It 'domande: id di domande.json e testi.it.json coincidono, con testo e aiuto' {
        $domande = @(ConvertFrom-TestJsonArray -Percorso (Join-Path $script:Engine 'catalog\domande.json'))
        $testi = $script:TestiIt.domande
        @($domande | ForEach-Object { [string]$_.id } | Sort-Object) | Should -Be @(@($testi.Keys) | Sort-Object)
        foreach ($d in $domande) {
            $d.PSObject.Properties.Name | Should -Not -Contain 'testo' -Because $d.id
            $d.PSObject.Properties.Name | Should -Not -Contain 'aiuto' -Because $d.id
            [string]$testi[[string]$d.id].testo | Should -Not -BeNullOrEmpty -Because $d.id
            [string]$testi[[string]$d.id].aiuto | Should -Not -BeNullOrEmpty -Because $d.id
            # Anche i testi delle opzioni stanno nelle tabelle di lingua, non in domande.json.
            $opzioniTesti = $testi[[string]$d.id].opzioni
            foreach ($o in @($d.opzioni)) {
                $o.PSObject.Properties.Name | Should -Not -Contain 'testo' -Because "$($d.id)/$($o.id)"
                [string]$opzioniTesti[[string]$o.id] | Should -Not -BeNullOrEmpty -Because "$($d.id)/$($o.id)"
            }
            if (@($d.opzioni).Count -gt 0) {
                @(@($d.opzioni) | ForEach-Object { [string]$_.id } | Sort-Object) | Should -Be @(@($opzioniTesti.Keys) | Sort-Object) -Because $d.id
            }
        }
    }

    It 'avvio: id di avvio-noti.json e testi.it.json coincidono, con la nota' {
        $noti = @(ConvertFrom-TestJsonArray -Percorso (Join-Path $script:Engine 'catalog\avvio-noti.json'))
        $testi = $script:TestiIt.avvio
        @($noti | ForEach-Object { [string]$_.id } | Sort-Object) | Should -Be @(@($testi.Keys) | Sort-Object)
        foreach ($n in $noti) {
            [string]$n.id | Should -Not -BeNullOrEmpty
            $n.PSObject.Properties.Name | Should -Not -Contain 'nota' -Because $n.id
            [string]$testi[[string]$n.id].nota | Should -Not -BeNullOrEmpty -Because $n.id
        }
    }

    It 'se esistono i file en, hanno le stesse chiavi di it' {
        $enLingua = Join-Path $script:Engine 'lingue\en.json'
        if (Test-Path -LiteralPath $enLingua) {
            $en = ConvertTo-TestHashtable (Get-Content -LiteralPath $enLingua -Raw -Encoding UTF8 | ConvertFrom-Json)
            @(@($en.Keys) | Sort-Object) | Should -Be @(@($script:TabellaIt.Keys) | Sort-Object)
        }
        $enTesti = Join-Path $script:Engine 'catalog\testi.en.json'
        if (Test-Path -LiteralPath $enTesti) {
            $en = ConvertTo-TestHashtable (Get-Content -LiteralPath $enTesti -Raw -Encoding UTF8 | ConvertFrom-Json)
            foreach ($sezione in 'azioni', 'domande', 'avvio') {
                @(@($en[$sezione].Keys) | Sort-Object) | Should -Be @(@($script:TestiIt[$sezione].Keys) | Sort-Object) -Because $sezione
            }
            foreach ($id in @($script:TestiIt.domande.Keys)) {
                $opIt = $script:TestiIt.domande[$id].opzioni
                if ($null -ne $opIt) {
                    $opEn = $en.domande[$id].opzioni
                    $opEn | Should -Not -BeNullOrEmpty -Because $id
                    @(@($opEn.Keys) | Sort-Object) | Should -Be @(@($opIt.Keys) | Sort-Object) -Because $id
                    foreach ($opId in @($opIt.Keys)) {
                        [string]$opEn[$opId] | Should -Not -BeNullOrEmpty -Because "$id/$opId"
                    }
                }
            }
        }
    }
}

Describe 'Get-CCTesto e Set-CCLingua' {
    It 'lingua vuota o sconosciuta diventa it, senza errori' {
        Set-CCLingua -Codice '' | Should -Be 'it'
        Set-CCLingua -Codice 'xx' | Should -Be 'it'
        Set-CCLingua -Codice '  ' | Should -Be 'it'
        Get-CCLingua | Should -Be 'it'
    }

    It 'risolve una chiave nota e una sconosciuta torna la chiave stessa' {
        Get-CCTesto -Chiave 'apply.fermatoDaTe' | Should -Be 'Fermato da te'
        Get-CCTesto -Chiave 'chiave.che.non.esiste' | Should -Be 'chiave.che.non.esiste'
    }

    It 'riempie i segnaposto {nome}; senza valore resta vuoto' {
        Get-CCTesto -Chiave 'programmi.disinstalla.titolo' -Valori @{ nome = 'Acme' } | Should -Be 'Disinstalla Acme'
        Get-CCTesto -Chiave 'programmi.disinstalla.titolo' | Should -Be 'Disinstalla '
    }

    It 'sceglie il plurale {uno, altro} con -N' {
        Get-CCTesto -Chiave 'migrazione.allineamento.messaggio' -N 1 | Should -BeLike 'Una partizione*'
        Get-CCTesto -Chiave 'migrazione.allineamento.messaggio' -N 3 | Should -BeLike '3 partizioni*'
    }

    It 'ripiega lingua attiva -> it -> chiave' {
        $fileZz = Join-Path $script:Engine 'lingue\zz.json'
        try {
            [System.IO.File]::WriteAllText($fileZz, '{"apply.fermatoDaTe": "Stopped by you"}', (New-Object System.Text.UTF8Encoding($false)))
            Set-CCLingua -Codice 'zz' | Should -Be 'zz'
            Get-CCTesto -Chiave 'apply.fermatoDaTe' | Should -Be 'Stopped by you'
            Get-CCTesto -Chiave 'programmi.disinstalla.titolo' -Valori @{ nome = 'Acme' } | Should -Be 'Disinstalla Acme'
            Get-CCTesto -Chiave 'chiave.che.non.esiste' | Should -Be 'chiave.che.non.esiste'
        }
        finally {
            $null = Set-CCLingua -Codice 'it'
            Remove-Item -LiteralPath $fileZz -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Modelli InfoFile grezzi (string.Format C#)' {
    It '-Grezzo lascia i segnaposto nel testo, senza sostituirli' {
        $grezzo = Get-CCTesto -Chiave 'store.infofile.creazioneNonRiuscita' -Grezzo
        $grezzo | Should -BeLike '*{codice}*'
        $grezzo | Should -BeLike '*{percorso}*'
        # Senza -Grezzo e senza valori i segnaposto si svuotano: e' il comportamento normale
        # dei testi utente, ed e' per questo che i modelli C# devono passare da -Grezzo.
        Get-CCTesto -Chiave 'store.infofile.creazioneNonRiuscita' | Should -Be 'creazione non riuscita (errore ): '
    }

    It 'ogni modello store.infofile.* convertito riempie codice e percorso come string.Format' {
        $chiavi = @(@($script:TabellaIt.Keys) | Where-Object { $_ -like 'store.infofile.*' } | Sort-Object)
        $chiavi.Count | Should -Be 8
        foreach ($k in $chiavi) {
            $grezzo = Get-CCTesto -Chiave $k -Grezzo
            $grezzo | Should -BeLike '*{codice}*' -Because $k
            $formato = $grezzo.Replace('{codice}', '{0}').Replace('{percorso}', '{1}')
            $formato = [regex]::Replace($formato, '\{([A-Za-z_]\w*)\}', '{{$1}}')
            $formato | Should -Not -BeLike '*{codice}*' -Because $k
            $formato | Should -Not -BeLike '*{percorso}*' -Because $k
            $messaggio = [string]::Format($formato, 183, 'C:\prova\cartella')
            $messaggio | Should -BeLike '*errore 183*' -Because $k
            if ($grezzo -like '*{percorso}*') { $messaggio | Should -BeLike '*C:\prova\cartella*' -Because $k }
        }
    }

    It 'Initialize-CCInfoFile recupera tutti i modelli con -Grezzo' {
        $store = Get-Content -LiteralPath (Join-Path $script:Engine 'core\Store.ps1') -Raw -Encoding UTF8
        $chiamate = [regex]::Matches($store, "Get-CCTesto\s+-Chiave\s+'store\.infofile\.[A-Za-z]+'[^)]*\)")
        $chiamate.Count | Should -Be 8
        foreach ($c in $chiamate) { $c.Value | Should -BeLike '*-Grezzo*' -Because $c.Value }
    }
}

Describe 'Codici stabili nelle voci' {
    It 'New-CCResult senza -Codice non ha la proprieta codice e mantiene l ordine' {
        $r = New-CCResult -Categoria 'c' -Titolo 't' -Stato 'OK' -Messaggio 'm'
        $r.PSObject.Properties.Name | Should -Be @('categoria', 'titolo', 'stato', 'messaggio', 'dettagli', 'azione')
    }

    It 'New-CCResult con -Codice aggiunge codice in coda' {
        $r = New-CCResult -Categoria 'c' -Titolo 't' -Stato 'WARN' -Messaggio 'm' -Codice 'disco_quasi_pieno'
        $r.codice | Should -Be 'disco_quasi_pieno'
        $r.PSObject.Properties.Name | Should -Be @('categoria', 'titolo', 'stato', 'messaggio', 'dettagli', 'azione', 'codice')
    }
}

Describe 'Fusione dei testi del catalogo' {
    BeforeAll {
        Register-CCExecutor -Tipo 'test-lingua' -Reversibile $true `
            -GetState { param($Azione) 0 } `
            -Apply { param($Azione) } `
            -Restore { param($Azione, $Stato) } `
            -IsDone { param($Azione, $Stato) $false }
        $script:AzioneBase = [pscustomobject]@{
            id = 'prova-lingua'; modulo = 'impostazioni'
            livello = 'sicura'; tipo = 'test-lingua'
            parametri = [pscustomobject]@{ nome = 'x'; valore = 1 }
            bloccata_da = @(); sintomi = @(); riavvio = $false
        }
    }
    AfterAll {
        Unregister-CCExecutor -Tipo 'test-lingua'
    }

    It 'un azione senza titolo ne testi viene rifiutata' {
        $dir = Join-Path $script:Cartella 'senza-testi'
        $null = New-Item -ItemType Directory -Path $dir -Force
        $p = Join-Path $dir 'azioni.json'
        [System.IO.File]::WriteAllText($p, (ConvertTo-Json -InputObject @($script:AzioneBase) -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
        { Get-CCCatalog -Percorso $p } | Should -Throw '*titolo*'
    }

    It 'i testi accanto al catalogo si fondono nell azione' {
        $dir = Join-Path $script:Cartella 'con-testi'
        $null = New-Item -ItemType Directory -Path $dir -Force
        $p = Join-Path $dir 'azioni.json'
        [System.IO.File]::WriteAllText($p, (ConvertTo-Json -InputObject @($script:AzioneBase) -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
        $pt = Join-Path $dir 'testi.it.json'
        [System.IO.File]::WriteAllText($pt, (ConvertTo-Json -InputObject @{ azioni = @{ 'prova-lingua' = @{ titolo = 'Titolo dai testi'; spiegazione = 'Spiegazione dai testi' } } } -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
        $c = @(Get-CCCatalog -Percorso $p)
        $c.Count | Should -Be 1
        $c[0].titolo | Should -Be 'Titolo dai testi'
        $c[0].spiegazione | Should -Be 'Spiegazione dai testi'
    }

    It 'il catalogo reale arriva con titolo e spiegazione da testi.it.json' {
        $c = @(Get-CCCatalog)
        foreach ($a in $c) {
            [string]$a.titolo | Should -Not -BeNullOrEmpty -Because $a.id
            [string]$a.spiegazione | Should -Not -BeNullOrEmpty -Because $a.id
        }
        $prima = @($c | Where-Object { $_.id -eq 'rete-flush-dns' })[0]
        $prima.titolo | Should -Be ([string]$script:TestiIt.azioni['rete-flush-dns'].titolo)
    }

    It 'le domande reali arrivano con testo e aiuto da testi.it.json' {
        $d = @(Get-CCQuestions)
        $d.Count | Should -Be $script:TestiIt.domande.Count
        foreach ($q in $d) {
            $q.testo | Should -Be ([string]$script:TestiIt.domande[[string]$q.id].testo) -Because $q.id
            $q.aiuto | Should -Be ([string]$script:TestiIt.domande[[string]$q.id].aiuto) -Because $q.id
            foreach ($o in @($q.opzioni)) {
                [string]$o.testo | Should -Be ([string]$script:TestiIt.domande[[string]$q.id].opzioni[[string]$o.id]) -Because "$($q.id)/$($o.id)"
            }
        }
    }

    It 'Get-CCAvvioNoti fonde la nota dai testi' {
        $noti = @(Get-CCAvvioNoti)
        $noti.Count | Should -Be $script:TestiIt.avvio.Count
        foreach ($n in $noti) {
            [string]$n.nota | Should -Be ([string]$script:TestiIt.avvio[[string]$n.id].nota) -Because $n.id
        }
    }
}

Describe 'CLI -Lingua' {
    It 'Domande con -Lingua sconosciuta risponde in italiano senza errori' {
        $pwsh = (Get-Process -Id $PID).Path
        $cli = Join-Path $script:Engine 'clearcheck.ps1'
        $out = & $pwsh -NoProfile -File $cli -Comando Domande -Lingua xx
        $LASTEXITCODE | Should -Be 0
        $busta = ($out -join "`n") | ConvertFrom-Json
        $busta.ok | Should -BeTrue
        @($busta.dati).Count | Should -Be $script:TestiIt.domande.Count
        $busta.dati[0].testo | Should -Be ([string]$script:TestiIt.domande[[string]$busta.dati[0].id].testo)
    }

    It 'Domande con -Lingua vuota risponde in italiano senza errori' {
        $pwsh = (Get-Process -Id $PID).Path
        $cli = Join-Path $script:Engine 'clearcheck.ps1'
        # Niente "-Lingua ''" come argomento nativo: Windows PowerShell 5.1 (e la modalita legacy
        # di passaggio argomenti) scarta la stringa vuota dalla riga di comando del processo
        # figlio, che riceve -Lingua senza valore ("Missing an argument for parameter 'Lingua'").
        # Con -Command il figlio analizza '' come letterale stringa vuota e lo lega al parametro
        # in modo identico in 5.1 e 7: e' il ripiego a italiano che il test deve verificare.
        # Il motore accetta gia' la stringa vuota (Set-CCLingua la mappa a 'it'): nessuna
        # modifica lato motore necessaria.
        $cliQ = $cli -replace "'", "''"
        $out = & $pwsh -NoProfile -Command "& '$cliQ' -Comando Domande -Lingua ''"
        $LASTEXITCODE | Should -Be 0
        $busta = ($out -join "`n") | ConvertFrom-Json
        $busta.ok | Should -BeTrue
        @($busta.dati).Count | Should -Be $script:TestiIt.domande.Count
        $busta.dati[0].testo | Should -Be ([string]$script:TestiIt.domande[[string]$busta.dati[0].id].testo)
    }
}
