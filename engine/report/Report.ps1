# Modulo Report: report HTML e JSON di una sessione, storico delle sessioni.
# Stesso aspetto dei report di VM Network Check (colori, semaforo, righe).

function ConvertTo-CCHtml {
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()]$Testo)
    if ($null -eq $Testo) { return '' }
    [System.Net.WebUtility]::HtmlEncode([string]$Testo)
}

function Get-CCProprieta {
    param($Oggetto, [string]$Nome)
    if ($null -eq $Oggetto) { return $null }
    $p = $Oggetto.PSObject.Properties[$Nome]
    if ($null -eq $p) { return $null }
    $p.Value
}

function Format-CCByte {
    [CmdletBinding()]
    param([double]$Byte)
    $ci = [System.Globalization.CultureInfo]::InvariantCulture
    if ($Byte -ge 1GB) { return (([math]::Round($Byte / 1GB, 1)).ToString($ci) -replace '\.', ',') + ' GB' }
    if ($Byte -ge 1MB) { return (([math]::Round($Byte / 1MB, 1)).ToString($ci) -replace '\.', ',') + ' MB' }
    if ($Byte -ge 1KB) { return (([math]::Round($Byte / 1KB, 1)).ToString($ci) -replace '\.', ',') + ' KB' }
    ([math]::Round($Byte, 0)).ToString($ci) + ' byte'
}

function Format-CCNumero {
    param($Valore)
    if ($null -eq $Valore) { return '-' }
    (([double]$Valore).ToString([System.Globalization.CultureInfo]::InvariantCulture)) -replace '\.', ','
}

function Get-CCEtichettaMisura {
    param([string]$Voce)
    switch ($Voce) {
        'avvio_s' { 'Tempo di avvio del PC (secondi)' }
        'avvio_principale_s' { 'Avvio fino al desktop (secondi)' }
        'ram_usata_pct' { 'Memoria (RAM) usata (%)' }
        'processi' { 'Programmi in funzione' }
        'avvio_attivi' { 'Programmi che partono con il PC' }
        'servizi_automatici_attivi' { 'Servizi di Windows attivi all avvio' }
        'spazio_libero_gb' { 'Spazio libero sul disco (GB)' }
        'spazio_libero_pct' { 'Spazio libero sul disco (%)' }
        'rete_critici' { 'Problemi gravi di rete' }
        'rete_avvisi' { 'Avvisi di rete' }
        default { $Voce }
    }
}

function Get-CCIconaBase64 {
    $file = Join-Path (Split-Path -Parent $script:CCRoot) 'assets\icona.png'
    if (-not (Test-Path -LiteralPath $file)) { return '' }
    try { [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($file)) } catch { '' }
}

function Get-CCVoceEtichetta {
    param($Voce)
    $esito = [string](Get-CCProprieta $Voce 'esito')
    if ($esito -eq 'saltato') { return 'saltata' }
    if ($esito -ne 'fatto' -and $esito -ne 'in-corso') { return 'non applicata' }
    if (-not [bool](Get-CCProprieta $Voce 'reversibile')) { return 'non annullabile' }
    if ([bool](Get-CCProprieta $Voce 'ripristinata')) { return 'annullata' }
    'annullabile'
}

function Get-CCVoceByte {
    param($Voce)
    $d = Get-CCProprieta $Voce 'dettaglio'
    if ($null -eq $d) { return [long]0 }
    $b = Get-CCProprieta (@($d)[0]) 'liberati_byte'
    if ($null -eq $b) { return [long]0 }
    [long]$b
}

# Testo lasciato dall'esecutore nel dettaglio (es. indirizzo manuale
# ripristinato dopo un reset, o l'avviso sul codice di netsh).
function Get-CCVoceDettaglioTesto {
    param($Voce, [string]$Nome)
    $d = Get-CCProprieta $Voce 'dettaglio'
    if ($null -eq $d) { return $null }
    $v = Get-CCProprieta (@($d)[0]) $Nome
    if ($null -eq $v -or '' -eq [string]$v) { return $null }
    [string]$v
}

