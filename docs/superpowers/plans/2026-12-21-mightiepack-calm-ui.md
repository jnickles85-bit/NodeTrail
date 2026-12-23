# MightiePack Calm UI Implementation Plan

> **For agentic workers (including Hermes Agent teams):** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` (recommended) or `superpowers:executing-plans` to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Branch hygiene:** Before Task 1, create a clean branch off `main` (e.g. `git checkout main && git pull && git checkout -b feat/calm-ui`) — do **not** commit onto `feat/spirit-cal-step1-passive-telemetry`. Copy the design spec and this plan into `docs/superpowers/specs/2026-12-21-mightiepack-calm-ui-design.md` and `docs/superpowers/plans/2026-12-21-mightiepack-calm-ui.md` in that branch.

**Goal:** Add an opt-in (default OFF) Calm UI module to MightiePack (`Interface: 16001`) delivering Smoked Walnut & Double Gold tooltips/chat, a 3-slot curated soft-font system (default Nunito), Objective Tracker hiding, enlarged Target Frame DoTs, and Calm Craft / Loud Alerts dungeon nameplates across two waves gated by a live `16001` client probe.

**Architecture:** One registered MightiePack module (`CalmUI`) with 6 isolated feature files under `MightiePack/Modules/CalmUI/`, one dedicated `/mp` UI page (`MightiePack/Window/CalmUITab.lua`), and all colors centralized in `MightiePack/Theme.lua`. Wave 1 ships zero-secret-risk chrome + a read-only `16001` probe (`/mp uiprobe`); after Jeremy runs `/mp uiprobe` in a Forever dungeon and supplies the SavedVariables snapshot, Wave 2 ships probe-verified Target DoTs and Nameplates.

**Tech Stack:** Lua 5.1.5 (WoW: Forever `Interface: 16001`), MightiePack `Theme.lua` / `Modules.lua` / `Window.lua`, OFL `.ttf` fonts (`Nunito`, `Comic Neue`, `Fredoka`, `Quicksand`, existing `EB Garamond`), optional `LibSharedMedia-3.0` detection, MightiePack `tests/` Lua 5.1.5 test suite + `tools/sync_touchstone.py --verify-shipped`.

**Spec:** [mightiepack-calm-ui-design.md](file:///C:/Users/Player/.gemini/antigravity/brain/15472541-73bf-48aa-ac32-10dc5e03d6ee/mightiepack-calm-ui-design.md) *(copy to `docs/superpowers/specs/2026-12-21-mightiepack-calm-ui-design.md` on the feature branch so executors read both).*

## Global Constraints

- **Lua 5.1.5 only:** Every spec in `tests/*.lua` must pass under `lua5.1` (`for f in tests/*.lua; do lua5.1 "$f" || fails=$((fails+1)); done`).
- **Single color palette:** Zero inline RGB literals outside `MightiePack/Theme.lua` (`tests/theme_tokens_spec.lua` enforces this).
- **Opt-in default OFF:** `pkg.moduleDefaults.CalmUI = false`. While `CalmUI` (or a sub-toggle) is OFF, zero WoW frames, fonts, or CVars may be touched.
- **Secret-value discipline (`16001`):** Always check `issecretvalue and issecretvalue(v)` **before** any comparison, arithmetic, table lookup, or `tostring(v)`. Fail closed on secrets.
- **Combat lockdown discipline:** Never call `Show`, `Hide`, `SetPoint`, `SetSize`, or reparent protected Blizzard frames during `InCombatLockdown()`; defer to `PLAYER_REGEN_ENABLED`.
- **Edit Mode & town defaults untouched:** Never reposition Blizzard Edit Mode HUD frames or touch friendly player / town NPC floating names.
- **Licensing & TOC packaging:** Bundle only OFL `.ttf` fonts + license files under `MightiePack/Fonts/`, declare every shipped asset in `MightiePack/MightiePack.toc` `## Assets:`, and keep `README.md` `## Layout` & `## Options` in sync (`tests/audit_round2_player_spec.lua` E9).
- **Touchstone sync intact:** `python3 tools/sync_touchstone.py --verify-shipped` must stay green.

## Review Focus

1. **Corrupted `MightiePackDB.calmUI` sub-table** (e.g., string/number instead of table) → must preserve under `MightiePackDB._corrupt.calmUI`, print once, and reset to clean defaults without crashing (pinned in **Task 2**).
2. **`Fonts = OFF` while `Tooltips` / `Chat` / `Nameplates` / `TargetDots` are ON** → must make **zero** `SetFont` calls anywhere; conversely `Fonts = ON` with a slot set to `"blizzard"` must leave that domain's font untouched (pinned in **Task 3**).
3. **Toggling Objective Tracker or entering/reloading in `InCombatLockdown()`** → must never call `Hide`/`Show` on `ObjectiveTrackerFrame` during combat; queues a deferred apply that executes once on `PLAYER_REGEN_ENABLED` (pinned in **Task 5**).
4. **Solo non-Tank vs. Solo with Pet vs. Group aggro** → pure solo non-Tank without a pet must **never** trigger crimson aggro alerts; solo Hunter/Warlock with `UnitExists("pet")` **does** trigger aggro alerts; Tank flips to alerting when *not* tanking / losing threat (pinned in **Task 9**).
5. **Secret values returned by `UnitThreatSituation`, `UnitPowerType`, `UnitClassification`, `UnitCastingInfo` in dungeons** → must fail closed via `issecretvalue()` without raising errors or calling `tostring()` on secrets, while `notInterruptible` drives the cast highlight exclusively via `SetAlphaFromBoolean` (pinned in **Task 7 & Task 9**).

---

## File Structure

**Created:**
- `MightiePack/Fonts/Nunito-Bold.ttf` + `MightiePack/Fonts/OFL-Nunito.txt` (default soft rounded font)
- `MightiePack/Fonts/ComicNeue-Bold.ttf` + `MightiePack/Fonts/OFL-ComicNeue.txt`
- `MightiePack/Fonts/Fredoka-SemiBold.ttf` + `MightiePack/Fonts/OFL-Fredoka.txt`
- `MightiePack/Fonts/Quicksand-Bold.ttf` + `MightiePack/Fonts/OFL-Quicksand.txt`
- `MightiePack/Modules/CalmUI/Core.lua` — module registration (`CalmUI`, default OFF), SavedVariables config + `_corrupt` guard, role helper (`IsTank()`), sub-module lifecycle dispatcher, reload-on-disable helper.
- `MightiePack/Modules/CalmUI/Fonts.lua` — 3-slot font registry (`ui`, `chat`, `plates`), OFL pack + optional `LibSharedMedia-3.0` detection, sole owner of all `SetFont` / load-time global font overrides.
- `MightiePack/Modules/CalmUI/Tooltips.lua` — in-place Smoked Walnut & Double Gold skin for `GameTooltip`, `ItemRefTooltip`, `ShoppingTooltip1`, `ShoppingTooltip2`, and tooltip status bar.
- `MightiePack/Modules/CalmUI/Chat.lua` — in-place Smoked Walnut & Double Gold frame + tab chrome for `ChatFrame1..N` without recoloring chat channels.
- `MightiePack/Modules/CalmUI/ObjectiveTracker.lua` — combat-safe `ObjectiveTrackerFrame` hide/restore with `PLAYER_REGEN_ENABLED` deferral.
- `MightiePack/Modules/CalmUI/Probe.lua` — read-only `/mp uiprobe` diagnostic capturing `issecretvalue`-safe `16001` snapshots into `MightiePackDB.calmUIProbe`.
- `MightiePack/Window/CalmUITab.lua` — dedicated `/mp` sidebar page (master status, 6 independent sub-toggles, 3-slot font/size/outline controls; minimal v1).
- `MightiePack/Modules/CalmUI/TargetDots.lua` *(Wave 2)* — Target Frame player-DoT enlarger/promoter with probe-driven fallback to a dedicated `HARMFUL|PLAYER` overlay row anchored to `TargetFrame`.
- `MightiePack/Modules/CalmUI/Nameplates.lua` *(Wave 2)* — enemy-only in-place `CompactUnitFrame` nameplate skin (Calm Craft bars, mana-caster cue, elite/rare trim, role-aware solo/pet-guarded aggro pulse, `SetAlphaFromBoolean` interruptible cast glow, enlarged player DoTs).
- `tests/calm_ui_*_spec.lua` — Lua 5.1.5 unit specs per task.

**Modified:**
- `MightiePack/Theme.lua` — add Calm UI craft/combat tokens (`terracotta`, `terracottaDark`, `casterBlue`, `casterBlueDark`, `casterEdge`, `aggroRed`, `aggroPulse`, `kickGold`, `kickPulse`, `castAmber`, `castAmberBright`, `walnutTooltipBg`, `walnutChatBg`, `walnutBorderOuter`, `walnutBorderInner`).
- `MightiePack/Core.lua` — add `CalmUI = false` to `pkg.moduleDefaults`, wire `/mp ui` and `/mp uiprobe` slash dispatch.
- `MightiePack/Window.lua` — add `INTERFACE` sidebar group with `Calm UI` page (`calm_ui` tab) hosted by `Window/CalmUITab.lua`.
- `MightiePack/MightiePack.toc` — add new `## Assets:` font/license entries and CalmUI Lua files in load order.
- `README.md` — keep `## Layout`, `## Options`, and slash command table in parity (`tests/audit_round2_player_spec.lua` E9).

---

# WAVE 1 — Calm Chrome, Typography, UI Page & Live `16001` Probe

### Task 1: Add Calm UI Palette Tokens to `Theme.lua` and Bundle OFL Fonts

**Files:**
- Create: `MightiePack/Fonts/Nunito-Bold.ttf`, `MightiePack/Fonts/OFL-Nunito.txt`, `MightiePack/Fonts/ComicNeue-Bold.ttf`, `MightiePack/Fonts/OFL-ComicNeue.txt`, `MightiePack/Fonts/Fredoka-SemiBold.ttf`, `MightiePack/Fonts/OFL-Fredoka.txt`, `MightiePack/Fonts/Quicksand-Bold.ttf`, `MightiePack/Fonts/OFL-Quicksand.txt`
- Modify: `MightiePack/Theme.lua`
- Modify: `MightiePack/MightiePack.toc` (`## Assets:` line)
- Test: `tests/calm_ui_theme_spec.lua`

**Interfaces:**
- Consumes: `pkg.Theme.craftPalette`, `pkg.Theme.pack`, `pkg.Theme.R(name, alpha)`
- Produces:
  - `T.R("walnutSurface")` → `#1B140E` @ `0.94`
  - `T.R("walnutBorderOuter")` → `#DAB05D` @ `1.0`
  - `T.R("walnutBorderInner")` → `#7A6233` @ `1.0`
  - `T.R("plateNormal")`, `T.R("plateNormalDark")` → `#9E473F`, `#7D332C`
  - `T.R("plateCaster")`, `T.R("plateCasterDark")`, `T.R("plateCasterEdge")` → `#4B6D9E`, `#375178`, `#6E8CB8`
  - `T.R("plateAggro")`, `T.R("plateAggroPulse")` → `#EF4444`, `#FCA5A5`
  - `T.R("plateKickGlow")`, `T.R("plateKickPulse")` → `#F6D17A`, `#FFF3C4`
  - `T.R("plateCastBar")`, `T.R("plateCastBarBright")` → `#D97706`, `#FBBF24`
  - `T.R("plateEliteEdge")` → `#DAB05D`
  - `T.R("dotExpireBorder")` → `#F59E0B`

- [ ] **Step 1: Write the failing test**

Create `tests/calm_ui_theme_spec.lua` asserting every token above resolves via `T.R(name)` to non-white RGB values matching the spec hex table (within `0.005`), `walnutSurface` defaults to alpha `0.94`, and all 4 new `.ttf` + license files exist on disk and appear in `MightiePack/MightiePack.toc` `## Assets:`.

- [ ] **Step 2: Run test to verify it fails**

Run: `lua5.1 tests/calm_ui_theme_spec.lua`
Expected: FAIL (missing tokens fall back to `1, 1, 1` white; missing font files).

- [ ] **Step 3: Download/add the 4 OFL `.ttf` fonts + license texts, add the tokens to `MightiePack/Theme.lua`, and register them in `MightiePack/MightiePack.toc` `## Assets:`**

Download official Google Fonts OFL `.ttf` files (`Nunito-Bold.ttf`, `ComicNeue-Bold.ttf`, `Fredoka-SemiBold.ttf`, `Quicksand-Bold.ttf`) and their `OFL.txt` license files into `MightiePack/Fonts/`. Add the craft colors to `T.craftPalette` and named entries to `T.pack` in `MightiePack/Theme.lua`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `lua5.1 tests/calm_ui_theme_spec.lua && lua5.1 tests/theme_tokens_spec.lua`
Expected: PASS on both specs.

- [ ] **Step 5: Commit**

```bash
git add MightiePack/Fonts/ MightiePack/Theme.lua MightiePack/MightiePack.toc tests/calm_ui_theme_spec.lua
git commit -m "feat(calm-ui): add craft combat palette tokens and OFL rounded font bundle"
```

---

### Task 2: CalmUI Module Scaffold, Opt-In Defaults, Corrupt-Store Guard & Role Helper

**Files:**
- Create: `MightiePack/Modules/CalmUI/Core.lua`
- Modify: `MightiePack/Core.lua` (`pkg.moduleDefaults` + `/mp ui` and `/mp uiprobe` slash commands)
- Modify: `MightiePack/MightiePack.toc`
- Test: `tests/calm_ui_core_spec.lua`

**Interfaces:**
- Consumes: `pkg.RegisterModule`, `pkg.IsModuleEnabled`, `pkg.GetSettings`, `pkg.Print`, `Touchstone` role getter (if present)
- Produces:
  - `pkg.CalmUI.SUB_DEFAULTS = { fonts = true, tooltips = true, chat = true, objectiveTracker = false, targetDots = true, nameplates = true }`
  - `pkg.CalmUI.GetConfig() -> table` (ensures `MightiePackDB.calmUI` table with `_corrupt` preservation if non-table, fills missing defaults without clobbering saved values)
  - `pkg.CalmUI.IsMasterEnabled() -> boolean`
  - `pkg.CalmUI.IsSubEnabled(key: string) -> boolean` (returns `false` whenever master is OFF)
  - `pkg.CalmUI.SetSubEnabled(key: string, on: boolean) -> boolean (needsReload)`
  - `pkg.CalmUI.RegisterSub(key: string, impl: table)` (`impl.Enable()`, `impl.Disable()`, `impl.Apply()`, `impl.needsReloadOnDisable`)
  - `pkg.CalmUI.IsTankRole() -> boolean` (reads Touchstone's active character role; safely returns `false` when Touchstone is off/unset)

- [ ] **Step 1: Write the failing test**

Create `tests/calm_ui_core_spec.lua` asserting:
1. Fresh `MightiePackDB` sets `modules.CalmUI == false` (opt-in default OFF) and `CalmUI.IsSubEnabled("fonts") == false` while master is OFF.
2. Turning master ON gives `fonts=true, tooltips=true, chat=true, targetDots=true, nameplates=true, objectiveTracker=false`.
3. **(Review Focus #1)** Setting `MightiePackDB.calmUI = "corrupt_string"` preserves `"corrupt_string"` under `MightiePackDB._corrupt.calmUI`, prints one warning via `pkg.Print`, and returns valid defaults.
4. `CalmUI.IsTankRole()` returns `true` when Touchstone role is `"tank"`, `false` for `"dps"`/`"healer"`/`nil`.
5. Turning off a sub-feature marked `needsReloadOnDisable = true` returns `needsReload = true`.

- [ ] **Step 2: Run test to verify it fails**

Run: `lua5.1 tests/calm_ui_core_spec.lua`
Expected: FAIL (`pkg.CalmUI` is nil).

- [ ] **Step 3: Implement `MightiePack/Modules/CalmUI/Core.lua` and wire `CalmUI = false` in `MightiePack/Core.lua`**

Mirror `Core.lua`'s `_corrupt` sub-table pattern verbatim (never nesting `_corrupt`). Register module `"CalmUI"` via `pkg.RegisterModule("CalmUI", { label = "Calm UI", Enable = ..., Disable = ... })`. Wire `/mp ui` (opens `/mp` window to Calm UI tab) and `/mp uiprobe` (calls `pkg.CalmUI.Probe.Run()`). Update any existing spec in `tests/` that assumes all modules default `true` to recognize `CalmUI` as explicitly opt-in.

- [ ] **Step 4: Run tests to verify they pass**

Run: `lua5.1 tests/calm_ui_core_spec.lua && lua5.1 tests/pack_settings_spec.lua && lua5.1 tests/no_nodetrail_keys_spec.lua`
Expected: PASS on all three.

- [ ] **Step 5: Commit**

```bash
git add MightiePack/Modules/CalmUI/Core.lua MightiePack/Core.lua MightiePack/MightiePack.toc tests/calm_ui_core_spec.lua
git commit -m "feat(calm-ui): add opt-in CalmUI module scaffold, config guard, and role helper"
```

---

### Task 3: 3-Slot Curated Font System (`Fonts.lua`) + Optional `LibSharedMedia-3.0`

**Files:**
- Create: `MightiePack/Modules/CalmUI/Fonts.lua`
- Modify: `MightiePack/MightiePack.toc`
- Test: `tests/calm_ui_fonts_spec.lua`

**Interfaces:**
- Consumes: `pkg.CalmUI.GetConfig`, `pkg.CalmUI.IsSubEnabled`, `pkg.CalmUI.RegisterSub`
- Produces:
  - `pkg.CalmUI.Fonts.BUILTINS` — ordered list: `blizzard`, `nunito`, `comic_neue`, `fredoka`, `quicksand`, `eb_garamond`
  - `pkg.CalmUI.Fonts.ListFonts() -> table` (builtins + `LibSharedMedia-3.0` fonts if `LibStub` is loaded, deduped)
  - `pkg.CalmUI.Fonts.ResolveSlot(slot: "ui"|"chat"|"plates") -> path|nil, sizeDelta: number, outline: ""|"OUTLINE"|"THICKOUTLINE"` (returns `nil` when `Fonts` is OFF or slot font is `"blizzard"`)
  - `pkg.CalmUI.Fonts.ApplyFontString(fs, slot, baseSize) -> boolean` (no-op returning `false` when `ResolveSlot(slot)` is `nil`)
  - `pkg.CalmUI.Fonts.ApplyAll()` — applies `ui` slot to Blizzard UI/tooltip Font objects (`GameFontNormal`, `GameTooltipText`, `GameTooltipHeaderText`, etc.), `chat` slot to `ChatFrame1..NUM_CHAT_WINDOWS`, and `plates` slot to load-time globals (`NAMEPLATE_FONT`, `DAMAGE_TEXT_FONT`) + invokes registered plate/DoT font refresh callbacks.

- [ ] **Step 1: Write the failing test**

Create `tests/calm_ui_fonts_spec.lua` asserting:
1. Default config for all 3 slots (`ui`, `chat`, `plates`) uses `"nunito"`, `sizeDelta = 0`, `outline = ""` (`"OUTLINE"` for `plates`).
2. **(Review Focus #2)** When `Fonts = OFF`, `ApplyAll()` and `ApplyFontString(fs, "chat", 13)` make **zero** `SetFont` calls and do not touch `NAMEPLATE_FONT` or `DAMAGE_TEXT_FONT`.
3. **(Review Focus #2)** When `Fonts = ON` and `plates` slot is `"blizzard"` while `ui` is `"nunito"`, `ui` font objects receive `Nunito-Bold.ttf` while `NAMEPLATE_FONT` and plate `ApplyFontString` remain completely untouched.
4. When a mock `LibStub("LibSharedMedia-3.0")` is present with `"MyCustomFont"`, `ListFonts()` includes it and `ResolveSlot()` resolves its path cleanly; when `LibStub` is absent, `ListFonts()` returns the 6 builtins without error.

- [ ] **Step 2: Run test to verify it fails**

Run: `lua5.1 tests/calm_ui_fonts_spec.lua`
Expected: FAIL (`pkg.CalmUI.Fonts` is nil).

- [ ] **Step 3: Implement `MightiePack/Modules/CalmUI/Fonts.lua`**

Guard every `SetFont`/`GetFont` with `pcall`. Register with `pkg.CalmUI.RegisterSub("fonts", { ..., needsReloadOnDisable = true })`. Store default slot table in `CalmUI.GetConfig().fonts`.

- [ ] **Step 4: Run test to verify it passes**

Run: `lua5.1 tests/calm_ui_fonts_spec.lua`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add MightiePack/Modules/CalmUI/Fonts.lua MightiePack/MightiePack.toc tests/calm_ui_fonts_spec.lua
git commit -m "feat(calm-ui): add 3-slot curated font manager with optional SharedMedia"
```

---

### Task 4: Smoked Walnut & Double Gold Tooltips (`Tooltips.lua`) and Chat Frame (`Chat.lua`)

**Files:**
- Create: `MightiePack/Modules/CalmUI/Tooltips.lua`
- Create: `MightiePack/Modules/CalmUI/Chat.lua`
- Modify: `MightiePack/MightiePack.toc`
- Test: `tests/calm_ui_chrome_spec.lua`

**Interfaces:**
- Consumes: `pkg.Theme.R`, `pkg.Theme.NewFrame`, `pkg.CalmUI.IsSubEnabled`, `pkg.CalmUI.RegisterSub`
- Produces:
  - `pkg.CalmUI.Tooltips.SkinTooltip(tt)` — applies Smoked Walnut fill (`walnutSurface`), outer `walnutBorderOuter` + recessed inner `walnutBorderInner` hairlines, and soft `barCavity` + `goldDim` tooltip status bar styling without altering tooltip text lines or fonts.
  - `pkg.CalmUI.Chat.SkinChatFrame(frame, tab)` — creates/updates a behind-chat Smoked Walnut & Double Gold backdrop frame and walnut/gold tab styling without altering chat channel colors or fonts.

- [ ] **Step 1: Write the failing test**

Create `tests/calm_ui_chrome_spec.lua` asserting:
1. With `Tooltips = ON`, `SkinTooltip(GameTooltip)` paints using `T.R("walnutSurface")`, `T.R("walnutBorderOuter")`, and `T.R("walnutBorderInner")`, preserves existing tooltip lines untouched, and makes zero `SetFont` calls.
2. With `Tooltips = OFF`, `GameTooltip` receives zero backdrop/border mutations.
3. With `Chat = ON`, `SkinChatFrame(ChatFrame1, ChatFrame1Tab)` creates the behind-frame walnut backdrop at a lower frame level than `ChatFrame1`, styles active/idle tab fills from `Theme.lua`, makes zero `ChangeChatColor` / channel recolor calls, and makes zero `SetFont` calls.
4. Both `Tooltips.lua` and `Chat.lua` pass `tests/theme_tokens_spec.lua` (zero inline RGB triples).

- [ ] **Step 2: Run test to verify it fails**

Run: `lua5.1 tests/calm_ui_chrome_spec.lua`
Expected: FAIL (`Tooltips` / `Chat` nil).

- [ ] **Step 3: Implement `MightiePack/Modules/CalmUI/Tooltips.lua` and `MightiePack/Modules/CalmUI/Chat.lua`**

Hook `GameTooltip`, `ItemRefTooltip`, `ShoppingTooltip1`, `ShoppingTooltip2` (handling both modern `NineSlice` and classic `BackdropTemplate` via guarded `pcall`). For Chat, hook `ChatFrame1..NUM_CHAT_WINDOWS` and `FCFTab_UpdateColors` (guarded) using `Theme.lua` tokens exclusively. Register both with `needsReloadOnDisable = true`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `lua5.1 tests/calm_ui_chrome_spec.lua && lua5.1 tests/theme_tokens_spec.lua`
Expected: PASS on both.

- [ ] **Step 5: Commit**

```bash
git add MightiePack/Modules/CalmUI/Tooltips.lua MightiePack/Modules/CalmUI/Chat.lua MightiePack/MightiePack.toc tests/calm_ui_chrome_spec.lua
git commit -m "feat(calm-ui): add Smoked Walnut & Double Gold tooltip and chat skins"
```

---

### Task 5: Combat-Safe Objective Tracker Hide Toggle (`ObjectiveTracker.lua`)

**Files:**
- Create: `MightiePack/Modules/CalmUI/ObjectiveTracker.lua`
- Modify: `MightiePack/MightiePack.toc`
- Test: `tests/calm_ui_tracker_spec.lua`

**Interfaces:**
- Consumes: `pkg.CalmUI.IsSubEnabled`, `pkg.CalmUI.RegisterSub`, `InCombatLockdown`
- Produces:
  - `pkg.CalmUI.ObjectiveTracker.Apply() -> "hidden"|"shown"|"deferred"`
  - `pkg.CalmUI.ObjectiveTracker.OnCombatEnd()` (flushes pending apply on `PLAYER_REGEN_ENABLED`)

- [ ] **Step 1: Write the failing test**

Create `tests/calm_ui_tracker_spec.lua` asserting:
1. Default state (`objectiveTracker = false`) leaves `ObjectiveTrackerFrame` untouched.
2. Out of combat with `objectiveTracker = true`, `Apply()` hides `ObjectiveTrackerFrame` and returns `"hidden"`.
3. **(Review Focus #3)** While `InCombatLockdown()` returns `true`, calling `Apply()` makes **zero** `Hide`/`Show` calls on `ObjectiveTrackerFrame`, returns `"deferred"`, and `OnCombatEnd()` applies the pending hide once combat ends.
4. Toggling back to `false` out of combat restores `ObjectiveTrackerFrame:Show()` cleanly without needing a reload (`needsReloadOnDisable = false`).

- [ ] **Step 2: Run test to verify it fails**

Run: `lua5.1 tests/calm_ui_tracker_spec.lua`
Expected: FAIL (`ObjectiveTracker` nil).

- [ ] **Step 3: Implement `MightiePack/Modules/CalmUI/ObjectiveTracker.lua`**

Support both `ObjectiveTrackerFrame` and legacy `QuestWatchFrame` via guarded lookup; register a `PLAYER_REGEN_ENABLED` listener to flush deferred toggles. Register with `needsReloadOnDisable = false`.

- [ ] **Step 4: Run test to verify it passes**

Run: `lua5.1 tests/calm_ui_tracker_spec.lua`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add MightiePack/Modules/CalmUI/ObjectiveTracker.lua MightiePack/MightiePack.toc tests/calm_ui_tracker_spec.lua
git commit -m "feat(calm-ui): add combat-safe Objective Tracker hide toggle"
```

---

### Task 6: Minimal `/mp` Calm UI Settings Page (`Window/CalmUITab.lua`) + Sidebar Integration

**Files:**
- Create: `MightiePack/Window/CalmUITab.lua`
- Modify: `MightiePack/Window.lua` (add `INTERFACE` sidebar group → `Calm UI` page)
- Modify: `MightiePack/MightiePack.toc`
- Modify: `README.md` (update `## Options`, slash commands, and `## Layout`)
- Test: `tests/calm_ui_window_spec.lua`

**Interfaces:**
- Consumes: `pkg.Theme`, `pkg.Window`, `pkg.CalmUI.GetConfig`, `pkg.CalmUI.SetSubEnabled`, `pkg.CalmUI.Fonts.ListFonts`, `pkg.CalmUI.Fonts.ApplyAll`
- Produces:
  - `pkg.Window.CalmUITab.Build(host)` — renders master status banner (with one-click Enable button when master is OFF), the 6 independent sub-toggle checkboxes (firing standard reload confirm popup when disabling a hooked surface), and the 3-slot Font controls (Font dropdown, Size `-4..+6` stepper, Outline cycle: `None` / `Outline` / `Thick`). Zero color pickers or bar-size sliders.

- [ ] **Step 1: Write the failing test**

Create `tests/calm_ui_window_spec.lua` asserting:
1. `Window.lua` includes the `INTERFACE` → `Calm UI` sidebar entry and opens it via `/mp ui`.
2. Building the page renders all 6 sub-toggle checkboxes reflecting saved config, and all 3 font slot selectors (`UI & Tooltips`, `Chat`, `Nameplates & Numbers`).
3. Clicking a font choice updates `MightiePackDB.calmUI.fonts[slot]` and calls `Fonts.ApplyAll()`.
4. `tests/audit_round2_player_spec.lua` (E9 README/TOC/sidebar parity) and `tests/theme_tokens_spec.lua` pass.

- [ ] **Step 2: Run test to verify it fails**

Run: `lua5.1 tests/calm_ui_window_spec.lua`
Expected: FAIL (`CalmUITab` missing).

- [ ] **Step 3: Implement `MightiePack/Window/CalmUITab.lua`, wire it into `MightiePack/Window.lua`, and update `README.md`**

Follow `Window/ForagerTab.lua` and `Options.lua` widget conventions using `pkg.Theme` primitives only.

- [ ] **Step 4: Run tests to verify they pass**

Run: `lua5.1 tests/calm_ui_window_spec.lua && lua5.1 tests/window_tabs_spec.lua && lua5.1 tests/audit_round2_player_spec.lua && lua5.1 tests/theme_tokens_spec.lua`
Expected: PASS on all four.

- [ ] **Step 5: Commit**

```bash
git add MightiePack/Window/CalmUITab.lua MightiePack/Window.lua MightiePack/MightiePack.toc README.md tests/calm_ui_window_spec.lua
git commit -m "feat(calm-ui): add Calm UI sidebar page with 6 sub-toggles and 3-slot font controls"
```

---

### Task 7: Live `16001` Read-Only Combat/Nameplate Probe (`Probe.lua`) — Wave 1 Gate

**Files:**
- Create: `MightiePack/Modules/CalmUI/Probe.lua`
- Modify: `MightiePack/MightiePack.toc`
- Modify: `README.md` (document `/mp uiprobe` in slash table + `## Layout`)
- Test: `tests/calm_ui_probe_spec.lua`

**Interfaces:**
- Consumes: `issecretvalue`, `C_NamePlate.GetNamePlates`, `UnitThreatSituation`, `UnitPowerType`, `UnitClassification`, `UnitCastingInfo`, `UnitChannelInfo`, `TargetFrame`, `C_CurveUtil`
- Produces:
  - `pkg.CalmUI.Probe.Run() -> table` — writes a timestamped, `issecretvalue`-safe report to `MightiePackDB.calmUIProbe` covering:
    1. `inInstance`, `instanceType`, `inCombat`, `inGroup`, `hasPet`
    2. For active enemy nameplate units (up to 4): `UnitThreatSituation("player", u)`, `UnitPowerType(u)`, `UnitClassification(u)`, `UnitCastingInfo(u)`/`UnitChannelInfo(u)` `notInterruptible` secretness, and exact child region keys on `plate.UnitFrame` (healthBar, castBar, name, BuffFrame)
    3. `Region.SetAlphaFromBoolean` method presence on a probe texture
    4. `TargetFrame` debuff pool structure (`TargetFrame.auraPools` vs. `TargetFrameDebuff1`) and whether `C_UnitAuras.GetAuraDataByIndex("target", 1, "HARMFUL|PLAYER")` fields are secret
    5. `C_CurveUtil` presence & method list

- [ ] **Step 1: Write the failing test**

Create `tests/calm_ui_probe_spec.lua` asserting:
1. **(Review Focus #5)** When mock `UnitThreatSituation`, `UnitPowerType`, `UnitCastingInfo` (`notInterruptible`), and `C_UnitAuras` return secret values (flagged by a mock `issecretvalue` that throws if `tostring()` or `==` is ever called on them), `Probe.Run()` completes cleanly and records `"SECRET(<type>)"` without raising.
2. When values are non-secret, `Probe.Run()` records `"ok(<val>)"`, `plateChildKeys`, `hasSetAlphaFromBoolean`, and stores the snapshot in `MightiePackDB.calmUIProbe`.

- [ ] **Step 2: Run test to verify it fails**

Run: `lua5.1 tests/calm_ui_probe_spec.lua`
Expected: FAIL (`Probe` nil).

- [ ] **Step 3: Implement `MightiePack/Modules/CalmUI/Probe.lua`**

Mirror `Modules/Touchstone/Probe.lua`'s `describe(v)` pattern (`issecretvalue` check strictly first, read-only, zero protected calls). Print a short chat confirmation telling the user where the dump was saved (`MightiePackDB.calmUIProbe`).

- [ ] **Step 4: Run full Wave 1 verification suite**

Run:
```bash
fails=0; for f in tests/*.lua; do lua5.1 "$f" || fails=$((fails + 1)); done; echo "$fails failure(s)"; exit $fails
python3 tools/sync_touchstone.py --verify-shipped
```
Expected: `0 failure(s)` and Touchstone verify green.

- [ ] **Step 5: Commit**

```bash
git add MightiePack/Modules/CalmUI/Probe.lua MightiePack/MightiePack.toc README.md tests/calm_ui_probe_spec.lua
git commit -m "feat(calm-ui): add read-only 16001 nameplate/aura probe (/mp uiprobe)"
```

---

## GATE: Live `16001` Probe Capture (Human Step Between Wave 1 & Wave 2)

> **STOP before starting Task 8.** Have Jeremy load Wave 1 in WoW: Forever `16001`, run `/mp uiprobe` once in open-world combat (with a DoT on target) and once inside a dungeon pull (with an enemy casting and a DoT on target), then share `MightiePackDB.calmUIProbe` from SavedVariables. Use the recorded child paths and secret flags to pick the exact hook branch in Tasks 8 and 9.

---

# WAVE 2 — Probe-Verified Combat Clarity (Target Frame DoTs & Enemy Nameplates)

### Task 8: Target Frame Enlarged Player DoTs (`TargetDots.lua`)

**Files:**
- Create: `MightiePack/Modules/CalmUI/TargetDots.lua`
- Modify: `MightiePack/MightiePack.toc`
- Modify: `README.md`
- Test: `tests/calm_ui_targetdots_spec.lua`

**Interfaces:**
- Consumes: `pkg.Theme.R`, `pkg.CalmUI.IsSubEnabled`, `pkg.CalmUI.RegisterSub`, `pkg.CalmUI.Fonts.ApplyFontString`, `InCombatLockdown`, `issecretvalue`
- Produces:
  - `pkg.CalmUI.TargetDots.Update(unit)` — selects strategy based on the live `16001` probe findings:
    - **Branch A (in-place safe):** promotes player-owned debuffs ahead of others on `TargetFrame` at ~28px with `gold` border (`T.R("walnutBorderOuter")`) and crisp `plates`-slot countdown font; shrinks other players' debuffs to ~17px.
    - **Branch B (probe fallback — in-place reorder blocked/tainted in combat):** leaves Blizzard's native `TargetFrame` debuffs untouched and renders a dedicated `HARMFUL|PLAYER` enlarged DoT row (`MightiePackTargetDotsRow`, ~28px icons, `gold` border, native cooldown swipe + `plates`-slot font) anchored cleanly to `TargetFrame` out of combat.
  - Optional expiring-DoT amber border (`T.R("dotExpireBorder")`) wired **only** if `Probe` confirmed secret-safe `C_CurveUtil` aura duration support.

- [ ] **Step 1: Write the failing test**

Create `tests/calm_ui_targetdots_spec.lua` asserting:
1. Leaves `TargetFrame`'s own position, portrait, and bars completely untouched.
2. With `TargetDots = ON`, player-owned debuffs render at 28px with `gold` border and use `Fonts.ApplyFontString(cdText, "plates", ...)` (making zero `SetFont` calls if `Fonts = OFF`).
3. With `TargetDots = OFF`, zero `TargetFrame` hooks or overlay frames are created/shown.
4. Secret aura fields (`issecretvalue(aura.spellId) == true`) do not raise errors; combat-time anchor changes defer cleanly.

- [ ] **Step 2: Run test to verify it fails**

Run: `lua5.1 tests/calm_ui_targetdots_spec.lua`
Expected: FAIL (`TargetDots` nil).

- [ ] **Step 3: Implement `MightiePack/Modules/CalmUI/TargetDots.lua` using the probe-confirmed branch (A or B)**

Register with `pkg.CalmUI.RegisterSub("targetDots", { ..., needsReloadOnDisable = true })`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `lua5.1 tests/calm_ui_targetdots_spec.lua && lua5.1 tests/theme_tokens_spec.lua`
Expected: PASS on both.

- [ ] **Step 5: Commit**

```bash
git add MightiePack/Modules/CalmUI/TargetDots.lua MightiePack/MightiePack.toc README.md tests/calm_ui_targetdots_spec.lua
git commit -m "feat(calm-ui): add enlarged Target Frame player DoTs"
```

---

### Task 9: Calm Craft / Loud Alerts Enemy Nameplates (`Nameplates.lua`)

**Files:**
- Create: `MightiePack/Modules/CalmUI/Nameplates.lua`
- Modify: `MightiePack/MightiePack.toc`
- Modify: `README.md`
- Test: `tests/calm_ui_nameplates_spec.lua`

**Interfaces:**
- Consumes: `pkg.Theme.R`, `pkg.CalmUI.IsSubEnabled`, `pkg.CalmUI.RegisterSub`, `pkg.CalmUI.IsTankRole`, `pkg.CalmUI.Fonts.ApplyFontString`, `issecretvalue`, `InCombatLockdown`
- Produces:
  - `pkg.CalmUI.Nameplates.ClassifyUnit(unit, ctx) -> { isEnemy, isCaster, isElite, isAggroAlert }` (pure, fully unit-testable state resolver with `issecretvalue` guards)
  - `pkg.CalmUI.Nameplates.ApplyPlate(plate, unit)` — skins enemy `CompactUnitFrame` nameplates in-place (skips friendly players/NPCs):
    - Calm muted terracotta (`plateNormal`) for normal melee, steel-blue (`plateCaster`) + subtle `MANA` tag when non-secret `UnitPowerType(unit) == 0`, subtle `plateEliteEdge` trim for `elite`/`rareelite`/`rare`/`worldboss`
    - Role-aware aggro alert (`plateAggro` + pulsing `plateAggroPulse` border + `!` marker) active **only** when `IsInGroup() or UnitExists("pet")`: non-Tank alerts on threat status `>= 2` (pulling/holding); Tank alerts on engaged mob when threat status `< 2` (not tanking/losing)
    - Secret-safe interruptible cast highlight: attaches warm gold pulse border (`plateKickGlow`/`plateKickPulse`) whose visibility is driven via `glowFrame:SetAlphaFromBoolean(notInterruptible, 0, 1)` during casts, plus styled amber castbar (`plateCastBar`)
    - Enlarged player-DoT icons above the nameplate bar using native player-debuff frames + `plates` font slot

- [ ] **Step 1: Write the failing test**

Create `tests/calm_ui_nameplates_spec.lua` asserting:
1. Friendly units (`UnitIsFriend("player", unit) == true` or non-attackable town NPCs) are skipped untouched.
2. Normal melee mob resolves `isCaster = false, isAggroAlert = false` → paints `plateNormal`; mana mob (`powerType == 0`) resolves `isCaster = true` → paints `plateCaster`; elite mob adds `plateEliteEdge`.
3. **(Review Focus #4)** Solo non-Tank (`inGroup=false, hasPet=false`) with `threatStatus=3` resolves `isAggroAlert = false`; solo Hunter/Warlock (`inGroup=false, hasPet=true`) with `threatStatus=3` resolves `isAggroAlert = true`; in-group DPS (`inGroup=true, isTank=false`) alerts on `threatStatus >= 2`; in-group Tank (`inGroup=true, isTank=true`) alerts on engaged mob with `threatStatus < 2` and stays calm on `threatStatus == 3`.
4. **(Review Focus #5)** Secret `UnitThreatSituation`, `UnitPowerType`, or `UnitClassification` fail closed (`isAggroAlert = false`, `isCaster = false`, `isElite = false`) with zero errors; secret `notInterruptible` is passed straight into `SetAlphaFromBoolean(notInterruptible, 0, 1)` without Lua ever branching on it.
5. With `Nameplates = ON` and `Fonts = OFF`, zero `SetFont` calls occur.

- [ ] **Step 2: Run test to verify it fails**

Run: `lua5.1 tests/calm_ui_nameplates_spec.lua`
Expected: FAIL (`Nameplates` nil).

- [ ] **Step 3: Implement `MightiePack/Modules/CalmUI/Nameplates.lua` using exact child region paths confirmed by the live `16001` probe**

Register with `pkg.CalmUI.RegisterSub("nameplates", { ..., needsReloadOnDisable = true })`. Defer any protected-size mutations if `InCombatLockdown()`.

- [ ] **Step 4: Run full repo verification suite**

Run:
```bash
fails=0; for f in tests/*.lua; do lua5.1 "$f" || fails=$((fails + 1)); done; echo "$fails failure(s)"; exit $fails
python3 tools/sync_touchstone.py --verify-shipped
```
Expected: `0 failure(s)` across the entire repo, `tests/theme_tokens_spec.lua` green, `tests/audit_round2_player_spec.lua` green, Touchstone verify green.

- [ ] **Step 5: Commit**

```bash
git add MightiePack/Modules/CalmUI/Nameplates.lua MightiePack/MightiePack.toc README.md tests/calm_ui_nameplates_spec.lua
git commit -m "feat(calm-ui): add Calm Craft enemy nameplates with role-aware aggro and secret-safe kick glow"
```

---

## Hermes Agent Handoff Checklist

When handing this to your Hermes team (Deepseek V4.1 Flash:1214 Cloud on Xhigh/max):
1. Provide **both** files: [mightiepack-calm-ui-design.md](file:///C:/Users/Player/.gemini/antigravity/brain/15472541-73bf-48aa-ac32-10dc5e03d6ee/mightiepack-calm-ui-design.md) and this plan.
2. Have Hermes branch cleanly off `main` (`feat/calm-ui`) and execute **Tasks 1–7 (Wave 1 + Probe)** task-by-task with TDD + full `lua5.1` suite verification after each task.
3. Pause at the **Gate** after Task 7: run `/mp uiprobe` in WoW: Forever (`16001`) in open world + a dungeon, paste `MightiePackDB.calmUIProbe` back to Hermes, and then run **Tasks 8–9 (Wave 2)**.
