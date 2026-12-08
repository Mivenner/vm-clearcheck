# VM ClearCheck 0.5.2 - Attese sotto controllo mentre applico - Piano

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** the guided path never runs hour-long actions; while changes are applied the screen shows the current phase ("N di M"), a "Ferma" button stops between one change and the next, the restore point gives up after 3 minutes, and uninstaller windows open in front. Release as 0.5.2.

**Architecture:**
- The catalog marks long actions with `"lunga": true`. The plan passes the flag on. The UI drops these actions from the guided plan and labels them in the Tecnico screens.
- The elevated engine, when it runs `applica` with `-Out <guid>`, writes `uscite\<guid>.avanzamento.json` before each phase. It also creates `uscite\<guid>.continua`, a file that only Users may delete. The app deletes it to ask for a stop. The engine checks that the file still exists before each change.
- `motore-client` lets the caller choose the job id and reads and stops a job. The Tauri app keeps the id of the running `applica` and exposes it through two commands, `avanzamento_applica` and `ferma_applica`. The UI polls once a second.

**Tech Stack:**
- PowerShell 5.1 + Pester 5. Pester runs only on Windows CI; `/opt/pwsh/pwsh` may be used locally for syntax checks only.
- Rust: crate `motore-client` and the app in `app/src-tauri`.
- Vanilla JS + vitest/jsdom in `app/test` (run with `npm test` in `app`).

**Spec:** `docs/superpowers/specs/2026-12-08-attese-applica-design.md` (approved; binding).

## Global Constraints

- **UI copy, exact:**
  - badge `Lunga: fino a un'ora`
  - phase `Creo il punto di ripristino...`
  - phase `Modifica ${indice} di ${totale}: ${titolo}`, for example `Modifica 3 di 8: Disattiva SysMain`
  - button `Ferma`
  - after pressing it: `Mi fermo appena finisce la modifica in corso...`
  - uninstall hint: `Si e' aperta la finestra di rimozione di ${programma}: se ti chiede qualcosa, rispondi li'.`
  - Storico label `saltata`
- **Engine copy, exact:**
  - restore point reason `Windows non ha creato il punto di ripristino entro 3 minuti`
  - stopped item: `esito = 'saltato'`, `errore = 'Fermato da te'`
- **Restore point limit:** 180000 ms. When it runs out, the child process is killed and the engine goes on with the changes.
- **Uninstaller window:** `Start-Process ... -WindowStyle Normal`.
- **Long actions** (`"lunga": true`): `pulizia-componenti`, `riparazione-dism`, `riparazione-sfc`, plus any catalog action whose `spiegazione` says "Richiede N minuti" with N >= 5. Today there are exactly these three.
- **Out of scope (spec non-goals):**
  - Nothing is stopped in the middle of a change: no killing of DISM, SFC or uninstallers.
  - No percentages: the progress bar stays indeterminate and only "N di M" is shown.
  - No change to how the licence is stored.
- **Security:**
  - Progress and stop files live only in `<dati>\uscite` and are named after the GUID already validated for `-Out` (`Test-CCUscitaId` / `id_uscita_valido`).
  - The engine checks the stop signal only by presence or absence (`Test-CCEsisteVoce`, which does not follow links) and never reads its content.
  - The progress file holds only `fase`, `indice`, `totale`, `titolo` and `tipo`, all taken from the plan action and never from app input.
  - The app never follows a reparse point.