function Get-CCSessioneRiepilogo {
    param([Parameter(Mandatory)]$Sessione)
    $voci = @($Sessione.voci | Where-Object { $null -ne $_ })
    $fatte = 0; $errori = 0; $nonAnn = 0; $byte = [long]0
    $elenco = @()
    foreach ($v in $voci) {
        $esito = [string]$v.esito
        if ($esito -eq 'fatto') {
            $fatte++
            $byte += (Get-CCVoceByte $v)
            if (-not [bool]$v.reversibile) { $nonAnn++ }
        }
        elseif ($esito -eq 'errore') { $errori++ }
        $elenco += [pscustomobject][ordered]@{
            id_azione    = [string]$v.id_azione
            titolo       = [string]$v.titolo
            tipo         = [string]$v.tipo
            esito        = $esito
            annullabile  = [bool]$v.reversibile
            ripristinata = [bool](Get-CCProprieta $v 'ripristinata')
            etichetta    = (Get-CCVoceEtichetta $v)
            errore       = (Get-CCProprieta $v 'errore')
            messaggio    = (Get-CCVoceDettaglioTesto $v 'messaggio')
            avviso       = (Get-CCVoceDettaglioTesto $v 'avviso')
            liberati_byte = (Get-CCVoceByte $v)
        }
    }
    [pscustomobject][ordered]@{
        azioni = $voci.Count; fatte = $fatte; errori = $errori; non_annullabili = $nonAnn
        liberati_byte = $byte; voci = @($elenco)
    }
}

function Get-CCStorico {
    [CmdletBinding()]
    param([System.Collections.IList]$Avvisi = $null)
    foreach ($s in @(Get-CCSessions -Avvisi $Avvisi)) {
        $r = Get-CCSessioneRiepilogo -Sessione $s
        $pr = Get-CCProprieta $s 'punto_ripristino'
        $mPrima = Get-CCProprieta $s 'misura_prima'
        $mDopo = Get-CCProprieta $s 'misura_dopo'
        [pscustomobject][ordered]@{
            id                      = [string]$s.id
            creata                  = [string]$s.creata
            descrizione             = [string](Get-CCProprieta $s 'descrizione')
            azioni                  = $r.azioni
            fatte                   = $r.fatte
            errori                  = $r.errori
            non_annullabili         = $r.non_annullabili
            liberati_byte           = $r.liberati_byte
            punto_ripristino        = [bool]$pr
            punto_ripristino_motivo = [string](Get-CCProprieta $s 'punto_ripristino_motivo')
            misura_dopo             = ($null -ne $mDopo)
            misura_dopo_attesa      = [bool](Get-CCProprieta $s 'misura_dopo_attesa')
            # La misura dopo fatta dall'attivita' all'accesso (dopo il riavvio), non quella subito dopo applica.
            misura_dopo_riavvio     = ($null -ne $mDopo -and [bool](Get-CCProprieta $s 'misura_dopo_programmata'))
            # I numeri per il confronto prima/dopo dell'app (stessi campi di Get-CCMeasure).
            misura_prima_valori     = $mPrima
            misura_dopo_valori      = $mDopo
            # Verifica dell'indirizzo manuale dopo il riavvio (reset di rete).
            verifica_ip             = (Get-CCProprieta $s 'verifica_ip')
            verifica_ip_attesa      = (Test-CCVerificaIpInAttesa -Sessione $s)
            voci                    = @($r.voci)
        }
    }
}

function New-CCReportRiga {
    param([string]$Stato, [string]$Titolo, [string]$Messaggio, [string]$Dettagli = '', [string]$Azione = '')
    $col, $lab = switch ($Stato) {
        'OK' { '#2ecc71', 'OK' }
        'WARN' { '#f1c40f', 'Attenzione' }
        'CRIT' { '#e74c3c', 'Critico' }
        'INFO' { '#38d6ff', 'Info' }
        default { '#8fa3c7', 'N/D' }
    }
    $h = "<div class='row'><div><span class='badge' style='background:$col'>$lab</span></div><div><div class='t'>$(ConvertTo-CCHtml $Titolo)</div><div class='m'>$(ConvertTo-CCHtml $Messaggio)</div>"
    if ($Dettagli) { $h += "<div class='d'>$(ConvertTo-CCHtml $Dettagli)</div>" }
    if ($Azione) { $h += "<div class='a'>&#9654; $(ConvertTo-CCHtml $Azione)</div>" }
    $h + "</div></div>`n"
}

