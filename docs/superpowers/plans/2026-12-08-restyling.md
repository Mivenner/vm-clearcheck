# VM ClearCheck 0.5.1 - Restyling grafico - Piano

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** give the UI a modern Windows 11 look that follows the system light/dark theme, with Mike's assistant panel, a stepper in the colloquio and a cleaner "Misuro il PC". Release as 0.5.1.

**Architecture:**
- CSS custom properties hold one light palette and one dark palette (`@media (prefers-color-scheme: dark)`).
- A new module `app/ui/js/assistente.js` builds the two-column layout. The existing screens call it.
- Behaviour and engine calls do not change.

**Tech Stack:** vanilla JS + CSS in `app/ui`, vitest/jsdom tests in `app/test`, Playwright (preinstalled) for screenshots.

**Spec:** `docs/superpowers/specs/2026-12-08-restyling-design.md` (approved; binding).

## Global Constraints

- **No `style` attributes and no `innerHTML`/`outerHTML`/`insertAdjacentHTML`/`document.write`.** Use classes only: `dom.test.js` enforces both rules.
- **Keep these exactly:**
  - the ids `modalita`, `licenza`, `menu`, `avviso-licenza`, `schermo`;
  - `role="status"`, `svg.radar` and `.attesa-frase` in `attesa()`;
  - `aria-pressed` on the answer buttons;
  - the button texts `Avanti`, `Indietro`, `No`.
- **"Si'" becomes "Sì"** in UI JS and UI tests only. Engine and catalog strings stay ASCII.
- **Palette tokens:**

  | Token | Light value | Dark value |
  |---|---|---|
  | `--sfondo` | `#eef3f8` | `#111a2b` |
  | `--sfondo-2` | `#e3ebf4` | `#0e1626` |
  | `--vetro` | `rgba(255,255,255,.72)` | `rgba(28,40,62,.72)` |
  | `--scheda` | `#ffffff` | `#1a2539` |
  | `--bordo` | `rgba(15,40,80,.10)` | `rgba(120,200,255,.14)` |
  | `--testo` | `#14233a` | `#e8f0fb` |
  | `--tenue` | `#5a6b82` | `#9fb0c7` |
  | `--accento` | `#07759c` (scurito per il contrasto AA) | `#38d6ff` |
  | `--accento-tenue` | `rgba(7,117,156,.10)` | `rgba(56,214,255,.12)` |
  | `--sul-accento` | `#ffffff` | `#06202c` |
  | `--ok` | `#1f9d55` | `#3ddc84` |
  | `--errore` | `#c0392b` | `#ff6b6b` |
  | `--ambra` | `#b7791f` | `#f5b942` |

  - Light is the default. Dark goes under `@media (prefers-color-scheme: dark)`.
  - Old names (`--notte`, `--ciano`, …) are removed and their uses migrated.
  - Body font: `"Segoe UI Variable", "Segoe UI", system-ui, sans-serif`.
- **Animations** stay off under `prefers-reduced-motion: reduce`.
- **Never show invented data:** no percentages or per-area states that the engine does not provide.
- **Commits:** every commit ends with the trailer lines given by the controller. Version bump only in Task 5.

## Review Focus

1. **Dark theme contrast:** text on `--accento` buttons must be readable in both themes. Use `--sul-accento`.
2. **Narrow window (< 860px):** the two-column layout must collapse to one column with no horizontal scroll.
3. **Before the measurement,** the assistant summary must show "da misurare", never `undefined` or `NaN`. Covered by a test in Task 2.
4. **Menu `aria-current`** must follow navigation, including passi reached by buttons inside screens and not only from the menu. Covered by a test in Task 1.
5. **Everything was built for the dark background.** Charts (`grafici.js` classes), tables, the colours of warnings and errors, and the radar must stay visible in the light theme. Check in the Task 5 screenshots.

---

### Task 1: Theme tokens, header, segmented menu, progress-bar rename

**Files:**
- Modify:
  - `app/ui/stile.css`;
  - `app/ui/index.html`;
  - `app/ui/js/main.js`;
  - `app/ui/js/schermate-cliente.js` (the `barraAvanzamento` class names, plus the after-open hook).
- Test: `app/test/cliente.test.js` or a new `app/test/barra.test.js`.