- **Engine:** PS 5.1 syntax only (no `??`, no ternary). In Pester, values used in `InModuleScope` go through `-Parameters`.
- **UI:** CSP forbids `style` attributes and `innerHTML` (`dom.test.js` enforces both). Use classes only, with the tokens in `stile.css`.
- **Language:** plain Italian, ASCII apostrophes (`e'`, `li'`) except `Sì`.
- **TDD:** each task writes the failing tests first.
- **Version:** `0.5.2` in every version file (Task 6). Earlier tasks do not touch versions.
- **Commits:** every commit message ends, after a blank line, with:
  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  Claude-Session: https://claude.ai/code/session_01CcCCP2dq2tcwyhDYZ28foV
  ```

## Rulings (open points the spec leaves to the builder)

- **The stop signal is a "permission to continue" file that the app deletes.** The app runs unelevated, and `uscite` gives Users read-only access, so the app cannot create a file there.
  - The elevated engine creates `uscite\<id>.continua` (empty). Its ACL is the inherited one plus one Allow `Delete` rule for Users (`S-1-5-32-545`).
  - "Ferma" deletes it. The engine stops when the file is missing.
  - Users cannot create anything in `uscite`, so they cannot plant links there. This is still the spec's presence/absence signal, kept in the same folder.
- **Job id:**
  - `motore-client` gains `nuovo_id_lavoro()` and `esegui_richiesta_con_id(...)`.
  - The Tauri command `motore` makes the id before it starts an `applica`, keeps it in the managed state `LavoroApplica` while the engine runs, and clears it when the engine ends, with a drop guard.
  - Only one `applica` at a time.
- **Progress file:** `uscite\<id>.avanzamento.json`, UTF-8 without BOM, written atomically (tmp + move) with `{ "fase": "ripristino"|"modifica", "indice": int, "totale": int, "titolo": string, "tipo": string }`.
  - `ripristino` has `indice 0` and empty `titolo` and `tipo`.
  - `modifica` has `1 <= indice <= totale`.
  - The engine cuts `titolo` to 200 UTF-16 units.
- **Restore point limit:** a new helper `Invoke-CCProcessoConLimite` uses `System.Diagnostics.Process` with redirected output read asynchronously, then `WaitForExit(ms)`, then `Kill()`. `Kill` ends only `powershell.exe`, and Windows may still finish the point in the background. That is accepted.
- **Polling:**
  - The UI reads progress every 1000 ms while the apply promise is pending, and stops when it settles or when the panel leaves the DOM.
  - `Ferma` appears only after the first valid progress arrives. Before that the `.continua` file may not exist yet.
- **Cleanup:**
  - The engine deletes both job files in a `finally` at the end of `Invoke-CCApply`.
  - The cleanup of old files in `Write-CCUscitaFile` keeps the 1-hour rule. `*.continua` files are the exception: they are deleted only after 24 hours, so another `-Out` run cannot delete the file of a long DISM and fake a stop.
  - The app deletes only `.continua`, and only on "Ferma".
- **Uninstall hint program name:** the progress file has only `titolo`, so `programma` is `titolo` without the leading `Disinstalla ` (see `New-CCAppsAzioni`). If the prefix is missing, the whole `titolo` is used.
- **"Guided" means the passo `piano`, at every level.** In Tecnico the guided `piano` also uses `modalita: 'tecnico'`, so `schermataPiano` gains an explicit `guidato` option. `tecnico-piano` passes `guidato: false`.

## Review Focus

1. **"Ferma" pressed while the UAC prompt is up or the engine is still measuring.** There is no `.continua` file yet, so the press would do nothing. The button must stay hidden until the first progress arrives. Test in Task 5.
2. **A single change running more than an hour (DISM),** while another engine run with `-Out` cleans `uscite`. The `.continua` file must survive, otherwise the engine reports a stop nobody asked for. Test in Task 3.
3. **A broken progress file:** half-written, empty, too big, a link, or holding values out of range. The app must show nothing new and keep the last good text, with no error on screen. Tests in Tasks 4 and 5.
4. **An `applica` that fails or is refused at the UAC prompt.** The job slot must be freed, so the next "Applica" works and does not answer "gia' in corso". Test in Task 4.
5. **The restore-point child writes a lot of output or never ends.** Reading its redirected output must not deadlock, and the limit must still fire. Test in Task 2.

---

### Task 1: `lunga` in catalog and plan, guided filter, Tecnico badge

**Files:**
- Modify:
  - `engine/catalog/azioni.json`: add `"lunga": true` to the three actions;
  - `engine/core/Catalog.ps1`: `Assert-CCAzione` and the item emitted by `Get-CCPlan`;
  - `app/ui/js/schermate-cliente.js`: `schermataPiano` / `carica()` and `rigaPiano`;
  - `app/ui/js/schermate-tecnico.js`: `schermataPianoTecnico` passes `guidato: false`;
  - `app/ui/js/schermate-tecnico-avanzate.js`: the Prestazioni table and the Ripara button;
  - `app/ui/stile.css`;
  - `app/test/fixtures/piano.json`: one item with `lunga: true`.
- Test: `tests/Catalog.Tests.ps1`, `app/test/cliente.test.js`, `app/test/tecnico.test.js`.

**Interfaces:**
- Produces:
  - Every plan item has `lunga: [bool]`. It is `$false` when the catalog has no `lunga` field, for example in generated actions.
  - `Assert-CCAzione` throws `Azione ${id}: 'lunga' deve essere vero o falso.` when `lunga` is present but is not `[bool]`.
  - `export function etichettaLunga(voce) -> HTMLElement|null` in `schermate-cliente.js`. It returns `<span class="etichetta-lunga">Lunga: fino a un'ora</span>` when `voce?.lunga === true`, otherwise `null`.
  - `schermataPiano(ctx, { modalita, guidato = true, dopo })`. When `guidato` is true, `carica()` also drops `v.lunga === true`, on top of the existing level filter.

