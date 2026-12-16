BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:VecchioData = $env:VMCC_DATA
    . (Join-Path $PSScriptRoot 'Supporto.ps1')
    $script:BaseFidata = New-TestBaseFidata
    $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-report-'

    function New-TestMisuraRep {
        param([hashtable]$Valori = @{})
        $m = [ordered]@{
            data = '2026-12-04T10:00:00'; avvio_s = $null; avvio_principale_s = $null; ram_usata_pct = $null
            ram_totale_gb = $null; processi = $null; avvio_attivi = $null; servizi_automatici_attivi = $null
            spazio_libero_gb = $null; spazio_libero_pct = $null; rete = $null
        }
        foreach ($k in $Valori.Keys) { $m[$k] = $Valori[$k] }
        [pscustomobject]$m
    }
    function New-TestVoce {
        param([string]$Id, [string]$Titolo, [string]$Tipo, [bool]$Reversibile, [string]$Esito = 'fatto', $Dettaglio = $null, $Errore = $null)
        [pscustomobject][ordered]@{
            id_azione = $Id; titolo = $Titolo; tipo = $Tipo; reversibile = $Reversibile
            azione = [pscustomobject]@{ id = $Id; tipo = $Tipo; modulo = 'impostazioni' }
            stato_prima = $null; esito = $Esito; errore = $Errore; ripristinata = $false; riavvio = $false; dettaglio = $Dettaglio
        }
    }
    function Save-TestSessioneRep {
        param([string]$Id)
        $voci = @(
            (New-TestVoce -Id 'popup-x' -Titolo 'Disattiva <b>suggerimenti</b> & "pubblicita"' -Tipo 'registro' -Reversibile $true),
            (New-TestVoce -Id 'pulizia-temp-utente' -Titolo 'Pulisci i file temporanei' -Tipo 'pulizia' -Reversibile $false -Dettaglio ([pscustomobject]@{ liberati_byte = [long]52428800; saltati = 1 })),
            (New-TestVoce -Id 'servizio-fax' -Titolo 'Ferma il servizio fax' -Tipo 'servizio' -Reversibile $true -Esito 'errore' -Errore 'accesso negato xyz')
        )
        $prima = New-TestMisuraRep -Valori @{ avvio_s = 60; ram_usata_pct = 80; avvio_attivi = 14; spazio_libero_pct = 20; processi = 200; spazio_libero_gb = 40 }
        $dopo = New-TestMisuraRep -Valori @{ avvio_s = 35; ram_usata_pct = 60; avvio_attivi = 8; spazio_libero_pct = 22; processi = 150; spazio_libero_gb = 44 }
        $s = [pscustomobject][ordered]@{
            id = $Id; creata = '2026-12-04T12:00:00.000'; descrizione = 'prova'; voci = $voci
            punto_ripristino = $false; punto_ripristino_motivo = 'protezione disattivata'
            misura_prima = $prima; misura_dopo = $dopo
        }
        Save-CCSession -Sessione $s
        $s
    }
}

AfterAll {
    Remove-TestBaseFidata $script:BaseFidata
    $env:VMCC_DATA = $script:VecchioData
}

Describe 'ConvertTo-CCHtml' {
    It 'escapa i caratteri speciali e accetta il nulla' {
        ConvertTo-CCHtml -Testo '<script>alert("x")</script> & co' | Should -Be '&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt; &amp; co'
        ConvertTo-CCHtml -Testo $null | Should -Be ''
    }
}

