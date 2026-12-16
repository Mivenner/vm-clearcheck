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

# Separatore decimale del report: virgola in italiano, punto nelle altre lingue.
function Get-CCSeparatoreDecimale {
    if ((Get-CCLingua) -eq 'it') { return ',' }
    '.'
}

function Format-CCByte {
    [CmdletBinding()]
    param([double]$Byte)
    $ci = [System.Globalization.CultureInfo]::InvariantCulture
    $sep = Get-CCSeparatoreDecimale
    if ($Byte -ge 1GB) { return (([math]::Round($Byte / 1GB, 1)).ToString($ci) -replace '\.', $sep) + ' ' + (Get-CCTesto -Chiave 'report.gb') }
    if ($Byte -ge 1MB) { return (([math]::Round($Byte / 1MB, 1)).ToString($ci) -replace '\.', $sep) + ' ' + (Get-CCTesto -Chiave 'report.mb') }
    if ($Byte -ge 1KB) { return (([math]::Round($Byte / 1KB, 1)).ToString($ci) -replace '\.', $sep) + ' ' + (Get-CCTesto -Chiave 'report.kb') }
    ([math]::Round($Byte, 0)).ToString($ci) + ' ' + (Get-CCTesto -Chiave 'report.byte')
}

function Format-CCNumero {
    param($Valore)
    if ($null -eq $Valore) { return '-' }
    (([double]$Valore).ToString([System.Globalization.CultureInfo]::InvariantCulture)) -replace '\.', (Get-CCSeparatoreDecimale)
}

