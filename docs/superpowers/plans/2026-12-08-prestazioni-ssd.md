# VM ClearCheck 0.4.0 - Prestazioni, controlli avanzati e passaggio a SSD - Piano

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** add the Tecnico tiles Prestazioni, Salute dischi, Ripara Windows and Passaggio a SSD, backed by new catalog actions, executors and engine commands. Release as 0.4.0.

**Architecture:**
- Engine (PowerShell 5.1):
  - new catalog actions and five new executors (`piano-energia`, `ibernazione`, `trim`, `manutenzione`, `estendi-partizione`);
  - two read-only elevated commands (`salute`, `migrazione`).
- Client (Rust): the two commands map to new `Richiesta` variants, plus a Tauri command `apri_link` with a fixed allowlist.
- UI (vanilla JS): four new Tecnico screens reuse `schermataModuloApplicabile`, `applicatore`, `caselle`, `tabella` and `attesa`.

**Tech Stack:** PowerShell 5.1 + Pester 5 (Windows CI only), Rust (crate `motore-client`, app `app/src-tauri`), JS + vitest/jsdom (`app/test`).

**Spec:** `docs/superpowers/specs/2026-12-08-prestazioni-ssd-design.md`. Sections 5 and 7 bind: section 7 overrides section 5 where they differ.

## Global Constraints

**Language and UI:**
- All user-visible text is in Italian, plain language for non-experts.
- Engine strings use ASCII apostrophes (`e'`, `piu'`), as the existing modules do.
- CSP forbids `style` attributes: use CSS classes only. Respect `prefers-reduced-motion`.

**Engine (PowerShell 5.1):**
- Must run on Windows 10 1809+ and 11 x64. No PS7-only syntax: no `??`, no ternary, no `-Parallel`.
- Shelling out to system tools: match only GUIDs, numbers and exit codes. Their text output is localized.
- Executors register via `Register-CCExecutor -Tipo -GetState -Apply -Restore -Reversibile [-IsDone] [-Esiste]`.
- Reversible executors must be added to `Get-CCAzioneRipristino` in `engine/core/Apply.ps1`, following the `registro-elimina` case.
- `livello: sicura` requires a reversible executor (`Assert-CCAzione`). Non-reversible actions are always `avanzata`.
- Executor `Apply` returns a short Italian `dettaglio` string. Errors are thrown with an Italian message.
- No downloads and no remote code anywhere.

**Client and app:**
- Elevated command line ≤ 2000 characters (`RIGA_ELEVATA_MAX`).
- `apri_link` opens only these ids:
  - `rescuezilla` → `https://rescuezilla.com/download`
  - `rufus` → `https://rufus.ie/`
  - `etcher` → `https://etcher.balena.io/`

**Repository:**
- Version `0.4.0` in `app/src-tauri/tauri.conf.json`, `app/package.json`, `app/package-lock.json` (2 places), `app/src-tauri/Cargo.toml` and `Cargo.lock` (vm-clearcheck entry).
- Commits end with the two attribution lines the controller gives. No model ids in commits.

## Review Focus

| Condition | Expected behaviour | Pinned in |
|---|---|---|
| `powercfg` output in Italian (or any language) | The active GUID is still found (regex on the GUID only) | Task 2 |
| CBS.log missing, locked or with no `[SR]` lines after the start time | SFC `dettaglio` says the result could not be read. It never claims "nessun file danneggiato" | Task 3 |
| A disk that reports no reliability counters (USB, RAID) | INFO "non comunica il suo stato di salute", never OK | Task 4 |
| C: followed by a recovery partition, then the unallocated space | No `ssd-estendi-c` offered (0 bytes after C:) | Task 3 |
| DISM fails (no Internet) | The UI does not start SFC and shows the DISM message | Task 7 |

## File structure

| File | Change |
|---|---|
| `engine/core/Catalog.ps1` | `CCModuliValidi` += `prestazioni`, `riparazione`, `ssd` |
| `engine/core/Executors.ps1` | `registro` executor: optional `parametri.build_minima` in `Esiste` |
| `engine/core/Apply.ps1` | `Get-CCAzioneRipristino` cases for `piano-energia`, `ibernazione`, `trim` |
| `engine/modules/Performance.ps1` (new) | Executors `piano-energia`, `ibernazione`, `trim` and their parsers |
| `engine/modules/Maintenance.ps1` (new) | Executors `manutenzione`, `estendi-partizione`, SFC/DISM result parsing |
| `engine/modules/Disks.ps1` (new) | `salute`, `migrazione`, disk and candidate judgments, guide steps |
| `engine/modules/Measure.ps1` | `Get-CCOldPcAdvice`: SSD text plus failing system disk |
| `engine/report/Report.ps1` | "Dischi" section |
| `engine/clearcheck.ps1` | Commands `salute`, `migrazione`, param `-Fase` |
| `engine/catalog/azioni.json` | New actions |
| `engine/catalog/bloatware.json` | New Store entries |
| `THIRD-PARTY-NOTICES.md` | New: Win11Debloat attribution |
| `crates/motore-client/src/comandi.rs` | `Salute`, `Migrazione` variants |
| `app/src-tauri/src/comandi.rs` | Mapping plus `apri_link` |
| `app/src-tauri/src/main.rs` | Register the command |
| `app/ui/js/schermate-tecnico.js` | Four screens |
| `app/ui/js/attesa.js` | `FRASI_RIPARA` |
| `app/ui/js/api.js` (or wherever `invoke` wrappers live) | `apriLink(id)` |
| `README.md` | Docs |