**Interfaces:**
- **Produces:** `export function registraDopoApertura(f: (ctx, passo) => void)` in `schermate-cliente.js`. It is called at the end of `apri()`, with a default no-op.
- **`main.js`:** registers a function that sets `aria-current="page"` on the one menu button whose section contains the passo, and removes it from the others. Sections:
  - `tecnico` and `tecnico-*` belong to the home button;
  - `benvenuto`, `misura`, `colloquio`, `piano`, `applico`, `prima-dopo`, `report` belong to "Percorso guidato";
  - `storico` belongs to "Storico".
  - Menu buttons carry `data-sezione="home" | "percorso" | "storico"`.

**Changes:**
- **`index.html`:**
  - The header gets the subtitle span `.barra-sottotitolo` with the text `Controllo e ottimizzazione del PC`, wrapped with the title in `.barra-nome`.
  - The icon sits inside `.barra-icona` with rounded corners.
- **`#modalita`** becomes the licence pill. A `::before` dot uses `--ok` for Casa and Tecnico and `--tenue` for Gratis. Set `data-livello` on `#modalita` in `disegnaBarra`.
- **Progress bar:** `barraAvanzamento` uses `progresso-barra` / `progresso-barra indeterminata` instead of `barra`. Update the CSS to match. `.barra-fondo` and `.barra-riempimento` become `.progresso-fondo` and `.progresso-riempimento`. Grafici's `.barra-prima` and `.barra-dopo` stay as they are.
- **CSS:**
  - **Tokens:** the light and dark palette tokens.
  - **Header:** glass effect with blur and a bottom border.
  - **Menu:** `.menu` is a segmented control, and `[aria-current="page"]` gets the accent background and the `--sul-accento` text colour.
  - **Base styles:** buttons (primary uses the accent; `.secondario` is outlined), `.schermata` as a card (`--scheda`, border, radius 14px, shadow), body background as a gradient from `--sfondo` to `--sfondo-2`.

- [ ] **Step 1: Write failing tests:**
  - `menu_segna_la_sezione_aperta`: Tecnico; `vaiA(ctx,'storico')` puts `aria-current="page"` on Storico only; then `vaiA(ctx,'tecnico-pulizia')` puts it on the home button only.
  - `barra_avanzamento_usa_progresso_barra`: `barraAvanzamento().nodo` has class `progresso-barra`.
  - `badge_ha_data_livello`.
- [ ] **Step 2:** In `app`, run `npm test`. Expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** In `app`, run `npm test`. Expect PASS.
- [ ] **Step 5:** Commit with `feat(ui): tema chiaro/scuro di sistema, barra e menu nuovi`.

### Task 2: Assistant panel and two-column layout

**Files:**
- Create: `app/ui/js/assistente.js`.
- Modify:
  - `app/ui/js/schermate-cliente.js` (benvenuto, misura, colloquio, piano);
  - `app/ui/stile.css`.
- Test: new `app/test/assistente.test.js` and the existing `cliente.test.js`.

**Interfaces:**
- **Produces:**
  - `export const FRASI_ASSISTENTE = { benvenuto, misura, colloquio, piano }`. Each value is one Italian string; use the exact texts below.
  - `export function riepilogoPc(misura)`: returns `[{ voce, valore }]` with the voci `Memoria`, `Disco libero`, `Avvio`, `Punteggio`.
    - With `misura == null`, every `valore` is `'da misurare'`.
    - Otherwise:
      - `Memoria` is `"<ram_totale_gb> GB (usata <ram_usata_pct arrotondato>%)"`;
      - `Disco libero` is `"<spazio_libero_gb> GB"`;
      - `Avvio` is `"<avvio_s arrotondato> s"`.
    - Any field that is missing or not a number gives `'da misurare'` for that voce only.
    - `Punteggio` is filled by the caller (see `conAssistente`).
  - `export function conAssistente(ctx, passo, ...contenuto)`: returns `el('div', { class: 'con-assistente' }, pannello, el('div', { class: 'scheda-principale' }, ...contenuto))`.
    - `pannello` is an `aside.assistente` holding:
      - `img.avatar` (`img/avatar.png`, alt `Mike`);
      - `.assistente-etichetta` with the lines `ASSISTENTE VIRTUALE` and `Mike`;
      - `.fumetto` containing `FRASI_ASSISTENTE[passo]`;
      - a `dl.riepilogo` from `riepilogoPc(ctx.dati?.misuraPrima)`, with `Punteggio` taken from `ctx.dati?.punteggioPrima?.punteggio` as `"<n>/100"` or `'da misurare'`.
