# VM ClearCheck - Distribution (plan 3 of 3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** VM ClearCheck can be distributed in three ways:
- an NSIS installer that installs WebView2 when it is missing;
- a portable zip for the USB stick, which keeps a copy of the reports on the stick and falls back to an offline report when WebView2 is missing;
- automatic updates through GitHub Releases.

Releases are built from a tag, and the CI pipeline is ready for code signing. The app also reopens once after the reboot to complete the before/after comparison.

**Architecture:**
- The bundling is done by Tauri: NSIS, `webviewInstallMode`, `signCommand` and the updater plugin. There is no hand-written installer.
- Rust decides at startup:
  - whether WebView2 exists (if not: native dialog, then the offline report via the engine);
  - whether the copy is portable (marker file next to the exe);
  - whether it was launched with `--confronto <session>` (reopened after the reboot).
- The engine gains one command, `report-diagnosi`, a report with no modifications, which the offline fallback uses.
- Releases come from one workflow on `v*` tags, which produces a draft GitHub Release. Mike publishes it.

**Tech Stack:** Tauri 2 bundler (NSIS), tauri-plugin-updater 2, tauri-plugin-process 2, `tauri-apps/tauri-action@v0`, windows-sys (MessageBoxW, Registry), PowerShell 5.1/7 + Pester 5, vitest.

**Spec:** `docs/superpowers/specs/2026-12-04-vm-clearcheck-design.md` (§5.1 reopening after reboot, §5.6 storico and reports, §7 distribution, §9 Portable / WebView2, §10 signing and updater). Previous plan: `docs/superpowers/plans/2026-12-05-vm-clearcheck-app.md` (its Global Constraints still apply).

## Global Constraints

- Everything in the Global Constraints of plan 2 still applies. In particular:
  - Italian only;
  - Cliente by default;
  - no client data sent over the network;
  - mode and technician name come only from the license, in Rust;
  - `el()`/`svg()` are the only DOM builders;
  - the busy lock;
  - never an empty argument to the engine;
  - absolute paths only.