---

### Task 1: Catalog modules, `build_minima`, Prestazioni registry actions

**Files:**
- Modify: `engine/core/Catalog.ps1:4`, `engine/core/Executors.ps1` (registro `-Esiste`), `engine/catalog/azioni.json`.
- Test: `tests/Catalog.Tests.ps1`.

**Interfaces:**
- Produces:
  - `Get-CCBuildWindows() -> int`: `[Environment]::OSVersion.Version.Build`, overridable in tests via `$script:CCBuildFinta` when it is non-null.
  - Registro `Esiste` = `$true`, unless `parametri.build_minima` is set and `Get-CCBuildWindows` is lower than it.
  - Module names `prestazioni`, `riparazione` and `ssd`.

New actions. All have `tipo: registro`, `livello: sicura`, `bloccata_da: []`, `sintomi: ["lentezza"]`, `riavvio: false`, `modulo: prestazioni`.

| id | chiave | nome | valore | tipo | extra |
|---|---|---|---|---|---|
| `prestazioni-effetti-visivi-animazione-finestre` | `HKCU:\Control Panel\Desktop\WindowMetrics` | `MinAnimate` | `"0"` | String | |
| `prestazioni-effetti-visivi-barra-applicazioni` | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` | `TaskbarAnimations` | 0 | DWord | |
| `prestazioni-effetti-visivi-anteprima-desktop` | `HKCU:\Software\Microsoft\Windows\DWM` | `EnableAeroPeek` | 0 | DWord | |
| `prestazioni-effetti-visivi-selezione-trasparente` | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` | `ListviewAlphaSelect` | 0 | DWord | |
| `prestazioni-widget` | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` | `TaskbarDa` | 0 | DWord | `build_minima: 22000` |
| `prestazioni-copilot` | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` | `ShowCopilotButton` | 0 | DWord | `build_minima: 22000` |
| `prestazioni-bing-start` | `HKCU:\Software\Microsoft\Windows\CurrentVersion\Search` | `BingSearchEnabled` | 0 | DWord | |

Text for these actions:
- Titles and explanations are short and Italian.
- The effetti-visivi explanations say "vale dal prossimo accesso".
- The widget explanation says that on some Windows 11 versions Windows blocks the change.

Move `lentezza-app-in-background` to `modulo: prestazioni` and make its `sintomi` contain `"lentezza"`.

- [ ] **Step 1: Write failing tests in `tests/Catalog.Tests.ps1`**
  - `It 'i moduli prestazioni, riparazione e ssd sono validi'`: `Assert-CCAzione` accepts a test action with each module.
  - `It 'build_minima nasconde l azione sotto quella build'`:
    - with `$script:CCBuildFinta = 19045` (set via `InModuleScope VMClearCheck`), `Get-CCVerificaAzione` on a registro action with `build_minima = 22000` gives `Applicabile` = `$false`;
    - with `22631` and the value absent, `Applicabile` = `$true`.
  - `It 'le azioni prestazioni del catalogo sono valide'`: all the ids from the table exist with `modulo -eq 'prestazioni'`, and `Test-CCCatalogoAzioni` passes on the real catalog.
- [ ] **Step 2:** Run the static check below. Pester runs only on Windows CI. Locally, run the script below and expect no output and exit 0:

```bash
/opt/pwsh/pwsh -NoProfile -Command "Import-Module ./engine/VMClearCheck.psd1 -Force; Test-CCCatalogoAzioni -Azioni @(Get-CCCatalog)"
```

  If the module cannot load on Linux, use `python3 -c "import json;json.load(open('engine/catalog/azioni.json',encoding='utf-8-sig'))"` plus a pwsh parse check: `[System.Management.Automation.Language.Parser]::ParseFile(...)` with zero errors for every changed `.ps1`.
- [ ] **Step 3:** Implement the changes listed in Files and Interfaces.
- [ ] **Step 4:** Rerun the step-2 checks and confirm they pass.
- [ ] **Step 5:** Commit: `prestazioni: moduli nuovi, build minima, azioni di registro`.

### Task 2: Executors `piano-energia`, `ibernazione`, `trim`