Describe 'New-CCReport' {
    BeforeAll {
        $script:IdRep = '20261204-120000-ab12'
        $null = Save-TestSessioneRep -Id $script:IdRep
    }

    It 'rifiuta un id non valido e una sessione inesistente' {
        { New-CCReport -Sessione '..\boh' } | Should -Throw '*non valido*'
        { New-CCReport -Sessione '20261204-999999-zz99' } | Should -Throw '*non trovata*'
    }
    It 'voce con messaggio e avviso nel dettaglio: fatto con avviso nel report' {
        $id = '20261204-130000-cd34'
        $voci = @(
            (New-TestVoce -Id 'rete-reset-ip' -Titolo 'Ripristina la configurazione TCP/IP' -Tipo 'rete-reset' -Reversibile $true -Dettaglio ([pscustomobject]@{
                messaggio = "Indirizzo manuale 192.168.1.50 ripristinato sulla scheda 'Ethernet'."
                avviso = "netsh ha restituito il codice 1: alcune chiavi non sono state azzerate, ma la configurazione manuale e' stata ripristinata e verificata."
            }))
        )
        $s = [pscustomobject][ordered]@{
            id = $id; creata = '2026-12-04T13:00:00.000'; descrizione = 'prova reset'; voci = $voci
            punto_ripristino = $true; punto_ripristino_motivo = ''
            misura_prima = (New-TestMisuraRep); misura_dopo = (New-TestMisuraRep)
        }
        Save-CCSession -Sessione $s
        $r = New-CCReport -Sessione $id
        $html = Get-Content -LiteralPath $r.html -Raw -Encoding UTF8
        $html | Should -BeLike '*Fatto con avviso*'
        $html | Should -BeLike '*192.168.1.50 ripristinato*'
        $html | Should -BeLike '*Attenzione*'
        $riep = Get-CCSessioneRiepilogo -Sessione (Get-CCSession -Id $id)
        $riep.voci[0].messaggio | Should -BeLike '*192.168.1.50*'
        $riep.voci[0].avviso | Should -BeLike '*codice 1*'
    }
    It 'rete con dettagli e verifica post-riavvio nel report e nello storico' {
        $id = '20261209-150000-ef78'
        $rete = [pscustomobject][ordered]@{
            critici = 1; avvisi = 1
            dettagli = @('Critico - Gateway predefinito: non risponde', 'Avviso - DNS: risposte lente')
        }
        $s = [pscustomobject][ordered]@{
            id = $id; creata = '2026-12-09T15:00:00.000'; descrizione = 'prova verifica'; voci = @()
            punto_ripristino = $true; punto_ripristino_motivo = ''
            misura_prima = (New-TestMisuraRep); misura_dopo = (New-TestMisuraRep -Valori @{ rete = $rete })
            verifica_ip = [pscustomobject][ordered]@{
                esito = 'ripristinato'
                messaggio = "L'indirizzo manuale non era presente dopo il riavvio: ripristinato dai valori salvati (scheda 'Ethernet': IP 192.168.1.50/24)."
                data = '2026-12-09T15:05:00'
            }
        }
        Save-CCSession -Sessione $s
        $r = New-CCReport -Sessione $id
        $html = Get-Content -LiteralPath $r.html -Raw -Encoding UTF8
        $html | Should -BeLike '*Problemi gravi: 1. Avvisi: 1.*'
        $html | Should -BeLike '*Critico - Gateway predefinito: non risponde*'
        $html | Should -BeLike '*Avviso - DNS: risposte lente*'
        $html | Should -BeLike '*Verifica indirizzo dopo il riavvio*'
        $html | Should -BeLike '*ripristinato dai valori salvati*'
        $storico = @(Get-CCStorico | Where-Object { $_.id -eq $id })[0]
        $storico.verifica_ip.esito | Should -Be 'ripristinato'
        $storico.verifica_ip_attesa | Should -BeFalse
    }
    It 'scrive HTML e JSON nella cartella report e restituisce i percorsi' {
        $r = New-CCReport -Sessione $script:IdRep -Cliente 'Mario Rossi' -Tecnico 'Mike'
        Test-Path -LiteralPath $r.html | Should -BeTrue
        Test-Path -LiteralPath $r.json | Should -BeTrue
        (Split-Path -Leaf (Split-Path -Parent $r.html)) | Should -Be 'report'
        (Split-Path -Leaf $r.html) | Should -Match '^.+_\d{8}-\d{6}.*\.html$'
        $j = Get-Content -LiteralPath $r.json -Raw -Encoding UTF8 | ConvertFrom-Json
        $j.sessione | Should -Be $script:IdRep
        $j.punteggio_prima | Should -Be 53
        $j.punteggio_dopo | Should -Be 83
        $j.liberati_byte | Should -Be 52428800
        $j.cliente | Should -Be 'Mario Rossi'
    }
    It 'l HTML contiene punteggio, confronto, azioni, spazio liberato e Come annullare' {
        $r = New-CCReport -Sessione $script:IdRep -Cliente 'Mario Rossi' -Tecnico 'Mike'
        $h = Get-Content -LiteralPath $r.html -Raw -Encoding UTF8
        $h | Should -Match '(?s)<!DOCTYPE html>.*</html>'
        $h | Should -Match '<b[^>]*>53</b>'
        $h | Should -Match '<b[^>]*>83</b>'
        $h | Should -Match 'Come annullare'
        $h | Should -Match '50 MB'
        $h | Should -Match 'Mario Rossi'
        $h | Should -Match 'data:image/png;base64,'
        $h | Should -Match 'class=.sem.'
        $h | Should -Match 'class=.row.'
        $h | Should -Match '20261204-120000-ab12'
    }
    It 'il testo viene escapato' {
        $r = New-CCReport -Sessione $script:IdRep
        $h = Get-Content -LiteralPath $r.html -Raw -Encoding UTF8
        $h | Should -Not -Match '<b>suggerimenti</b>'
        $h | Should -Match '&lt;b&gt;suggerimenti&lt;/b&gt;'
    }
    It 'le azioni non annullabili sono segnate come tali' {
        $r = New-CCReport -Sessione $script:IdRep
        $h = Get-Content -LiteralPath $r.html -Raw -Encoding UTF8
        $h | Should -Match 'non annullabile'
    }
    It 'con -Semplice niente dettagli tecnici' {
        $r = New-CCReport -Sessione $script:IdRep -Semplice
        $h = Get-Content -LiteralPath $r.html -Raw -Encoding UTF8
        $h | Should -Match 'Come annullare'
        $h | Should -Match '<b[^>]*>83</b>'
        $h | Should -Not -Match 'accesso negato xyz'
        $h | Should -Not -Match 'pulizia-temp-utente'
        $h | Should -Not -Match '20261204-120000-ab12'
        $h | Should -Not -Match 'clearcheck\.ps1'
        # Il motivo del punto di ripristino si dice anche nel semplice, in parole umane.
        $h | Should -Match 'Motivo: protezione disattivata'
        $j = Get-Content -LiteralPath $r.json -Raw -Encoding UTF8 | ConvertFrom-Json
        $j.semplice | Should -BeTrue
    }
    It 'la sezione Dischi c e solo nel report tecnico' {
        Mock -ModuleName VMClearCheck Get-CCSaluteDischi {
            [ordered]@{
                dischi  = @([pscustomobject]@{ numero = 0; modello = 'Disco <prova>'; tipo = 'SSD'; dimensione_gb = 465.8; sistema = $true; usura_pct = 7; temperatura_c = 38
                        risultati = @(New-CCResult -Categoria 'Dischi' -Titolo 'Salute' -Stato 'OK' -Messaggio 'ok') })
                windows = [ordered]@{ danneggiato = $null; messaggio = '' }
            }
        }
        $h = Get-Content -LiteralPath (New-CCReport -Sessione $script:IdRep).html -Raw -Encoding UTF8
        $h | Should -Match '<h2>Dischi</h2>'
        $h | Should -Match 'Disco &lt;prova&gt;'
        $h | Should -Match '7%'
        $h = Get-Content -LiteralPath (New-CCReport -Sessione $script:IdRep -Semplice).html -Raw -Encoding UTF8
        $h | Should -Not -Match '<h2>Dischi</h2>'
    }
    It 'la sezione Rete nomina le operazioni sospette dai dettagli della misura' {
        $id = '20261204-122000-ef56'
        $s = Save-TestSessioneRep -Id $id
        $s.misura_dopo = New-TestMisuraRep -Valori @{ rete = [pscustomobject][ordered]@{ critici = 1; avvisi = 0; dettagli = @('Critico - Operazioni pianificate: 2 operazioni con comandi sospetti', '  - \InetHealth: conhost.exe --headless <b>powershell</b>', '  - \exodusUpdate: C:\Users\Michele\AppData\Roaming\exodusUpdater\exodus.exe') } }
        Save-CCSession -Sessione $s
        $h = Get-Content -LiteralPath (New-CCReport -Sessione $id).html -Raw -Encoding UTF8
        $h | Should -Match 'Prova rapida della rete'
        $h | Should -Match 'InetHealth: conhost\.exe'
        $h | Should -Match 'exodusUpdate: C:\\Users\\Michele'
        $h | Should -Match '&lt;b&gt;powershell&lt;/b&gt;'
        $h | Should -Not -Match '<b>powershell</b>'
    }
    It 'senza la misura dopo il report si fa lo stesso' {
        $id = '20261204-121000-cd34'
        $s = Save-TestSessioneRep -Id $id
        $s.PSObject.Properties.Remove('misura_dopo')
        Save-CCSession -Sessione $s
        $r = New-CCReport -Sessione $id
        $h = Get-Content -LiteralPath $r.html -Raw -Encoding UTF8
        $h | Should -Match 'Come annullare'
        $h | Should -Match '<b[^>]*>53</b>'
        # Nessuna misura programmata: il report non promette quella dopo il riavvio.
        $h | Should -Match 'disponibile per questa sessione'
        $h | Should -Not -Match 'prossimo accesso'
    }
    It 'con la misura dopo il riavvio in attesa il report lo dice' {
        $id = '20261204-121500-cd35'
        $s = Save-TestSessioneRep -Id $id
        $s.PSObject.Properties.Remove('misura_dopo')
        $s | Add-Member -NotePropertyName misura_dopo_attesa -NotePropertyValue $true
        Save-CCSession -Sessione $s
        $r = New-CCReport -Sessione $id
        $h = Get-Content -LiteralPath $r.html -Raw -Encoding UTF8
        $h | Should -Match 'prossimo accesso'
        (Get-Content -LiteralPath $r.json -Raw -Encoding UTF8 | ConvertFrom-Json).misura_dopo_attesa | Should -BeTrue
    }
}

