# VM ClearCheck 0.5.0 - Tre livelli (Gratis, Casa, Tecnico) - Piano

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** the signed licence decides one of three levels (Gratis, Casa, Tecnico). The app shows each level's tiles and a "Sblocca di piu'" screen. Release as 0.5.0.

**Architecture:**
- The `licenza` crate gains `Livello` and finds the best valid licence among `tecnico.lic` and `casa.lic`.
- The engine gains the modality `casa`:
  - in the plan, Casa allows `sicura` actions plus `avanzata` actions of a fixed module list;
  - imported licences are saved under a file name chosen by level.
- The app state exposes `livello`. The UI reuses the Tecnico screens: the home shows each tile unlocked or locked by level.

**Tech Stack:**
- PowerShell 5.1 + Pester 5, Windows CI only;
- Rust: crates `licenza`, `nuova-licenza`, `motore-client`, app `app/src-tauri`;
- JS + vitest/jsdom in `app/test`.

**Spec:** `docs/superpowers/specs/2026-12-08-livelli-licenza-design.md` (approved; Casa costs 29,90 €).

## Global Constraints

- **Language:**
  - All user-visible text is in Italian, plain language for non-experts.
  - Engine and Rust strings use ASCII apostrophes (`e'`, `piu'`), as the existing code does.
- **Licence format:**
  - Stays `formato: 1`, with no new fields.
  - The level comes only from `permessi`. If `permessi` contains `"casa"` and does not contain `"tecnico"`, the level is Casa. Every other valid licence is Tecnico, including empty `permessi`, so already-issued licences keep working.
- **Level names, exact strings everywhere:** `"gratis"`, `"casa"`, `"tecnico"`. Level order: tecnico > casa > gratis.
- **Casa modules** (avanzata allowed in Casa): `prestazioni`, `riparazione`, `ssd`, `avvio`, `pulizia`, `programmi`.
- **Licence file names:** `tecnico.lic` and `casa.lic`, both searched next to the exe and in `<dati>/licenze`.
- **No prices in the app.** Prices live on the shop page.
- **Shop links:**
  - The ids are `negozio-casa` and `negozio-tecnico`. Their URLs are empty constants until Mike opens the shop.
  - An empty URL means "not available": `url_link` returns `None`, and the UI hides the buy buttons.
- **No network calls, no telemetry, no machine binding** (spec, anti-goals).
- **Engine:**
  - PS 5.1 syntax only: no `??` and no ternary.
  - In Pester, values used inside `InModuleScope` go through `-Parameters`.
- **UI:** CSP forbids `style` attributes, so use classes only.
- **Version:** `0.5.0` in `app/src-tauri/Cargo.toml`, `tauri.conf.json`, `package.json`, `package-lock.json` and `Cargo.lock`. The existing test `versione_uguale_in_tutti_i_file` checks it.

## Review Focus

1. **An old licence with `permessi: []` or `["tecnico"]` must still give Tecnico.** Covered by tests in Task 1.
2. **A valid Casa licence plus an expired Tecnico licence gives Casa, with no warning banner** (`motivo_licenza: None`). Covered by tests in Tasks 1 and 5.
3. **A Casa licence saved as `tecnico.lic` next to the exe gives Casa**, because the level comes from the content and not from the file name. Covered by a test in Task 1.
4. **Importing a Casa licence while a Tecnico one is installed does not overwrite the Tecnico file.** It goes to `casa.lic`. Covered by tests in Tasks 3 and 4.
5. **In Casa, applying an `avanzata` action of module `rete` or `impostazioni` is refused**, because it is not in the plan. Covered by a test in Task 3.

## Rulings

- The passo ids stay `tecnico-*`, because they are internal and the users never see them. Only the titles change by level.
- Spec section 4 says the holder's name appears "nell'app e nei report". In Casa the name appears in the app badge, and the report stays the simple one (`-Semplice`). Putting a name on the simple report would need a report-engine change, and a Casa user is not a technician. If this ruling is wrong, it is a small follow-up.

---

### Task 1: `Livello` in the `licenza` crate and search across the four files

**Files:**
- Modify: `crates/licenza/src/lib.rs`