**Files:**
- Create: `engine/modules/Performance.ps1`.
- Modify: `engine/core/Apply.ps1` (`Get-CCAzioneRipristino`), `engine/catalog/azioni.json`.
- Test: `tests/Performance.Tests.ps1` (new; copy the `BeforeAll` import pattern of `tests/Services.Tests.ps1`).

**Interfaces:**
- Produces (pure functions, testable on text):
  - `ConvertFrom-CCPowercfgAttivo([string]$Testo) -> [string]`: lowercase GUID or `$null`.
  - `ConvertFrom-CCPowercfgElenco([string]$Testo) -> [string[]]`: every GUID in `powercfg /list`, lowercase.
  - `ConvertFrom-CCFsutilTrim([string]$Testo) -> [Nullable[bool]]`:
    - `$true` when TRIM is on, i.e. the NTFS line has `DisableDeleteNotify = 0`;
    - `$false` when it is `1`;
    - `$null` otherwise.

    Match the line containing `NTFS`, else the first `= <digit>`.
  - `Test-CCPortatile() -> bool`: `Win32_Battery` count > 0.
  - `Test-CCDiscoSistemaSsd() -> bool`: the system drive's physical disk `MediaType` is `SSD`, or `BusType` is `NVMe`.
- Executors (shell-outs via `& powercfg.exe` / `& fsutil.exe`, checking `$LASTEXITCODE`):

| Executor | Reversible | GetState | Apply | Restore | Esiste | IsDone |
|---|---|---|---|---|---|---|
| `piano-energia` | yes | active GUID | `powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c`; if that GUID is not in the list, `powercfg /duplicatescheme 8c5e7fda-…` then setactive the new GUID parsed from the output | setactive the saved GUID if listed, else `381b4222-f694-41f0-9685-ff5bb260df2e` (Bilanciato) | `-not (Test-CCPortatile)` and `powercfg /list` exits 0 | active GUID equals `8c5e7fda-…` |
| `ibernazione` | yes | `[pscustomobject]@{ attiva = (Test-Path "$env:SystemDrive\hiberfil.sys" -force) ; mb = size }` (use `Get-Item -Force`) | `powercfg /hibernate off` | if `Stato.attiva` then `powercfg /hibernate on` | hiberfil exists and > 1 GB and not portatile | not `attiva` |
| `trim` | yes | `ConvertFrom-CCFsutilTrim (fsutil behavior query DisableDeleteNotify)` | `fsutil behavior set DisableDeleteNotify 0` | if Stato is `$false` then `fsutil behavior set DisableDeleteNotify 1` | `Test-CCDiscoSistemaSsd` | Stato -eq `$true` |

Ruling: when the duplicate scheme is active, IsDone is false, so the action stays proposable. That is harmless and simpler than tracking the duplicate GUID.

Catalog actions:

| id | tipo | livello | modulo | parametri | riavvio | sintomi |
|---|---|---|---|---|---|---|
| `prestazioni-piano-energia` | piano-energia | avanzata | prestazioni | `{}` | false | `["lentezza"]` |
| `prestazioni-ibernazione` | ibernazione | avanzata | prestazioni | `{}` | false | `["spazio"]` |
| `ssd-trim` | trim | sicura | ssd | `{}` | false | `[]` |

- `prestazioni-ibernazione`: the explanation says "spegne anche l'avvio rapido".
- `ssd-trim`: the explanation says "TRIM mantiene veloce l'SSD".

- [ ] **Step 1: Write failing tests**
  - `It 'trova il GUID attivo anche in italiano'`: input `"GUID combinazione per il risparmio di energia: 381b4222-f694-41f0-9685-ff5bb260df2e  (Bilanciato)"` → `'381b4222-f694-41f0-9685-ff5bb260df2e'`. An empty string gives `$null`.
  - `It 'elenca tutti i GUID'`: a two-line `/list` sample gives 2 GUIDs.
  - `It 'legge TRIM'`:
    - `"NTFS DisableDeleteNotify = 0  (Disattivato)"` → `$true`;
    - `"NTFS DisableDeleteNotify = 1"` → `$false`;
    - `"boh"` → `$null`;
    - a two-line NTFS/ReFS sample where NTFS = 0 and ReFS = 1 → `$true`.
  - `It 'gli esecutori nuovi sono registrati e reversibili'`: `(Get-CCExecutor piano-energia).Reversibile` is `$true`, and likewise for `ibernazione` and `trim`.
  - `It 'Get-CCAzioneRipristino accetta i tipi nuovi'`: a minimal session entry of each tipo is not rejected.
- [ ] **Step 2:** Run the pwsh parse check plus the pure functions under `/opt/pwsh/pwsh` with a throwaway script in the scratchpad. Expect correct values.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Rerun the step-2 checks and confirm they pass.
- [ ] **Step 5:** Commit: `prestazioni: piano energia, ibernazione e TRIM annullabili`.

### Task 3: Executors `manutenzione` and `estendi-partizione`