Describe 'Storico' {
    It 'Get-CCStorico riassume le sessioni e segna le azioni non annullabili' {
        $null = Save-TestSessioneRep -Id '20261204-122000-ef56'
        $avvisi = New-Object System.Collections.ArrayList
        $st = Get-CCStorico -Avvisi $avvisi
        $x = @($st | Where-Object { $_.id -eq '20261204-122000-ef56' })[0]
        $x | Should -Not -BeNullOrEmpty
        $x.liberati_byte | Should -Be 52428800
        $x.azioni | Should -Be 3
        $x.fatte | Should -Be 2
        $x.errori | Should -Be 1
        $x.punto_ripristino | Should -BeFalse
        $pul = @($x.voci | Where-Object { $_.id_azione -eq 'pulizia-temp-utente' })[0]
        $pul.annullabile | Should -BeFalse
        $pul.etichetta | Should -Be 'non annullabile'
        $reg = @($x.voci | Where-Object { $_.id_azione -eq 'popup-x' })[0]
        $reg.annullabile | Should -BeTrue
    }
    It 'voce saltata ha etichetta saltata' {
        $v = New-TestVoce -Id 'x-saltata' -Titolo 'Saltata' -Tipo 'registro' -Reversibile $true -Esito 'saltato' -Errore 'Fermato da te'
        Get-CCVoceEtichetta $v | Should -Be 'saltata'
        $e = New-TestVoce -Id 'x-errore' -Titolo 'Errore' -Tipo 'registro' -Reversibile $true -Esito 'errore' -Errore 'no'
        Get-CCVoceEtichetta $e | Should -Be 'non applicata'
    }
    It 'Get-CCStorico porta le misure prima e dopo e segna la misura fatta dopo il riavvio' {
        $s = Save-TestSessioneRep -Id '20261204-123000-gh78'
        $x = @(Get-CCStorico | Where-Object { $_.id -eq '20261204-123000-gh78' })[0]
        $x.misura_dopo | Should -BeTrue
        $x.misura_dopo_riavvio | Should -BeFalse
        $x.misura_prima_valori.ram_usata_pct | Should -Be 80
        $x.misura_dopo_valori.ram_usata_pct | Should -Be 60
        $s | Add-Member -NotePropertyName misura_dopo_programmata -NotePropertyValue $true -Force
        Save-CCSession -Sessione $s
        $y = @(Get-CCStorico | Where-Object { $_.id -eq '20261204-123000-gh78' })[0]
        $y.misura_dopo_riavvio | Should -BeTrue
        $s.PSObject.Properties.Remove('misura_dopo')
        Save-CCSession -Sessione $s
        $z = @(Get-CCStorico | Where-Object { $_.id -eq '20261204-123000-gh78' })[0]
        $z.misura_dopo | Should -BeFalse
        $z.misura_dopo_riavvio | Should -BeFalse
        $z.misura_dopo_valori | Should -BeNullOrEmpty
    }
}