- [ ] **Step 1: Write the failing Pester tests** in `Catalog.Tests.ps1`:
  - `le azioni lunghe del catalogo hanno lunga`: `pulizia-componenti`, `riparazione-dism` and `riparazione-sfc` have `lunga -eq $true`.
  - `ogni azione che richiede 5 minuti o piu' e' lunga`: for each catalog action whose `spiegazione` matches `Richiede (\d+)`, if the first number is at least 5 then `lunga` is `$true`.
  - `lunga non booleano viene rifiutato`: `Test-CCCatalogoAzioni` on an action with `lunga = 'si'` throws a message matching `lunga`.
  - `il piano riporta lunga`: `Get-CCPlan -Modalita tecnico` on a test catalog with one `lunga` action and one without gives `lunga` `$true` and `$false`.
- [ ] **Step 2: Write the failing vitest tests:**
  - In `cliente.test.js`, extend `MISTO` with `{ id: 'riparazione-dism', ..., livello: 'avanzata', lunga: true }` and `{ id: 'prestazioni-x', ..., livello: 'avanzata', lunga: false }`, then:
    - Replace `tecnico: tutte le voci` with `tecnico: tutte le voci tranne le lunghe`. It expects the switches for the safe item and `prestazioni-x`, and no `riparazione-dism` or `riparazione-sfc` (mark `riparazione-sfc` `lunga: true` too).
    - `gratis` and `casa` keep their current expectations.
  - In `tecnico.test.js`:
    - `piano tecnico mostra le lunghe con l'etichetta`: `tecnico-piano` with a plan containing one `lunga` item shows it, and the item has a `.etichetta-lunga` with the exact text `Lunga: fino a un'ora`.
    - `prestazioni: la pulizia dei componenti ha l'etichetta Lunga`.
    - `ripara: il bottone ha accanto l'etichetta Lunga`.
- [ ] **Step 3:**
  - Push the branch and check that workflow "Motore" fails on the new Pester tests.
  - Run `npm test` in `app`. Expected: FAIL.
- [ ] **Step 4: Implement.**
  - Put the badge in `rigaPiano`, inside the `label`, after the title.
  - In Prestazioni, add a `Durata` column that renders `etichettaLunga(v) ?? '-'`.
  - In Ripara, put the static badge next to the `Ripara Windows (...)` button.
  - Add `.etichetta-lunga` to `stile.css` with the shape of `.livello` and `color: var(--ambra-testo); border-color: var(--ambra); background: var(--ambra-tenue); font-weight: 600;`.
- [ ] **Step 5:** Workflow "Motore" is green, and `npm test` passes.
- [ ] **Step 6:** Commit with `feat: azioni lunghe fuori dal percorso guidato, etichetta Lunga nel Tecnico`.

### Task 2: Restore point with a 3-minute limit, uninstaller in front

**Files:**
- Modify:
  - `engine/core/Apply.ps1`: new `Invoke-CCProcessoConLimite`; `New-CCRestorePoint` uses it;
  - `engine/modules/Apps.ps1`: both `Start-Process` calls of the `disinstalla` executor.
- Test: `tests/Apply.Tests.ps1` (`Describe 'Punto di ripristino'`) and `tests/Apps.Tests.ps1`.

**Interfaces:**
- Produces:
  - `Invoke-CCProcessoConLimite -File <string> -Argomenti <string> -Millisecondi <int>` returns `[pscustomobject]@{ scaduto = [bool]; righe = [string[]] }`.
    - `righe` are the trimmed, non-empty stdout and stderr lines.
    - When the limit is reached the process is killed (`Kill()`, with errors ignored), `scaduto = $true` and `righe = @()`.
    - Use `UseShellExecute = $false`, `CreateNoWindow = $true`, and both streams redirected and read with `ReadToEndAsync()` before waiting.
  - `$script:CCLimitePuntoRipristinoMs = 180000`.
  - `New-CCRestorePoint [-Millisecondi <int> = $script:CCLimitePuntoRipristinoMs]` keeps its result shape `{ ok; motivo }`. On `scaduto` it returns `ok = $false` and `motivo = 'Windows non ha creato il punto di ripristino entro 3 minuti'`. Otherwise it reads `righe` exactly as it reads the output today.