**Interfaces:**
- Produces:
  - `pub enum Livello { Casa, Tecnico }`, deriving `Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord`, declared Casa first so that `Tecnico > Casa`;
  - `impl Livello { pub fn testo(self) -> &'static str }` returning `"casa"` or `"tecnico"`, and `pub fn nome_file(self) -> &'static str` returning `"casa.lic"` or `"tecnico.lic"`;
  - `pub fn livello_di(d: &DatiLicenza) -> Livello`;
  - `cerca(...)` keeps its signature and returns the highest-level valid licence. When there is none, it returns the motivo of the first error found.

- [ ] **Step 1: Write the failing tests** in the existing `tests` module:
  - `livello_da_permessi`:
    - `[]` gives Tecnico;
    - `["tecnico"]` gives Tecnico;
    - `["casa"]` gives Casa;
    - `["casa","tecnico"]` gives Tecnico;
    - `["altro"]` gives Tecnico.
  - `cerca_preferisce_tecnico_a_casa`: a valid Casa licence in `<exe>/casa.lic` and a valid Tecnico one in `<dati>/licenze/tecnico.lic` give Tecnico.
  - `cerca_tecnico_scaduta_ripiega_su_casa`: an expired Tecnico in `<exe>/tecnico.lic` and a valid Casa in `<dati>/licenze/casa.lic` give Casa and `motivo == None`.
  - `cerca_casa_salvata_come_tecnico_lic`: a Casa licence written to `<exe>/tecnico.lic` gives `livello_di == Casa`.
  - The existing `cerca_*` tests still pass unchanged.
- [ ] **Step 2:** Run `cargo test -p licenza`. Expected: FAIL, because `Livello` is not defined.
- [ ] **Step 3: Implement.**
  - Candidates, in this order:
    1. `exe/tecnico.lic`
    2. `dati/licenze/tecnico.lic`
    3. `exe/casa.lic`
    4. `dati/licenze/casa.lic`
  - Verify every existing file. Keep the first valid licence with the highest level, compared with `livello_di`. Record the first error.
  - Update the doc comment of `cerca`.
- [ ] **Step 4:** Run `cargo test -p licenza`. Expected: PASS.
- [ ] **Step 5:** Commit with `feat(licenza): livello Casa/Tecnico e ricerca della licenza migliore`.

### Task 2: `--livello` in `nuova-licenza`

**Files:**
- Modify: `crates/nuova-licenza/src/main.rs`

**Interfaces:**
- Consumes: nothing new. The tool writes `permessi` itself.

**Behaviour:**
- `emetti` accepts `--livello casa|tecnico`.
- `casa` means `permessi = ["casa"]` and `scadenza = "2099-12-31"`.
- `tecnico` means `permessi = ["tecnico"]` and `mesi` as given, default 12.
- `--livello` together with `--permessi` is an error. `--livello casa` together with `--mesi` is also an error. Both errors use Italian messages.
- Any other value gives the error `--livello vuole casa o tecnico.`
- Add `[--livello casa|tecnico]` to `USO`.

- [ ] **Step 1: Write the failing tests:**
  - `livello_casa_senza_scadenza_vicina`: the issued licence has `permessi == ["casa"]` and `scadenza == "2099-12-31"`.
  - `livello_tecnico_dodici_mesi`.
  - `livello_e_permessi_insieme_errore`.
  - `livello_casa_e_mesi_insieme_errore`.
  - `livello_sconosciuto_errore`.

  Reuse the test helpers already in the file. If emission is not testable as it stands, extract the pure function `fn dati_da_opzioni(o: &HashMap<String,String>, oggi: Date) -> Esito<DatiLicenza>` and test that.
- [ ] **Step 2:** Run `cargo test -p nuova-licenza`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `cargo test -p nuova-licenza`. Expected: PASS.
- [ ] **Step 5:** Commit with `feat(nuova-licenza): opzione --livello casa|tecnico`.

### Task 3: Engine, modality `casa` and import by level

**Files:**
- Modify:
  - `engine/core/Catalog.ps1` (`Get-CCPlan`, new `$script:CCModuliCasa`);
  - `engine/core/Store.ps1` (`Import-CCLicenza`);
  - `engine/clearcheck.ps1` (`-Modalita` check, new `[string]$Livello = 'tecnico'` param, the `importa-licenza` branch).