Describe 'Misura dopo il riavvio dopo applica' {
    It 'serve se cambia un servizio, l avvio o c e un riavvio' {
        $v = { param($modulo, $tipo, $riavvio, $esito) [pscustomobject]@{ esito = $esito; riavvio = $riavvio; tipo = $tipo; azione = [pscustomobject]@{ modulo = $modulo } } }
        $mk = { param($voci) [pscustomobject]@{ voci = @($voci) } }
        Test-CCRichiedeMisuraDopo -Sessione (& $mk @((& $v 'impostazioni' 'registro' $false 'fatto'))) | Should -BeFalse
        Test-CCRichiedeMisuraDopo -Sessione (& $mk @((& $v 'impostazioni' 'registro' $true 'fatto'))) | Should -BeTrue
        Test-CCRichiedeMisuraDopo -Sessione (& $mk @((& $v 'servizi' 'servizio' $false 'fatto'))) | Should -BeTrue
        Test-CCRichiedeMisuraDopo -Sessione (& $mk @((& $v 'avvio' 'avvio-run' $false 'fatto'))) | Should -BeTrue
        Test-CCRichiedeMisuraDopo -Sessione (& $mk @((& $v 'servizi' 'servizio' $false 'errore'))) | Should -BeFalse
    }
    It 'Get-CCMisuraRecente trova la misura salvata nelle ultime 2 ore' {
        $dir = Get-CCDataDir -Sub 'misure'
        Get-ChildItem -LiteralPath $dir -File | Remove-Item -Force
        Get-CCMisuraRecente | Should -BeNullOrEmpty
        $ora = Get-Date
        Write-CCJsonFile -Path (Join-Path $dir 'vecchia.json') -Oggetto ([pscustomobject]@{ data = $ora.AddHours(-3).ToString('yyyy-MM-ddTHH:mm:ss'); processi = 1 })
        Get-CCMisuraRecente | Should -BeNullOrEmpty
        Write-CCJsonFile -Path (Join-Path $dir 'recente.json') -Oggetto ([pscustomobject]@{ data = $ora.AddMinutes(-30).ToString('yyyy-MM-ddTHH:mm:ss'); processi = 2 })
        (Get-CCMisuraRecente).processi | Should -Be 2
    }
}