- "Distribuzione: installer (MSI/NSIS generato da Tauri) e versione portatile (zip con exe + motore) per la chiavetta. Aggiornamenti tramite GitHub Releases (updater di Tauri, pacchetti firmati)." We use NSIS only (no MSI).
- "WebView2 ... Se manca: l'installer lo installa (serve rete); la versione portatile senza WebView2 propone di installarlo o, offline, lancia il motore da riga di comando che produce comunque il report HTML."
- "Portatile. Backup e dati di ripristino stanno sempre sul PC del cliente (`%ProgramData%\VM ClearCheck\`) ... Sulla chiavetta finisce una copia dei report e lo storico del tecnico."
- "l'app si riapre una volta sola (attivita' pianificata all'accesso, rimossa dopo) e completa il confronto." The reopening uses HKCU `RunOnce`, which Windows removes by itself after one run.
- "La prima versione esce non firmata ... La CI va preparata in modo che aggiungere la firma (Azure Artifact Signing o certificato) sia un passaggio in piu', senza riorganizzare la pipeline."
- "Le chiavi dell'updater di Tauri ... chiave privata come segreto di GitHub Actions, mai nel repository." Secret names: `TAURI_SIGNING_PRIVATE_KEY`, `TAURI_SIGNING_PRIVATE_KEY_PASSWORD`. The public key goes in `tauri.conf.json` (it is public).
- Updates happen only on an explicit click of a Tecnico button, `Cerca aggiornamenti`. There is never an automatic network call, and there are no updates in the portable version.
- Uninstalling never deletes `%ProgramData%\VM ClearCheck\`, because the restore backups live there.
- App version `0.3.0`, engine version unchanged except where Task 1 bumps it. Git identity: Mike Venneri. No pushes to main. Tags and releases are created by Mike from the GitHub UI (the proxy here refuses tag pushes).

## Review Focus

1. **Uninstalling or reinstalling over an older version.** Sessions, backups and the imported license in ProgramData survive, so the client can still undo. Test: the CI install/uninstall smoke test in Task 4.
2. **A stick that is read-only, full, or unplugged during the report copy.** The report is still created on the PC and the user sees an Italian notice saying the copy on the stick failed. Test in Task 3.
3. **Updater with no network, no public key, or in the portable version.** In the portable version and without a public key the button does not appear. With no network the user gets an Italian message and the app never crashes. Tests in Task 5.
4. **Reopening after reboot:**
   - the session does not exist, or its "dopo" measurement never arrives (the logon task did not run): the app shows the Storico with a clear message;
   - several sessions are pending: each is handled;
   - the exe was moved or uninstalled: RunOnce fails silently, which is acceptable.

   Tests in Task 7.
5. **WebView2 fallback.** UAC declined, a missing engine, or the report failing each give an Italian native message, never a blank window or a panic. Tests in Task 2.

---

## File structure

```
engine/clearcheck.ps1, engine/report/Report.ps1      report-diagnosi command (Task 1)
tests/Cli.Tests.ps1, tests/Report.Tests.ps1           Pester tests (Task 1)
app/src-tauri/src/avvio.rs                            command-line args, portable marker, WebView2 decision (Tasks 2,3,7)
app/src-tauri/src/fallback.rs                         MessageBox + offline report when WebView2 is missing (Task 2)
app/src-tauri/src/chiavetta.rs                        copy of reports to the stick (Task 3)
app/src-tauri/src/aggiornamenti.rs                    updater commands (Task 5)
app/src-tauri/src/riapertura.rs                       HKCU RunOnce for the comparison (Task 7)
app/src-tauri/tauri.conf.json, capabilities/default.json, Cargo.toml
app/ui/js/aggiornamenti.js, app/ui/js/confronto.js    UI (Tasks 5,7)
scripts/firma.ps1                                     signing hook, does nothing when unconfigured (Task 4)
packaging/portatile/LEGGIMI.txt, packaging/portatile/portatile   portable zip content (Task 4)
.github/workflows/app.yml (modified), .github/workflows/release.yml (new)
README.md (sections Installazione, Versione portatile, Aggiornamenti, Rilasci, Firma)
```

---

### Task 1: Engine - `report-diagnosi` command

**Files:**
- Modify: `engine/clearcheck.ps1` (new case `report-diagnosi`), `engine/report/Report.ps1` (if a helper is needed)
- Test: `tests/Cli.Tests.ps1`, `tests/Report.Tests.ps1`
- Modify: `README.md` (commands table)

**Interfaces:**
- Produces:
  - `report-diagnosi [-Cliente <t>] [-Tecnico <t>] [-Semplice]`, admin only (otherwise exit 3 with the same message `report` uses).
  - It creates and saves a "diagnosis only" session with:
    - `descrizione` = `diagnosi senza modifiche`;
    - `voci` = `@()`;
    - `misura_prima` = a fresh measurement (`Get-CCMeasure -Secondi 30`);
    - `diagnosi` = network results (quick check, same as `rete` without `-Completa`) plus `Get-CCOldPcAdvice`.
  - It then calls `New-CCReport -Sessione <id>` with the given options.
  - `dati` = `{ sessione, html, json }`.
  - It works with `-Out` like every other command.
  - Task 2 calls it with `Richiesta::ReportDiagnosi { cliente }`.
- Consumes: `New-CCSession`/`Save-CCSession` (or whatever `Invoke-CCApply` uses to create sessions: read `engine/core/Apply.ps1`), `Get-CCMeasure`, the network diagnosis used by `rete`, `Get-CCOldPcAdvice`, `New-CCReport`.

- [ ] **Step 1: Write failing Pester tests:**
  - `report-diagnosi senza admin esce con 3`
  - `report-diagnosi crea una sessione senza voci e il report` (admin-guarded, temp VMCC_DATA): the html and json files exist, the session has 0 voci, and `descrizione` is as above;
  - `report-diagnosi compare nello storico con zero voci`;
  - `il report di diagnosi contiene la diagnosi rete e i consigli` (the html contains the titles of at least one network result and one advice).
- [ ] **Step 2: Push and confirm in the `motore` CI that the new tests fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Push and confirm `motore` is green on all jobs.**
- [ ] **Step 5: Commit** (`motore: report-diagnosi, report senza modifiche`).

---

### Task 2: WebView2 missing - native fallback

**Files:**
- Create: `app/src-tauri/src/avvio.rs` (pure functions), `app/src-tauri/src/fallback.rs` (Windows)
- Modify: `app/src-tauri/src/main.rs`, `crates/motore-client/src/comandi.rs` (new `Richiesta::ReportDiagnosi { cliente: String }`, admin, mapped to `report-diagnosi`; in Cliente mode it adds `-Semplice` and never `-Tecnico`, with the same rules as `Report`)
- Test: unit tests in `avvio.rs` and `comandi.rs`

**Interfaces:**
- Produces:
  - `pub enum SceltaFallback { Installa, ReportOffline, Esci }`
  - `pub fn webview2_presente() -> bool`: `tauri::webview_version().is_ok()`, called before building the app.
  - `pub fn testo_dialogo() -> &'static str`: exactly `Per l'interfaccia grafica serve Microsoft WebView2, che su questo PC manca.\n\nSi': apri la pagina per installarlo (serve internet).\nNo: crea subito un report del PC senza interfaccia (serve il permesso di amministratore).\nAnnulla: esci.`
  - `pub fn esegui_fallback(cartella_exe: &Path) -> i32` (Windows), built on a `MessageBoxW` with `MB_YESNOCANCEL | MB_ICONWARNING`, title `VM ClearCheck`:
    - Yes opens `https://go.microsoft.com/fwlink/p/?LinkId=2124703` with `ShellExecuteW "open"`.
    - No runs `Richiesta::ReportDiagnosi { cliente: "" }` through `esegui_richiesta`. The mode comes from the license (`licenza::cerca`), as in the app. It then opens the returned html (`ShellExecuteW "open"`).
    - Every failure (UAC declined, engine missing, `ok:false`) shows a `MessageBoxW` with the Italian text of `ErroreMotore` or the busta's `errori`.
    - Returns the process exit code: 0 ok, 1 error, 2 cancelled.