- **Exact texts:**
  - `benvenuto`: `Ciao, sono Mike di vm technology. Ti aiuto a capire cosa rallenta questo PC e a sistemarlo, senza toccare i tuoi file.`
  - `misura`: `Sto guardando com'e' messo il computer. Non cambio nulla: guardo soltanto.`
  - `colloquio`: `Dimmi cosa ti da' piu' fastidio: cosi' scelgo le modifiche giuste per te.`
  - `piano`: `Ecco cosa ti propongo. Ogni voce si puo' togliere, e tutto si puo' annullare dallo Storico.`
- **Using it:**
  - The four screens keep their outer `section.schermata.<nome>` and put `conAssistente(...)` inside it.
  - The benvenuto screen drops its old `.mike` block.
  - `.schermata` with `.con-assistente` gets a `max-width` of 1120px.
- **CSS:**
  - `.con-assistente` uses `grid-template-columns: 300px 1fr` with a 20px gap, and becomes one column under 860px.
  - The avatar is cropped with `object-fit: cover` and `object-position: top`, 220px high.
  - The fumetto uses `--accento-tenue`.
  - `.scheda-principale` is a card. In this layout the outer `.schermata` card has no background.

- [ ] **Step 1: Write failing tests:**
  - `riepilogo_senza_misura_da_misurare`: four voci, all `da misurare`.
  - `riepilogo_con_misura` uses the `punteggio.json` fixture `misura`: `Memoria` is `7.9 GB (usata 71%)`, `Disco libero` is `18.6 GB`, `Avvio` is `48 s`.
  - `riepilogo_campo_mancante`.
  - `colloquio_ha_pannello_assistente_con_frase`.
  - `benvenuto_ha_avatar_nel_pannello`.
- [ ] **Step 2:** In `app`, run `npm test`. Expect FAIL.
- [ ] **Step 3:** Implement. Keep all the behaviour tests in `cliente.test.js` green.
- [ ] **Step 4:** In `app`, run `npm test`. Expect PASS.
- [ ] **Step 5:** Commit with `feat(ui): pannello dell'assistente e layout a due colonne`.

### Task 3: Colloquio stepper, answer cards, nav buttons, "Sì"

**Files:**
- Modify:
  - `app/ui/js/schermate-cliente.js` (`schermataColloquio`);
  - `app/ui/stile.css`;
  - every `"Si'"` in `app/ui/js/*.js` (`grep -n "Si'" app/ui/js/*.js`) and in `app/test/*.js`.
- Test: `app/test/cliente.test.js`.

**Interfaces:**
- **Produces:** `export function passiNumerati(totale, attuale)`, where `attuale` is 0-based. It returns `ol.passi` with `totale` items of class `passo`:
  - items with index < `attuale` also get `fatto` and show `✓`;
  - the item at `attuale` gets `ora` and `aria-current="step"` and shows its number;
  - the others show their number.
- **Colloquio layout:**
  - Above the question: `passiNumerati`, then `p.progresso` (text unchanged: `Domanda X di N`), the `h1` and the help text.
  - **Answers:** `button.risposta` cards with a CSS `::before` indicator. The si-no answers get a round indicator, `.opzione` answers a square one. `[aria-pressed="true"]` shows the accent border and `--accento-tenue` background. Hover uses `translateY(-1px)`, which is off under reduced motion.
  - **Navigation:** one `div.azioni.azioni-ai-lati` with `justify-content: space-between`. `Indietro` goes left when `indice > 0`, otherwise an empty spacer. For option questions, `Avanti` goes right. Si-no questions have no `Avanti`, because answering moves on.
- **Answer text:** `"Si'"` becomes `"Sì"` in the UI and its tests.

- [ ] **Step 1: Write failing tests:**
  - `passi_numerati_stati`: `(7, 4)` gives 4 `fatto`, one `ora` with text `5`, and 2 plain items.
  - `colloquio_mostra_i_passi`.
  - `domanda_opzioni_indietro_a_sinistra_avanti_a_destra`: inside `.azioni-ai-lati`, the first child is Indietro and the last is Avanti.
  - `risposta_si_con_accento`: a button with the text `Sì` exists.
- [ ] **Step 2:** In `app`, run `npm test`. Expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** In `app`, run `npm test`. Expect PASS.
- [ ] **Step 5:** Commit with `feat(ui): passi numerati e risposte a schede nel colloquio`.

### Task 4: "Misuro il PC" and the wait component

**Files:**
- Modify:
  - `app/ui/js/attesa.js`;
  - `app/ui/js/schermate-cliente.js` (`schermataMisura`);
  - `app/ui/stile.css`.
