BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Psm = Join-Path $script:Root 'engine\VMClearCheck.psd1'
    $script:Cli = Join-Path $script:Root 'engine\clearcheck.ps1'
    if ($PSVersionTable.PSEdition -eq 'Core') { $script:Exe = (Get-Process -Id $PID).Path } else { $script:Exe = 'powershell.exe' }
    Import-Module $script:Psm -Force -DisableNameChecking
    $script:VecchioData = $env:VMCC_DATA
    . (Join-Path $PSScriptRoot 'Supporto.ps1')
    $script:BaseFidata = New-TestBaseFidata
    $env:VMCC_DATA = New-TestPercorsoDati 'vmcc-apps-'

    $script:Base = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
    $script:ChiaveFinto = Join-Path $script:Base 'VMCCFinto'
    $script:ChiaveSistema = Join-Path $script:Base 'VMCCFintoSistema'

    function Remove-TestApps {
        foreach ($k in @($script:ChiaveFinto, $script:ChiaveSistema)) {
            try { Remove-Item -LiteralPath $k -Recurse -Force -ErrorAction SilentlyContinue } catch { $null = $_ }
        }
    }
    Remove-TestApps
    $sei = (Get-Date).AddYears(-6).ToString('yyyyMMdd', [System.Globalization.CultureInfo]::InvariantCulture)
    $null = New-Item -Path $script:ChiaveFinto -Force
    $null = New-ItemProperty -LiteralPath $script:ChiaveFinto -Name 'DisplayName' -Value 'Super Registry Booster' -PropertyType String -Force
    $null = New-ItemProperty -LiteralPath $script:ChiaveFinto -Name 'DisplayVersion' -Value '1.2.3' -PropertyType String -Force
    $null = New-ItemProperty -LiteralPath $script:ChiaveFinto -Name 'Publisher' -Value 'Finto Software' -PropertyType String -Force
    $null = New-ItemProperty -LiteralPath $script:ChiaveFinto -Name 'InstallDate' -Value $sei -PropertyType String -Force
    $null = New-ItemProperty -LiteralPath $script:ChiaveFinto -Name 'EstimatedSize' -Value 2048 -PropertyType DWord -Force
    $null = New-ItemProperty -LiteralPath $script:ChiaveFinto -Name 'UninstallString' -Value '"C:\VMCC Finto\unins.exe" /SILENT' -PropertyType String -Force
    $null = New-Item -Path $script:ChiaveSistema -Force
    $null = New-ItemProperty -LiteralPath $script:ChiaveSistema -Name 'DisplayName' -Value 'Super Registry Booster Sistema' -PropertyType String -Force
    $null = New-ItemProperty -LiteralPath $script:ChiaveSistema -Name 'SystemComponent' -Value 1 -PropertyType DWord -Force

    # Su alcune immagini di pwsh il modulo Appx non si carica: servono comandi veri da simulare con Mock.
    $script:StubAppx = @()
    if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) {
        function global:Get-AppxPackage { param([string]$Name, [switch]$AllUsers) }
        $script:StubAppx += 'Get-AppxPackage'
    }
    if (-not (Get-Command Remove-AppxPackage -ErrorAction SilentlyContinue)) {
        function global:Remove-AppxPackage { param([string]$Package, [switch]$AllUsers) }
        $script:StubAppx += 'Remove-AppxPackage'
    }

    function Get-TestApp {
        param([string]$Nome)
        @(Get-CCInstalledApps | Where-Object { $_.nome -eq $Nome })
    }
}