- Test:
  - `tests/Catalog.Tests.ps1`;
  - the Pester file that already covers `Import-CCLicenza` (find it with `grep -l Import-CCLicenza tests/*.ps1`);
  - `tests/Cli.Tests.ps1`.

**Interfaces:**
- Produces:
  - `$script:CCModuliCasa = @('prestazioni','riparazione','ssd','avvio','pulizia','programmi')`;
  - `Get-CCPlan -Modalita` with `ValidateSet('cliente','casa','tecnico')`. In `casa` an action passes if `livello -eq 'sicura'` or its `modulo` is in `CCModuliCasa`. Plan sources receive `'casa'` as `$Modalita`. Check every plan source in `engine/modules/*.ps1` for `-eq 'tecnico'` comparisons, and decide case by case whether Casa should behave like tecnico for that module: yes for the Casa modules, no otherwise.
  - `Import-CCLicenza -Percorso <p> [-Nome 'tecnico.lic'|'casa.lic']`, default `'tecnico.lic'`. Any other name throws.
  - CLI: `-Modalita casa` is accepted, and `importa-licenza -Livello casa|tecnico` maps to `-Nome "$Livello.lic"`. Any other `-Livello` throws `Livello non valido: '<x>' (usare casa o tecnico).` inside the try block, as `-Fase` already does.

- [ ] **Step 1: Write the failing Pester tests:**
  - `Get-CCPlan in casa include avanzata di prestazioni e riparazione`.
  - `Get-CCPlan in casa esclude avanzata di rete e impostazioni`.
  - `Get-CCPlan in casa include tutte le sicure`.
  - `Import-CCLicenza -Nome casa.lic scrive casa.lic e lascia tecnico.lic`.
  - `Import-CCLicenza -Nome altro.lic lancia`.
  - CLI: `-Modalita casa` is accepted, and `-Livello pippo` gives an error envelope with the Italian message.
- [ ] **Step 2:** Push to the branch and check that workflow "Motore" fails on the new tests. Pester runs only on Windows CI; locally `/opt/pwsh/pwsh` may be used only for syntax checks.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Workflow "Motore" is green.
- [ ] **Step 5:** Commit with `feat(motore): modalita' casa e licenza importata per livello`.

### Task 4: `motore-client`, `Modalita::Casa` and the level on import

**Files:**
- Modify: `crates/motore-client/src/comandi.rs`

**Interfaces:**
- Produces:
  - `Modalita::{Cliente, Casa, Tecnico}`. `Casa` is passed as `-Modalita casa`.
  - Reports in Casa push `-Semplice`, never `-Tecnico`.
  - `Richiesta::ImportaLicenza { percorso: PathBuf, livello: String }` passes `-Livello <livello>`. Builder validation: `livello` must be `"casa"` or `"tecnico"`, otherwise `ErroreMotore::ParametroNonValido("livello della licenza non valido.")`.
  - `richiede_admin` does not change.

- [ ] **Step 1: Write the failing tests:**
  - `casa_passa_modalita_casa`.
  - `report_in_casa_e_semplice`: contains `-Semplice` and does not contain `-Tecnico`.
  - `importa_licenza_passa_livello`.
  - `importa_licenza_livello_non_valido`.
  - Update every existing test that builds `ImportaLicenza` to add `livello: "tecnico".into()`.
- [ ] **Step 2:** Run `cargo test -p motore-client`. Expected: FAIL.
- [ ] **Step 3:** Implement. If the JSON path that turns UI requests into `Richiesta` can build `ImportaLicenza`, keep it refused there: that path builds it only through `importa_licenza`.
- [ ] **Step 4:** Run `cargo test -p motore-client`. Expected: PASS.
- [ ] **Step 5:** Commit with `feat(motore-client): modalita' Casa e livello nell'importazione`.

### Task 5: App state with `livello`, contesto, updates and shop links

**Files:**
- Modify:
  - `app/src-tauri/src/stato.rs`;
  - `app/src-tauri/src/comandi.rs`;
  - `app/src-tauri/src/aggiornamenti.rs`.
- Check: `app/src-tauri/src/fallback.rs` (it uses `stato.contesto()` and should need no change).

