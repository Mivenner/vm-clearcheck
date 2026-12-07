# VM ClearCheck - App Tauri (piano 2 di 3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Windows desktop app (Tauri 2) that drives the existing PowerShell engine. Cliente mode guides the user with Mike's avatar. Tecnico mode is unlocked by an Ed25519-signed license. Plus the `nuova-licenza` tool that Mike uses to issue licenses.

**Architecture:**
- The engine (`engine/clearcheck.ps1`, already on main, v0.1.0) stays the only code that touches Windows.
- The Rust side does three things:
  - verifies the license (crate `licenza`);
  - builds and runs engine command lines (crate `motore-client`, no Tauri dependency, so it can be tested on Linux);
  - exposes a small allowlist of Tauri commands. Rust, not the UI, decides the mode, the technician's name and which commands are allowed.
- The UI is plain HTML/CSS/ES modules with no bundler (`withGlobalTauri`). All engine strings are rendered with `textContent`. The logic modules are tested with vitest.
- Elevated commands run through UAC (`ShellExecuteExW` with "runas"). Their JSON comes back through a file that the engine writes into its protected data folder (`-Out <guid>`).

**Tech Stack:** Rust 2021 (cargo workspace), Tauri 2.x, ed25519-dalek 2, base64 0.22, serde/serde_json, time 0.3, windows-sys (Win32 Shell/Threading). Node 22 + vitest + jsdom for the UI. PowerShell 5.1/7 + Pester 5 for the engine change. GitHub Actions on windows-2022 and ubuntu-latest.

**Spec:** `docs/superpowers/specs/2026-12-04-vm-clearcheck-design.md` (sections 2, 4, 5.1, 5.5, 5.6, 7, 9, 10). Engine contract: `README.md`, sections "Comandi" and "Busta JSON".

## Global Constraints