- Consumes: motore-client `esegui_richiesta`, `EsecutoreWindows`, `cartella_dati_predefinita`; licenza `cerca`, `chiave_pubblica_incorporata`.

- [ ] **Step 1: Write failing tests:**
  - in `comandi.rs`: `report_diagnosi_cliente_semplice_senza_tecnico`, `report_diagnosi_tecnico_usa_nome_licenza`, `report_diagnosi_richiede_admin`;
  - in `avvio.rs`: `testo_dialogo_spiega_le_tre_scelte` (contains `WebView2`, `Si'`, `No`, `Annulla`), `scelta_da_codice_messagebox` (IDYES=6 gives Installa, IDNO=7 gives ReportOffline, anything else gives Esci).
- [ ] **Step 2: Run** `cargo test -p motore-client -p vm-clearcheck`. Expected: FAIL.
- [ ] **Step 3: Implement.** In `main.rs`: on Windows, if `!webview2_presente()` call `std::process::exit(esegui_fallback(..))` before `tauri::Builder`.
- [ ] **Step 4: Run** the tests and the Windows cross-check (`cargo clippy --target x86_64-pc-windows-msvc`). Push, and `app` is green.
- [ ] **Step 5: Commit** (`app: senza WebView2 report offline dal motore`).

---

### Task 3: Portable version - copy to the stick