**Interfaces:**
- Consumes: `licenza::{Livello, livello_di}` from Task 1, and `Modalita::Casa` and `ImportaLicenza { percorso, livello }` from Task 4.
- Produces, in `StatoApp`:
  - `livello: &'static str`, one of `"gratis" | "casa" | "tecnico"`;
  - `intestatario: Option<Tecnico>`, with the holder of a Casa or Tecnico licence;
  - `modalita` stays: `"tecnico"` only for the Tecnico level, `"cliente"` otherwise;
  - `tecnico` stays `Some` only for the Tecnico level;
  - `negozio: bool`, true when both shop URLs are non-empty.
- Produces, elsewhere:
  - `contesto()`: Tecnico gives `Modalita::Tecnico` with the name, Casa gives `Modalita::Casa` with `tecnico: None`, Gratis gives `Modalita::Cliente`;
  - `disponibili(livello: &str, portatile, pubkey)` is true for `"casa"` and `"tecnico"`;
  - `importa_licenza` takes the level from the `DatiLicenza` that `licenza_importabile` returns, and passes `livello_di(&d).testo()`;
  - `LINK` gains `("negozio-casa", NEGOZIO_CASA)` and `("negozio-tecnico", NEGOZIO_TECNICO)`, with `const NEGOZIO_CASA: &str = "";` and `const NEGOZIO_TECNICO: &str = "";`, each with a comment saying Mike fills it in when the shop opens;
  - `url_link` returns `None` for an empty URL.

- [ ] **Step 1: Write the failing tests** (update the existing ones that build `StatoApp`):
  - `stato_casa`: `livello == "casa"`, `modalita == "cliente"`, `tecnico == None`, `intestatario` set, and `contesto().modalita == Modalita::Casa`.
  - `stato_tecnico_invariato`: an old licence with `permessi: []` gives `livello "tecnico"`.
  - `stato_gratis`.
  - `aggiornamenti_anche_in_casa`.
  - `url_link_negozio_vuoto_e_none`.
  - `cerca_licenza_in_tecnico_scaduta_e_casa_valida`: livello casa and `motivo_licenza == None`.
- [ ] **Step 2:** Run `cargo test -p vm-clearcheck`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `cargo test --workspace` and `cargo clippy --workspace -- -D warnings`. Expected: PASS and no warnings.
- [ ] **Step 5:** Commit with `feat(app): livello Gratis/Casa/Tecnico nello stato dell'app`.

### Task 6: UI, tiles by level, the bar and the "Sblocca di piu'" screen

**Files:**
- Create: `app/ui/js/sblocca.js`.
- Modify:
  - `app/ui/js/main.js`;
  - `app/ui/js/schermate-tecnico.js` (`TESSERE`, `schermataHome`, back-button titles);
  - `app/ui/js/aggiornamenti.js`;
  - `app/ui/js/confronto.js`;
  - `app/ui/js/flusso.js`;
  - `app/ui/stile.css`.
- Test:
  - `app/test/tecnico.test.js`;
  - `app/test/flusso.test.js`;
  - new `app/test/sblocca.test.js`.

**Interfaces:**
- Consumes: `stato.livello`, `stato.intestatario`, `stato.negozio` from Task 5, and the existing `apriLink(id)` and `importaLicenza` / `scegliFile`.
- Produces:
  - `export const livello = (stato) => stato?.livello ?? 'gratis'`, put in `formato.js` or a small shared module;
  - each `TESSERE` item gains `livello: 'casa' | 'tecnico'`:
    - `casa`: Avvio, Programmi, Pulizia, Prestazioni, Salute dischi, Ripara Windows, Passaggio a SSD, Storico, and Aggiornamenti;
    - `tecnico`: all the rest.

**Behaviour:**
- **Home `tecnico`:**
  - The title is `Home tecnico` for Tecnico and `Strumenti` for Casa.
  - Tiles above the user's level appear disabled, with the note `Disponibile con Tecnico`.
- **Home screen and back button:** every place that decides the home (`casa()` in main.js and confronto.js, the `Home tecnico` buttons) uses the level:
  - Gratis goes to `benvenuto`;
  - Casa and Tecnico go to `tecnico`;
  - the button text is `Strumenti` for Casa.