- [ ] **Step 1: Write the failing Pester tests:**
  - `Invoke-CCProcessoConLimite chiude un processo che non finisce`:
    - Run `powershell.exe -NoProfile -Command Start-Sleep -Seconds 60` with `-Millisecondi 1000`.
    - It gives `scaduto $true` and returns in under 15 s (`Measure-Command`).
    - Afterwards no `powershell.exe` process started after the test began still runs `Start-Sleep -Seconds 60`. Check `Win32_Process.CommandLine`.
  - `Invoke-CCProcessoConLimite restituisce le righe`: `-Command "'OK'"` gives `scaduto $false` and `righe -contains 'OK'`.
  - `Invoke-CCProcessoConLimite non si blocca con tanta uscita`: `-Command "'x' * 2MB; 'FINE'"` with `-Millisecondi 60000` gives `scaduto $false` and a last line of `FINE`.
  - `New-CCRestorePoint oltre il limite`:
    - Mock `Test-CCAdmin` to return `$true`.
    - Mock `Invoke-CCProcessoConLimite` to return `{ scaduto = $true; righe = @() }`.
    - The result is `ok $false` and `motivo` is exactly `Windows non ha creato il punto di ripristino entro 3 minuti`.
  - `New-CCRestorePoint usa 3 minuti`: `Should -Invoke Invoke-CCProcessoConLimite -ParameterFilter { $Millisecondi -eq 180000 }`.
  - `New-CCRestorePoint OK e ERR come prima`: the mock returns `righe = @('OK')`, which gives `ok $true`. It then returns `@('ERR:limite')`, which gives `motivo 'limite'`.
  - `applica prosegue dopo il limite del punto di ripristino`: `New-CCRestorePoint` is mocked to return the 3-minute reason. `Invoke-CCApply -PuntoRipristino` gives `punto_ripristino_motivo` equal to that text and `voci[0].esito 'fatto'`.
  - In `Apps.Tests.ps1`:
    - Extend `disinstalla: lancia il programma di rimozione` so that its `-ParameterFilter` also requires `$WindowStyle -eq 'Normal'`.
    - Add `disinstalla senza argomenti apre la finestra in primo piano`: the uninstall string has no arguments, and the filter requires `$WindowStyle -eq 'Normal' -and $Wait`.
- [ ] **Step 2:** Push and check that workflow "Motore" fails on the new tests.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Workflow "Motore" is green.
- [ ] **Step 5:** Commit with `feat(motore): punto di ripristino entro 3 minuti, rimozione in primo piano`.

### Task 3: Engine progress file, "continua" file and stop between changes

**Files:**
- Modify:
  - `engine/core/Apply.ps1`: new job functions; `Invoke-CCApply`;
  - `engine/core/Store.ps1`: the cleanup in `Write-CCUscitaFile`;
  - `engine/clearcheck.ps1`: the `applica` branch;
  - `engine/report/Report.ps1`: `Get-CCVoceEtichetta`.
- Test: `tests/Apply.Tests.ps1` (new `Describe 'Avanzamento e Ferma'`), `tests/Cli.Tests.ps1` and `tests/Report.Tests.ps1`.

**Interfaces:**
- Consumes: `Test-CCUscitaId`, `Get-CCCartellaUscite`, `Test-CCEsisteVoce`, `Write-CCJsonFile`, and the protected-root check used by `Write-CCUscitaFile`. Extract that check into `Assert-CCUsciteScrivibili` and use it in both places.
- Produces, all in `Apply.ps1`:
  - `Get-CCFileLavoro -Id <guid> -Tipo ('avanzamento'|'continua')` returns `<uscite>\<id>.avanzamento.json` or `<uscite>\<id>.continua`. It throws `Parametro -Out non valido.` for an invalid id.
  - `New-CCConsensoLavoro -Id <guid>` returns `[bool]`. It creates the empty `.continua` file, then adds Allow `Delete` for `S-1-5-32-545` to its ACL. Users keep no write right on the file. Any failure gives `Write-CCAvviso "Il pulsante Ferma non e' disponibile: <motivo>"` and returns `$false`.
  - `Test-CCLavoroFermato -Id <guid>` returns `[bool]`: `-not (Test-CCEsisteVoce -Path <continua>)`. It never reads the file.
  - `Write-CCAvanzamento -Id -Fase ('ripristino'|'modifica') -Indice <int> -Totale <int> -Titolo <string> -Tipo <string>` writes atomically and swallows every error. A progress write never stops `applica`.
  - `Remove-CCFileLavoro -Id <guid>` deletes both files and ignores errors.
  - `Invoke-CCApply ... [-Lavoro <string> = '']`:
    - An empty `-Lavoro` keeps today's behaviour and writes no files.
    - A non-empty one is validated with `Test-CCUscitaId`.
    - Order: `New-CCConsensoLavoro`; then `Write-CCAvanzamento ripristino 0 N` (only with `-PuntoRipristino` and N > 0) and the restore point; then for each action i:
      1. If the `.continua` file was created and `Test-CCLavoroFermato` is true, add the item with `esito 'saltato'`, `errore 'Fermato da te'` and `stato_prima $null`, and do not call `GetState` or `Apply`. The same goes for every later action.
      2. Otherwise run `Write-CCAvanzamento modifica i N <titolo> <tipo>`, then the existing logic.
    - The loop sits in a `try`, and `finally` calls `Remove-CCFileLavoro`.
  - `clearcheck.ps1` `applica` passes `-Lavoro ([string]$Out)`, which is empty without `-Out`.
  - In `Write-CCUscitaFile`, the cleanup deletes `*.continua` only when `LastWriteTime` is more than 24 hours old. Other files keep the 1-hour rule.
  - `Get-CCVoceEtichetta` returns `'saltata'` for `esito 'saltato'`.