**Files:**
- Create: `engine/modules/Maintenance.ps1`.
- Modify: `engine/catalog/azioni.json`.
- Test: `tests/Maintenance.Tests.ps1`, `tests/fixtures/cbs-*.log`.

**Interfaces:**
- Produces:
  - `$script:CCOperazioniManutenzione = @('componenti','ripara-dism','ripara-sfc')`.
  - `Get-CCSfcEsito -Righe [string[]] -Dopo [datetime] -> [pscustomobject]@{ letto: bool; riparati: int; non_riparabili: int; testo: string }`.
    - Only lines whose leading timestamp (`yyyy-MM-dd HH:mm:ss`) is ≥ `$Dopo` and that contain `[SR]` count.
    - `Repairing corrupted file` / `Repaired file` → riparati.
    - `Cannot repair member file` → non_riparabili.
    - `letto = $true` iff at least one `[SR]` line ≥ `Dopo` exists.
    - `testo`:
      - `letto` false → `"Esito non letto: apri %windir%\Logs\CBS\CBS.log"`;
      - 0/0 → `"Nessun file di Windows danneggiato"`;
      - repaired only → `"{n} file di Windows riparati"`;
      - any non_riparabili → `"{n} file non riparabili: serve il tecnico"`, with the repaired count if any.
  - `Get-CCDismMessaggio([int]$Codice) -> string`:

    | Codice | Message |
    |---|---|
    | `0` | `"Immagine di Windows sana o riparata"` |
    | `-2146498529` (0x800f081f) or `-2146498530` (0x800f0906) | `"Windows Update non raggiungibile: collega Internet e riprova"` |
    | `740` | `"Servono i diritti di amministratore"` |
    | anything else | `"DISM non riuscito (codice 0x{hex})"` |

  - `Get-CCSpazioDopoC -Partizioni [object[]] -DimensioneDisco [int64] -LetteraC [string] -> [int64]`:
    - each partition is `{ DriveLetter, Offset, Size }`;
    - returns the bytes between the end of C: and the next partition's Offset, or the disk end if none follows;
    - returns 0 if C: is missing.
  - Executor `manutenzione`, non-reversible:
    - GetState returns `$null`. Esiste returns `$true` only if `parametri.operazione` is in the allowlist. IsDone returns `$false`.
    - Apply:
      - `componenti` → `dism.exe /Online /Cleanup-Image /StartComponentCleanup`. Never `/ResetBase`.
      - `ripara-dism` → `/RestoreHealth`.
      - `ripara-sfc` → note the start time, run `sfc.exe /scannow`, then read the last 20000 lines of `$env:windir\Logs\CBS\CBS.log` with `Get-Content -Tail`, inside try/catch. On a read failure use `letto=$false`.
      - DISM: a non-zero code throws `Get-CCDismMessaggio`; zero returns it.
      - SFC: return `testo`.
      - An unknown operazione throws `"operazione non ammessa"`.
  - Executor `estendi-partizione`, non-reversible:
    - Esiste is `$true` when `Get-CCSpazioDopoC` ≥ 1 GB on the system disk.
    - Apply: `Resize-Partition -DriveLetter C -Size (Get-PartitionSupportedSize -DriveLetter C).SizeMax`, returning `"C: ora usa tutto il disco"`.

Catalog actions. All are `livello: avanzata` with `bloccata_da: []`.

| id | modulo | tipo | operazione | riavvio | sintomi |
|---|---|---|---|---|---|
| `pulizia-componenti` | prestazioni | manutenzione | `componenti` | false | `["spazio"]` |
| `riparazione-dism` | riparazione | manutenzione | `ripara-dism` | false | `[]` |
| `riparazione-sfc` | riparazione | manutenzione | `ripara-sfc` | true | `[]` |
| `ssd-estendi-c` | ssd | estendi-partizione | — | false | `[]` |

Explanations state the duration and "Non si puo' annullare":

| Action | Duration |
|---|---|
| componenti | 5-15 minuti |
| DISM | 10-30 minuti, serve Internet |
| SFC | 10-20 minuti |

The `pulizia-componenti` explanation also says "di solito libera da qualche centinaio di MB a qualche GB".

Ruling (deviation from spec 5.3): `AnalyzeComponentStore` is not run, because the plan runs unelevated and DISM needs admin. The action is offered in Tecnico, not preselected.

- [ ] **Step 1: Write failing tests**
  - `Get-CCSfcEsito` with fixture `cbs-riparati.log`: 2 `[SR] Repairing corrupted file` lines after Dopo and 1 before → riparati 2, letto true.
  - Fixture `cbs-nonriparabili.log`: 1 `Cannot repair member file` → testo contains `non riparabili`.
  - Fixture `cbs-vecchio.log`: all lines before Dopo → letto false, and testo does not contain `Nessun file`.
  - `Get-CCDismMessaggio -2146498529` matches `Internet`, and `0` matches `sana`.
  - `Get-CCSpazioDopoC`:
    - C: at offset 1 MB, size 100 GB, disk 500 GB, nothing after → ≈ 400 GB;
    - the same with a recovery partition right after C: → 0;
    - no C: → 0.
  - `manutenzione` Apply with `operazione='format'` throws.