- Test: `app/test/attesa.test.js` and `cliente.test.js`.

**Interfaces:**
- **`attesa(titolo, { frasi, aree, grande })`:**
  - When `grande` is true, the radar is 180px with the elapsed-time text centred over it, and the `.attesa` block gets the class `attesa-grande`.
  - `aree` is an optional array of `{ titolo, dettaglio }`, rendered as `ul.aree > li.area` (a dot, the title, a small detail). It is static, with no states.
  - Default calls (without these options) look and behave as today, so every other screen is unchanged.
  - `role="status"`, `svg.radar` and `.attesa-frase` are kept.
- **`schermataMisura`:**
  - Inside `conAssistente`: `p.progresso` with `Passo 2 di 7`, the `h1` `Misuro il PC` and the paragraph `Ci vuole circa un minuto. Non cambio nulla: guardo soltanto.`
  - Then `attesa(..., { grande: true, aree: AREE_MISURA })`.
  - `AREE_MISURA` contains:
    - `Sistema e memoria` / `Windows, processore, RAM`;
    - `Dischi` / `Spazio libero e salute`;
    - `Avvio` / `Programmi che partono con Windows`;
    - `Rete` / `Velocita' e stabilita' della connessione`.
  - The existing thin progress bar stays below.

- [ ] **Step 1: Write failing tests:**
  - `attesa_grande_con_aree`: 4 `li.area` items, class `attesa-grande`, and `svg.radar`, `.attesa-frase` and `[role=status]` still present.
  - `attesa_normale_senza_aree`: no `.aree`.
  - `misura_mostra_le_aree`.
- [ ] **Step 2:** In `app`, run `npm test`. Expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** In `app`, run `npm test`. Expect PASS.
- [ ] **Step 5:** Commit with `feat(ui): schermata Misuro il PC rinnovata`.

### Task 5: Restyle the other screens, lighter images, screenshots, version 0.5.1

**Files:**
- Modify:
  - `app/ui/stile.css` (cards, tables, `.tessere`/`.tessera` incl. the locked state, `.piano` rows, the `grafici` colours, warnings/errors, `.pannello-conferma`, Storico, Sblocca);
  - `app/ui/img/avatar.png`;
  - `app/ui/img/icona.png`;
  - the version files (same set as 0.5.0: `app/src-tauri/Cargo.toml`, `tauri.conf.json`, `app/package.json`, `app/package-lock.json`, `Cargo.lock`, `engine/VMClearCheck.psd1`, `engine/core/Output.ps1`; the test `versione_uguale_in_tutti_i_file` checks them).
- Create: `app/test/anteprima/` is NOT committed. Screenshots go to the scratchpad path given by the controller.

**Changes:**
- **CSS only, with no JS behaviour change.** Every screen should look consistent in both themes.
  - Replace hard-coded dark colours everywhere.
  - Charts: `barra-prima` uses `--tenue`, `barra-dopo.migliorato` uses `--accento`, `grigio` uses a mid grey readable in both themes.
- **Images:**
  - Resize `avatar.png` to 600px wide, keeping the aspect ratio, and save it as optimised PNG. Target under 400 KB; if PNG stays above that, use a high-quality JPEG `avatar.jpg` and update the `src`.
  - Resize `icona.png` to 256×256. Check that `app/src-tauri/icons` is untouched: the bundle icons are separate.
- **Screenshots:**
  - Write a throwaway harness outside the repo. It serves `app/ui`, injects a fake `window.__TAURI__.core.invoke` that answers from `app/test/fixtures/*.json`, and opens the screens.
  - Use Playwright with `colorScheme` set to `light` and to `dark`, viewport 1100×700, `deviceScaleFactor` 1.
  - Capture benvenuto, misura (during the wait), colloquio (an option question), piano, prima-dopo, home tecnico, sblocca and storico, in both themes.
  - Look at every image and fix anything unreadable or broken before committing.
- **Version:** bump to `0.5.1`.

- [ ] **Step 1:** Restyle, resize the images and bump the version.
- [ ] **Step 2:** Run `npm test`, `cargo test --workspace` and `cargo clippy --workspace -- -D warnings`. All must PASS.
- [ ] **Step 3:** Take the screenshots, review them, and fix anything broken.
- [ ] **Step 4:** Commit with `feat(ui): stile nuovo su tutte le schermate, immagini leggere, versione 0.5.1`.