- [ ] **Step 1: Write the failing Pester tests.** Use a GUID per test and a test executor `test-spia` that records data in a script variable while it applies.
  - `con -Lavoro scrive l'avanzamento prima di ogni modifica`:
    - Two `test-spia` actions. Their `Apply` reads `avanzamento.json`.
    - The recorded entries are `{fase 'modifica', indice 1, totale 2, titolo 'Azione a', tipo 'test-spia'}`, and the same with `indice 2`.
  - `con -Lavoro la prima fase e' il punto di ripristino`: the mocked `New-CCRestorePoint` reads the file and sees `fase 'ripristino'`, `indice 0`, `totale 2`.
  - `alla fine i file del lavoro non ci sono piu'`: both files are gone after success, and also after an action that throws.
  - `Ferma: senza il file continua le modifiche dopo sono saltate`:
    - Three actions. The first one's `Apply` deletes `<id>.continua`.
    - The items are `fatto`, then `saltato`/`Fermato da te` twice.
    - The `GetState` counter is 1.
    - `Get-CCSession` shows the same esiti on disk.
  - `il file continua concede agli Utenti solo l'eliminazione`: the rule for `S-1-5-32-545` contains `Delete` and none of `WriteData`, `AppendData`, `ChangePermissions` or `TakeOwnership`.
  - `il contenuto del file continua non conta`: overwrite it with junk. The engine does not stop.
  - `senza -Lavoro nessun file nuovo in uscite`.
  - `-Lavoro non valido lancia`: `'..\x'` throws `Parametro -Out non valido.`, and no session is created.
  - `Ferma prima del punto di ripristino`: the mocked `New-CCRestorePoint` deletes the `.continua` file. Every action is `saltato`.
  - In `Cli.Tests.ps1`, `-Out tiene i file continua recenti e toglie quelli di oltre 24 ore`: seed one `.continua` 2 hours old and one 25 hours old. After a `versione -Out` run, only the first one is left.
  - In `Report.Tests.ps1`, `voce saltata ha etichetta saltata`.
- [ ] **Step 2:** Push and check that workflow "Motore" fails.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Workflow "Motore" is green. Also run `/opt/pwsh/pwsh -NoProfile -Command "[System.Management.Automation.Language.Parser]::ParseFile('engine/core/Apply.ps1',[ref]$null,[ref]$e); $e"` locally. Expected: no errors.
- [ ] **Step 5:** Commit with `feat(motore): avanzamento dell'applicazione e Ferma tra una modifica e l'altra`.

### Task 4: Rust: job id, progress reading, stop, Tauri commands

**Files:**
- Create: `crates/motore-client/src/lavoro.rs`.
- Modify:
  - `crates/motore-client/src/esegui.rs`;
  - `crates/motore-client/src/lib.rs` (exports);
  - `app/src-tauri/src/comandi.rs`;
  - `app/src-tauri/src/main.rs` (`.manage(LavoroApplica::default())` and the two handlers).