- [ ] **Step 2:** Run the pure functions under `/opt/pwsh/pwsh` with a scratch script against the fixtures and confirm the expected values. Also run the parse check.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Rerun the step-2 checks and confirm they pass.
- [ ] **Step 5:** Commit: `riparazione: DISM, SFC, pulizia componenti, estendi C:`.

### Task 4: Commands `salute` and `migrazione` (engine)

**Files:**
- Create: `engine/modules/Disks.ps1`.
- Modify: `engine/clearcheck.ps1` (switch, `-Fase` param restricted with `ValidateSet('', 'prima', 'dopo')`, admin check as in `applica`), `engine/modules/Measure.ps1` (`Get-CCOldPcAdvice`), `engine/report/Report.ps1`.
- Test: `tests/Disks.Tests.ps1`, `tests/Cli.Tests.ps1`.

**Interfaces:**
- Consumes: `Get-CCSpazioDopoC` (Task 3), `ConvertFrom-CCFsutilTrim`, `Test-CCDiscoSistemaSsd` (Task 2), `New-CCResult` (existing).
- Produces:
  - `Get-CCDiscoGiudizio -Disco [pscustomobject] -> CCResult[]`. Input fields: `tipo` (`HDD|SSD|NVMe|sconosciuto`), `stato_windows` (`Healthy|Warning|Unhealthy|...`), `usura_pct`, `temperatura_c`, `errori_lettura` and `ore_accensione`, each `$null` when unknown.

    | Rule | Result |
    |---|---|
    | Unhealthy | CRIT `"Il disco si sta guastando: copia subito i dati"` |
    | Warning | WARN |
    | usura ≥ 95 | CRIT |
    | usura ≥ 80 | WARN |
    | errori_lettura > 0 | WARN |
    | temperatura > 60 on HDD, > 70 otherwise | WARN |
    | all four counters `$null` | one INFO `"Il disco non comunica il suo stato di salute"` |
    | nothing triggered | one OK |

    Categoria `'Dischi'`.
  - `Get-CCCandidatoGiudizio -DimensioneVecchio [int64] -UsatoVecchio [int64] -DimensioneNuovo [int64] -> [string]`:
    - `'ok'` if Nuovo ≥ Vecchio;
    - `'riduci'` if Nuovo ≥ Usato × 1.1;
    - `'piccolo'` otherwise.
  - `Get-CCTastoAvvio([string]$Produttore) -> string`. Case-insensitive contains:

    | Produttore contains | Text |
    |---|---|
    | `HP`/`Hewlett` | `F9` |
    | `Dell` | `F12` |
    | `Lenovo` | `F12` |
    | `ASUS` | `F8 o Esc` |
    | `Acer` | `F12` |
    | `MSI`/`Micro-Star` | `F11` |
    | anything else | `"F12, F11, F8 o Esc (dipende dal PC)"` |

  - `Get-CCSaluteDischi -> [ordered]@{ dischi = @(...); windows = @{ danneggiato; messaggio } }`.
    - Disk fields are as in spec 5.5, plus `risultati`.
    - `windows` comes from `dism /Online /Cleanup-Image /CheckHealth`:
      - exit 0 → `danneggiato=$false`;
      - exit != 0, or the output matches `(?i)repairable|riparabil` → `$true`;
      - a failure to run → `$null`.
  - `Get-CCMigrazione -Fase [string] -> [ordered]@{ fase; disco_sistema; candidati = @({numero, modello, dimensione_gb, giudizio}); controlli = CCResult[]; passi = @({ n; testo; link }) }`.
    - Fase `''` → `'dopo'` if `Test-CCDiscoSistemaSsd`, else `'prima'`.
    - "Prima" controls: spec 5.6 points 1-6. BitLocker via `Get-BitLockerVolume` in try, with no key shown. Ibernazione and avvio rapido from `HiberbootEnabled` or hiberfil.
    - "Prima" `passi`: the 5 steps of spec 5.6. Step 1 has `link='rescuezilla'`, step 2 has `link='rufus'`, the others `link=$null`. Step 3 text includes `Get-CCTastoAvvio` for `Win32_ComputerSystem.Manufacturer`.
    - "Dopo" controls: the spec 5.6 table. For extending C:, `Get-CCSpazioDopoC` ≥ 1 GB gives WARN; unallocated space elsewhere ≥ 1 GB gives INFO; alignment is `Offset % 4096`.
    - "Dopo" `passi` is empty.
  - CLI: `salute` → `Write-CCEnvelope -Dati (Get-CCSaluteDischi)` with `$codice = Get-CCCodiceDiagnosi` over all disks' `risultati`. `migrazione` → `Get-CCMigrazione -Fase $Fase`. Both throw the admin message when not elevated: `'Leggere lo stato dei dischi richiede i diritti di amministratore.'`
  - `Get-CCOldPcAdvice`:
    - the HDD result's `Dettagli` gets `" Il tecnico puo' farlo con l'assistente di VM ClearCheck."` appended;
    - add a CRIT `'Disco in pericolo'` when the system disk's `HealthStatus` is `Unhealthy`, with Messaggio `"Copia subito foto e documenti e chiama il tecnico"`.
  - Report: in `New-CCReport` (technical report only), add a "Dischi" table from `Get-CCSaluteDischi` inside try/catch, with columns: disco, tipo, stato, usura, temperatura.