Describe 'Invoke-CCReportDiagnosi' {
    It 'il report di diagnosi contiene la diagnosi rete e i consigli' {
        Mock -ModuleName VMClearCheck Get-CCMeasure { [pscustomobject]@{ data = '2026-12-04T10:00:00'; avvio_s = $null; avvio_principale_s = $null; ram_usata_pct = 50; ram_totale_gb = 8; processi = 100; avvio_attivi = 5; servizi_automatici_attivi = 40; spazio_libero_gb = 100; spazio_libero_pct = 50; rete = $null } }
        Mock -ModuleName VMClearCheck Invoke-CCNetDiagnosi { [pscustomobject]@{ risultati = @(New-CCResult -Categoria 'Rete' -Titolo 'Proxy di prova' -Stato 'WARN' -Messaggio 'Un proxy e acceso.'); dati = [pscustomobject]@{}; suggerimenti = @() } }
        Mock -ModuleName VMClearCheck Get-CCOldPcAdvice { @(New-CCResult -Categoria 'PC vecchio' -Titolo 'Disco lento di prova' -Stato 'WARN' -Messaggio 'Passare a un SSD.') }
        Mock -ModuleName VMClearCheck Register-CCAfterReboot { throw 'non deve registrare nulla' }
        $r = Invoke-CCReportDiagnosi -Secondi 1 -Cliente 'Mario Rossi'
        Test-CCSessionId -Id $r.sessione | Should -BeTrue
        $h = [System.IO.File]::ReadAllText($r.html)
        $h | Should -Match 'Proxy di prova'
        $h | Should -Match 'Disco lento di prova'
        $s = Get-CCSession -Id $r.sessione
        @($s.voci).Count | Should -Be 0
        $s.descrizione | Should -Be 'diagnosi senza modifiche'
        @($s.diagnosi).Count | Should -Be 2
        $st = @(Get-CCStorico | Where-Object { $_.id -eq $r.sessione })
        $st.Count | Should -Be 1
        $st[0].azioni | Should -Be 0
        Should -Not -Invoke -ModuleName VMClearCheck -CommandName Register-CCAfterReboot
    }
}