**Files:**
- Create: `app/src-tauri/src/chiavetta.rs`
- Modify: `app/src-tauri/src/avvio.rs` (`pub fn portatile(cartella_exe: &Path) -> bool`: true when the file `<cartella_exe>\portatile` exists), `app/src-tauri/src/stato.rs` (`StatoApp.portatile: bool`), `app/src-tauri/src/comandi.rs` (after a successful `report` or `report_diagnosi` in the portable version, copy the files and add the note to the busta's `avvisi`), `app/src-tauri/src/fallback.rs` (after the offline report in the portable version, also copy it to the stick and include the note in the final message box)
- Modify: `app/ui/js/schermate-cliente.js` / `schermate-tecnico.js`: the report panel shows the busta's `avvisi` (if it does not already). No other UI change.
- Test: unit tests in `chiavetta.rs`, `avvio.rs`, `stato.rs`; one vitest test for the notice

**Interfaces:**
- Produces:
  - `pub fn copia_report_su_chiavetta(cartella_exe: &Path, html: &Path, json: &Path, computer: &str, sessione: &str) -> Result<PathBuf, String>`
    - It copies to `<cartella_exe>\dati\report\<computer>-<sessione>\` (created as needed) and returns that folder.
    - `computer` is sanitized: only `[A-Za-z0-9-_]`, other characters become `_`, at most 40 characters.
    - Errors are in Italian.
  - Busta notes:
    - success: `Copia del report salvata sulla chiavetta: <cartella>.`
    - failure: `Report creato sul PC, ma la copia sulla chiavetta non e' riuscita: <motivo>.`
  - `StatoApp.portatile` is used by Task 5 (no updater in the portable version).

- [ ] **Step 1: Write failing tests:**
  - `portatile_con_file_marcatore`, `non_portatile_senza_marcatore`;
  - `copia_crea_la_cartella_e_i_due_file`;
  - `nome_computer_ripulito` (`"PC/..\\x"` gives `"PC____x"`);
  - `destinazione_in_sola_lettura_errore_in_italiano` (Unix: chmod 0o500 on the target dir; skip on Windows);
  - `origine_mancante_errore`;
  - `stato_app_espone_portatile`;
  - vitest `report_mostra_avvisi_della_busta`.
- [ ] **Step 2: Run** the tests. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `cargo test -p vm-clearcheck` and `npx vitest run`. Push, and `app` is green.
- [ ] **Step 5: Commit** (`app: versione portatile con copia dei report sulla chiavetta`).

---

### Task 4: Installer, portable zip, signing hook

**Files:**
- Modify: `app/src-tauri/tauri.conf.json`:
  - `version` `0.3.0`;
  - `bundle.active: true`, `bundle.targets: ["nsis"]`;
  - `bundle.windows.webviewInstallMode: {"type": "downloadBootstrapper"}`;
  - `bundle.windows.nsis: {"installMode": "perMachine", "languages": ["Italian"], "displayLanguageSelector": false}`;
  - `bundle.windows.signCommand: "powershell -NoProfile -ExecutionPolicy Bypass -File ../../scripts/firma.ps1 %1"` (check the exact path base Tauri uses and adjust);
  - `bundle.publisher` `vm technology`, `bundle.shortDescription` `Controllo e ottimizzazione del PC`.
- Create: `scripts/firma.ps1`:
  - parameter: the file path;
  - when the env `VMCC_FIRMA` is not `1`, it writes `Firma non configurata: <file> non firmato.` and exits 0;
  - when it is `1`, it signs with `signtool sign /fd sha256 /tr $env:VMCC_FIRMA_TIMESTAMP /td sha256` plus `$env:VMCC_FIRMA_ARGOMENTI` (the certificate or Azure Artifact Signing arguments, kept in secrets) and exits with signtool's code.
- Create: `packaging/portatile/LEGGIMI.txt` (Italian: what the folder holds, keep `motore\` next to the exe, where the reports go, the WebView2 note, unsigned/SmartScreen) and `packaging/portatile/portatile` (empty marker file).
- Modify: `.github/workflows/app.yml`, job `build-windows`:
  - `npx tauri build` (with bundle);
  - a "Firma" env block reading the optional secrets (`VMCC_FIRMA: ${{ secrets.VMCC_FIRMA }}` and so on);
  - artifacts `vm-clearcheck-installer` (the NSIS setup exe) and `vm-clearcheck-portatile` (a zip of the exe, `motore\`, `portatile` and `LEGGIMI.txt`);
  - a smoke job step: silent install `/S`, check that `C:\Program Files\VM ClearCheck\vm-clearcheck.exe` and `...\motore\clearcheck.ps1` exist, create a fake session file in `%ProgramData%\VM ClearCheck\sessioni\` through the engine (or run `report-diagnosi` with the installed engine), uninstall silently, and assert the ProgramData session still exists and the install folder is gone.
- Modify: `README.md` (sections `Installazione`, `Versione portatile`, `Firma del codice`: which secrets to set to turn signing on).
- Test: the CI steps above, plus a Pester test `tests/Firma.Tests.ps1`: `firma.ps1 senza VMCC_FIRMA esce con 0 e lo dice`.

**Interfaces:**
- Produces:
  - CI artifacts `vm-clearcheck-installer`, `vm-clearcheck-portatile`. The release workflow (Task 6) builds the same two.
  - `scripts/firma.ps1 <file>`.
- Consumes: `packaging/portatile/portatile` (Task 3 marker name `portatile`).

- [ ] **Step 1: Write the failing Pester test for `firma.ps1`, and the CI smoke step (it fails while bundling is off).**
- [ ] **Step 2: Push and confirm it fails.**
- [ ] **Step 3: Implement the config, script, packaging and workflow changes.**
- [ ] **Step 4: Push and confirm `app` and `motore` are green, both artifacts exist, and the smoke step passed.**
- [ ] **Step 5: Commit** (`app: installer NSIS con WebView2, zip portatile, firma pronta`).

---

### Task 5: Updater (Tecnico only, on request)

**Files:**
- Create: `app/src-tauri/src/aggiornamenti.rs`, `app/ui/js/aggiornamenti.js`
- Modify: `app/src-tauri/Cargo.toml` (`tauri-plugin-updater = "2"`, `tauri-plugin-process = "2"`), `main.rs` (register the plugins and commands), `tauri.conf.json`:
  - `plugins.updater.pubkey`: `""` placeholder until Mike generates the key;
  - `plugins.updater.endpoints: ["https://github.com/Mivenner/vm-clearcheck/releases/latest/download/latest.json"]`;
  - `plugins.updater.windows.installMode: "passive"`;
  - `bundle.createUpdaterArtifacts: true`.
  - Capabilities: none added for JS. The updater is driven only from Rust commands.
- Modify: `app/ui/js/schermate-tecnico.js` (a tile `Aggiornamenti`, shown only when `stato.aggiornamenti_disponibili`), `README.md` (section `Aggiornamenti`: `npx tauri signer generate -w <outside the repo>`, put the private key and password in the two GitHub secrets, paste the public key in `tauri.conf.json`).
- Test: unit tests in `aggiornamenti.rs`; vitest `app/test/aggiornamenti.test.js`

**Interfaces:**
- Produces:
  - `StatoApp.aggiornamenti_disponibili: bool` = `modalita == tecnico && !portatile && pubkey_configurata`. `pubkey_configurata` is read from the app config at startup (`!pubkey.trim().is_empty()`).
  - Tauri commands (Rust refuses them when `aggiornamenti_disponibili` is false, with the error `Aggiornamenti non disponibili in questa versione.`):
    - `cerca_aggiornamento() -> { disponibile: bool, versione: string|null, note: string|null }`;
    - `installa_aggiornamento()` downloads, installs, then restarts via tauri-plugin-process.
  - Network or parse errors give `Non riesco a controllare gli aggiornamenti: <motivo>.`
  - UI:
    - button `Cerca aggiornamenti`;
    - result `Hai gia' l'ultima versione (0.3.0).` or `Disponibile la versione X.` with the notes and a button `Installa e riavvia`, which asks for confirmation;
    - both calls are wrapped in `mentreOccupato`.
- Consumes: `StatoApp` (`portatile` from Task 3).

- [ ] **Step 1: Write failing tests:**
  - Rust, pure `fn disponibili(modalita, portatile, pubkey) -> bool`:
    - `cliente_mai`;
    - `portatile_mai`;
    - `senza_chiave_mai`;
    - `tecnico_installato_con_chiave_si`.
  - vitest:
    - `tile_nascosta_senza_aggiornamenti`;
    - `nessun_controllo_senza_clic` (no `cerca_aggiornamento` invoke at startup);
    - `errore_di_rete_mostrato_in_italiano`;
    - `installa_chiede_conferma`.
- [ ] **Step 2: Run** the tests. Expected: FAIL.
- [ ] **Step 3: Implement.** Use the `tauri_plugin_updater::UpdaterExt` API from Rust.
- [ ] **Step 4: Run** the tests. Push, and `app` is green. With an empty pubkey and `createUpdaterArtifacts`, the build must still pass. If Tauri refuses to build updater artifacts without a key, set `createUpdaterArtifacts` from the release workflow only (Task 6) and say so in the report.
- [ ] **Step 5: Commit** (`app: aggiornamenti su richiesta del tecnico`).

---

### Task 6: Release workflow from a tag

**Files:**
- Create: `.github/workflows/release.yml`
- Modify: `README.md` (section `Rilasci`: create the tag `vX.Y.Z` from the GitHub UI (Releases → Draft a new release → choose a tag), the workflow builds a draft, check it and publish)

**Interfaces:**
- Produces:
  - On `push: tags: ['v*']` (and `workflow_dispatch` with a `tag` input), job `windows-2022`, `permissions: contents: write`.
  - Checks that the tag without its `v` equals `tauri.conf.json` `version`; if not, it fails with `La versione del tag (X) non corrisponde a tauri.conf.json (Y).`
  - Runs the full test suites (cargo workspace, vitest).
  - Uses `tauri-apps/tauri-action@v0` with `tagName: ${{ github.ref_name }}`, `releaseName: 'VM ClearCheck ${{ github.ref_name }}'`, `releaseDraft: true`, `includeUpdaterJson: true`.
    - env `TAURI_SIGNING_PRIVATE_KEY`/`_PASSWORD` come from secrets.
    - The signing env comes from secrets, as in Task 4.
    - When the updater secret is missing, it builds without updater artifacts (the step condition is written in the workflow) and the release has no `latest.json`.
  - Then builds the portable zip, as in Task 4, and attaches it with `gh release upload <tag> vm-clearcheck-<version>-portatile.zip --clobber`.
- Consumes: Task 4 packaging, Task 5 updater config.

- [ ] **Step 1: Add the workflow.** Test it with `workflow_dispatch` on a throwaway tag value, using an input `prova: true` that skips the release upload and only builds and checks versions. Run it via `gh api -X POST repos/Mivenner/vm-clearcheck/actions/workflows/release.yml/dispatches -f ref=claude/sharp-dijkstra-68s1o1 -f 'inputs[tag]=v0.3.0' -f 'inputs[prova]=true'`.
- [ ] **Step 2: Confirm the dry run is green, and that a mismatched tag (`v9.9.9`) fails with the Italian message.**
- [ ] **Step 3: Commit** (`ci: rilascio da tag con bozza su GitHub Releases`).

---

### Task 7: Reopening once after the reboot

**Files:**
- Create: `app/src-tauri/src/riapertura.rs`, `app/ui/js/confronto.js`
- Modify: `app/src-tauri/src/avvio.rs` (`pub fn sessione_da_argomenti(args: &[String]) -> Option<String>`: `--confronto <id>`, where the id must match `^\d{8}-\d{6}-[A-Za-z0-9]{4}$`, otherwise None), `comandi.rs` (after a successful `applica`, if the session has `misura_dopo_programmata == true` and the app is not portable, call `programma_riapertura`), `stato.rs` (`StatoApp.confronto: Option<String>`), `main.js` (start on the `confronto` screen when `stato.confronto` is set)
- Test: unit tests in `riapertura.rs` and `avvio.rs`; vitest `app/test/confronto.test.js`

**Interfaces:**
- Produces:
  - `pub fn valore_runonce(exe: &Path, sessione: &str) -> String` returns `"<exe>" --confronto <sessione>` (exe quoted).
  - `#[cfg(windows)] pub fn programma_riapertura(exe: &Path, sessione: &str) -> Result<(), String>` writes `HKCU\Software\Microsoft\Windows\CurrentVersion\RunOnce`, value `VMClearCheckConfronto`. With several sessions only the latest is kept, because the confronto screen shows every pending session.
  - `confronto.js` exports `schermataConfronto(ctx, sessione)`:
    - It polls `{tipo:'sessioni'}` every 15 s for up to 15 minutes. The test injects the timer.
    - While the session lacks `misura_dopo_riavvio`, it shows `Sto completando il confronto dopo il riavvio...` with a progress indicator.
    - When the comparison is ready, it shows the Task 7 (plan 2) before/after view, using the Storico data (`misura_prima_valori`, `misura_dopo_valori`), with `barreConfronto(righeConfronto(...))`.
    - Other sessions that now also have a fresh "dopo" are listed with a link to their comparison.
    - On timeout or an unknown session, it shows `Il confronto non e' ancora pronto: lo trovi nello Storico appena la misura dopo il riavvio sara' completata.` and a button `Apri lo Storico`.
- Consumes: Task 8 (plan 2) storico fields `misura_dopo_riavvio`, `misura_prima_valori`, `misura_dopo_valori`; Task 3 `portatile`.

- [ ] **Step 1: Write failing tests:**
  - `argomento_confronto_valido`;
  - `argomento_confronto_non_valido_ignorato` (`--confronto ../x`, a missing value, an unknown flag);
  - `valore_runonce_tra_virgolette` (a path with spaces);
  - `riapertura_solo_se_misura_programmata_e_non_portatile` (pure decision function `fn da_programmare(sessione_json, portatile) -> bool`);
  - vitest:
    - `confronto_attende_poi_mostra_i_numeri`;
    - `confronto_scaduto_porta_allo_storico`;
    - `sessione_sconosciuta_porta_allo_storico`;
    - `altre_sessioni_pronte_elencate`;
    - `stringhe_ostili_restano_testo`.
- [ ] **Step 2: Run** the tests. Expected: FAIL.
- [ ] **Step 3: Implement.** Use `windows-sys` `RegCreateKeyExW`/`RegSetValueExW` (REG_SZ).
- [ ] **Step 4: Run** `cargo test -p vm-clearcheck` and `npx vitest run`. Push, and `app` is green.
- [ ] **Step 5: Commit** (`app: si riapre dopo il riavvio e completa il confronto`).

---

### Task 8: Items left open from plan 2

**Files:**
- Modify: `crates/motore-client/tests/motore_windows.rs`, `app/ui/js/schermate-cliente.js` (`senzaConfronto`), `crates/nuova-licenza/tests/cli.rs`, `app/ui/js/dom.js`
- Test: the tests named below

**Interfaces:** no new interfaces.

- [ ] **Step 1: Write failing tests or test changes:**
  - (a) In `motore_windows.rs`, gate `report_id_di_sessione_senza_sessione` behind `VMCC_PROVE_CARTELLA_DATI` like the other data-folder tests, or accept the admin error when not admin.
  - (b) In `motore_windows.rs`, `controlla_importata` must back up an existing real `licenze\tecnico.lic` before overwriting it and restore it afterwards, even on failure (drop guard).
  - (c) vitest `senza_confronto_prima_vuota_usa_i_numeri_dopo`: a "prima" measurement with no numeric fields and no penalita falls through to the "dopo" numbers.
  - (d) In `cli.rs`, `emetti_e_mostra_valida` asserts `contains("licenza valida")` and `!contains("NON valida")`.
  - (e) vitest `url_con_barra_rovescia_rifiutato`: `el('img', {src: '\\\\host/x'})` and `{src: '/\\host/x'}` throw (normalize `\` to `/` in `urlSicuro`).
- [ ] **Step 2: Run** the tests locally. The Windows ones run in CI. Expected: FAIL where a fix is needed.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the tests. Push, and `app` and `motore` are green.
- [ ] **Step 5: Commit** (`rimandi del piano 2: prove Windows sicure sul PC del tecnico, confronto e URL`).