- [ ] **Step 1: Write failing tests**
  - `Get-CCDiscoGiudizio`:
    - Unhealthy → a CRIT result;
    - usura 85 → WARN;
    - usura 96 → CRIT;
    - HDD at 61 °C → WARN;
    - SSD at 65 °C → no WARN;
    - all counters null with Healthy → exactly 1 INFO and no OK;
    - Healthy with usura 3 and temperatura 35 → exactly 1 OK.
  - `Get-CCCandidatoGiudizio`: with old disk 500 GB, used 100 GB:
    - new 512 GB → ok;
    - 240 GB → riduci;
    - 100 GB → piccolo.
  - `Get-CCTastoAvvio`: `'HP'` → `'F9'`, `'Gigabyte'` → contains `'dipende'`.
  - Cli: `salute` and `migrazione` are accepted command names. `-Fase boh` fails parameter validation.
- [ ] **Step 2:** Run the pure functions under `/opt/pwsh/pwsh` with a scratch script and confirm the expected values. Also run the parse check.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Rerun the step-2 checks and confirm they pass.
- [ ] **Step 5:** Commit: `dischi: salute, assistente passaggio a SSD, consigli e report`.

### Task 5: Bloatware list and attribution

**Files:**
- Modify: `engine/catalog/bloatware.json` (`store`).
- Create: `THIRD-PARTY-NOTICES.md`.
- Test: `tests/Apps.Tests.ps1`.

Add these `{pacchetto, nome}` entries if not already present. Never add the excluded ones (spec 5.2).