- Windows 10 (1809+) and 11, 64 bit. Diritti di amministratore richiesti per applicare (UAC all'avvio delle azioni): the app starts without elevation. Only `applica`, `ripristina`, `report` and `importa-licenza` ask for UAC.
- Solo italiano. Testi chiari per non tecnici in modalita' Cliente. Every UI string and every error shown to the user is in Italian.
- Modalita' Cliente is the default at startup. Tecnico only with a valid license. Licenza scaduta = modalita' Cliente.
- License file `tecnico.lic`: JSON with nome tecnico, id, data di emissione, scadenza, permessi, signed with Ed25519. The app holds only the public key and verifies offline.
- La chiave privata non sta mai nel repository. Le chiavi dell'updater di Tauri: segreto di GitHub Actions, mai nel repository (not used in this plan).
- License lookup: accanto all'eseguibile (chiavetta), then `%ProgramData%\VM ClearCheck\licenze\`. Il nome del tecnico compare nei report, and it is taken from the license, never typed in.
- Engine launched with `-ExecutionPolicy Bypass`, as a separate process: `powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File <motore>\clearcheck.ps1 ...`.
- Cliente mode applies only `sicura` actions, after explicit confirmation. Actions with `annullabile: false` need a second, explicit "non annullabile" confirmation.
- No data leaves the PC. No network calls from the app. CSP allows no remote origins.
- Palette: `#0a1428` (blu notte, background), `#38d6ff` (ciano, accent). Icon `assets/icona.png` (512x512), avatar `assets/avatar.png` (1014x1200).
- Il punteggio non e' mai l'unico dato mostrato: accanto ci sono sempre i numeri.
- App version `0.2.0`. Git identity for commits: Mike Venneri. No pushes to main.
- Out of scope (plan 3): installer, portable zip, WebView2 bootstrap and the offline fallback, updater, code signing, auto-reopen of the app after reboot. The engine's logon task already completes the "dopo" measurement. In this plan the app shows it the next time it is opened.

## Review Focus

1. **Hostile engine strings.** Program names, publishers and service names come from the registry and may contain `<img src=x onerror=...>`. They must appear as literal text. The test lives in Task 6 (`el()` never interprets markup) and Task 8 (programmi rows).
2. **UAC declined or closed.** The user expects to return to the plan screen with "Serve il permesso di amministratore: nessuna modifica fatta.", toggles intact, no crash. Tests in Task 4 (`ErroreMotore::UacRifiutato`) and Task 7 (screen state).
3. **Names with quotes or odd characters.** A cliente name such as `Rossi "Bar" \ & C.\`, a leading `-`, a newline, or more than 80 characters must reach the engine verbatim or be rejected with a clear message. It must never shift arguments. Tests in Task 4 (quoting round-trip and validation).
4. **License edge cases.** Tampered payload, wrong key, expired yesterday, expiring today (still valid), issued in the future, bad base64, file over 16 KB, or empty public key. Each case gives Cliente mode with an Italian reason, never a panic. Tests in Task 2 and Task 5.
5. **Broken engine run.** Missing `powershell.exe`, a missing engine folder, empty or non-JSON stdout, exit 3, or a missing `uscite` file after an elevated run. Each gives an Italian error card, and the UI never freezes during the ~1 minute measurement (commands are async). Tests in Task 4 and Task 7.

---

## File structure

```
Cargo.toml                         workspace: crates/licenza, crates/nuova-licenza, crates/motore-client, app/src-tauri
crates/licenza/src/lib.rs          formato, emetti, verifica, cerca (no I/O outside cerca)
crates/licenza/chiave-pubblica.txt public key, base64 (32 bytes) or empty until Mike generates it
crates/nuova-licenza/src/main.rs   CLI genera-chiavi | emetti | mostra
crates/motore-client/src/lib.rs    re-exports
crates/motore-client/src/comandi.rs    allowlist and argument building, mode enforcement
crates/motore-client/src/quota.rs      Windows command-line quoting
crates/motore-client/src/busta.rs      envelope parsing, exit codes, ErroreMotore
crates/motore-client/src/esegui.rs     trait Esecutore + Windows implementation (cfg(windows))
app/src-tauri/                     Tauri crate: main.rs, stato.rs (license state), comandi.rs (#[tauri::command]s)
app/src-tauri/tauri.conf.json, capabilities/default.json, icons/ (generated from assets/icona.png)
app/ui/index.html, app/ui/stile.css, app/ui/img/avatar.png, app/ui/img/icona.png
app/ui/js/{api,dom,flusso,formato,grafici,schermate-cliente,schermate-tecnico,storico,main}.js
app/test/*.test.js, app/test/fixtures/*.json, app/package.json, app/vitest.config.js
engine/clearcheck.ps1 (modified), tests/Cli.Tests.ps1 (modified), README.md (modified)
.github/workflows/app.yml
```

---

### Task 1: Engine - output through file and license import

**Files:**
- Modify: `engine/clearcheck.ps1` (param block; envelope writing; new `importa-licenza` case)
- Modify: `engine/core/Store.ps1` (two helpers)
- Test: `tests/Cli.Tests.ps1` (or the existing CLI test file, following its pattern)
- Modify: `README.md` (commands table and a short "Uscita su file" paragraph)

**Interfaces:**
- Produces:
  - `-Out <guid>`: when present and matching `^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$`, the full envelope is also written as UTF-8 (no BOM) to `<datadir>\uscite\<guid>.json` after being written to stdout. With an invalid value the command fails with exit 3 and the error `Parametro -Out non valido.` before doing anything.
  - Files in `uscite` older than 1 hour are deleted on every `-Out` write.
  - The `uscite` folder inherits the hardened root ACL (Users: read).
  - New command `importa-licenza -Licenza <path>`, admin only. It accepts a file of at most 16384 bytes that parses as JSON with the string keys `formato`, `licenza` and `firma`. It writes the file to `<datadir>\licenze\tecnico.lic`, replacing any existing one. `dati` = `{ percorso: <destination> }`. The signature is NOT verified here; the app verifies it on read.
  - Rust (Task 4) relies on exactly these names: `uscite`, `licenze`, `tecnico.lic`, `-Out`, `-Licenza`.
- Consumes: `Get-CCDataDir`, `Assert-CCDataDirProtetta`, `Test-CCAdmin`, `Write-CCEnvelope` (engine).

- [ ] **Step 1: Write failing Pester tests** in the CLI test file:
  - `-Out con guid valido scrive la busta anche in uscite`: run `versione -Out <new guid>` with `VMCC_DATA` pointing at the test data dir, following the existing tests' pattern for the data dir. Assert that `uscite\<guid>.json` exists and that its parsed `comando` equals `'versione'` and matches stdout.
  - `-Out non valido esce con 3`: `-Out '..\x'` gives exit 3 and `errori[0]` matches `Parametro -Out non valido`, with no file created.
  - `-Out elimina le uscite vecchie`: a pre-existing `uscite\<other guid>.json` with LastWriteTime 2 hours ago is gone after the run.
  - `importa-licenza senza admin esce con 3` (skipped when the runner is admin, following the existing admin guards).
  - `importa-licenza rifiuta file troppo grande o non JSON`: 16385 bytes gives exit 3; `{"x":1}` gives exit 3. Admin-guarded.
  - `importa-licenza copia in licenze\tecnico.lic`: admin-guarded; the content is identical bytes.
- [ ] **Step 2: Run the tests.** Locally there is no PowerShell, so push the branch and check the `motore` workflow. Expected: the new tests FAIL.
- [ ] **Step 3: Implement.**
  - Add `[string]$Licenza` to the param block.
  - Add `Get-CCCartellaUscite` and `Get-CCCartellaLicenze` to Store.ps1. Each creates its subfolder with the same create-and-check routine already used for the other subfolders of the data root.
  - The `-Out` write happens inside `Write-CCEnvelope`'s caller path, so error envelopes (catch branch) are written too.
- [ ] **Step 4: Push and confirm the `motore` workflow is green** on all 4 jobs (`gh api repos/Mivenner/vm-clearcheck/actions/runs?branch=claude/sharp-dijkstra-68s1o1&per_page=1`).
- [ ] **Step 5: Commit** (`motore: -Out su file nella cartella protetta e comando importa-licenza`).

---

### Task 2: Crate `licenza`

**Files:**
- Create: `Cargo.toml` (workspace, `resolver = "2"`, members listed in File structure; `app/src-tauri` is added in Task 5)
- Create: `crates/licenza/Cargo.toml`, `crates/licenza/src/lib.rs`, `crates/licenza/chiave-pubblica.txt` (empty file)
- Test: unit tests in `crates/licenza/src/lib.rs` (`#[cfg(test)]`)

**Interfaces:**
- Produces (exact names, used by Tasks 3 and 5):
  ```rust
  pub const DIMENSIONE_MAX: u64 = 16384;
  #[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
  pub struct DatiLicenza { pub nome: String, pub id: String, pub emessa: String /* AAAA-MM-GG */,
                           pub scadenza: String /* AAAA-MM-GG */, pub permessi: Vec<String> }
  #[derive(Serialize, Deserialize)]
  pub struct FileLicenza { pub formato: u32 /* = 1 */, pub licenza: String /* base64(JSON di DatiLicenza) */,
                           pub firma: String /* base64(firma Ed25519 dei byte decodificati di `licenza`) */ }
  pub enum ErroreLicenza { Formato(String), Firma, Scaduta(String), NonAncoraValida(String),
                           ChiaveMancante, TroppoGrande }     // impl Display in Italian
  pub fn chiave_pubblica_incorporata() -> Option<[u8; 32]>     // include_str!("../chiave-pubblica.txt"), trim, base64; None if empty or invalid
  pub fn emetti(chiave_privata: &[u8; 32], dati: &DatiLicenza) -> String   // the .lic JSON text
  pub fn verifica(testo: &[u8], chiave: Option<&[u8; 32]>, oggi: time::Date) -> Result<DatiLicenza, ErroreLicenza>
  pub fn cerca(cartella_exe: &Path, cartella_dati: &Path, chiave: Option<&[u8;32]>, oggi: time::Date) -> EsitoRicerca
  pub struct EsitoRicerca { pub licenza: Option<(DatiLicenza, PathBuf)>, pub motivo: Option<String> }
  ```
- Rules:
  - The signature covers the decoded payload bytes exactly; no JSON canonicalization.
  - Valid when `emessa <= oggi + 1 day` and `oggi <= scadenza`, so the license is valid all day on its expiry date.
  - `cerca` tries `<cartella_exe>\tecnico.lic`, then `<cartella_dati>\licenze\tecnico.lic`, and returns the first valid one. When none is valid, `motivo` holds the Display of the first error found. With no files at all, `motivo` = `Nessuna licenza tecnico trovata.`
  - Files over `DIMENSIONE_MAX` give `TroppoGrande` without being read whole.

- [ ] **Step 1: Write failing tests.** Generate keys in the tests with `SigningKey::from_bytes(&[7u8; 32])`.
  - `valida_restituisce_i_dati`
  - `payload_alterato_firma_non_valida`: flip one char of the base64 `licenza`, expect `Firma` or `Formato`.
  - `chiave_sbagliata_firma_non_valida`
  - `scaduta_ieri`: gives `Scaduta`.
  - `scade_oggi_e_valida`
  - `emessa_dopodomani_non_ancora_valida`
  - `base64_rotto_formato`
  - `formato_2_rifiutato`
  - `chiave_mancante`: `verifica(.., None, ..)` gives `ChiaveMancante`, and its Display contains `chiave pubblica`.
  - `cerca_preferisce_accanto_all_exe` (tempdir)
  - `cerca_salta_la_scaduta_e_usa_l_importata`
  - `cerca_file_troppo_grande` (16385 bytes)
  - `cerca_niente_trovato_motivo`
- [ ] **Step 2: Run `cargo test -p licenza`.** Expected: FAIL (not implemented).
- [ ] **Step 3: Implement** `lib.rs`. Use `ed25519_dalek::{SigningKey, VerifyingKey, Signature}` with `verify_strict`, and `base64::engine::general_purpose::STANDARD`.
- [ ] **Step 4: Run `cargo test -p licenza`.** Expected: all PASS. `cargo clippy -p licenza -- -D warnings` is clean.
- [ ] **Step 5: Commit** (`licenza: formato firmato Ed25519, verifica e ricerca`).

---

### Task 3: Tool `nuova-licenza`

**Files:**
- Create: `crates/nuova-licenza/Cargo.toml` (bin `nuova-licenza`), `crates/nuova-licenza/src/main.rs`
- Test: `crates/nuova-licenza/tests/cli.rs` (runs `env!("CARGO_BIN_EXE_nuova-licenza")`)
- Modify: `README.md` (a "Licenze tecnico" section: one-time key generation outside the repo, issuing licenses, committing `chiave-pubblica.txt`)

**Interfaces:**
- Consumes: `licenza::{emetti, verifica, DatiLicenza}` (Task 2).
- Produces the CLI (Italian messages; exit 0 ok, 2 usage/error):
  - `nuova-licenza genera-chiavi --cartella <DIR>`:
    - writes `<DIR>/vmcc-privata.key` (base64 of the 32-byte seed) and `<DIR>/chiave-pubblica.txt`, and prints the public key;
    - refuses with exit 2 if either file exists;
    - refuses if `<DIR>` or any ancestor contains `.git`, with the message `La chiave privata non va mai dentro un repository git.`
  - `nuova-licenza emetti --chiave <file> --nome <testo> [--id <testo>] [--mesi 12] [--permessi a,b] --uscita <file.lic>`:
    - `id` defaults to a random 16-hex string; `emessa` = today; `scadenza` = today + mesi;
    - `--mesi` must be between 1 and 36;
    - `--nome` must be 1-80 chars with no control characters;
    - refuses to overwrite `--uscita`.
  - `nuova-licenza mostra --file <file.lic> [--pubblica <file>]`: prints nome, id, emessa, scadenza and the validity verdict (default key: the embedded one).

- [ ] **Step 1: Write failing integration tests:**
  - `genera_chiavi_crea_i_due_file`
  - `genera_chiavi_non_sovrascrive`
  - `genera_chiavi_rifiuta_dentro_git` (tempdir with `.git` subdir, target = child)
  - `emetti_e_mostra_valida` (`mostra --pubblica` with the generated file; output contains the name and `valida`)
  - `emetti_mesi_fuori_intervallo` (0 and 37 give exit 2)
  - `emetti_non_sovrascrive`
- [ ] **Step 2: Run `cargo test -p nuova-licenza`.** Expected: FAIL.
- [ ] **Step 3: Implement** with plain `std::env::args` parsing (no clap) and `rand_core::OsRng` for the seed and id.
- [ ] **Step 4: Run `cargo test -p nuova-licenza`.** Expected: PASS. Clippy clean.
- [ ] **Step 5: Commit** (`nuova-licenza: chiavi ed emissione licenze`).

---

### Task 4: Crate `motore-client`

**Files:**
- Create: `crates/motore-client/Cargo.toml`, `src/lib.rs`, `src/comandi.rs`, `src/quota.rs`, `src/busta.rs`, `src/esegui.rs`
- Test: `#[cfg(test)]` modules in each file. Windows-only code sits behind `#[cfg(windows)]` and is compiled in CI.

**Interfaces:**
- Produces (used by Task 5):
  ```rust
  pub enum Modalita { Cliente, Tecnico }
  pub enum Richiesta {
      Versione, Domande, ProfiloAuto, Misura, Punteggio, Consigli, Avvio, Programmi, Pulizia, Sessioni,
      Rete { completa: bool }, Monitora { minuti: u32, intervallo: u32 },
      Piano { profilo: PathBuf }, Applica { azioni: Vec<String>, profilo: PathBuf },
      Ripristina { sessione: String, voce: Option<String> },
      Report { sessione: String, cliente: String }, ImportaLicenza { percorso: PathBuf } }
  pub struct Contesto { pub modalita: Modalita, pub tecnico: Option<String> /* from license */ }
  pub fn argomenti(r: &Richiesta, c: &Contesto) -> Result<Vec<String>, ErroreMotore>   // after "-File <script>"
  pub fn richiede_admin(r: &Richiesta) -> bool          // Applica, Ripristina, Report, ImportaLicenza
  pub fn quota_argomento(a: &str) -> String              // CommandLineToArgvW-compatible quoting
  pub fn riga_di_comando(args: &[String]) -> String      // joins quoted args
  #[derive(Deserialize, Serialize, Clone)] pub struct Busta { pub strumento: String, pub versione: Option<String>,
      pub comando: Option<String>, pub ok: bool, pub dati: serde_json::Value,
      pub errori: Vec<String>, pub avvisi: Vec<String> }   // missing arrays -> empty
  pub struct Esito { pub busta: Busta, pub codice: i32 }  // codice 0/1/2/3
  pub enum ErroreMotore { UacRifiutato, PowershellMancante, MotoreMancante(PathBuf), UscitaNonValida(String),
      UscitaMancante, ParametroNonValido(String), NonPermesso(String), Io(String) }   // Display in Italian
  pub fn interpreta(stdout: &[u8], codice: Option<i32>) -> Result<Esito, ErroreMotore>
  pub trait Esecutore { fn esegui(&self, args: &[String], elevato: bool, out_id: Option<&str>) -> Result<Esito, ErroreMotore>; }
  #[cfg(windows)] pub struct EsecutoreWindows { pub script: PathBuf, pub cartella_dati: PathBuf }
  pub fn cartella_dati_predefinita() -> PathBuf  // %ProgramData%\VM ClearCheck (FOLDERID_ProgramData; on non-Windows: env PROGRAMDATA or /tmp/vmcc for tests)
  ```
- Rules enforced by `argomenti` (the UI cannot bypass them):
  - `-Modalita` always comes from `Contesto`.
  - In Cliente mode, `Report` always adds `-Semplice` and an empty `-Tecnico`. All other requests are allowed in both modes: the engine itself filters the plan by `-Modalita`, the full network diagnosis and monitoring are allowed in Cliente when the user reports the internet symptom (spec 9), and `ImportaLicenza` is how a technician unlocks. `NonPermesso` stays in the enum for `Report` with a tecnico name in Cliente mode.
  - In Tecnico mode: `Report` passes `-Tecnico <nome from license>` and `-Cliente <cliente>`.
  - Text values (`cliente`, action ids, `voce`) are rejected with `ParametroNonValido` when they contain control characters, start with `-`, or (for cliente) exceed 80 chars.
  - Action ids must match `^[a-z0-9][a-z0-9._-]{0,79}$`.
  - Session ids follow the engine's `Assert-CCSessionId` pattern (read it in `engine/core/Apply.ps1`).
  - Paths are passed as given.
- `EsecutoreWindows`:
  - Not elevated: `std::process::Command` on `powershell.exe` (`%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe`) with `-NoProfile -NonInteractive -ExecutionPolicy Bypass -File <script>` + args, `CREATE_NO_WINDOW`, stdout captured.
  - Elevated: `ShellExecuteExW` with verb `runas`, `SW_HIDE`, `SEE_MASK_NOCLOSEPROCESS`, params = `riga_di_comando` of the same list plus `-Out <new guid>`. It waits, gets the exit code, then reads `<cartella_dati>\uscite\<guid>.json`. `ERROR_CANCELLED` (1223) gives `UacRifiutato`. A missing file gives `UscitaMancante`.

- [ ] **Step 1: Write failing tests:**
  - `quota.rs`: the cases `""` gives `""` (two quote chars), `a b`, `a"b`, `a\\"b`, `trail\\` (with space), `Rossi "Bar" \ & C.\`. Also a test `round_trip`: a Rust port of the CommandLineToArgvW parsing rules, written inside the test module, parses the output of `riga_di_comando` back and gets the input.
  - `comandi.rs`:
    - `cliente_report_forza_semplice`
    - `cliente_report_ignora_tecnico`
    - `tecnico_report_usa_nome_della_licenza`
      - `modalita_sempre_dal_contesto`
    - `nome_cliente_con_trattino_iniziale_rifiutato`
    - `nome_cliente_con_a_capo_rifiutato`
    - `nome_cliente_81_caratteri_rifiutato`
    - `azione_con_virgola_rifiutata` (a comma would split in the engine)
    - `sessione_non_valida_rifiutata`
    - `richiede_admin_solo_per_i_quattro`
  - `busta.rs`:
    - `busta_valida_codice_1`
    - `stdout_vuoto_uscita_non_valida`
    - `stdout_non_json_uscita_non_valida` (the message includes the first 200 chars)
    - `bom_utf8_accettato`
    - `campi_mancanti_diventano_vuoti`
    - `codice_none_diventa_3`
  - Every `ErroreMotore` Display is Italian. `UacRifiutato` displays exactly `Serve il permesso di amministratore: nessuna modifica fatta.`
- [ ] **Step 2: Run `cargo test -p motore-client`.** Expected: FAIL.
- [ ] **Step 3: Implement.** Use the `windows-sys` features `Win32_UI_Shell`, `Win32_System_Threading`, `Win32_Foundation`, `Win32_UI_WindowsAndMessaging` and `uuid` (v4) for the out id.
- [ ] **Step 4: Run `cargo test -p motore-client`.** Expected: PASS on Linux. `cargo check -p motore-client --target x86_64-pc-windows-msvc` is left to CI (Task 5).
- [ ] **Step 5: Commit** (`motore-client: comandi permessi, quoting, busta, esecuzione con UAC`).

---

### Task 5: Tauri app shell, Rust commands and CI

**Files:**
- Create: `app/src-tauri/{Cargo.toml,build.rs,tauri.conf.json,capabilities/default.json,src/main.rs,src/stato.rs,src/comandi.rs}`, `app/src-tauri/icons/*` (generated with `npx tauri icon ../assets/icona.png`), `app/package.json` (devDeps `@tauri-apps/cli@^2`, `vitest`, `jsdom`), `app/ui/index.html` (placeholder "VM ClearCheck" page loading `js/main.js`), `app/ui/js/main.js` (placeholder)
- Create: `.github/workflows/app.yml`
- Modify: root `Cargo.toml` (add `app/src-tauri` to members)

**Interfaces:**
- Consumes: `licenza::{cerca, chiave_pubblica_incorporata}`, `motore-client::*`.
- `tauri.conf.json`:
  - `productName` `VM ClearCheck`, `version` `0.2.0`, `identifier` `it.vmtechnology.clearcheck`;
  - `app.withGlobalTauri: true`, `build.frontendDist: "../ui"`;
  - one window `principale`, 1100x760, min 900x640, title `VM ClearCheck`;
  - `app.security.csp` = `default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'; connect-src ipc: http://ipc.localhost`;
  - `bundle.active: false` (bundling is plan 3);
  - `bundle.resources`: `{"../../engine/": "motore/"}`.
- Engine path at runtime: `<resource_dir>/motore/clearcheck.ps1`. In `tauri dev` the same mapping applies.
- `capabilities/default.json`: `core:default`, `dialog:allow-open`, `dialog:allow-save`, `opener:allow-open-path` limited to `$PROGRAMDATA/VM ClearCheck/**`. Nothing else.
- Tauri commands (JS names; every one is `async` and runs the engine through `tauri::async_runtime::spawn_blocking`):
  - `stato_app() -> { modalita: "cliente"|"tecnico", tecnico: {nome,id,scadenza}|null, motivo_licenza: string|null, versione: "0.2.0" }`. The license is resolved at startup and on `ricarica_licenza`, with `cartella_exe` = the exe's directory.
  - `ricarica_licenza() -> same as stato_app`
  - `motore(richiesta: {tipo: string, ...campi}) -> Busta`. `tipo` is the snake_case variant name of `Richiesta` (e.g. `"piano"`). The UI sends `profilo` as a JSON object; Rust writes it to `%LOCALAPPDATA%\VM ClearCheck\profilo-<guid>.json` and passes the path. Errors come back as `{ errore: string }`, the Display of `ErroreMotore`.
  - `importa_licenza(percorso: string) -> stato_app`. It runs `Richiesta::ImportaLicenza`, then `ricarica_licenza`.
  - `apri_percorso(percorso: string)`: only paths under `cartella_dati_predefinita()`, otherwise an error.
  - `salva_copia(origine: string, destinazione: string)`: copies a report file chosen by the UI. `origine` must be under `cartella_dati_predefinita()`.
- `app.yml` (on push and pull_request):
  - job `test-linux` (ubuntu-latest): `cargo test -p licenza -p nuova-licenza -p motore-client`, `cargo clippy` on those crates with `-D warnings`, then `npm ci && npm test` in `app/`;
  - job `build-windows` (windows-2022): `cargo test --workspace`, then `npm ci`, `npx tauri build --no-bundle`, and upload an artifact `vm-clearcheck-app` containing `target/release/vm-clearcheck.exe` and the `engine/` folder as `motore/`.

- [ ] **Step 1: Write failing Rust tests** in `stato.rs` (pure function `fn stato_da(esito: EsitoRicerca) -> StatoApp`):
  - `senza_licenza_cliente_con_motivo`
  - `licenza_valida_tecnico_con_nome`
  - `motivo_chiave_mancante_in_italiano`
  - In `comandi.rs`, pure `fn richiesta_da_json(v: serde_json::Value) -> Result<Richiesta, String>`: tests `tipo_sconosciuto_rifiutato`, `campi_mancanti_rifiutati`, `piano_profilo_oggetto_richiesto`.
- [ ] **Step 2: Run** `cargo test -p vm-clearcheck`. It needs the webkit system libs on Linux; if they are missing locally, rely on the CI `build-windows` job. Expected: FAIL.
- [ ] **Step 3: Implement** main.rs, stato.rs and comandi.rs. Generate the icons, then copy `assets/avatar.png` and `assets/icona.png` into `app/ui/img/`.
- [ ] **Step 4: Push and confirm the `app` workflow is green.** The Windows artifact contains `vm-clearcheck.exe` and `motore/clearcheck.ps1`.
- [ ] **Step 5: Commit** (`app: guscio Tauri 2, comandi Rust e CI di build`).

---

### Task 6: UI foundations

**Files:**
- Create: `app/ui/stile.css`, `app/ui/js/{api,dom,formato,flusso}.js`, `app/vitest.config.js` (environment `jsdom`)
- Modify: `app/ui/index.html` (layout: top bar with icon, title and mode badge; `<main id="schermo">`; footer `vm technology`)
- Test: `app/test/{dom,formato,flusso,api}.test.js`

**Interfaces:**
- `dom.js`:
  - `el(tag, attrs = {}, ...figli) -> HTMLElement`: strings become text nodes; attributes are set via `setAttribute`, except `on*` keys, which must be functions and are bound with `addEventListener`. No `innerHTML` anywhere in `app/ui/js` (a test greps for it).
  - `mostra(nodo)` replaces `#schermo`'s children.
- `api.js`: `statoApp()`, `ricaricaLicenza()`, `motore(richiesta)` (throws `Error(errore)` on `{errore}`), `importaLicenza(percorso)`, `apriPercorso(p)`, `salvaCopia(o, d)`, `scegliFile(opzioni)`, `scegliDestinazione(opzioni)`. All of them go through `window.__TAURI__.core.invoke`, or `window.__TAURI__.dialog` for the two dialogs.
- `formato.js`: `byte(n)` (`"1,5 GB"` with Italian decimal comma, units B/KB/MB/GB, base 1024), `durata(ms)` (`"1 min 05 s"`, `"42 s"`), `data(iso)` (`"05/12/2026 14:30"`).
- `flusso.js`:
  - `creaFlusso()` returns `{ stato, vai(passo), avanti(), indietro() }`;
  - Cliente steps in order: `benvenuto, misura, colloquio, piano, applico, prima-dopo, report`;
  - `indietro()` is not allowed from `applico` onward;
  - `vai('storico')` is allowed from any step and remembers the step to return to.
- `stile.css`: CSS variables `--notte: #0a1428`, `--ciano: #38d6ff`. Large readable buttons (min 44px tall), visible `:focus-visible` outline in ciano, `prefers-reduced-motion` disables animations.

- [ ] **Step 1: Write failing tests:**
  - `el_non_interpreta_markup`: `el('td', {}, '<img src=x onerror=alert(1)>')` has `textContent` equal to the input and no `img` child.
  - `el_on_richiede_funzione`: `el('button', {onclick: 'x'})` throws.
  - `nessun_innerHTML_nel_codice`: read every file in `app/ui/js` and assert there is no `innerHTML`/`outerHTML`/`insertAdjacentHTML`.
  - `byte(1610612736) === '1,5 GB'`, `byte(0) === '0 B'`, `durata(65000) === '1 min 05 s'`.
  - Flow: `flusso_avanti_in_ordine`, `indietro_bloccato_da_applico`, `storico_e_ritorno`.
  - `api_motore_errore_diventa_eccezione`: mock `window.__TAURI__.core.invoke` resolving `{errore:'x'}`; expect a rejection with message `x`.
- [ ] **Step 2: Run** `cd app && npx vitest run`. Expected: FAIL.
- [ ] **Step 3: Implement** the four modules, the CSS and the index layout.
- [ ] **Step 4: Run** `npx vitest run`. Expected: PASS.
- [ ] **Step 5: Commit** (`app: basi dell'interfaccia (dom sicuro, formati, flusso)`).

---

### Task 7: Cliente flow screens

**Files:**
- Create: `app/ui/js/schermate-cliente.js`, `app/ui/js/grafici.js`
- Modify: `app/ui/js/main.js` (start: `statoApp()`, then build the flow, then show `benvenuto`)
- Create: `app/test/fixtures/{domande,piano,misura,punteggio,applica,report,sessioni}.json`. These are envelope `dati` shapes derived from the engine code:
  - `Get-CCQuestions` in `engine/core/Catalog.ps1`: `id, testo, aiuto, tipo, etichetta_se_si, opzioni, rileva, suggerimento`;
  - the plan entries (`Get-CCPlan`), the session (`Invoke-CCApply`, `engine/core/Apply.ps1`), `punteggio` (`misura`, `punteggio`, `penalita`) and the `report` dati (`New-CCReport`).

  Read those functions and copy the exact field names. Each fixture includes one hostile string `<b>x</b>`.
- Test: `app/test/cliente.test.js`, `app/test/grafici.test.js`

**Interfaces:**
- Consumes: `api.js`, `dom.js`, `formato.js`, `flusso.js` (Task 6); engine commands through `motore({tipo})`.
- `schermate-cliente.js` exports `schermata(passo, ctx)`, where `ctx = { flusso, stato, dati: {} }` is a mutable session state: `misuraPrima`, `profilo`, `piano`, `scelte: Set`, `sessione`, `punteggioPrima`, `punteggioDopo`, `report`. Steps:
  - **benvenuto**: avatar image (`img/avatar.png`, alt `Mike`) and the speech bubble `Ciao, sono Mike di vm technology. Ti aiuto a capire cosa rallenta questo PC e a sistemarlo, senza toccare i tuoi file.` Buttons: `Iniziamo` and a small `Storico`.
  - **misura**: `motore({tipo:'punteggio'})` with an animated bar driven by time, filling to 95% over 70 s and to 100% when the call resolves. Text: `Sto misurando il PC (circa un minuto)...`.
  - **colloquio**: one question per screen from `motore({tipo:'domande'})`. Answer buttons: `Si'` / `No` for `tipo: 'si-no'`, otherwise one button per `opzioni` entry, using the shape the fixture shows. The answer suggested by `suggerimento` is highlighted with the note `(rilevato automaticamente)`. Shows progress `Domanda 3 di 8`. Builds `profilo = { etichette:[...], sintomi:[...] }` the way `Read-CCProfiloCli` expects.
  - **piano**: `motore({tipo:'piano', profilo})`. One row per entry with titolo, spiegazione and a toggle, all on by default; pulizia rows also show `byte(byte)` and the file count. Button `Applica le modifiche scelte (N)`, disabled at N=0.
    - If any chosen entry has `annullabile === false`, a confirmation panel first lists those entries with `Queste azioni non si possono annullare:` and needs the button `Ho capito, procedi`.
    - Then `applico` runs `motore({tipo:'applica', azioni:[...ids], profilo})`.
    - On rejection whose message is the UAC message, return to `piano` with the toggles intact and the message shown in an alert box.
    - If `profilo.sintomi` contains the internet symptom (use the id that `engine/catalog/domande.json` defines for "internet che si blocca"), the screen also shows a card `Controllo approfondito di internet` with the buttons `Diagnosi completa` (`rete {completa:true}`) and `Controlla per 5 minuti` (`monitora {minuti:5, intervallo:30}`), and their results in a list with stato OK/WARN/CRIT.
  - **applico**: indeterminate animated bar and `Creo un punto di ripristino e applico le modifiche...`. On success it stores the `sessione`, then calls `motore({tipo:'punteggio'})` for `punteggioDopo`.
  - **prima-dopo**: two score numbers (prima → dopo) and `grafici.barreConfronto(righe)` for RAM usata, processi, programmi all'avvio, servizi automatici and spazio libero. Every bar has its number. Failed actions (session voci with `esito !== 'fatto'`) are listed in amber. If the session says the "dopo" needs a reboot, it adds the note `Il tempo di avvio si confronta dopo il prossimo riavvio.`
  - **report**: `motore({tipo:'report', sessione: id, cliente: ''})`, then buttons `Apri il report` (`apriPercorso(html)`) and `Salva una copia...` (`scegliDestinazione` then `salvaCopia`).
- `grafici.js`: `barreConfronto(righe: [{etichetta, prima, dopo, unita, meglio: 'meno'|'piu'}]) -> SVGElement`. Bars are scaled to the row max, value labels are text nodes, and the "dopo" bar is ciano if it improved, otherwise grey.

- [ ] **Step 1: Write failing tests** with `invoke` mocked from the fixtures:
  - `benvenuto_mostra_avatar_e_saluto`
  - `colloquio_una_domanda_per_schermata`
  - `colloquio_evidenzia_suggerimento`
  - `colloquio_costruisce_profilo` (answers yes to stampa gives `etichette` containing `stampa`)
  - `piano_toggle_cambia_conteggio`
  - `piano_non_annullabile_chiede_conferma`: with the toggle on for an `annullabile:false` entry, clicking apply shows the panel and does not call `applica` until `Ho capito, procedi`.
  - `piano_uac_rifiutato_torna_al_piano_con_scelte`
  - `piano_errore_motore_mostra_messaggio` (any other rejection: message shown, no crash)
  - `piano_sintomo_internet_mostra_controllo_rete` (and absent without the symptom)
  - `prima_dopo_mostra_numeri_accanto_al_punteggio`
  - `stringhe_ostili_restano_testo` (piano title `<b>x</b>` gives no `b` element)
  - `grafici_etichette_numeriche`
  - `grafici_peggioramento_grigio`
- [ ] **Step 2: Run** `npx vitest run`. Expected: FAIL.
- [ ] **Step 3: Implement** `schermate-cliente.js`, `grafici.js` and the `main.js` wiring.
- [ ] **Step 4: Run** `npx vitest run`. Expected: PASS.
- [ ] **Step 5: Commit** (`app: percorso Cliente con avatar, colloquio, piano, prima/dopo e report`).

---

### Task 8: Tecnico mode, license import and Storico

**Files:**
- Create: `app/ui/js/schermate-tecnico.js`, `app/ui/js/storico.js`
- Modify: `app/ui/js/main.js` (mode badge, menu), `app/ui/index.html` (nav area)
- Create: `app/test/fixtures/{avvio,programmi,pulizia,rete,consigli}.json`, derived from `engine/modules/*.ps1` as in Task 7
- Test: `app/test/tecnico.test.js`, `app/test/storico.test.js`
- Modify: `README.md` (an "App" section: how to run from the CI artifact, the modes, the license, where data lives)

**Interfaces:**
- Consumes: Tasks 6-7 modules; `importaLicenza`, `ricaricaLicenza`; the `sessioni` and `ripristina` commands.
- Top bar badge: `Cliente` or `Tecnico: <nome> (fino al <scadenza>)`.
  - In Cliente mode the badge offers `Sblocca modalita' Tecnico...`: `scegliFile({filters:[{name:'Licenza', extensions:['lic']}]})`, then `importaLicenza`. On failure it shows `motivo_licenza`.
  - At startup in Cliente mode with a `motivo_licenza` other than "Nessuna licenza tecnico trovata.", show the reason in a small notice. This covers an expired or invalid license next to the exe.
- `schermate-tecnico.js`: a Tecnico home with tiles. Each tile calls its engine command and renders a sortable table (click on a header sorts) of the `dati`:
  - `Misura e punteggio` (`punteggio`, with penalita listed);
  - `Servizi e piano completo` (`piano` with `profilo` from a quick checkbox form of the profile tags; all levels shown with a `livello` column; same apply and confirmation logic as Task 7, reusing its functions rather than copying them);
  - `Avvio` (`avvio`);
  - `Programmi` (`programmi`);
  - `Pulizia` (`pulizia`, with sizes);
  - `Rete` (`rete` with a `Diagnosi completa` checkbox for `completa`, and `Monitora` with minuti/intervallo inputs, defaults 5 / 30);
  - `Consigli` (`consigli`);
  - `Report` (form: `Cliente` text, max 80, with `Tecnico` shown read-only from the license; then `report` and the same open / save buttons as Task 7);
  - `Storico`.
- `storico.js` (available in both modes, from the Benvenuto link and the Tecnico tile):
  - Lists the `sessioni` newest first with date, description and the number of voci. Voci that are not annullabili are marked `non annullabile`.
  - Per session: `Annulla tutta la sessione` (`ripristina {sessione}`).
  - Per voce: `Annulla` (`ripristina {sessione, voce}`), hidden for non-annullabile voci.
  - Each action first asks for confirmation: `Vuoi annullare ...? Il PC torna come prima per queste voci.` (Si'/No).
  - Sessions whose "dopo" measurement completed after a reboot show `Confronto dopo il riavvio disponibile` and open the prima-dopo view (Task 7 `grafici`) for that session.

- [ ] **Step 1: Write failing tests:**
  - `badge_tecnico_mostra_nome_e_scadenza`
  - `cliente_vede_avviso_licenza_scaduta`
  - `importa_licenza_aggiorna_badge` (mocked `importa_licenza` returns the tecnico state)
  - `tabella_programmi_ordinabile`
  - `programmi_nome_ostile_resta_testo`
  - `report_tecnico_nome_non_modificabile`
  - `report_cliente_oltre_80_rifiutato_prima_di_chiamare`
  - `storico_marca_non_annullabili`
  - `storico_annulla_voce_chiede_conferma` (no `ripristina` call before Si')
  - `storico_dopo_riavvio_apre_confronto`
- [ ] **Step 2: Run** `npx vitest run`. Expected: FAIL.
- [ ] **Step 3: Implement** the two modules and the main.js and README changes.
- [ ] **Step 4: Run** `npx vitest run` and push. Expected: PASS locally and the `app` workflow is green.
- [ ] **Step 5: Commit** (`app: modalita' Tecnico, import licenza e storico con ripristino`).