AfterAll {
    foreach ($f in @($script:StubAppx)) { Remove-Item -LiteralPath ('Function:\' + $f) -ErrorAction SilentlyContinue }
    Remove-TestApps
    Remove-TestBaseFidata $script:BaseFidata
    $env:VMCC_DATA = $script:VecchioData
}

Describe 'Programmi installati' {
    It 'inventario trova la voce desktop con segnali da-evitare e vecchio' {
        $a = @(Get-TestApp -Nome 'Super Registry Booster')
        $a.Count | Should -Be 1
        $a[0].tipo | Should -Be 'desktop'
        $a[0].versione | Should -Be '1.2.3'
        $a[0].editore | Should -Be 'Finto Software'
        $a[0].dimensione_mb | Should -Be 2
        $a[0].disinstalla | Should -Be '"C:\VMCC Finto\unins.exe" /SILENT'
        $a[0].id | Should -Match '^app-[A-Za-z0-9._-]+$'
        @($a[0].segnali) | Should -Contain 'da-evitare'
        @($a[0].segnali) | Should -Contain 'vecchio'
        @($a[0].segnali) | Should -Not -Contain 'bloatware'
    }

    It 'SystemComponent=1 viene escluso' {
        @(Get-TestApp -Nome 'Super Registry Booster Sistema').Count | Should -Be 0
    }

    It 'il segnale vecchio ignora date illeggibili e editore Microsoft' {
        $regole = Get-CCBloatware
        $vecchia = [datetime]::new(2015, 1, 1)
        @(Get-CCSegnaliDesktop -Nome 'Qualcosa' -Editore 'Acme' -InstallatoIl $vecchia -Regole $regole) | Should -Contain 'vecchio'
        @(Get-CCSegnaliDesktop -Nome 'Qualcosa' -Editore 'Microsoft Corporation' -InstallatoIl $vecchia -Regole $regole) | Should -Not -Contain 'vecchio'
        @(Get-CCSegnaliDesktop -Nome 'Qualcosa' -Editore 'Acme' -InstallatoIl $null -Regole $regole) | Should -Not -Contain 'vecchio'
        @(Get-CCSegnaliDesktop -Nome 'Qualcosa' -Editore 'Acme' -InstallatoIl (Get-Date) -Regole $regole) | Should -Not -Contain 'vecchio'
        (ConvertTo-CCDataInstallazione -Testo '20190315').Year | Should -Be 2019
        ConvertTo-CCDataInstallazione -Testo 'boh' | Should -BeNullOrEmpty
        ConvertTo-CCDataInstallazione -Testo '' | Should -BeNullOrEmpty
    }

    It 'abbandonato riconosce i programmi non piu supportati' {
        $regole = Get-CCBloatware
        @(Get-CCSegnaliDesktop -Nome 'Adobe Flash Player 32 NPAPI' -Editore 'Adobe' -InstallatoIl $null -Regole $regole) | Should -Contain 'abbandonato'
        @(Get-CCSegnaliDesktop -Nome 'Apple QuickTime' -Editore 'Apple' -InstallatoIl $null -Regole $regole) | Should -Contain 'abbandonato'
        @(Get-CCSegnaliDesktop -Nome 'Java 8 Update 301' -Editore 'Oracle' -InstallatoIl $null -Regole $regole) | Should -Not -Contain 'abbandonato'
    }

    It 'antivirus-doppio: segna i prodotti di terzi solo se piu di uno e attivo' {
        $on = 266240
        $off = 262144
        $due = @(
            [pscustomobject]@{ displayName = 'Windows Defender'; productState = $on },
            [pscustomobject]@{ displayName = 'Acme Antivirus'; productState = $on }
        )
        @(Get-CCNomiAntivirusDoppi -Prodotti $due) | Should -Be @('Acme Antivirus')
        $passivo = @(
            [pscustomobject]@{ displayName = 'Windows Defender'; productState = $off },
            [pscustomobject]@{ displayName = 'Acme Antivirus'; productState = $on }
        )
        @(Get-CCNomiAntivirusDoppi -Prodotti $passivo).Count | Should -Be 0
        @(Get-CCNomiAntivirusDoppi -Prodotti @()).Count | Should -Be 0
        $regole = Get-CCBloatware
        @(Get-CCSegnaliDesktop -Nome 'Acme Antivirus' -Editore 'Acme' -InstallatoIl $null -Regole $regole -NomiAntivirus @('Acme Antivirus')) | Should -Contain 'antivirus-doppio'
        @(Get-CCSegnaliDesktop -Nome 'Acme' -Editore 'Acme' -InstallatoIl $null -Regole $regole -NomiAntivirus @('Acme Antivirus')) | Should -Contain 'antivirus-doppio'
        # Nomi corti non bastano: 'Go' e' dentro 'Google Antivirus Pro' ma non e' quel prodotto.
        @(Get-CCSegnaliDesktop -Nome 'Go' -Editore 'x' -InstallatoIl $null -Regole $regole -NomiAntivirus @('Google Antivirus Pro')) | Should -Not -Contain 'antivirus-doppio'
        @(Get-CCSegnaliDesktop -Nome 'PC' -Editore 'x' -InstallatoIl $null -Regole $regole -NomiAntivirus @('Acme PC Protection')) | Should -Not -Contain 'antivirus-doppio'
    }

    It 'app dello Store: nome leggibile, sicura solo se arrivata con Windows, Xbox bloccata dal gioco' {
        $mk = { param($p) [pscustomobject]@{ id = 'app-store-x'; nome = $p; versione = '1'; editore = 'x'; installato_il = $null
                dimensione_mb = $null; tipo = 'store'; pacchetto = $p; disinstalla = $null; disinstalla_silenziosa = $null; segnali = @('bloatware') } }
        $apps = @((& $mk '4DF9E0F8.Netflix'), (& $mk 'king.com.CandyCrushSaga'), (& $mk 'Microsoft.XboxApp'))
        $az = @(New-CCAppsAzioni -Modalita tecnico -Apps $apps -Predisposti @('king.com.CandyCrushSaga', 'Microsoft.XboxApp'))
        $az.Count | Should -Be 3
        $netflix = @($az | Where-Object { $_.parametri.pacchetto -eq '4DF9E0F8.Netflix' })[0]
        $netflix.titolo | Should -Be "Rimuovi l'app Netflix"
        $netflix.livello | Should -Be 'avanzata'
        $netflix.spiegazione | Should -Not -Match 'preinstallata'
        $candy = @($az | Where-Object { $_.parametri.pacchetto -eq 'king.com.CandyCrushSaga' })[0]
        $candy.titolo | Should -Be "Rimuovi l'app Candy Crush Saga"
        $candy.livello | Should -Be 'sicura'
        $candy.spiegazione | Should -Match 'preinstallata con Windows'
        @($candy.bloccata_da).Count | Should -Be 0
        $xbox = @($az | Where-Object { $_.parametri.pacchetto -eq 'Microsoft.XboxApp' })[0]
        @($xbox.bloccata_da) | Should -Contain 'gaming'
        # Se non si sa quali app sono arrivate con Windows, nessuna e' sicura.
        Mock -ModuleName VMClearCheck Get-CCPacchettiPredisposti { @() }
        @(New-CCAppsAzioni -Modalita tecnico -Apps $apps | Where-Object { $_.livello -eq 'sicura' }).Count | Should -Be 0
    }

    It 'appx: Remove-AppxPackage viene chiamato per l utente corrente' {
        Mock -ModuleName VMClearCheck Get-AppxPackage { [pscustomobject]@{ Name = 'VMCC.Finto'; PackageFullName = 'VMCC.Finto_1.0.0.0_x64__abc' } }
        Mock -ModuleName VMClearCheck Remove-AppxPackage { }
        $azione = [pscustomobject]@{
            id = 'app-appx-prova'; modulo = 'programmi'; titolo = 'prova'; spiegazione = 'prova'
            livello = 'sicura'; tipo = 'appx'
            parametri = [pscustomobject]@{ pacchetto = 'VMCC.Finto' }
            bloccata_da = @(); sintomi = @(); riavvio = $false
        }
        $ex = Get-CCExecutor -Tipo 'appx'
        $ex | Should -Not -BeNullOrEmpty
        $ex.Reversibile | Should -BeFalse
        $s = Invoke-CCApply -Azioni @($azione)
        $s.voci[0].esito | Should -Be 'fatto'
        $s.voci[0].stato_prima | Should -Be 'VMCC.Finto_1.0.0.0_x64__abc'
        Should -Invoke Remove-AppxPackage -ModuleName VMClearCheck -Times 1 -Exactly -ParameterFilter { $Package -eq 'VMCC.Finto_1.0.0.0_x64__abc' -and -not $AllUsers }
    }

    It 'appx non installato: non compare nel piano' {
        Mock -ModuleName VMClearCheck Get-AppxPackage { $null }
        Mock -ModuleName VMClearCheck Get-CCPacchettiPredisposti { @('VMCC.Finto') }
        $app = [pscustomobject]@{ id = 'app-store-vmcc-finto'; nome = 'VMCC.Finto'; versione = '1'; editore = 'x'; installato_il = $null
            dimensione_mb = $null; tipo = 'store'; pacchetto = 'VMCC.Finto'; disinstalla = $null; disinstalla_silenziosa = $null; segnali = @('bloatware') }
        $az = @(New-CCAppsAzioni -Modalita cliente -Apps @($app))
        $az.Count | Should -Be 1
        $az[0].tipo | Should -Be 'appx'
        $az[0].livello | Should -Be 'sicura'
        $az[0].id | Should -Be 'app-appx-vmcc-finto'
        $sorgente = { param($Profilo, $Modalita) New-CCAppsAzioni -Modalita $Modalita -Apps @($app) }.GetNewClosure()
        Register-CCPlanSource -Nome 'apps' -Source $sorgente
        try {
            @(Get-CCPlan -Modalita tecnico | Where-Object { $_.id -eq 'app-appx-vmcc-finto' }).Count | Should -Be 0
        }
        finally { Register-CCPlanSource -Nome 'apps' -Source { param($Profilo, $Modalita) New-CCAppsAzioni -Modalita $Modalita } }
    }

    It 'appx: solo i pacchetti di bloatware.json diventano azioni' {
        $store = [pscustomobject]@{ id = 'a'; nome = 'Microsoft.WindowsCalculator'; versione = '1'; editore = 'x'; installato_il = $null
            dimensione_mb = $null; tipo = 'store'; pacchetto = 'Microsoft.WindowsCalculator'; disinstalla = $null; disinstalla_silenziosa = $null; segnali = @() }
        @(New-CCAppsAzioni -Modalita tecnico -Apps @($store)).Count | Should -Be 0
        (Test-CCNomeBloatware -Nome 'king.com.CandyCrushSaga' -Store @('king.com.CandyCrushSaga')) | Should -BeTrue
        (Test-CCNomeBloatware -Nome 'king.com.CandyCrushSagaExtra' -Store @('king.com.CandyCrushSaga')) | Should -BeFalse
        (Test-CCNomeBloatware -Nome '828B5831.HiddenCityMysteryofShadows' -Store @('HiddenCity')) | Should -BeTrue
    }

    It 'disinstalla e'' sempre avanzata e non reversibile' {
        $ex = Get-CCExecutor -Tipo 'disinstalla'
        $ex | Should -Not -BeNullOrEmpty
        $ex.Reversibile | Should -BeFalse
        $a = @(Get-TestApp -Nome 'Super Registry Booster')
        $az = @(New-CCAppsAzioni -Modalita tecnico -Apps @($a))
        $az.Count | Should -Be 1
        $az[0].tipo | Should -Be 'disinstalla'
        $az[0].livello | Should -Be 'avanzata'
        $az[0].modulo | Should -Be 'programmi'
        @(New-CCAppsAzioni -Modalita cliente -Apps @($a)).Count | Should -Be 0
        # 'vecchio' da solo e' solo informativo: nessuna azione.
        $solo = [pscustomobject]@{ id = 'app-desktop-x'; nome = 'Vecchio'; versione = '1'; editore = 'x'; installato_il = '2010-01-01'
            dimensione_mb = $null; tipo = 'desktop'; pacchetto = $null; disinstalla = 'C:\x.exe'; disinstalla_silenziosa = $null; segnali = @('vecchio') }
        @(New-CCAppsAzioni -Modalita tecnico -Apps @($solo)).Count | Should -Be 0
    }

    It 'disinstalla: lancia il programma di rimozione con Start-Process (simulato)' {
        Mock -ModuleName VMClearCheck Start-Process { [pscustomobject]@{ ExitCode = 0 } }
        $a = @(Get-TestApp -Nome 'Super Registry Booster')
        $az = @(New-CCAppsAzioni -Modalita tecnico -Apps @($a))
        $az.Count | Should -Be 1
        $s = Invoke-CCApply -Azioni @($az[0])
        $s.voci[0].esito | Should -Be 'fatto'
        Should -Invoke Start-Process -ModuleName VMClearCheck -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'C:\VMCC Finto\unins.exe' -and $ArgumentList -eq '/SILENT' -and $Wait -and $WindowStyle -eq 'Normal' }
    }

    It 'disinstalla senza argomenti apre la finestra in primo piano' {
        Mock -ModuleName VMClearCheck Start-Process { [pscustomobject]@{ ExitCode = 0 } }
        $az = @(New-CCAppsAzioni -Modalita tecnico -Apps @(Get-TestApp -Nome 'Super Registry Booster'))
        $solo = [pscustomobject]@{ id = [string]$az[0].parametri.id; nome = 'Senza Argomenti'; disinstalla = '"C:\Programmi\Solo\rimuovi.exe"'; disinstalla_silenziosa = $null }
        Mock -ModuleName VMClearCheck Find-CCAppPerId -MockWith { $solo }.GetNewClosure()
        $s = Invoke-CCApply -Azioni @($az[0])
        $s.voci[0].esito | Should -Be 'fatto'
        Should -Invoke Start-Process -ModuleName VMClearCheck -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'C:\Programmi\Solo\rimuovi.exe' -and $WindowStyle -eq 'Normal' -and $Wait }
    }

    It 'disinstalla: la stringa viene letta con attenzione' {
        $c = ConvertTo-CCComandoDisinstalla -Stringa '"C:\Program Files\Acme App\unins000.exe" /SILENT /NORESTART'
        $c.File | Should -Be 'C:\Program Files\Acme App\unins000.exe'
        $c.Argomenti | Should -Be '/SILENT /NORESTART'
        $c = ConvertTo-CCComandoDisinstalla -Stringa 'C:\Program Files\Acme App\uninst.exe /U'
        $c.File | Should -Be 'C:\Program Files\Acme App\uninst.exe'
        $c.Argomenti | Should -Be '/U'
        $c = ConvertTo-CCComandoDisinstalla -Stringa 'MsiExec.exe /I{12345678-ABCD-1234-ABCD-1234567890AB}'
        $c.File | Should -Be 'msiexec.exe'
        $c.Argomenti | Should -Be '/X{12345678-ABCD-1234-ABCD-1234567890AB}'
        $c = ConvertTo-CCComandoDisinstalla -Stringa '"C:\Programmi\Solo\rimuovi.exe"'
        $c.File | Should -Be 'C:\Programmi\Solo\rimuovi.exe'
        $c.Argomenti | Should -Be ''
        ConvertTo-CCComandoDisinstalla -Stringa '   ' | Should -BeNullOrEmpty
    }

    It 'bloatware.json non contiene pacchetti di sistema' {
        $b = Read-CCJson -Percorso (Join-Path $script:Root 'engine\catalog\bloatware.json')
        @($b.store).Count | Should -BeGreaterThan 20
        # Ogni voce e' { pacchetto, nome }: il nome leggibile va nel titolo dell'azione.
        $pacchetti = @($b.store | ForEach-Object { [string]$_.pacchetto })
        foreach ($x in @($b.store)) {
            [string]$x.pacchetto | Should -Not -BeNullOrEmpty
            [string]$x.nome | Should -Not -BeNullOrEmpty -Because $x.pacchetto
        }
        $vietati = @('Microsoft.WindowsStore', 'Microsoft.WindowsCalculator', 'Microsoft.Windows.Photos', 'Microsoft.WindowsNotepad',
            'Microsoft.WindowsTerminal', 'Microsoft.DesktopAppInstaller', 'Microsoft.SecHealthUI')
        foreach ($v in $vietati) { $pacchetti | Should -Not -Contain $v }
        foreach ($x in @($b.store | Where-Object { $_.pacchetto -match '(?i)xbox' })) { @($x.bloccata_da) | Should -Contain 'gaming' }
        foreach ($r in @($b.da_evitare) + @($b.abbandonati)) { { [regex]::new([string]$r) } | Should -Not -Throw }
        @($b.da_evitare).Count | Should -BeGreaterThan 2
        @($b.abbandonati).Count | Should -BeGreaterThan 2
    }

    It 'la lista dello Store non contiene app che servono' {
        $b = Read-CCJson -Percorso (Join-Path $script:Root 'engine\catalog\bloatware.json')
        $pacchetti = @($b.store | ForEach-Object { [string]$_.pacchetto })
        $servono = @('Microsoft.WindowsStore', 'Microsoft.WindowsCalculator', 'Microsoft.Windows.Photos', 'Microsoft.WindowsNotepad',
            'Microsoft.WindowsTerminal', 'Microsoft.Paint', 'Microsoft.ScreenSketch', 'MSTeams',
            'MicrosoftCorporationII.QuickAssist', 'Microsoft.MicrosoftStickyNotes')
        foreach ($v in $servono) { $pacchetti | Should -Not -Contain $v }
    }

    It 'la lista dello Store contiene le voci aggiunte da Win11Debloat e nessun doppione' {
        $b = Read-CCJson -Percorso (Join-Path $script:Root 'engine\catalog\bloatware.json')
        $pacchetti = @($b.store | ForEach-Object { [string]$_.pacchetto })
        $pacchetti | Should -Contain 'Clipchamp.Clipchamp'
        $pacchetti | Should -Contain 'Microsoft.BingSearch'
        @($pacchetti | Group-Object | Where-Object { $_.Count -gt 1 }).Count | Should -Be 0
    }

    It 'comando programmi della CLI restituisce l inventario' {
        $out = & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Cli -Comando programmi 2>$null
        $j = (($out | ForEach-Object { "$_" }) -join "`n") | ConvertFrom-Json
        $j.ok | Should -BeTrue
        $j.comando | Should -Be 'programmi'
        @($j.dati | Where-Object { $_.nome -eq 'Super Registry Booster' }).Count | Should -Be 1
    }
}

Describe 'ConvertTo-CCInteroRegistro' {
    It 'legge i numeri anche scritti in formati insoliti' {
        ConvertTo-CCInteroRegistro 1 | Should -Be 1
        ConvertTo-CCInteroRegistro '1' | Should -Be 1
        ConvertTo-CCInteroRegistro @('1', '0') | Should -Be 1
        ConvertTo-CCInteroRegistro ([byte[]](1, 0, 0, 0)) | Should -Be 1
        ConvertTo-CCInteroRegistro @() | Should -Be 0
        ConvertTo-CCInteroRegistro 'boh' | Should -Be 0
        ConvertTo-CCInteroRegistro $null | Should -Be 0
    }
    It 'la dimensione in formato elenco non fa saltare la voce' {
        ConvertTo-CCMegabyte @('2048') | Should -Be 2
        ConvertTo-CCMegabyte @() | Should -BeNullOrEmpty
    }
}