| pacchetto | nome |
|---|---|
| `Clipchamp.Clipchamp` | Clipchamp (video) |
| `Microsoft.BingWeather` | Meteo |
| `Microsoft.Windows.AIHub` | AI Hub |
| `Microsoft.PCManager` | PC Manager |
| `Microsoft.MicrosoftPCManager` | PC Manager |
| `Microsoft.MicrosoftJournal` | Journal |
| `Microsoft.MicrosoftOfficeHub` | Office (pubblicita' di Microsoft 365) |
| `Microsoft.MicrosoftSolitaireCollection` | Solitario |
| `Microsoft.NetworkSpeedTest` | Test velocita' rete |
| `Microsoft.Office.Sway` | Sway |
| `Microsoft.PowerAutomateDesktop` | Power Automate |
| `Microsoft.WindowsFeedbackHub` | Hub di Feedback |
| `MicrosoftCorporationII.MicrosoftFamily` | Family |
| `MicrosoftTeams` | Teams (versione personale) |
| `Microsoft.BingSearch` | Ricerca Bing |
| `MicrosoftCorporationII.Windows365` | Windows 365 |
| `Microsoft.StartExperiencesApp` | Suggerimenti nel menu Start |
| `ACGMediaPlayer` | ACG Media Player |
| `ActiproSoftwareLLC` | Actipro |
| `AdobeSystemsIncorporated.AdobePhotoshopExpress` | Photoshop Express |
| `AutodeskSketchBook` | SketchBook |
| `CyberLinkMediaSuiteEssentials` | CyberLink Media Suite |
| `DrawboardPDF` | Drawboard PDF |
| `OneCalendar` | One Calendar |
| `PolarrPhotoEditorAcademicEdition` | Polarr |
| `Sidia.LiveWallpaper` | Live Wallpaper |
| `WinZipUniversal` | WinZip |

Explicitly not added, because people use them:
- `MSTeams` (Teams for work);
- `Microsoft.MicrosoftStickyNotes`;
- `MicrosoftCorporationII.QuickAssist`;
- `Microsoft.Todos`;
- `Microsoft.WindowsAlarms`;
- `Microsoft.WindowsSoundRecorder`;
- mail (`windowscommunicationsapps`);
- every manufacturer app.

`THIRD-PARTY-NOTICES.md`: "Lista di app dello Store tratta da Win11Debloat (https://github.com/Raphire/Win11Debloat), licenza MIT, Copyright (c) 2020 Raphire", followed by the full MIT licence text. The text is at `/tmp/claude-0/s/472008736453/scratchpad/w11/LICENSE`. Copy it verbatim.

- [ ] **Step 1: Write failing tests**
  - `It 'la lista non contiene app che servono'`: none of these is in `store`:
    - `Microsoft.WindowsStore`
    - `Microsoft.WindowsCalculator`
    - `Microsoft.Windows.Photos`
    - `Microsoft.WindowsNotepad`
    - `Microsoft.WindowsTerminal`
    - `Microsoft.Paint`
    - `Microsoft.ScreenSketch`
    - `MSTeams`
    - `MicrosoftCorporationII.QuickAssist`
    - `Microsoft.MicrosoftStickyNotes`
  - `It 'contiene le nuove voci'`: `Clipchamp.Clipchamp` and `Microsoft.BingSearch` are present.
  - The entries have no duplicate pacchetto.
- [ ] **Step 2:** Run `python3` checks of those assertions on the JSON and confirm they pass.
- [ ] **Step 3:** Commit: `app inutili: lista ampliata da Win11Debloat (MIT)`.

### Task 6: Rust client and `apri_link`

**Files:**
- Modify: `crates/motore-client/src/comandi.rs`, `app/src-tauri/src/comandi.rs`, `app/src-tauri/src/main.rs` (invoke_handler list).

**Interfaces:**
- Produces:
  - `Richiesta::Salute` → command `"salute"`.
  - `Richiesta::Migrazione { fase: Option<String> }` → `"migrazione"` plus `-Fase <fase>` when Some. `fase` is validated to be `"prima"` or `"dopo"`, else `ErroreMotore::ParametroNonValido`.
  - Both are in `richiede_admin`.
  - JSON from the UI:
    - `{tipo:'salute'}`;
    - `{tipo:'migrazione', fase?: 'prima'|'dopo'}`.
  - Tauri command `apri_link(id: String) -> Result<(), String>`:
    - a `const LINK: [(&str, &str); 3]` with the Global Constraints URLs;
    - an unknown id returns `Err("Collegamento non ammesso.")`;
    - otherwise `app.opener().open_url(url, None::<&str>)`.
  - The pure helper `fn url_link(id: &str) -> Option<&'static str>` is unit-tested.

- [ ] **Step 1: Write failing tests**
  - motore-client:
    - `salute_e_migrazione_richiedono_admin`;
    - `migrazione_con_fase_passa_fase` (args contain `-Fase`, `dopo`);
    - `migrazione_fase_non_valida_rifiutata` (`"x"` → Err).
  - app:
    - `richiesta_da_json` maps `salute` and `migrazione` (with and without fase);
    - `url_link("rescuezilla") == Some("https://rescuezilla.com/download")`;
    - `url_link("https://evil")` is None.
- [ ] **Step 2:** `cargo test -p motore-client` and `cargo test -p vm-clearcheck` (on Linux, as the App workflow does): the new tests fail.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `cargo test --workspace` and `cargo clippy --workspace --all-targets -- -D warnings`. Both must pass.
- [ ] **Step 5:** Commit: `client: comandi salute e migrazione, apri_link con lista fissa`.

### Task 7: UI - four Tecnico screens

**Files:**
- Modify:
  - `app/ui/js/schermate-tecnico.js`;
  - `app/ui/js/attesa.js`;
  - the JS module that wraps Tauri `invoke` (find it with `grep -rn "invoke(" app/ui/js`): add `apriLink(id)`;
  - `app/ui/stile.css` only if needed.
- Test: `app/test/tecnico.test.js`, `app/test/fixtures/salute.json`, `app/test/fixtures/migrazione-prima.json`, `app/test/fixtures/migrazione-dopo.json`.

**Interfaces:**
- Consumes: JSON shapes from Task 4, action ids from Tasks 1-3, `apri_link` from Task 6.
- Produces:
  - `export const FRASI_RIPARA` in attesa.js: at least 6 phrases about repair taking a long time and not to switch off the PC.
  - `applicatore(ctx, passo, { conferma, dopo, attesaTitolo = 'Creo un punto di ripristino e applico le modifiche...', frasi })`: the new optional params are passed to `attesa()`. `applica` returns the response `r`, so callers can chain.
  - `schermataModuloApplicabile` accepts `richiesta: null`: it skips the data request, and `disegna(null, piano)` is called.
  - Exported pure helpers:
    - `prestazioniScelte(piano: Map) -> string[]`: the preselected ids, i.e. every entry with `modulo === 'prestazioni'` and `livello === 'sicura'`, plus `prestazioni-piano-energia` when present. The plan already hides it on laptops (`Esiste`). `pulizia-componenti` and `prestazioni-ibernazione` are never preselected.
    - `deveContinuareRiparazione(r) -> boolean`: true iff `r.ok` and the session row for `riparazione-dism` has `esito === 'fatto'`.
    - `righeDischi(dati) -> rows` for `tabella`: disco (modello), tipo, dimensione, stato (worst of risultati), usura, temperatura.
  - Screens:
    - `tecnico-prestazioni` (`schermataModuloApplicabile`, `richiesta: null`):
      - a table of all plan entries with `modulo === 'prestazioni'`, two headings "Profilo prestazioni" / "Pulizia profonda" (the latter for `pulizia-componenti`, `prestazioni-ibernazione`), with checkboxes;
      - button `'Applica il profilo prestazioni'`;
      - confirmation mentions that the non-annullabili ones (pulizia componenti) cannot be undone.
    - `tecnico-dischi`: a `schermataModulo` with `{tipo:'salute'}` → `tabella(righeDischi)` plus a results list, using `attesa('Leggo lo stato dei dischi...')`.
    - `tecnico-ripara`:
      - shows `windows.messaggio` from `salute`, then the button "Ripara Windows (di solito 20-50 minuti)";
      - confirmation: "Non si puo' annullare. Non spegnere il PC.";
      - then `applica(['riparazione-dism'])` with `attesaTitolo: 'Riparo Windows con DISM (di solito 10-30 minuti)...'` and `frasi: FRASI_RIPARA`;
      - if `deveContinuareRiparazione(r)`, then `applica(['riparazione-sfc'])` with the SFC title;
      - otherwise it stops and shows the DISM table (its errore explains).
    - `tecnico-ssd`:
      - two buttons, "Prima del passaggio" / "Dopo il passaggio", request `{tipo:'migrazione', fase}`;
      - first load without fase, using the returned `fase`;
      - shows `controlli` as results, `candidati` as a table with giudizio texts (`ok` → "va bene", `riduci` → "va bene solo riducendo prima C:", `piccolo` → "troppo piccolo"), and `passi` as `<ol>` with a button "Apri la pagina" for steps with `link` (calls `apriLink(link)`);
      - in "Dopo" phase, checkboxes for `ssd-trim` and `ssd-estendi-c` when present in the plan, with an applicatore.
    - `TESSERE` gets four entries after 'Pulizia':

      | titolo | passo | nota |
      |---|---|---|
      | `Prestazioni` | `tecnico-prestazioni` | `Profilo prestazioni e pulizia profonda.` |
      | `Salute dischi` | `tecnico-dischi` | `Usura, temperatura ed errori dei dischi.` |
      | `Ripara Windows` | `tecnico-ripara` | `DISM e SFC con l'esito spiegato.` |
      | `Passaggio a SSD` | `tecnico-ssd` | `Controlli prima e dopo, guida con Rescuezilla.` |

- [ ] **Step 1: Write failing tests** in `app/test/tecnico.test.js`, following the existing mock style of `chiedi`:
  - `prestazioniScelte`: a map with sicura prestazioni entries, `prestazioni-piano-energia`, `pulizia-componenti` and a `servizi` entry → contains the sicura ones and the piano, and not componenti or the servizio.
  - `deveContinuareRiparazione`:
    - `{ok:true, dati:{azioni:[{id:'riparazione-dism', esito:'fatto'}]}}` → true;
    - with `esito:'errore'` → false;
    - `{ok:false}` → false.

    Check the real session shape the existing `tabellaEsiti` reads and use the same field names.
  - `righeDischi(fixture salute.json)` → one row per disk; a disk with a CRIT shows state "CRIT" or its Italian label as used elsewhere.
  - Screen `tecnico-ssd` with fixture `migrazione-prima.json` renders an `<ol>` with 5 items and one "Apri la pagina" button that calls `apriLink('rescuezilla')`.
  - Home tecnico shows the 4 new tile titles.
- [ ] **Step 2:** `cd app && npx vitest run`: the new tests fail.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `cd app && npx vitest run` passes completely. Run the lint, if `package.json` has one.
- [ ] **Step 5:** Commit: `tecnico: Prestazioni, Salute dischi, Ripara Windows, Passaggio a SSD`.

### Task 8: Version 0.4.0, README, CI green

**Files:**
- Modify: the version files listed in Global Constraints, and `README.md` (rows for `salute` and `migrazione` in the commands table, a short "Passaggio a SSD" section, a link to `THIRD-PARTY-NOTICES.md`).

- [ ] **Step 1:** Bump to 0.4.0. Check with `grep -rn '"0.3.3"\|version = "0.3.3"' app Cargo.lock`: there must be no matches left for vm-clearcheck.
- [ ] **Step 2:** Run `cargo test --workspace` and `cd app && npx vitest run`. Both must pass.
- [ ] **Step 3:** Commit `0.4.0: prestazioni, salute dischi, ripara Windows, passaggio a SSD`, then push to `claude/sharp-dijkstra-68s1o1`.
- [ ] **Step 4:** Watch the Windows CI workflows "Motore" and "App" on the branch, via `gh api repos/Mivenner/vm-clearcheck/actions/runs?branch=claude/sharp-dijkstra-68s1o1`. Fix Pester failures until green. The known flaky test `Invoke-CCNetDiagnosi rapida.nessun` may be re-run once.