**Interfaces:**
- Consumes: `id_uscita_valido` from `esegui.rs`, made `pub(crate)` without `cfg_attr(dead_code)`. Also the engine file names and JSON shape from Task 3.
- Produces in `motore-client`:
  - `pub fn nuovo_id_lavoro() -> String`, a v4 GUID with hyphens.
  - `pub fn esegui_richiesta_con_id(e: &dyn Esecutore, r: &Richiesta, c: &Contesto, id: &str) -> Result<Esito, ErroreMotore>`.
    - It validates `id` (`ParametroNonValido("id del lavoro non valido.")`).
    - It requires `richiede_admin(r)` (`ParametroNonValido("l'id del lavoro vale solo per i comandi da amministratore.")`).
    - Then it calls `e.esegui(&args, true, Some(id))`. `esegui_richiesta` keeps its behaviour.
  - `#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)] pub struct Avanzamento { pub fase: String, pub indice: u32, pub totale: u32, pub titolo: String, pub tipo: String }`.
  - `pub fn percorso_avanzamento(dati: &Path, id: &str) -> PathBuf` gives `dati/uscite/<id>.avanzamento.json`. `pub fn percorso_consenso(dati: &Path, id: &str) -> PathBuf` gives `dati/uscite/<id>.continua`.
  - `pub fn leggi_avanzamento(dati: &Path, id: &str) -> Result<Option<Avanzamento>, ErroreMotore>`:
    - An invalid id gives `Err(ParametroNonValido)`.
    - It returns `Ok(None)` for:
      - a missing file;
      - a link (`symlink_metadata`, or on Windows `file_attributes() & 0x400`);
      - something that is not a file;
      - a file over 4096 bytes;
      - invalid JSON (a leading BOM is allowed);
      - out-of-rule values. The rules are: `fase` is `ripristino` with `indice 0`, or `modifica` with `1 <= indice <= totale`; `totale <= 1000`; `titolo` has at most 200 chars; `tipo` is empty or matches `^[a-z][a-z-]{0,39}$`.
  - `pub fn ferma_lavoro(dati: &Path, id: &str) -> Result<bool, ErroreMotore>`:
    - An invalid id gives `Err`.
    - A missing `.continua` gives `Ok(false)`.
    - A link or non-file gives `Err(ParametroNonValido("il segnale di stop non e' un file normale."))` and deletes nothing.
    - Otherwise it runs `remove_file` and returns `Ok(true)`.
- Produces in the app (`comandi.rs`):
  - `#[derive(Clone, Default)] pub struct LavoroApplica(Arc<Mutex<Option<String>>>)` with:
    - `pub fn inizia(&self, id: String) -> Result<FineLavoro, String>`. When busy it returns `Err("Un'applicazione e' gia' in corso: aspetta che finisca.")`.
    - `pub fn id(&self) -> Option<String>`.
  - `pub struct FineLavoro(LavoroApplica)`, whose `Drop` clears the slot.
  - `pub fn avanzamento_in(l: &LavoroApplica, dati: &Path) -> Result<Option<Avanzamento>, String>` and `pub fn ferma_in(l: &LavoroApplica, dati: &Path) -> Result<bool, String>`. With no job they return `Ok(None)` and `Ok(false)`.
  - `#[tauri::command] pub async fn avanzamento_applica(lavoro: State<'_, LavoroApplica>) -> Result<Option<Avanzamento>, String>` and `#[tauri::command] pub async fn ferma_applica(lavoro: State<'_, LavoroApplica>) -> Result<bool, String>`. Both use `cartella_dati_predefinita()`.
  - `motore(...)` gains `lavoro: State<'_, LavoroApplica>`. For `Richiesta::Applica` it calls `nuovo_id_lavoro()`, keeps the `FineLavoro` guard for the whole blocking call, and runs `esegui_bloccante(&script, &r, &contesto, Some(&id))`. Other requests pass `None`. The non-Windows `esegui_bloccante` takes the same new parameter.

- [ ] **Step 1: Write the failing tests:**
  - In `motore-client`, using `tempfile`:
    - `esegui_richiesta_con_id_passa_l_id`;
    - `esegui_richiesta_con_id_non_valido_non_lancia_niente`;
    - `esegui_richiesta_con_id_solo_per_admin` (`Richiesta::Misura` gives `Err`, and the fake is not called);
    - `nuovo_id_lavoro_valido_e_diverso`;
    - `percorsi_del_lavoro`;
    - `avanzamento_letto` with `{"fase":"modifica","indice":3,"totale":8,"titolo":"Disinstalla Foo","tipo":"disinstalla"}`;
    - `avanzamento_con_bom_letto`;
    - `avanzamento_mancante_e_none`;
    - `avanzamento_a_meta_e_none` (`{"fase":`);
    - `avanzamento_troppo_grande_e_none`;
    - `avanzamento_fuori_regola_e_none`, covering `indice 0` with `modifica`, `indice 9 di 8`, `fase "boh"`, `tipo "../x"`, `tipo "Disinstalla"` and a 201-char `titolo`;
    - `avanzamento_id_non_valido_errore`;
    - `#[cfg(unix)] avanzamento_collegamento_e_none`;
    - `ferma_toglie_il_file_continua`;
    - `ferma_senza_file_e_false`;
    - `#[cfg(unix)] ferma_collegamento_rifiutato`: the link target still exists afterwards;
    - `ferma_cartella_rifiutata`: `<id>.continua` is a directory.
  - In the app (`comandi.rs` tests):
    - `lavoro_uno_alla_volta`;
    - `lavoro_liberato_quando_finisce`: drop the guard, then `id() == None` and `inizia` works again;
    - `lavoro_liberato_anche_se_il_motore_fallisce`: run a closure that returns `Err` while holding the guard;
    - `avanzamento_senza_lavoro_e_none`;
    - `ferma_senza_lavoro_e_false`;
    - `avanzamento_e_ferma_del_lavoro_in_corso`: in a tempdir standing in for the data dir.
