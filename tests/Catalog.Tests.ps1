BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    Import-Module $script:Psm -Force -DisableNameChecking
    # Questi test usano cataloghi di prova: le azioni generate dall'inventario del PC non c'entrano.
    Unregister-CCPlanSource -Nome 'avvio'
    Unregister-CCPlanSource -Nome 'apps'
    $script:Cartella = Join-Path ([System.IO.Path]::GetTempPath()) ('vmcc-cat-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $script:Cartella -Force

    function New-TestCatAzione {
        param([string]$Id, [string]$Livello = 'sicura', [string]$Tipo = 'test-cat', [string]$Nome = 'x',
            [string[]]$Bloccata = @(), [string[]]$Sintomi = @())
        [pscustomobject]@{
            id = $Id; modulo = 'impostazioni'; titolo = ('Azione ' + $Id); spiegazione = 'prova'
            livello = $Livello; tipo = $Tipo
            parametri = [pscustomobject]@{ nome = $Nome; valore = 1 }
            bloccata_da = $Bloccata; sintomi = $Sintomi; riavvio = $false
        }
    }
    function Write-TestCatalogo {
        param($Azioni)
        $p = Join-Path $script:Cartella ([guid]::NewGuid().ToString('N') + '.json')
        $json = ConvertTo-Json -InputObject @($Azioni) -Depth 6
        [System.IO.File]::WriteAllText($p, $json, (New-Object System.Text.UTF8Encoding($false)))
        $p
    }

    # Esecutore finto: lo stato e' $null (assente) se il nome vale 'inesistente'; fatto se Stato -eq valore.
    Register-CCExecutor -Tipo 'test-cat' -Reversibile $true `
        -GetState { param($Azione) if ($Azione.parametri.nome -eq 'inesistente') { $null } else { 0 } } `
        -Apply { param($Azione) } `
        -Restore { param($Azione, $Stato) } `
        -IsDone { param($Azione, $Stato) $Stato -eq $Azione.parametri.valore }

    Register-CCExecutor -Tipo 'test-cat-nr' -Reversibile $false `
        -GetState { param($Azione) 0 } `
        -Apply { param($Azione) } `
        -Restore { param($Azione, $Stato) }
}

AfterAll {
    Unregister-CCExecutor -Tipo 'test-cat'
    Unregister-CCExecutor -Tipo 'test-cat-nr'
    Remove-Item -LiteralPath $script:Cartella -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Catalogo' {
    It "il catalogo reale e' valido" {
        $c = @(Get-CCCatalog)
        $c.Count | Should -BeGreaterOrEqual 15
        # Cambia il modo in cui Windows scarica gli aggiornamenti: solo per il tecnico.
        @($c | Where-Object { $_.id -eq 'rete-recapito-aggiornamenti' })[0].livello | Should -Be 'avanzata'
        foreach ($a in $c | Where-Object { $_.livello -eq 'sicura' -and @('appx', 'pulizia') -notcontains $_.tipo }) {
            (Get-CCExecutor -Tipo $a.tipo).Reversibile | Should -BeTrue -Because $a.id
        }
    }
    It 'la validazione rifiuta un servizio protetto' {
        $p = Write-TestCatalogo @((New-TestCatAzione -Id 'a1' -Tipo 'servizio' -Nome 'WinDefend'))
        { Get-CCCatalog -Percorso $p } | Should -Throw '*protetto*'
    }
    It 'la validazione rifiuta id duplicati, tipo sconosciuto e livello non valido' {
        $p1 = Write-TestCatalogo @((New-TestCatAzione -Id 'd1'), (New-TestCatAzione -Id 'd1'))
        { Get-CCCatalog -Percorso $p1 } | Should -Throw
        $p2 = Write-TestCatalogo @((New-TestCatAzione -Id 'd2' -Tipo 'non-esiste'))
        { Get-CCCatalog -Percorso $p2 } | Should -Throw
        $p3 = Write-TestCatalogo @((New-TestCatAzione -Id 'd3' -Livello 'boh'))
        { Get-CCCatalog -Percorso $p3 } | Should -Throw
    }
}

Describe 'Azioni lunghe' {
    It 'le azioni lunghe del catalogo hanno lunga' {
        $c = @(Get-CCCatalog)
        foreach ($id in @('pulizia-componenti', 'riparazione-dism', 'riparazione-sfc')) {
            $a = @($c | Where-Object { $_.id -eq $id })[0]
            $a | Should -Not -BeNullOrEmpty -Because $id
            $a.lunga | Should -Be $true -Because $id
        }
    }
    It "ogni azione che richiede 5 minuti o piu' e' lunga" {
        foreach ($a in @(Get-CCCatalog)) {
            if ([string]$a.spiegazione -match 'Richiede (\d+)') {
                if ([int]$Matches[1] -ge 5) { $a.lunga | Should -Be $true -Because $a.id }
            }
        }
    }
    It 'lunga non booleano viene rifiutato' {
        $x = New-TestCatAzione -Id 'l1'
        $x | Add-Member -NotePropertyName lunga -NotePropertyValue 'si'
        { Test-CCCatalogoAzioni -Azioni @($x) } | Should -Throw '*lunga*'
    }
    It 'il piano riporta lunga' {
        $l = New-TestCatAzione -Id 'l2'
        $l | Add-Member -NotePropertyName lunga -NotePropertyValue $true
        $n = New-TestCatAzione -Id 'l3'
        $p = Write-TestCatalogo @($l, $n)
        $profilo = [pscustomobject]@{ etichette = @(); sintomi = @() }
        $piano = @(Get-CCPlan -Profilo $profilo -Modalita tecnico -Percorso $p)
        @($piano | Where-Object { $_.id -eq 'l2' })[0].lunga | Should -Be $true
        @($piano | Where-Object { $_.id -eq 'l3' })[0].lunga | Should -Be $false
    }
}

Describe 'Piano' {
    It "un'etichetta del profilo blocca l'azione" {
        $p = Write-TestCatalogo @((New-TestCatAzione -Id 'b1' -Bloccata @('stampa')))
        $con = [pscustomobject]@{ etichette = @('stampa'); sintomi = @() }
        $senza = [pscustomobject]@{ etichette = @(); sintomi = @() }
        @(Get-CCPlan -Profilo $con -Modalita cliente -Percorso $p).Count | Should -Be 0
        @(Get-CCPlan -Profilo $senza -Modalita cliente -Percorso $p).Count | Should -Be 1
    }
    It 'il cliente non vede azioni avanzate' {
        $p = Write-TestCatalogo @((New-TestCatAzione -Id 's1'), (New-TestCatAzione -Id 'v1' -Livello 'avanzata'))
        $profilo = [pscustomobject]@{ etichette = @(); sintomi = @() }
        $ids = @(Get-CCPlan -Profilo $profilo -Modalita cliente -Percorso $p | ForEach-Object { $_.id })
        $ids | Should -Be @('s1')
    }
    It 'il tecnico le vede' {
        $p = Write-TestCatalogo @((New-TestCatAzione -Id 's1'), (New-TestCatAzione -Id 'v1' -Livello 'avanzata'))
        $profilo = [pscustomobject]@{ etichette = @(); sintomi = @() }
        $ids = @(Get-CCPlan -Profilo $profilo -Modalita tecnico -Percorso $p | ForEach-Object { $_.id })
        $ids | Should -Be @('s1', 'v1')
    }
    It 'Get-CCPlan in casa include avanzata di prestazioni e riparazione' {
        $a1 = New-TestCatAzione -Id 'ca1' -Livello 'avanzata'; $a1.modulo = 'prestazioni'
        $a2 = New-TestCatAzione -Id 'ca2' -Livello 'avanzata'; $a2.modulo = 'riparazione'
        $p = Write-TestCatalogo @($a1, $a2)
        $profilo = [pscustomobject]@{ etichette = @(); sintomi = @() }
        $ids = @(Get-CCPlan -Profilo $profilo -Modalita casa -Percorso $p | ForEach-Object { $_.id })
        $ids | Should -Be @('ca1', 'ca2')
    }
    It 'Get-CCPlan in casa esclude avanzata di rete e impostazioni' {
        $a1 = New-TestCatAzione -Id 'cb1' -Livello 'avanzata'; $a1.modulo = 'rete'
        $a2 = New-TestCatAzione -Id 'cb2' -Livello 'avanzata'; $a2.modulo = 'impostazioni'
        $p = Write-TestCatalogo @($a1, $a2)
        $profilo = [pscustomobject]@{ etichette = @(); sintomi = @() }
        @(Get-CCPlan -Profilo $profilo -Modalita casa -Percorso $p).Count | Should -Be 0
    }
    It 'Get-CCPlan in casa esclude avanzata di programmi (decisione da tecnico)' {
        $a1 = New-TestCatAzione -Id 'cp1' -Livello 'avanzata'; $a1.modulo = 'programmi'
        $a2 = New-TestCatAzione -Id 'cp2'; $a2.modulo = 'programmi'
        $p = Write-TestCatalogo @($a1, $a2)
        $profilo = [pscustomobject]@{ etichette = @(); sintomi = @() }
        $ids = @(Get-CCPlan -Profilo $profilo -Modalita casa -Percorso $p | ForEach-Object { $_.id })
        $ids | Should -Be @('cp2')
    }
    It 'Get-CCPlan in casa include tutte le sicure' {
        $a1 = New-TestCatAzione -Id 'cc1'; $a1.modulo = 'rete'
        $a2 = New-TestCatAzione -Id 'cc2'; $a2.modulo = 'impostazioni'
        $a3 = New-TestCatAzione -Id 'cc3'; $a3.modulo = 'prestazioni'
        $p = Write-TestCatalogo @($a1, $a2, $a3)
        $profilo = [pscustomobject]@{ etichette = @(); sintomi = @() }
        $ids = @(Get-CCPlan -Profilo $profilo -Modalita casa -Percorso $p | ForEach-Object { $_.id })
        $ids | Should -Be @('cc1', 'cc2', 'cc3')
    }
    It "un'azione su un servizio inesistente non compare nel piano" {
        $p = Write-TestCatalogo @((New-TestCatAzione -Id 'e1' -Nome 'inesistente'), (New-TestCatAzione -Id 'e2' -Nome 'presente'))
        $profilo = [pscustomobject]@{ etichette = @(); sintomi = @() }
        $ids = @(Get-CCPlan -Profilo $profilo -Modalita cliente -Percorso $p | ForEach-Object { $_.id })
        $ids | Should -Be @('e2')
    }
    It "un'azione gia' allo stato di arrivo non compare nel piano" {
        $a = New-TestCatAzione -Id 'f1'
        $a.parametri.valore = 0
        $p = Write-TestCatalogo @($a)
        $profilo = [pscustomobject]@{ etichette = @(); sintomi = @() }
        @(Get-CCPlan -Profilo $profilo -Modalita cliente -Percorso $p).Count | Should -Be 0
    }
    It 'il sintomo mette in evidenza' {
        $p = Write-TestCatalogo @((New-TestCatAzione -Id 'x1'), (New-TestCatAzione -Id 'x2' -Sintomi @('avvio')), (New-TestCatAzione -Id 'x3'))
        $profilo = [pscustomobject]@{ etichette = @(); sintomi = @('avvio') }
        $piano = @(Get-CCPlan -Profilo $profilo -Modalita cliente -Percorso $p)
        $piano[0].id | Should -Be 'x2'
        $piano[0].in_evidenza | Should -BeTrue
        $piano[1].in_evidenza | Should -BeFalse
        @($piano | ForEach-Object { $_.id }) | Should -Be @('x2', 'x1', 'x3')
    }
    It 'il percorso generico esclude reset di rete, azioni lunghe e cache DNS/ARP' {
        $reset = New-TestCatAzione -Id 'rete-reset-winsock' -Tipo 'rete-reset' -Livello 'avanzata'
        $lunga = New-TestCatAzione -Id 'g-lunga' -Livello 'avanzata'
        $lunga | Add-Member -NotePropertyName lunga -NotePropertyValue $true
        $dns = New-TestCatAzione -Id 'rete-flush-dns'
        $normale = New-TestCatAzione -Id 'g-normale'
        $p = Write-TestCatalogo @($reset, $lunga, $dns, $normale)
        $generico = [pscustomobject]@{ etichette = @(); sintomi = @(); percorso = 'generica' }
        $ids = @(Get-CCPlan -Profilo $generico -Modalita tecnico -Percorso $p | ForEach-Object { $_.id })
        $ids | Should -Be @('g-normale')
        # Senza percorso generico l'azione lunga resta nel piano del tecnico.
        $problema = [pscustomobject]@{ etichette = @(); sintomi = @('internet') }
        $ids2 = @(Get-CCPlan -Profilo $problema -Modalita tecnico -Percorso $p | ForEach-Object { $_.id })
        $ids2 | Should -Contain 'g-lunga'
        $ids2 | Should -Contain 'rete-flush-dns'
    }
    It 'le azioni note escluse finiscono in Escluse con id e titolo (applica tollerante)' {
        $p = Write-TestCatalogo @((New-TestCatAzione -Id 'rete-flush-dns'), (New-TestCatAzione -Id 'g-normale'))
        $generico = [pscustomobject]@{ etichette = @(); sintomi = @(); percorso = 'generica' }
        $escluse = New-Object System.Collections.ArrayList
        $ids = @(Get-CCPlan -Profilo $generico -Modalita cliente -Percorso $p -Escluse $escluse | ForEach-Object { $_.id })
        $ids | Should -Be @('g-normale')
        @($escluse | ForEach-Object { $_.id }) | Should -Contain 'rete-flush-dns'
        @($escluse)[0].titolo | Should -Not -BeNullOrEmpty
    }
    It 'una fonte registrata contribuisce al piano e viene filtrata come le altre' {
        $p = Write-TestCatalogo @((New-TestCatAzione -Id 'c1'))
        Register-CCPlanSource -Nome 'test-fonte' -Source {
            param($Profilo, $Modalita)
            @((New-TestCatAzione -Id 'src1'), (New-TestCatAzione -Id 'src2' -Bloccata @('stampa')), (New-TestCatAzione -Id 'src3' -Nome 'inesistente'))
        }
        try {
            $profilo = [pscustomobject]@{ etichette = @('stampa'); sintomi = @() }
            $ids = @(Get-CCPlan -Profilo $profilo -Modalita cliente -Percorso $p | ForEach-Object { $_.id })
            $ids | Should -Be @('c1', 'src1')
        }
        finally { Unregister-CCPlanSource -Nome 'test-fonte' }
        @(Get-CCPlan -Profilo $profilo -Modalita cliente -Percorso $p).Count | Should -Be 1
    }
    It 'una fonte che fallisce, un azione generata non valida e un controllo non riuscito finiscono negli avvisi' {
        $p = Write-TestCatalogo @((New-TestCatAzione -Id 'w1'), (New-TestCatAzione -Id 'w4' -Tipo 'test-cat-err'))
        Register-CCExecutor -Tipo 'test-cat-err' -Reversibile $true `
            -GetState { param($Azione) throw 'stato illeggibile' } -Apply { param($Azione) } -Restore { param($Azione, $Stato) }
        Register-CCPlanSource -Nome 'test-rotta' -Source { param($Profilo, $Modalita) throw 'fonte esplosa' }
        Register-CCPlanSource -Nome 'test-invalida' -Source {
            param($Profilo, $Modalita)
            @((New-TestCatAzione -Id 'w2' -Livello 'boh'), (New-TestCatAzione -Id 'w3'), (New-TestCatAzione -Id 'w1'))
        }
        try {
            $avvisi = New-Object System.Collections.ArrayList
            $ids = @(Get-CCPlan -Modalita cliente -Percorso $p -Avvisi $avvisi | ForEach-Object { $_.id })
            $ids | Should -Be @('w1', 'w3')
            $testo = (@($avvisi) -join ' | ')
            $testo | Should -Match 'test-rotta'
            $testo | Should -Match 'fonte esplosa'
            $testo | Should -Match 'w2'
            $testo | Should -Match 'duplicato w1'
            $testo | Should -Match 'stato illeggibile'
        }
        finally {
            Unregister-CCPlanSource -Nome 'test-rotta'
            Unregister-CCPlanSource -Nome 'test-invalida'
            Unregister-CCExecutor -Tipo 'test-cat-err'
        }
    }
    It 'il piano reale su una macchina e'' coerente nella forma' {
        $profilo = [pscustomobject]@{ etichette = @(); sintomi = @() }
        foreach ($v in @(Get-CCPlan -Profilo $profilo -Modalita tecnico)) {
            $v.PSObject.Properties.Name | Should -Contain 'in_evidenza'
            $v.PSObject.Properties.Name | Should -Contain 'riavvio'
            $v.PSObject.Properties.Name | Should -Contain 'tipo'
            $v.PSObject.Properties.Name | Should -Contain 'hkcu'
            $v.hkcu | Should -BeOfType [bool]
            $v.annullabile | Should -BeOfType [bool]
            # I reset di rete nel piano restano non annullabili (il reset non
            # si annulla; da Storico si riapplica solo la configurazione salvata).
            $atteso = ([bool](Get-CCExecutor -Tipo $v.tipo).Reversibile -and $v.tipo -ne 'rete-reset')
            $v.annullabile | Should -Be $atteso
        }
    }
    It 'i reset di rete nel piano tecnico sono non annullabili ma con esecutore reversibile' {
        $profilo = [pscustomobject]@{ etichette = @(); sintomi = @() }
        $piano = @(Get-CCPlan -Profilo $profilo -Modalita tecnico)
        foreach ($id in 'rete-reset-ip', 'rete-reset-winsock', 'rete-reset-winhttp') {
            $v = @($piano | Where-Object { $_.id -eq $id })[0]
            $v | Should -Not -BeNullOrEmpty
            $v.annullabile | Should -BeFalse
        }
        (Get-CCExecutor -Tipo 'rete-reset').Reversibile | Should -BeTrue
    }
}