function Get-CCReportStyle {
@'
body{font-family:Segoe UI,Ubuntu,Helvetica,Arial,sans-serif;margin:0;background:#f4f6fa;color:#1b2740}
.hdr{background:#0a1428;color:#e6f1ff;padding:18px 28px;overflow:hidden}.hdr h1{margin:0;font-size:20px;color:#38d6ff}.hdr small{color:#8fa3c7}.hdr img{height:46px;width:46px;float:left;margin-right:14px;border-radius:8px}
.wrap{max-width:1100px;margin:20px auto;padding:0 16px}
.sem{display:flex;flex-wrap:wrap;gap:14px;align-items:center;background:#fff;border-radius:10px;padding:16px 20px;box-shadow:0 1px 4px rgba(0,0,0,.08);margin-bottom:18px}
.dot{width:46px;height:46px;border-radius:50%}
.kpi{display:flex;gap:10px;margin-left:auto}.kpi div{background:#f4f6fa;border-radius:8px;padding:8px 14px;text-align:center;font-size:12px;color:#5a6a8a}.kpi b{display:block;font-size:20px;color:#1b2740}
h2{font-size:15px;margin:22px 0 8px;color:#0a1428;border-bottom:2px solid #dfe6f2;padding-bottom:4px}
.row{background:#fff;border-radius:8px;padding:10px 14px;margin-bottom:6px;display:grid;grid-template-columns:110px 1fr;gap:10px;box-shadow:0 1px 3px rgba(0,0,0,.06)}
.badge{display:inline-block;padding:3px 10px;border-radius:12px;font-size:11px;font-weight:600;color:#0a1428}
.t{font-weight:600}.m{color:#3b4a66;font-size:13px}.d{color:#6b7a95;font-size:12px;margin-top:4px;white-space:pre-wrap;font-family:Consolas,Menlo,monospace}.a{color:#b03a2e;font-size:12px;margin-top:4px}
table{width:100%;border-collapse:collapse;background:#fff;border-radius:8px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.06);font-size:13px}
th{background:#0a1428;color:#e6f1ff;text-align:left;padding:8px 10px;font-weight:600}td{padding:7px 10px;border-top:1px solid #edf1f7;vertical-align:top}
td.mono{font-family:Consolas,Menlo,monospace;font-size:12px}tr.new td{background:#eafaf1}tr.chg td{background:#fef9e7}.tblwrap{overflow-x:auto}
.foot{color:#8fa3c7;font-size:11px;text-align:center;margin:26px 0}@media print{.row{break-inside:avoid}body{background:#fff}}
'@
}

function New-CCReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Sessione,
        [string]$Cliente = '',
        [string]$Tecnico = '',
        [switch]$Semplice,
        [object[]]$Diagnosi = $null
    )
    Assert-CCSessionId -Id $Sessione
    $s = Get-CCSession -Id $Sessione
    if ($null -eq $s) { throw "Sessione non trovata: $Sessione" }

    $prima = Get-CCProprieta $s 'misura_prima'
    $dopo = Get-CCProprieta $s 'misura_dopo'
    $pPrima = $null; $pDopo = $null
    if ($null -ne $prima) { $pPrima = (Get-CCScore -Misura $prima).punteggio }
    if ($null -ne $dopo) { $pDopo = (Get-CCScore -Misura $dopo).punteggio }
    $confronto = @()
    if ($null -ne $prima -and $null -ne $dopo) { $confronto = @(Compare-CCMeasure -Prima $prima -Dopo $dopo) }

    if ($PSBoundParameters.ContainsKey('Diagnosi')) { $diag = @($Diagnosi) }
    else {
        $diag = @(Get-CCProprieta $s 'diagnosi')
        if ($diag.Count -eq 0 -or $null -eq $diag[0]) {
            try { $diag = @(Get-CCOldPcAdvice) } catch { $diag = @() }
        }
    }
    $diag = @($diag | Where-Object { $null -ne $_ })
    $nCrit = @($diag | Where-Object { $_.stato -eq 'CRIT' }).Count
    $nWarn = @($diag | Where-Object { $_.stato -eq 'WARN' }).Count

    $riep = Get-CCSessioneRiepilogo -Sessione $s
    $punt = $pDopo
    if ($null -eq $punt) { $punt = $pPrima }
    $sem = 'VERDE'
    if ($nCrit -gt 0 -or ($null -ne $punt -and $punt -lt 50)) { $sem = 'ROSSO' }
    elseif ($nWarn -gt 0 -or ($null -ne $punt -and $punt -lt 80)) { $sem = 'GIALLO' }
    $semcol = switch ($sem) { 'VERDE' { '#2ecc71' } 'GIALLO' { '#f1c40f' } default { '#e74c3c' } }
    $semTxt = switch ($sem) {
        'VERDE' { "Il PC e' in buona forma." }
        'GIALLO' { 'Ci sono ancora cose da migliorare.' }
        default { 'Il PC ha problemi importanti da risolvere.' }
    }

    $computer = $env:COMPUTERNAME
    if (-not $computer) { try { $computer = [System.Environment]::MachineName } catch { $computer = 'PC' } }
    $quando = Get-Date
    $versione = Get-CCVersion
    $os = ''
    if (-not $Semplice) { try { $os = [string](Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).Caption } catch { $os = '' } }

    $sub = (ConvertTo-CCHtml $computer)
    if ($os) { $sub += ' - ' + (ConvertTo-CCHtml $os) }
    $sub += ' - ' + $quando.ToString('yyyy-MM-dd HH:mm:ss')
    if ($Cliente) { $sub += ' - Cliente: ' + (ConvertTo-CCHtml $Cliente) }
    if ($Tecnico) { $sub += ' - Tecnico: ' + (ConvertTo-CCHtml $Tecnico) }
    if (-not $Semplice) { $sub += ' - sessione ' + (ConvertTo-CCHtml $s.id) }

    $icona = Get-CCIconaBase64
    $imgTag = ''
    if ($icona) { $imgTag = '<img alt="" src="data:image/png;base64,' + $icona + '">' }
    $txtPrima = '-'; if ($null -ne $pPrima) { $txtPrima = [string]$pPrima }
    $txtDopo = '-'; if ($null -ne $pDopo) { $txtDopo = [string]$pDopo }

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<!DOCTYPE html><html lang="it"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>VM ClearCheck - ' + (ConvertTo-CCHtml $computer) + '</title><style>' + "`n")
    [void]$sb.Append((Get-CCReportStyle))
    [void]$sb.Append("`n</style></head><body>`n")
    [void]$sb.Append('<div class="hdr">' + $imgTag + '<h1>VM ClearCheck</h1><small>' + $sub + '</small></div>' + "`n")
    [void]$sb.Append('<div class="wrap"><div class="sem"><div class="dot" style="background:' + $semcol + '"></div><div><div style="font-size:18px;font-weight:700">Stato generale: ' + $sem + '</div><div class="m">' + (ConvertTo-CCHtml $semTxt) + '</div></div>' + "`n")
    [void]$sb.Append('<div class="kpi"><div><b>' + $txtPrima + '</b>punteggio prima</div><div><b>' + $txtDopo + '</b>punteggio dopo</div>')
    [void]$sb.Append('<div><b style="color:#27ae60">' + $riep.fatte + '</b>azioni fatte</div><div><b style="color:#e74c3c">' + $riep.errori + '</b>errori</div></div></div>' + "`n")

    # Misure prima e dopo
    [void]$sb.Append('<h2>Misure prima e dopo</h2>' + "`n")
    if ($confronto.Count -gt 0) {
        [void]$sb.Append("<div class='tblwrap'><table><tr><th>Misura</th><th>Prima</th><th>Dopo</th><th>Differenza</th></tr>")
        foreach ($c in $confronto) {
            $cls = ''
            if ($c.migliorato) { $cls = " class='new'" } elseif ($c.differenza -ne 0) { $cls = " class='chg'" }
            [void]$sb.Append("<tr$cls><td>$(ConvertTo-CCHtml (Get-CCEtichettaMisura $c.voce))</td><td>$(Format-CCNumero $c.prima)</td><td>$(Format-CCNumero $c.dopo)</td><td>$(Format-CCNumero $c.differenza)</td></tr>")
        }
        [void]$sb.Append('</table></div>' + "`n")
    }
    elseif ($null -ne $prima) {
        # Il testo dice quello che e' stato davvero programmato.
        if ([bool](Get-CCProprieta $s 'misura_dopo_attesa')) {
            $msgDopo = "La misura dopo non e' ancora disponibile: viene presa da sola al prossimo accesso, dopo il riavvio del PC."
        }
        else { $msgDopo = "La misura dopo non e' disponibile per questa sessione." }
        [void]$sb.Append((New-CCReportRiga -Stato 'INFO' -Titolo 'Misura dopo' -Messaggio $msgDopo))
    }
    else {
        [void]$sb.Append((New-CCReportRiga -Stato 'NA' -Titolo 'Misure' -Messaggio 'Nessuna misura salvata per questa sessione.'))
    }

    # Azioni fatte
    [void]$sb.Append('<h2>Cosa e'' stato fatto</h2>' + "`n")
    if ($riep.voci.Count -eq 0) {
        [void]$sb.Append((New-CCReportRiga -Stato 'NA' -Titolo 'Azioni' -Messaggio 'Nessuna azione in questa sessione.'))
    }
    foreach ($v in $riep.voci) {
        $stato = 'WARN'; $msg = ''
        if ($v.esito -eq 'fatto') { $stato = 'OK'; $msg = 'Fatto.' }
        elseif ($v.esito -eq 'errore') { $stato = 'CRIT'; $msg = "Non e' stato possibile completare questa operazione." }
        else { $msg = 'Non applicata.' }
        if ($v.esito -eq 'fatto') {
            if ($v.avviso) { $stato = 'WARN'; $msg = 'Fatto con avviso. ' + [string]$v.avviso }
            if ($v.messaggio) { $msg += ' ' + [string]$v.messaggio }
            if ($v.etichetta -eq 'non annullabile') { $msg += " Operazione non annullabile (non si puo' tornare indietro)." }
            elseif ($v.etichetta -eq 'annullata') { $msg += ' Poi annullata.' }
            else { $msg += " Si puo' annullare." }
            if ($v.liberati_byte -gt 0) { $msg += ' Spazio liberato: ' + (Format-CCByte $v.liberati_byte) + '.' }
        }
        $det = ''
        if (-not $Semplice) {
            $det = 'azione: ' + $v.id_azione + ' (' + $v.tipo + ')'
            if ($v.errore) { $det += "`nerrore: " + [string]$v.errore }
        }
        [void]$sb.Append((New-CCReportRiga -Stato $stato -Titolo $v.titolo -Messaggio $msg -Dettagli $det))
    }
    if ($riep.liberati_byte -gt 0) {
        [void]$sb.Append((New-CCReportRiga -Stato 'INFO' -Titolo 'Spazio liberato in totale' -Messaggio (Format-CCByte $riep.liberati_byte)))
    }
    $pr = [bool](Get-CCProprieta $s 'punto_ripristino')
    if ($pr) { [void]$sb.Append((New-CCReportRiga -Stato 'OK' -Titolo 'Punto di ripristino di Windows' -Messaggio 'Creato prima delle modifiche.')) }
    else {
        $mot = ''
        if (-not $Semplice) { $mot = [string](Get-CCProprieta $s 'punto_ripristino_motivo') }
        [void]$sb.Append((New-CCReportRiga -Stato 'INFO' -Titolo 'Punto di ripristino di Windows' -Messaggio "Non creato: le modifiche si annullano comunque con il ripristino di VM ClearCheck." -Dettagli $mot))
    }

    # Diagnosi
    if ($diag.Count -gt 0) {
        $cats = @($diag | ForEach-Object { [string]$_.categoria } | Select-Object -Unique)
        foreach ($cat in $cats) {
            [void]$sb.Append('<h2>' + (ConvertTo-CCHtml $cat) + '</h2>' + "`n")
            foreach ($st in 'CRIT', 'WARN', 'OK', 'INFO', 'NA') {
                foreach ($d in @($diag | Where-Object { [string]$_.categoria -eq $cat -and [string]$_.stato -eq $st })) {
                    $dd = ''
                    if (-not $Semplice) { $dd = [string]$d.dettagli }
                    [void]$sb.Append((New-CCReportRiga -Stato $st -Titolo ([string]$d.titolo) -Messaggio ([string]$d.messaggio) -Dettagli $dd -Azione ([string]$d.azione)))
                }
            }
        }
    }
    $reteDopo = Get-CCProprieta $dopo 'rete'
    if ($null -eq $reteDopo) { $reteDopo = Get-CCProprieta $prima 'rete' }
    if ($null -ne $reteDopo) {
        $cr = [int](Get-CCNumero -Oggetto $reteDopo -Nome 'critici')
        $av = [int](Get-CCNumero -Oggetto $reteDopo -Nome 'avvisi')
        $stRete = 'OK'; if ($cr -gt 0) { $stRete = 'CRIT' } elseif ($av -gt 0) { $stRete = 'WARN' }
        # Quale controllo e' fallito, non solo il conteggio.
        $detRete = ''
        $dettagliRete = Get-CCProprieta $reteDopo 'dettagli'
        if ($null -ne $dettagliRete) { $detRete = (@($dettagliRete) | ForEach-Object { [string]$_ }) -join "`n" }
        [void]$sb.Append('<h2>Rete</h2>' + "`n")
        [void]$sb.Append((New-CCReportRiga -Stato $stRete -Titolo 'Prova rapida della rete' -Messaggio "Problemi gravi: $cr. Avvisi: $av." -Dettagli $detRete))
    }
    $verificaIp = Get-CCProprieta $s 'verifica_ip'
    if ($null -ne $verificaIp) {
        $stVerifica = switch ([string](Get-CCProprieta $verificaIp 'esito')) {
            'errore' { 'CRIT' }
            'segnalato' { 'WARN' }
            default { 'OK' }
        }
        [void]$sb.Append((New-CCReportRiga -Stato $stVerifica -Titolo 'Verifica indirizzo dopo il riavvio' -Messaggio ([string](Get-CCProprieta $verificaIp 'messaggio'))))
    }

    # Dischi (solo nel report tecnico): una lettura fallita non ferma il report.
    if (-not $Semplice) {
        $dischi = @()
        try { $dischi = @((Get-CCSaluteDischi -SoloDischi).dischi | Where-Object { $null -ne $_ }) } catch { $dischi = @() }
        if ($dischi.Count -gt 0) {
            [void]$sb.Append('<h2>Dischi</h2>' + "`n")
            [void]$sb.Append("<div class='tblwrap'><table><tr><th>Disco</th><th>Tipo</th><th>Stato</th><th>Usura</th><th>Temperatura</th></tr>")
            foreach ($d in $dischi) {
                $stati = @(@($d.risultati) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_.stato })
                $stato = 'N/D'
                if ($stati -contains 'CRIT') { $stato = 'Critico' }
                elseif ($stati -contains 'WARN') { $stato = 'Attenzione' }
                elseif ($stati -contains 'OK') { $stato = 'OK' }
                elseif ($stati -contains 'INFO') { $stato = 'Non comunicato' }
                $usura = '-'; if ($null -ne $d.usura_pct) { $usura = [string]$d.usura_pct + '%' }
                $temp = '-'; if ($null -ne $d.temperatura_c) { $temp = [string]$d.temperatura_c + ' &#176;C' }
                $nome = [string]$d.modello
                if ($null -ne $d.dimensione_gb) { $nome += ' (' + [string]$d.dimensione_gb + ' GB)' }
                if ($d.sistema) { $nome += ' - sistema' }
                [void]$sb.Append("<tr><td>$(ConvertTo-CCHtml $nome)</td><td>$(ConvertTo-CCHtml ([string]$d.tipo))</td><td>$(ConvertTo-CCHtml $stato)</td><td>$(ConvertTo-CCHtml $usura)</td><td>$temp</td></tr>")
            }
            [void]$sb.Append('</table></div>' + "`n")
        }
    }

    # Come annullare
    [void]$sb.Append('<h2>Come annullare</h2>' + "`n")
    if ($Semplice) {
        [void]$sb.Append((New-CCReportRiga -Stato 'INFO' -Titolo 'Come annullare le modifiche' -Messaggio "Se qualcosa non va, chiami il suo tecnico: puo' tornare indietro con un solo comando. Le operazioni segnate come non annullabili (file eliminati, app rimosse) non si possono recuperare."))
    }
    else {
        $cmd = 'powershell -NoProfile -ExecutionPolicy Bypass -File clearcheck.ps1 -Comando ripristina -Sessione ' + $s.id
        [void]$sb.Append((New-CCReportRiga -Stato 'INFO' -Titolo 'Annullare tutta la sessione' -Messaggio "Da un prompt di PowerShell come amministratore, dalla cartella del motore." -Dettagli $cmd))
        [void]$sb.Append((New-CCReportRiga -Stato 'INFO' -Titolo 'Annullare una sola azione' -Messaggio 'Aggiungere -Voce con l''id dell''azione (riportato sopra).' -Dettagli ($cmd + ' -Voce <id azione>')))
        [void]$sb.Append((New-CCReportRiga -Stato 'WARN' -Titolo 'Operazioni non annullabili' -Messaggio "Pulizia dei file e app rimosse non si possono annullare: erano state mostrate e confermate prima. Per gli azzeramenti di rete l'annullamento ripristina la configurazione salvata (indirizzi manuali e proxy), non il reset in se'." -Dettagli ("Operazioni non annullabili in questa sessione: " + $riep.non_annullabili)))
    }
    [void]$sb.Append("<div class='foot'>VM ClearCheck v$(ConvertTo-CCHtml $versione) - vm technology - report del $($quando.ToString('yyyy-MM-dd HH:mm')); nessun dato esce dal PC.</div></div></body></html>")

    $dir = Get-CCDataDir -Sub 'report'
    $nomePc = ([string]$computer) -replace '[^A-Za-z0-9._-]', '_'
    $base = $nomePc + '_' + $quando.ToString('yyyyMMdd-HHmmss')
    $n = 1
    $nome = $base
    while ((Test-Path -LiteralPath (Join-Path $dir ($nome + '.html'))) -or (Test-Path -LiteralPath (Join-Path $dir ($nome + '.json')))) {
        $n++
        $nome = $base + '-' + $n
    }
    $fileHtml = Join-Path $dir ($nome + '.html')
    $fileJson = Join-Path $dir ($nome + '.json')
    [System.IO.File]::WriteAllText($fileHtml, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

    $dati = [ordered]@{
        strumento               = 'VM ClearCheck'
        versione                = $versione
        sessione                = [string]$s.id
        computer                = [string]$computer
        data                    = $quando.ToString('yyyy-MM-ddTHH:mm:ss')
        cliente                 = $Cliente
        tecnico                 = $Tecnico
        semplice                = [bool]$Semplice
        semaforo                = $sem
        punteggio_prima         = $pPrima
        punteggio_dopo          = $pDopo
        misura_prima            = $prima
        misura_dopo             = $dopo
        misura_dopo_attesa      = [bool](Get-CCProprieta $s 'misura_dopo_attesa')
        confronto               = @($confronto)
        azioni                  = @($riep.voci)
        azioni_fatte            = $riep.fatte
        errori                  = $riep.errori
        non_annullabili         = $riep.non_annullabili
        liberati_byte           = $riep.liberati_byte
        punto_ripristino        = $pr
        punto_ripristino_motivo = [string](Get-CCProprieta $s 'punto_ripristino_motivo')
        diagnosi                = @($diag)
    }
    Write-CCJsonFile -Path $fileJson -Oggetto $dati
    [pscustomobject][ordered]@{ html = $fileHtml; json = $fileJson }
}

# Report "solo diagnosi": misura, diagnosi rapida della rete e consigli, senza cambiare nulla sul PC.
# Crea e salva una sessione senza voci (e senza misura "dopo" ne' attivita' al prossimo accesso), poi ne fa il report.
function Invoke-CCReportDiagnosi {
    [CmdletBinding()]
    param(
        [string]$Cliente = '',
        [string]$Tecnico = '',
        [switch]$Semplice,
        [int]$Secondi = 30
    )
    $mis = Get-CCMeasure -Secondi $Secondi
    $rete = Invoke-CCNetDiagnosi
    $consigli = @()
    try { $consigli = @(Get-CCOldPcAdvice) } catch { $consigli = @() }
    $diag = @(@($rete.risultati) + $consigli | Where-Object { $null -ne $_ })
    $sess = Invoke-CCApply -Azioni @() -Descrizione 'diagnosi senza modifiche' -MisuraPrima $mis
    $sess | Add-Member -NotePropertyName diagnosi -NotePropertyValue $diag -Force
    Save-CCSession -Sessione $sess
    $rep = New-CCReport -Sessione $sess.id -Cliente $Cliente -Tecnico $Tecnico -Semplice:$Semplice
    [pscustomobject][ordered]@{ sessione = [string]$sess.id; html = $rep.html; json = $rep.json }
}