- [ ] **Step 2:** Run `cargo test -p motore-client -p vm-clearcheck`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `cargo test --workspace` and `cargo clippy --workspace --all-targets -- -D warnings`. Expected: PASS and no warnings.
- [ ] **Step 5:** Commit with `feat: id del lavoro, avanzamento e ferma_applica tra app e motore`.

### Task 5: UI, apply screen with the phase, "Ferma" and the uninstall hint

**Files:**
- Create: `app/ui/js/avanzamento.js`.
- Modify:
  - `app/ui/js/api.js`;
  - `app/ui/js/occupato.js`;
  - `app/ui/js/dom.js`;
  - `app/ui/js/schermate-cliente.js` (`schermataApplico`, `schermataPrimaDopo`);
  - `app/ui/js/schermate-tecnico.js` (`applicaIn`, `schermataApplicoTecnico`, `ESITI_APPLICA`);
  - `app/ui/js/storico.js` (`rigaVoce`);
  - `app/ui/stile.css`.
- Test: new `app/test/avanzamento.test.js`, plus `cliente.test.js`, `tecnico.test.js` and `storico.test.js`.

**Interfaces:**
- Consumes: the Tauri commands `avanzamento_applica` (`Avanzamento | null`) and `ferma_applica` (`bool`) from Task 4, and the item `esito 'saltato'` with `errore 'Fermato da te'` from Task 3.
- Produces:
  - `api.js`: `export const avanzamentoApplica = () => chiama('avanzamento_applica')` and `export const fermaApplica = () => chiama('ferma_applica')`.
  - `avanzamento.js`:
    - `export function testoFase(a) -> string|null`. It returns `null` unless `a` is a valid `ripristino` or `modifica` object.
    - `export function testoDisinstalla(a) -> string|null`. It returns non-null only for `a.tipo === 'disinstalla'`.
    - `export function pannelloApplica({ titolo = 'Applico le modifiche scelte', frasi, ogniMs = 1000 } = {}) -> { nodo, chiudi }`. `nodo` holds:
      1. `attesa(titolo, { frasi })`;
      2. `p.fase-applica` (`aria-live="polite"`), starting with `Preparo le modifiche...`;
      3. a slot for `p.nota-disinstalla`;
      4. a slot for the `Ferma` button (`class: 'secondario'`, `data-sempre-attivo`), inserted only after the first valid progress;
      5. `p.stato-ferma`.
    - Polling:
      - `ogniMs` polls `avanzamentoApplica()` and ignores rejections.
      - A `null` or invalid answer leaves the texts unchanged.
      - Polling stops on `chiudi()`, or once the node has been in the DOM and is no longer there (the `attesa.js` pattern).
    - Ferma:
      - A click disables the button and sets `p.stato-ferma` to `Mi fermo appena finisce la modifica in corso...`, then calls `fermaApplica()`.
      - If that rejects, the text becomes the error message and the button is enabled again.
  - `occupato.js` / `dom.js`: buttons with `data-sempre-attivo` are never switched off by `occupato`.
  - `schermataApplico`, `schermataApplicoTecnico` and `applicaIn` show `pannelloApplica(...)` in place of today's `attesa(...)`. `applicaIn` passes its `attesaTitolo` as `titolo` and keeps `frasi`. Each calls `chiudi()` when the apply promise settles.
  - Results:
    - `schermataPrimaDopo` lists stopped items apart from failures: `p` with `Non sono partite perche' hai premuto Ferma:` and a `ul` of titles. Failures are `esito !== 'fatto'`, minus the stopped items.
    - `ESITI_APPLICA.saltato = 'saltata'`.
    - In Storico, `rigaVoce` shows ` saltata: Fermato da te` for `esito 'saltato'`, in place of ` non applicata`.