Describe 'Domande e profilo' {
    It 'domande restituisce 8 domande con suggerimento' {
        $d = @(Get-CCQuestions)
        $d.Count | Should -Be 8
        foreach ($q in $d) { $q.PSObject.Properties.Name | Should -Contain 'suggerimento' }
        (@($d | Where-Object { $_.id -eq 'fastidi' })[0].opzioni).Count | Should -Be 6
    }
    It 'il profilo automatico non lancia e ha tutte le chiavi booleane' {
        $a = Get-CCAutoProfile
        foreach ($k in 'stampa', 'bluetooth', 'dominio', 'vpn', 'touch', 'condivisione', 'remoto') {
            $a.PSObject.Properties.Name | Should -Contain $k
            $a.$k | Should -BeOfType [bool]
        }
    }
}

Describe 'Azioni sicure non reversibili' {
    It 'una azione sicura con esecutore non reversibile fuori elenco viene rifiutata' {
        { Assert-CCAzione -Azione (New-TestCatAzione -Id 'nr-1' -Tipo 'test-cat-nr') } | Should -Throw
    }
}

Describe 'Moduli prestazioni e build minima' {
    It 'i moduli prestazioni, riparazione e ssd sono validi' {
        foreach ($m in 'prestazioni', 'riparazione', 'ssd') {
            $a = New-TestCatAzione -Id ('mod-' + $m)
            $a.modulo = $m
            { Assert-CCAzione -Azione $a } | Should -Not -Throw
        }
    }
    It 'build_minima nasconde l azione sotto quella build' {
        $a = [pscustomobject]@{
            id = 'bm-1'; modulo = 'prestazioni'; titolo = 'x'; spiegazione = 'x'; livello = 'sicura'; tipo = 'registro'
            parametri = [pscustomobject]@{ chiave = 'HKCU:\Software\VMClearCheckTest\Inesistente'; nome = 'Val'; valore = 0; tipo = 'DWord'; build_minima = 22000 }
            bloccata_da = @(); sintomi = @('lentezza'); riavvio = $false
        }
        try {
            InModuleScope VMClearCheck { $script:CCBuildFinta = 19045 }
            (Get-CCVerificaAzione -Azione $a).Applicabile | Should -BeFalse
            InModuleScope VMClearCheck { $script:CCBuildFinta = 22631 }
            (Get-CCVerificaAzione -Azione $a).Applicabile | Should -BeTrue
        }
        finally {
            InModuleScope VMClearCheck { $script:CCBuildFinta = $null }
        }
    }
    It 'le azioni prestazioni del catalogo sono valide' {
        $c = @(Get-CCCatalog)
        foreach ($id in 'prestazioni-effetti-visivi-animazione-finestre', 'prestazioni-effetti-visivi-barra-applicazioni',
            'prestazioni-effetti-visivi-anteprima-desktop', 'prestazioni-effetti-visivi-selezione-trasparente',
            'prestazioni-widget', 'prestazioni-copilot', 'prestazioni-bing-start') {
            $x = @($c | Where-Object { $_.id -eq $id })
            $x.Count | Should -Be 1
            $x[0].modulo | Should -Be 'prestazioni'
        }
        { Test-CCCatalogoAzioni -Azioni $c } | Should -Not -Throw
    }
}