- **Bar:**
  - The badge reads `Gratis`, `Casa: <nome>`, or `Tecnico: <nome> (fino al <data>)`.
  - Below Tecnico the button reads `Sblocca di piu'...` and goes to the passo `sblocca`. It replaces `Sblocca modalita' Tecnico...`.
- **Screen `sblocca`** (`sblocca` added to `FUORI_SEQUENZA` in flusso.js):
  - a short comparison of the three levels, taken from spec section 3 without prices;
  - the buttons `Compra Casa` and `Compra Tecnico`, shown only when `stato.negozio`, which call `apriLink('negozio-casa' | 'negozio-tecnico')`;
  - the button `Ho gia' una licenza` runs the current `sblocca(ctx)` import logic, moved or exported from main.js;
  - after a successful import, the user goes to the new level's home.

- [ ] **Step 1: Write the failing tests:**
  - `home casa mostra Strumenti e blocca Registro`: the Registro tile is disabled with `Disponibile con Tecnico`.
  - `home tecnico tutte attive`.
  - `badge gratis/casa/tecnico`.
  - `sblocca senza negozio nasconde Compra`.
  - `sblocca con negozio chiama apriLink negozio-casa`.
  - `flusso accetta sblocca`.
  - Update the fixtures and mocks of `statoApp` to include `livello`.
- [ ] **Step 2:** In `app`, run `npm test`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** In `app`, run `npm test`. Expected: PASS.
- [ ] **Step 5:** Commit with `feat(ui): livelli Gratis/Casa/Tecnico e schermata Sblocca di piu'`.

### Task 7: Docs and version 0.5.0

**Files:**
- Modify:
  - `README.md`;
  - version files (see Global Constraints);
  - `docs/superpowers/specs/2026-12-04-vm-clearcheck-design.md` (one line in section 10 pointing to the new spec).

**README changes:**
- **New section "Livelli":**
  - the table from spec section 3, without the price row;
  - "Prezzi e acquisto: in arrivo".
- **"Privacy" section:** add one sentence saying the purchase data (name and email) is handled by the shop and by Mike only to send the licence, and that the app still sends nothing.
- **Licence instructions for Mike:** `nuova-licenza emetti --livello casa|tecnico`.

- [ ] **Step 1:** Bump the version to 0.5.0 in all the files. Run `cargo test -p vm-clearcheck versione` and expect PASS.
- [ ] **Step 2:** Edit the README.
- [ ] **Step 3:** Run `cargo test --workspace` and, in `app`, `npm test`. Both should PASS.
- [ ] **Step 4:** Commit with `docs: livelli e versione 0.5.0`.

### Task 8: Release hygiene, from the Smart App Control review

These are the parts of the external checklist that apply today. Signing the scripts and dropping `-ExecutionPolicy Bypass` wait for a real certificate (SignPath): they belong to the signing work, not to this plan.

**Files:**
- Modify:
  - `packaging/portatile/LEGGIMI.txt`;
  - `engine/VMClearCheck.psd1` (`ModuleVersion`);
  - `app/src-tauri/src/stato.rs` (the test `versione_uguale_in_tutti_i_file`);
  - `.gitignore`.

**Changes:**
- **LEGGIMI.txt:** new section "Prima di estrarre", placed before "Come si usa". In plain Italian it says that on a zip downloaded from the internet Windows can block the files, so before extracting: right-click the zip, choose Proprieta', tick "Sblocca", then OK. Or, in PowerShell: `Unblock-File .\vm-clearcheck-<versione>-portatile.zip`.
- **`ModuleVersion`:** set it to `'0.5.0'`. Extend `versione_uguale_in_tutti_i_file` to read `engine/VMClearCheck.psd1` with `include_str!` and assert that it contains `ModuleVersion     = '<VERSIONE>'`. Match the existing spacing, or use a whitespace-tolerant check.
- **`.gitignore`:** add `dist/` and `*.zip`.

- [ ] **Step 1:** Extend the test. Run `cargo test -p vm-clearcheck versione`. Expected: FAIL, because the psd1 says 0.1.0.
- [ ] **Step 2:** Make the edits.
- [ ] **Step 3:** Run `cargo test -p vm-clearcheck versione`. Expected: PASS.
- [ ] **Step 4:** Commit with `chore: LEGGIMI con lo sblocco dello zip, versione del modulo allineata`.