- [ ] **Step 1: Write the failing tests** in `avanzamento.test.js`. Mock `window.__TAURI__.core.invoke` as `cliente.test.js` does, and use fake timers.
  - `testoFase`:
    - `ripristino` gives `Creo il punto di ripristino...`;
    - `{fase:'modifica',indice:3,totale:8,titolo:'Pulisci'}` gives `Modifica 3 di 8: Pulisci`;
    - `null`, `{}` and `{fase:'modifica',indice:0,totale:8}` give `null`.
  - `testoDisinstalla`:
    - `{tipo:'disinstalla',titolo:'Disinstalla Foo Bar'}` gives `Si e' aperta la finestra di rimozione di Foo Bar: se ti chiede qualcosa, rispondi li'.`;
    - other types give `null`.
  - `legge l'avanzamento ogni secondo`: after 1000 ms there is one `avanzamento_applica` call, after 3000 ms there are three, and `.fase-applica` shows the latest phase.
  - `Ferma nascosto finche' non arriva il primo avanzamento`: there is no `Ferma` button while the answers are `null`. It appears after the first valid one.
  - `Ferma resta acceso mentre il motore lavora`: inside `mentreOccupato(promessa pendente)`, `Ferma` is not `disabled` while other buttons are.
  - `dopo Ferma il bottone si spegne e la schermata lo dice`: a click calls `ferma_applica` once, then `disabled` is true and the text is `Mi fermo appena finisce la modifica in corso...`.
  - `Ferma rifiutato mostra l'errore e riaccende il bottone`.
  - `null dopo un avanzamento valido tiene l'ultimo testo`.
  - `un avanzamento rifiutato non rompe niente`: the next tick still polls.
  - `smette di leggere quando la schermata sparisce`: after removal, `vi.getTimerCount()` reaches 0 within 2 ticks. Also: `chiudi() ferma la lettura`.
  - `disinstalla mostra il suggerimento e la modifica dopo lo toglie`.
  - `il titolo dal motore resta testo`: a `titolo` of `<b>x</b>` creates no `b` element.
- [ ] **Step 2: Update and extend the screen tests:**
  - `cliente.test.js`:
    - In `applico_mostra_barra_e_va_al_prima_dopo`, expect `Preparo le modifiche...` and the progressbar.
    - `applico_mostra_la_fase_e_Ferma`.
    - `prima_dopo_separa_le_modifiche_fermate`: a session with one `fatto`, one `errore` and one `saltato`/`Fermato da te` shows the stopped title under `Non sono partite perche' hai premuto Ferma:` and not under `Queste modifiche non sono riuscite:`.
  - `tecnico.test.js`:
    - `applicaIn mostra la fase e Ferma`;
    - `tabella esiti: saltato diventa saltata`.
  - `storico.test.js`: `storico_voce_fermata_e_saltata`.
- [ ] **Step 3:** Run `npm test` in `app`. Expected: FAIL.
- [ ] **Step 4:** Implement. Add `.fase-applica`, `.nota-disinstalla` and `.stato-ferma` to `stile.css` with the existing tokens. `.nota-disinstalla` should stand out, using `--accento-tenue` as the background.
- [ ] **Step 5:** Run `npm test` in `app`. Expected: PASS, including `dom.test.js` (no `style` or `innerHTML`).
- [ ] **Step 6:** Commit with `feat(ui): fase in corso, pulsante Ferma e avviso di rimozione durante l'applicazione`.

### Task 6: Version 0.5.2 and docs

**Files:**
- Modify:
  - `app/src-tauri/Cargo.toml`;
  - `app/src-tauri/tauri.conf.json`;
  - `app/package.json`;
  - `app/package-lock.json` (`version` and `packages[""].version`);
  - `Cargo.lock` (the `vm-clearcheck` package);
  - `engine/VMClearCheck.psd1` (`ModuleVersion`);
  - `engine/core/Output.ps1` (`$script:CCVersione`);
  - `README.md`;
  - `docs/superpowers/specs/2026-12-04-vm-clearcheck-design.md`: one line in section 10 pointing to the new spec, as earlier releases did.

**README changes:**
- In the `-Out` paragraph (around line 259), add that with `applica` the engine also writes `uscite\<guid>.avanzamento.json` (phase, N of M, title, type) and `uscite\<guid>.continua`. Users may only delete `.continua`, and deleting it stops the run before the next change. Both files go away at the end. A `.continua` file is cleaned up after 24 hours, every other file after 1 hour.
- In "Le garanzie", around line 300 (restore point):
  - The restore point waits at most 3 minutes, then the run goes on, and the changes can still be undone from the Storico.
  - "Ferma" never stops a change halfway through.
- In the "Livelli" table or the App section: long actions (DISM, SFC, component cleanup) never appear in the guided path. In the Tecnico screens they carry the label "Lunga: fino a un'ora".

- [ ] **Step 1:** Bump every version file to `0.5.2`. Run `cargo test -p vm-clearcheck versione`. Expected: PASS (`versione_uguale_in_tutti_i_file`).
- [ ] **Step 2:** Edit the README and the design-doc line.
- [ ] **Step 3:** Run `cargo test --workspace` and, in `app`, `npm test`. Both PASS. Workflow "Motore" is green.
- [ ] **Step 4:** Commit with `docs: attese sotto controllo e versione 0.5.2`.
