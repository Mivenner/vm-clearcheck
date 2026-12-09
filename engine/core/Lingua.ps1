# Lingua del motore: i testi visibili stanno in lingue/<codice>.json, qui si sceglie la lingua e si
# traducono le chiavi (stesso formato del modulo dell'interfaccia, app/ui/js/lingua.js): segnaposto
# {nome} sostituiti dai valori, plurali come oggetti { uno, altro } scelti con il numero (n = 1 -> uno).
# Una chiave mancante ripiega sull'italiano, poi sulla chiave stessa: mai un testo vuoto e mai un errore,
# perche' Get-CCTesto sta anche nei percorsi che scrivono la busta JSON degli errori.

$script:CCLinguaAttiva = 'it'
$script:CCLingueCaricate = @{}

# Il file dei testi di una lingua, oppure $null se la lingua non ha un file.
function Get-CCLinguaFile {
    param([string]$Codice)
    if ([string]::IsNullOrWhiteSpace($Codice)) { return $null }
    $file = Join-Path $script:CCRoot ('lingue\' + $Codice + '.json')
    if (Test-Path -LiteralPath $file -PathType Leaf) { return $file }
    $null
}

# Imposta la lingua attiva del motore. Codice vuoto, malformato o senza file: si resta in italiano.
# Restituisce la lingua attiva.
function Set-CCLingua {
    [CmdletBinding()]
    param([AllowEmptyString()][AllowNull()][string]$Codice = '')
    $c = ([string]$Codice).Trim().ToLowerInvariant()
    if ($c -match '^([a-z]{2,3})([-_].*)?$') { $c = $Matches[1] } else { $c = 'it' }
    if ($null -eq (Get-CCLinguaFile -Codice $c)) { $c = 'it' }
    $script:CCLinguaAttiva = $c
    $script:CCLinguaAttiva
}

function Get-CCLingua {
    [CmdletBinding()]
    param()
    $script:CCLinguaAttiva
}

# La tabella chiave -> testo di una lingua (caricata alla prima richiesta e tenuta in cache).
# File assente o illeggibile: tabella vuota, cosi' il ripiego sull'italiano e sulla chiave resta possibile.
function Get-CCLinguaTabella {
    param([string]$Codice)
    if ($script:CCLingueCaricate.ContainsKey($Codice)) { return $script:CCLingueCaricate[$Codice] }
    $tabella = @{}
    $file = Get-CCLinguaFile -Codice $Codice
    if ($file) {
        try {
            $letto = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($file, (New-Object System.Text.UTF8Encoding($false, $true))))
            if ($null -ne $letto -and $letto -is [System.Management.Automation.PSCustomObject]) {
                foreach ($p in $letto.PSObject.Properties) { $tabella[$p.Name] = $p.Value }
            }
        }
        catch { $tabella = @{} }
    }
    $script:CCLingueCaricate[$Codice] = $tabella
    $tabella
}

# Un valore da mettere in un segnaposto: i numeri con decimali si scrivono con la cultura della lingua
# attiva (virgola in italiano, punto in inglese), come li scriveva l'operatore -f su un Windows di quella
# lingua; tutto il resto come l'interpolazione di PowerShell.
function ConvertTo-CCValoreTesto {
    param($Valore)
    if ($null -eq $Valore) { return '' }
    if ($Valore -is [double] -or $Valore -is [float] -or $Valore -is [decimal]) {
        $cultura = if ((Get-CCLingua) -eq 'it') { [System.Globalization.CultureInfo]::GetCultureInfo('it-IT') } else { [System.Globalization.CultureInfo]::GetCultureInfo('en-US') }
        return ([double]$Valore).ToString($cultura)
    }
    [string]$Valore
}

# Il testo di una chiave nella lingua attiva (ripiego: italiano, poi la chiave stessa).
# -Valori: hashtable dei segnaposto {nome}; un segnaposto senza valore diventa testo vuoto.
# -N: il numero per i plurali { uno, altro } (uno solo con n = 1); riempie anche {n}.
# -Grezzo: restituisce il testo senza sostituire i segnaposto (per i modelli string.Format di
# InfoFile, che i segnaposto li riempie il C#): i {nome} restano nel testo. Con un plurale
# restituisce la forma 'altro' (o 'uno' se manca), sempre senza sostituzioni.
function Get-CCTesto {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Chiave,
        [System.Collections.IDictionary]$Valori = $null,
        $N = $null,
        [switch]$Grezzo
    )
    try {
        if ([string]::IsNullOrEmpty($Chiave)) { return $Chiave }
        $voce = $null
        $tabella = Get-CCLinguaTabella -Codice $script:CCLinguaAttiva
        if ($tabella.ContainsKey($Chiave)) { $voce = $tabella[$Chiave] }
        if ($null -eq $voce -and $script:CCLinguaAttiva -ne 'it') {
            $italiano = Get-CCLinguaTabella -Codice 'it'
            if ($italiano.ContainsKey($Chiave)) { $voce = $italiano[$Chiave] }
        }
        if ($null -eq $voce) { return $Chiave }

        $n = $N
        if ($null -eq $n -and $null -ne $Valori -and $Valori.Contains('n')) { $n = $Valori['n'] }

        if ($voce -is [string]) { $testo = [string]$voce }
        else {
            $uno = $null; $altro = $null
            if ($voce -is [System.Collections.IDictionary]) { $uno = $voce['uno']; $altro = $voce['altro'] }
            elseif ($null -ne $voce.PSObject.Properties['uno'] -or $null -ne $voce.PSObject.Properties['altro']) {
                if ($null -ne $voce.PSObject.Properties['uno']) { $uno = $voce.uno }
                if ($null -ne $voce.PSObject.Properties['altro']) { $altro = $voce.altro }
            }
            if ($Grezzo) {
                if ($null -ne $altro) { return [string]$altro }
                if ($null -ne $uno) { return [string]$uno }
                return $Chiave
            }
            if ($null -ne $n -and [double]$n -eq 1 -and $null -ne $uno) { $testo = [string]$uno }
            elseif ($null -ne $altro) { $testo = [string]$altro }
            elseif ($null -ne $uno) { $testo = [string]$uno }
            else { return $Chiave }
        }

        if ($Grezzo) { return $testo }

        $sb = New-Object System.Text.StringBuilder
        $da = 0
        foreach ($m in [regex]::Matches($testo, '\{(\w+)\}')) {
            $null = $sb.Append($testo.Substring($da, $m.Index - $da))
            $nome = $m.Groups[1].Value
            if ($null -ne $Valori -and $Valori.Contains($nome)) { $null = $sb.Append((ConvertTo-CCValoreTesto $Valori[$nome])) }
            elseif ($nome -eq 'n' -and $null -ne $n) { $null = $sb.Append((ConvertTo-CCValoreTesto $n)) }
            $da = $m.Index + $m.Length
        }
        $null = $sb.Append($testo.Substring($da))
        $sb.ToString()
    }
    catch { $Chiave }
}