function Get-CCEtichettaMisura {
    param([string]$Voce)
    switch ($Voce) {
        'avvio_s' { Get-CCTesto -Chiave 'report.misura.avvio_s' }
        'avvio_principale_s' { Get-CCTesto -Chiave 'report.misura.avvio_principale_s' }
        'ram_usata_pct' { Get-CCTesto -Chiave 'report.misura.ram_usata_pct' }
        'processi' { Get-CCTesto -Chiave 'report.misura.processi' }
        'avvio_attivi' { Get-CCTesto -Chiave 'report.misura.avvio_attivi' }
        'servizi_automatici_attivi' { Get-CCTesto -Chiave 'report.misura.servizi_automatici_attivi' }
        'spazio_libero_gb' { Get-CCTesto -Chiave 'report.misura.spazio_libero_gb' }
        'spazio_libero_pct' { Get-CCTesto -Chiave 'report.misura.spazio_libero_pct' }
        'rete_critici' { Get-CCTesto -Chiave 'report.misura.rete_critici' }
        'rete_avvisi' { Get-CCTesto -Chiave 'report.misura.rete_avvisi' }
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
    if ($esito -eq 'saltato') { return (Get-CCTesto -Chiave 'report.etichetta.saltata') }
    if ($esito -ne 'fatto' -and $esito -ne 'in-corso') { return (Get-CCTesto -Chiave 'report.etichetta.nonApplicata') }
    if (-not [bool](Get-CCProprieta $Voce 'reversibile')) { return (Get-CCTesto -Chiave 'report.etichetta.nonAnnullabile') }
    if ([bool](Get-CCProprieta $Voce 'ripristinata')) { return (Get-CCTesto -Chiave 'report.etichetta.annullata') }
    Get-CCTesto -Chiave 'report.etichetta.annullabile'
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
        'OK' { '#2ecc71', (Get-CCTesto -Chiave 'report.badge.ok') }
        'WARN' { '#f1c40f', (Get-CCTesto -Chiave 'report.badge.attenzione') }
        'CRIT' { '#e74c3c', (Get-CCTesto -Chiave 'report.badge.critico') }
        'INFO' { '#38d6ff', (Get-CCTesto -Chiave 'report.badge.info') }
        default { '#8fa3c7', (Get-CCTesto -Chiave 'report.badge.nd') }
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
    if ($null -eq $s) { throw (Get-CCTesto -Chiave 'comune.sessioneNonTrovata' -Valori @{ id = $Sessione }) }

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
        'VERDE' { Get-CCTesto -Chiave 'report.semaforo.testoVerde' }
        'GIALLO' { Get-CCTesto -Chiave 'report.semaforo.testoGiallo' }
        default { Get-CCTesto -Chiave 'report.semaforo.testoRosso' }
    }
    $semVisibile = switch ($sem) {
        'VERDE' { Get-CCTesto -Chiave 'report.semaforo.verde' }
        'GIALLO' { Get-CCTesto -Chiave 'report.semaforo.giallo' }
        default { Get-CCTesto -Chiave 'report.semaforo.rosso' }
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
    if ($Cliente) { $sub += ' - ' + (ConvertTo-CCHtml (Get-CCTesto -Chiave 'report.cliente' -Valori @{ nome = $Cliente })) }
    if ($Tecnico) { $sub += ' - ' + (ConvertTo-CCHtml (Get-CCTesto -Chiave 'report.tecnico' -Valori @{ nome = $Tecnico })) }
    if (-not $Semplice) { $sub += ' - ' + (ConvertTo-CCHtml (Get-CCTesto -Chiave 'report.sessione' -Valori @{ id = [string]$s.id })) }

    $icona = Get-CCIconaBase64
    $imgTag = ''
    if ($icona) { $imgTag = '<img alt="" src="data:image/png;base64,' + $icona + '">' }
    $txtPrima = '-'; if ($null -ne $pPrima) { $txtPrima = [string]$pPrima }
    $txtDopo = '-'; if ($null -ne $pDopo) { $txtDopo = [string]$pDopo }

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<!DOCTYPE html><html lang="' + (Get-CCLingua) + '"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>' + (ConvertTo-CCHtml (Get-CCTesto -Chiave 'report.titoloPagina' -Valori @{ computer = [string]$computer })) + '</title><style>' + "`n")
    [void]$sb.Append((Get-CCReportStyle))
    [void]$sb.Append("`n</style></head><body>`n")
    [void]$sb.Append('<div class="hdr">' + $imgTag + '<h1>VM ClearCheck</h1><small>' + $sub + '</small></div>' + "`n")
    [void]$sb.Append('<div class="wrap"><div class="sem"><div class="dot" style="background:' + $semcol + '"></div><div><div style="font-size:18px;font-weight:700">' + (Get-CCTesto -Chiave 'report.statoGenerale' -Valori @{ stato = $semVisibile }) + '</div><div class="m">' + (ConvertTo-CCHtml $semTxt) + '</div></div>' + "`n")
    [void]$sb.Append('<div class="kpi"><div><b>' + $txtPrima + '</b>' + (Get-CCTesto -Chiave 'report.kpi.punteggioPrima') + '</div><div><b>' + $txtDopo + '</b>' + (Get-CCTesto -Chiave 'report.kpi.punteggioDopo') + '</div>')
    [void]$sb.Append('<div><b style="color:#27ae60">' + $riep.fatte + '</b>' + (Get-CCTesto -Chiave 'report.kpi.azioniFatte') + '</div><div><b style="color:#e74c3c">' + $riep.errori + '</b>' + (Get-CCTesto -Chiave 'report.kpi.errori') + '</div></div></div>' + "`n")

    # Misure prima e dopo
    [void]$sb.Append('<h2>' + (Get-CCTesto -Chiave 'report.misureTitolo') + '</h2>' + "`n")
    if ($confronto.Count -gt 0) {
        [void]$sb.Append("<div class='tblwrap'><table><tr><th>$(Get-CCTesto -Chiave 'report.tabella.misura')</th><th>$(Get-CCTesto -Chiave 'report.tabella.prima')</th><th>$(Get-CCTesto -Chiave 'report.tabella.dopo')</th><th>$(Get-CCTesto -Chiave 'report.tabella.differenza')</th></tr>")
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
            $msgDopo = Get-CCTesto -Chiave 'report.misuraDopo.attesa'
        }
        else { $msgDopo = Get-CCTesto -Chiave 'report.misuraDopo.assente' }
        [void]$sb.Append((New-CCReportRiga -Stato 'INFO' -Titolo (Get-CCTesto -Chiave 'report.misuraDopo.titolo') -Messaggio $msgDopo))
    }
    else {
        [void]$sb.Append((New-CCReportRiga -Stato 'NA' -Titolo (Get-CCTesto -Chiave 'report.misure.titolo') -Messaggio (Get-CCTesto -Chiave 'report.misure.nessuna')))
    }

    # Azioni fatte
    [void]$sb.Append('<h2>' + (Get-CCTesto -Chiave 'report.fattoTitolo') + '</h2>' + "`n")
    if ($riep.voci.Count -eq 0) {
        [void]$sb.Append((New-CCReportRiga -Stato 'NA' -Titolo (Get-CCTesto -Chiave 'report.azioni.titolo') -Messaggio (Get-CCTesto -Chiave 'report.azioni.nessuna')))
    }
    foreach ($v in $riep.voci) {
        $stato = 'WARN'; $msg = ''
        if ($v.esito -eq 'fatto') { $stato = 'OK'; $msg = Get-CCTesto -Chiave 'report.voce.fatto' }
        elseif ($v.esito -eq 'errore') { $stato = 'CRIT'; $msg = Get-CCTesto -Chiave 'report.voce.nonCompletata' }
        else { $msg = Get-CCTesto -Chiave 'report.voce.nonApplicata' }
        if ($v.esito -eq 'fatto') {
            if ($v.avviso) { $stato = 'WARN'; $msg = Get-CCTesto -Chiave 'report.voce.fattoConAvviso' -Valori @{ avviso = [string]$v.avviso } }
            if ($v.messaggio) { $msg += ' ' + [string]$v.messaggio }
            # Si decide sui campi booleani del riepilogo, non sul testo dell'etichetta (che cambia con la lingua).
            if (-not $v.annullabile) { $msg += (Get-CCTesto -Chiave 'report.voce.nonAnnullabile') }
            elseif ($v.ripristinata) { $msg += (Get-CCTesto -Chiave 'report.voce.annullata') }
            else { $msg += (Get-CCTesto -Chiave 'report.voce.annullabile') }
            if ($v.liberati_byte -gt 0) { $msg += (Get-CCTesto -Chiave 'report.voce.spazioLiberato' -Valori @{ spazio = (Format-CCByte $v.liberati_byte) }) }
        }
        $det = ''
        if (-not $Semplice) {
            $det = Get-CCTesto -Chiave 'report.azioneDettaglio' -Valori @{ id = [string]$v.id_azione; tipo = [string]$v.tipo }
            if ($v.errore) { $det += "`n" + (Get-CCTesto -Chiave 'report.erroreDettaglio' -Valori @{ errore = [string]$v.errore }) }
        }
        [void]$sb.Append((New-CCReportRiga -Stato $stato -Titolo $v.titolo -Messaggio $msg -Dettagli $det))
    }
    if ($riep.liberati_byte -gt 0) {
        [void]$sb.Append((New-CCReportRiga -Stato 'INFO' -Titolo (Get-CCTesto -Chiave 'report.spazioTotale') -Messaggio ((Format-CCByte $riep.liberati_byte) + '. ' + (Get-CCTesto -Chiave 'report.spazioNota'))))
    }
    $pr = [bool](Get-CCProprieta $s 'punto_ripristino')
    if ($pr) { [void]$sb.Append((New-CCReportRiga -Stato 'OK' -Titolo (Get-CCTesto -Chiave 'report.puntoRipristino.titolo') -Messaggio (Get-CCTesto -Chiave 'report.puntoRipristino.creato'))) }
    else {
        # Il motivo si dice anche nel report semplice, in parole umane:
        # senza, chi legge non sa se e' protezione spenta o altro.
        $mot = ([string](Get-CCProprieta $s 'punto_ripristino_motivo')).Trim()
        $mot = $mot -replace '^(Punto di ripristino non creato|Restore point not created):\s*', ''
        $msg = Get-CCTesto -Chiave 'report.puntoRipristino.nonCreato'
        if ($mot) { $msg += ' ' + (Get-CCTesto -Chiave 'report.puntoRipristino.motivo' -Valori @{ motivo = $mot }) }
        [void]$sb.Append((New-CCReportRiga -Stato 'INFO' -Titolo (Get-CCTesto -Chiave 'report.puntoRipristino.titolo') -Messaggio $msg))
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
        # Quale controllo e' fallito e su cosa, non solo il conteggio: le righe
        # della prova rapida nominano anche le operazioni pianificate sospette.
        $detRete = ''
        $dettagliRete = Get-CCProprieta $reteDopo 'dettagli'
        if ($null -ne $dettagliRete) { $detRete = (@($dettagliRete) | ForEach-Object { [string]$_ }) -join "`n" }
        [void]$sb.Append('<h2>' + (Get-CCTesto -Chiave 'report.rete.titolo') + '</h2>' + "`n")
        [void]$sb.Append((New-CCReportRiga -Stato $stRete -Titolo (Get-CCTesto -Chiave 'report.rete.provaRapida') -Messaggio (Get-CCTesto -Chiave 'report.rete.messaggio' -Valori @{ critici = $cr; avvisi = $av }) -Dettagli $detRete))
    }
    $verificaIp = Get-CCProprieta $s 'verifica_ip'
    if ($null -ne $verificaIp) {
        $stVerifica = switch ([string](Get-CCProprieta $verificaIp 'esito')) {
            'errore' { 'CRIT' }
            'segnalato' { 'WARN' }
            default { 'OK' }
        }
        [void]$sb.Append((New-CCReportRiga -Stato $stVerifica -Titolo (Get-CCTesto -Chiave 'report.verificaIp.titolo') -Messaggio ([string](Get-CCProprieta $verificaIp 'messaggio'))))
    }

    # Dischi (solo nel report tecnico): una lettura fallita non ferma il report.
    if (-not $Semplice) {
        $dischi = @()
        try { $dischi = @((Get-CCSaluteDischi -SoloDischi).dischi | Where-Object { $null -ne $_ }) } catch { $dischi = @() }
        if ($dischi.Count -gt 0) {
            [void]$sb.Append('<h2>' + (Get-CCTesto -Chiave 'report.dischi.titolo') + '</h2>' + "`n")
            [void]$sb.Append("<div class='tblwrap'><table><tr><th>$(Get-CCTesto -Chiave 'report.dischi.tabella.disco')</th><th>$(Get-CCTesto -Chiave 'report.dischi.tabella.tipo')</th><th>$(Get-CCTesto -Chiave 'report.dischi.tabella.stato')</th><th>$(Get-CCTesto -Chiave 'report.dischi.tabella.usura')</th><th>$(Get-CCTesto -Chiave 'report.dischi.tabella.temperatura')</th></tr>")
            foreach ($d in $dischi) {
                $stati = @(@($d.risultati) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_.stato })
                $stato = Get-CCTesto -Chiave 'report.badge.nd'
                if ($stati -contains 'CRIT') { $stato = Get-CCTesto -Chiave 'report.badge.critico' }
                elseif ($stati -contains 'WARN') { $stato = Get-CCTesto -Chiave 'report.badge.attenzione' }
                elseif ($stati -contains 'OK') { $stato = Get-CCTesto -Chiave 'report.badge.ok' }
                elseif ($stati -contains 'INFO') { $stato = Get-CCTesto -Chiave 'report.disco.nonComunicato' }
                $usura = '-'; if ($null -ne $d.usura_pct) { $usura = [string]$d.usura_pct + '%' }
                $temp = '-'; if ($null -ne $d.temperatura_c) { $temp = [string]$d.temperatura_c + ' &#176;C' }
                $nome = [string]$d.modello
                if ($null -ne $d.dimensione_gb) { $nome = Get-CCTesto -Chiave 'report.dischi.nomeConGb' -Valori @{ nome = $nome; gb = [string]$d.dimensione_gb } }
                if ($d.sistema) { $nome = Get-CCTesto -Chiave 'report.dischi.nomeSistema' -Valori @{ nome = $nome } }
                [void]$sb.Append("<tr><td>$(ConvertTo-CCHtml $nome)</td><td>$(ConvertTo-CCHtml ([string]$d.tipo))</td><td>$(ConvertTo-CCHtml $stato)</td><td>$(ConvertTo-CCHtml $usura)</td><td>$temp</td></tr>")
            }
            [void]$sb.Append('</table></div>' + "`n")
        }
    }

    # Come annullare
    [void]$sb.Append('<h2>' + (Get-CCTesto -Chiave 'report.annullare.titolo') + '</h2>' + "`n")
    if ($Semplice) {
        [void]$sb.Append((New-CCReportRiga -Stato 'INFO' -Titolo (Get-CCTesto -Chiave 'report.annullare.modificheTitolo') -Messaggio (Get-CCTesto -Chiave 'report.annullare.modificheMessaggio')))
    }
    else {
        $cmd = 'powershell -NoProfile -ExecutionPolicy Bypass -File clearcheck.ps1 -Comando ripristina -Sessione ' + $s.id
        [void]$sb.Append((New-CCReportRiga -Stato 'INFO' -Titolo (Get-CCTesto -Chiave 'report.annullare.sessioneTitolo') -Messaggio (Get-CCTesto -Chiave 'report.annullare.sessioneMessaggio') -Dettagli $cmd))
        [void]$sb.Append((New-CCReportRiga -Stato 'INFO' -Titolo (Get-CCTesto -Chiave 'report.annullare.voceTitolo') -Messaggio (Get-CCTesto -Chiave 'report.annullare.voceMessaggio') -Dettagli ($cmd + ' -Voce <id azione>')))
        [void]$sb.Append((New-CCReportRiga -Stato 'WARN' -Titolo (Get-CCTesto -Chiave 'report.annullare.nonAnnullabiliTitolo') -Messaggio (Get-CCTesto -Chiave 'report.annullare.nonAnnullabiliMessaggio') -Dettagli (Get-CCTesto -Chiave 'report.annullare.nonAnnullabiliDettaglio' -Valori @{ n = $riep.non_annullabili })))
    }
    [void]$sb.Append("<div class='foot'>" + (ConvertTo-CCHtml (Get-CCTesto -Chiave 'report.piePagina' -Valori @{ versione = [string]$versione; data = $quando.ToString('yyyy-MM-dd HH:mm') })) + '</div></div></body></html>')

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
    $sess = Invoke-CCApply -Azioni @() -Descrizione (Get-CCTesto -Chiave 'report.descrizioneDiagnosi') -MisuraPrima $mis
    $sess | Add-Member -NotePropertyName diagnosi -NotePropertyValue $diag -Force
    Save-CCSession -Sessione $sess
    $rep = New-CCReport -Sessione $sess.id -Cliente $Cliente -Tecnico $Tecnico -Semplice:$Semplice
    [pscustomobject][ordered]@{ sessione = [string]$sess.id; html = $rep.html; json = $rep.json }
}
