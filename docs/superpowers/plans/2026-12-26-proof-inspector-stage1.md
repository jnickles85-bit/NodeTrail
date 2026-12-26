# Proof Inspector Stage 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship Stage 1 of the "Why?" Proof Inspector — a floating movable `Theme.lua` popout panel with four honest proof modes (ablation waterfall + synergy bar, joint weapon profile bar, Order Decision Ladder, Refusal Proof card), Uncertainty Ruler with Calibration shortcut, live Context Strip (`byContext`), dual-slot switcher, and Option A discoverable entry points — with zero changes to any combat model's math.

**Architecture:** Thin patch-lane snapshot seam (`Verdict.parsePairSnapshot` + `ChestAdvisor._inspectPair`) + 2 tiny pure-eval guards (`PhysicalAuthority`, `Tank`) feed a brand-new, pack-owned, pure-Lua `MightiePack/Modules/ProofInspector/Core.lua` engine and `Panel.lua` UI. All patch-lane edits keep `tools/touchstone-patches/*.patch` byte-for-byte reversible to `pin.txt`.

**Tech Stack:** Lua 5.1 (WoW Classic Forever 16001), `Theme.lua`, `luac5.1`, standalone Lua 5.1 specs (`tests/*.lua`), GNU `patch`/`diff`/`sha256sum` for Contract 16 verification.

**Spec:** `docs/superpowers/specs/2026-12-26-proof-inspector-stage1-design.md`

## Global Constraints
- **Contract 1:** Refusals (`UNKNOWN` / `BLOCKED`) stay refusals; never ranked or bar-charted as upgrades.
- **Contract 2:** Zero live-stat arithmetic in combat (`pkg.InCombat()` fail-closed + `pcall` + `issecretvalue`).
- **Contract 3:** Manual context only; zero `IsInInstance` / `GetZoneText` calls.
- **Contract 7:** Never rank or show per-gold bars.
- **Contract 15:** `proofInspector` defaults ON (`true` when nil in `MightiePackDB`); all discovery via clickable UI, `/mp why` is alias only.
- **Contract 16:** Every edited file under `MightiePack/Modules/Touchstone/` MUST have its `tools/touchstone-patches/*.patch` regenerated (preserving header comments) and verified reversible (`patch -R` SHA-256 == `pin.txt`).
- **Contract 17:** Route caught runtime errors through `pkg.ReportCaughtError`.
- **Theme Purity:** Zero inline RGB triples, `#RRGGBB`, `|cAARRGGBB`, or texture paths outside `Theme.lua` (`tests/theme_tokens_spec.lua` must pass; register `Modules/ProofInspector/Panel.lua` in `WINDOW_FILES`).
- **Lua 5.1 200-local limit:** Do NOT add top-level `local` declarations to `ChestAdvisor.lua`; attach `ChestAdvisor._inspectPair` inside a `do ... end` block.
- **Combat-safe UI:** Never call `SetPropagateKeyboardInput` in combat; use `UISpecialFrames` for Escape closing.

## Review Focus
1. **Dagger ↔ non-dagger weapon swaps (`Physical.lua:1214-1219`)**: Individual stat bars must NOT include the `1.7` vs `2.4` normalization jump; `WeaponDps`, `WeaponSpeed`, and `candIsDagger`/`eqIsDagger` must isolate into one joint `Weapon Profile (DPS / Speed)` bar.
2. **Combined `Healing` + `SpellDamage` items on Healers (`Healer.lua:507`)**: Ablating `SpellDamage` alone must not trigger `moves_unpriced`; group or filter through `prepareScorer` priced words cleanly.
3. **Asymmetric A2 (`0.005`) vs legacy `Arbitration` (`0.01`) Uncertainty Ruler**: The ruler must plot `-band` / `+max(band, 0.005)` for `*Authority`/`Threat` verdicts and `±max(band, 0.01)` for legacy `Arbitration` verdicts.
4. **In-combat inspection & secret values (Contract 2)**: Opening Proof in combat on a new item must fail closed to a Refusal card without reading live WoW APIs; reopening with `link == nil` shows the last frozen proof marked `inCombatReadOnly = true`.
5. **Historical Log rows & non-item Planner gaps**: `LogTab` `Why?` must display `"Re-inspected against current gear & spec"` alongside the logged verdict; `HearthTab` Road Ahead `isGap == true` rows must NOT show a `Why?` button.

---

### Task 1: Seams A & B — Snapshot Capture, Pure-Eval Guards & Patch-Lane Sync

**Files:**
- Modify: `MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua` (+ regenerate `tools/touchstone-patches/ChestAdvisor__Verdict.lua.patch`)
- Modify: `MightiePack/Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua` (+ regenerate `tools/touchstone-patches/ChestAdvisor__ChestAdvisor.lua.patch`)
- Modify: `MightiePack/Modules/Models/PhysicalAuthority.lua`
- Modify: `MightiePack/Modules/Models/Tank.lua`
- Test: `tests/proof_inspector_seam_spec.lua`

**Interfaces:**
- Produces:
  - `Verdict.parsePairSnapshot(candLines, wornLines, apiBySide)` → `{ candStats, eqStats, plan, wornEnchant, candProc, candUnknown, eqProc, eqUnknown }` (where `wornEnchant` is a shallow copy of `rawget(wornEnchantBonus, eqStats)` or `nil`).
  - `ChestAdvisor._inspectPair(link, slotOverride)` → `snapshot` table or `nil, cause, reason` (`cause = "in_combat" | "invalid_link" | "unreadable"`).
    `snapshot` shape: `{ link, itemID, name, icon, quality, equipLoc, slot, slotWord, dualSlots = { { slot, label, wornLink }, ... }|nil, wornLink, wornName, wornIcon, candLines, wornLines, wornSlotFilled, apiBySide, candStats, eqStats, wornEnchant, setPlan, weaponMeta, wctx, w0Notes, isWeapon, spec, totals, verdict, reason, detail, capturedAt }`.
    `spec` has pre-populated `level`, `playerHitPercent`, `playerSpellHitPercent`, `playerExpertisePercent`, `playerDefense`, `playerWeaponSkill`, `_traitsSnapshot = true` (after running `PlayerTraits.EnrichSpec` once out of combat).
    `totals` has pre-populated `physical`, `caster`, `tank`, `truth` sub-tables (read once out of combat) so downstream ablation needs zero live WoW API reads.
  - `PhysicalAuthority.decide`: skips `PlayerTraits.EnrichSpec` when `spec._traitsSnapshot == true`.
  - `Tank.lua` `armorMitigation`: skips live `C_PaperDollInfo.GetArmorEffectiveness` when in combat (`UnitAffectingCombat`/`InCombatLockdown`), falling back cleanly to the existing armor formula.

- [ ] **Step 1:** Write `tests/proof_inspector_seam_spec.lua` asserting:
  - `Verdict.parsePairSnapshot` returns parsed `candStats`, `eqStats`, `plan`, and shallow copy of `wornEnchant` without mutating `wornEnchantBonus`.
  - `PhysicalAuthority.decide` skips `PlayerTraits.EnrichSpec` when `spec._traitsSnapshot == true`.
  - `Tank.lua` `armorMitigation` does not invoke `C_PaperDollInfo.GetArmorEffectiveness` when combat is active and still computes valid mitigation.
  - `ChestAdvisor._inspectPair` fails closed in combat (`nil, "in_combat", ...`), handles dual-slot rings/trinkets/DW weapons (`dualSlots` + `slotOverride`), and returns matching `(verdict, reason, detail)` via the single judge with zero new top-level locals in `ChestAdvisor.lua`.
- [ ] **Step 2:** Run `lua5.1.exe tests/proof_inspector_seam_spec.lua` to verify it fails before implementation.
- [ ] **Step 3:** Implement `Verdict.parsePairSnapshot` in `Verdict.lua`, `ChestAdvisor._inspectPair` (inside a `do ... end` block, zero new top-level locals) in `ChestAdvisor.lua`, and the 2 pure-eval guards in `PhysicalAuthority.lua` and `Tank.lua`.
- [ ] **Step 4:** Regenerate `tools/touchstone-patches/ChestAdvisor__Verdict.lua.patch` and `tools/touchstone-patches/ChestAdvisor__ChestAdvisor.lua.patch` (preserving patch headers) and verify reverse-patch SHA-256 matches `pin.txt` + `luac5.1.exe -p` passes on all 4 files.
- [ ] **Step 5:** Run `tests/proof_inspector_seam_spec.lua` + existing verdict/authority specs; commit.

---

### Task 2: ProofInspector Core Engine (`MightiePack/Modules/ProofInspector/Core.lua`)

**Files:**
- Create: `MightiePack/Modules/ProofInspector/Core.lua`
- Test: `tests/proof_inspector_core_spec.lua`

**Interfaces:**
- Consumes: `snapshot` from `ChestAdvisor._inspectPair(link, slotOverride)` (Task 1), `MightiePack.Models.{Physical,Caster,Healer,Tank,Threat}`, `Verdict`, `pkg.InCombat`, `pkg.ReportCaughtError`.
- Produces (`pkg.ProofInspector` / `_G.MightiePackProofInspector`):
  - `PI.Enabled()` / `PI.SetEnabled(on)` (defaults `true` when `MightiePackDB.proofInspector == nil`).
  - `PI.BuildProof(snapshot, opts)` — pure Lua builder returning `proof`:
    `{ mode ("MODEL"|"WEAPON_MODEL"|"ORDER"|"REFUSAL"), verdict, verdictWord, reason, roleLabel, contextKey, contextLabel, item = { link, name, icon, slotWord }, worn = { link, name, icon }, dualSlots, activeSlot, margin, band, bandSource, confidence, gate = { kind, lossFloor, gainFloor }, bars = { { kind ("stat"|"weapon"|"setbonus"|"synergy"), word, label, deltaText, margin, note } }, residual, unmeasured = { string... }, channelBreakdown, tankTracks = { posture, postureReason, survival = {...}, threat = {...} }|nil, calibration = { status ("calibrated"|"uncalibrated"|"model"), text, canOpenSettings }, contextStrip = { { key, label, margin, band, verdictWord, flipped } }, ladder = { fallbackWhy, order, gains, losses, rules = { string... } }|nil, refusal = { headline, gateReason, parsedStats = { string... } }|nil, historicalNote = string|nil, inCombatReadOnly = bool }`.
  - `PI.InspectLink(link, opts)` — combat-gated orchestrator calling `ChestAdvisor._inspectPair`, caching `_lastProof`, notifying panel listener.
  - `PI.InspectHovered()` — reads `GameTooltip:GetItem()` (pcall + `issecretvalue` screened) and calls `PI.InspectLink`, or opens empty drop-slot panel.
  - `PI.InspectCursor()` — reads `GetCursorInfo()` for `"item"`, clears cursor, inspects link.
  - `PI.LastProof()` — returns last frozen proof (for combat read-only reopen).
  - `PI.SetPanelHandler(fn)` — panel registration callback.

- [ ] **Step 1:** Write `tests/proof_inspector_core_spec.lua` covering:
  - Mode `MODEL` (Physical, Caster, Healer, Tank two-track, legacy `Arbitration` symmetric `0.01` vs Authority asymmetric `0.005`): per-stat waterfall bars + synergy residual summing to exact headline margin within `0.001`, Phase 2B set-bonus row isolation, Healer combined `Healing`+`SpellDamage` safe grouping, Truth Layer calibrated vs uncalibrated messaging, Context Strip `byContext` + `flip`.
  - Mode `WEAPON_MODEL`: dagger ↔ non-dagger swap isolates `Weapon Profile (DPS / Speed)` into one joint bar; `+10 Agi` bar has zero dagger-norm bleed.
  - Mode `ORDER`: zero `%` bars, populates `ladder` (`fallbackWhy`, `order`, `gains`, `losses`, `rules`).
  - Mode `REFUSAL`: `UNKNOWN`/`BLOCKED` populates `refusal` (`gateReason` + `parsedStats`); in-combat `InspectLink` fails closed without calling `_inspectPair`, while `InspectLink(nil)` returns last frozen proof with `inCombatReadOnly = true`.
  - Historical log inspection (`opts.source == "log"`) sets `proof.historicalNote`.
- [ ] **Step 2:** Run `lua5.1.exe tests/proof_inspector_core_spec.lua` to verify FAIL.
- [ ] **Step 3:** Implement `MightiePack/Modules/ProofInspector/Core.lua`.
- [ ] **Step 4:** Run `tests/proof_inspector_core_spec.lua` and `luac5.1.exe -p` to verify PASS; commit.

---

### Task 3: ProofInspector Floating Popout Panel (`MightiePack/Modules/ProofInspector/Panel.lua`)

**Files:**
- Create: `MightiePack/Modules/ProofInspector/Panel.lua`
- Modify: `tests/theme_tokens_spec.lua` (register `Modules/ProofInspector/Panel.lua` in `WINDOW_FILES`)
- Test: `tests/proof_inspector_panel_spec.lua`

**Interfaces:**
- Consumes: `pkg.ProofInspector` (Task 2), `MightiePackTheme` (`T.Panel`, `T.Bar`, `T.Button`, `T.Checkbox`, `T.ScrollList`, `T.Tooltip`, `T.Label`, `T.Text`, `T.Rule`, `T.IconFrame`, `T.Corners`, `T.R`, `T.space`, `T.size`), `MightiePackWindow.Open("settings")` / `SelectTab("settings")`.
- Produces (`pkg.ProofInspectorPanel`):
  - `Panel.Show(proof)` — creates/shows floating movable `MightiePackProofFrame` (~510×540, `DIALOG`, `UISpecialFrames` Escape-closable, persists `{ point, x, y }` in `MightiePackDB.proofPos`), renders the drag-drop compare slot, dual-slot switcher button, headline strip, historical/combat banner, and the active mode view (`MODEL`/`WEAPON_MODEL` waterfall + Uncertainty Ruler + Calibration button + Context Strip; `ORDER` Decision Ladder; `REFUSAL` Refusal Proof; or empty prompt when `proof == nil`).
  - `Panel.Hide()` / `Panel.IsShown()` / `Panel.Toggle()`.

- [ ] **Step 1:** Write `tests/proof_inspector_panel_spec.lua` testing headless frame creation and rendering across all 4 proof modes + empty state + dual-slot switcher click + Calibration button click (`SelectTab("settings")`) + drag-drop slot (`OnReceiveDrag` -> `InspectCursor`) + zero `SetPropagateKeyboardInput` calls.
- [ ] **Step 2:** Run `lua5.1.exe tests/proof_inspector_panel_spec.lua` to verify FAIL.
- [ ] **Step 3:** Implement `MightiePack/Modules/ProofInspector/Panel.lua` using strictly `Theme.lua` tokens/primitives (zero inline RGB/hex/texture literals) and register it in `tests/theme_tokens_spec.lua`.
- [ ] **Step 4:** Run `tests/proof_inspector_panel_spec.lua`, `tests/theme_tokens_spec.lua`, and `luac5.1.exe -p` to verify PASS; commit.

---

### Task 4: Seam D — Entry Points, Keybinding, Options, TOC, Docs & Patch Verification

**Files:**
- Create: `MightiePack/Bindings.xml`
- Modify: `MightiePack/MightiePack.toc`
- Modify: `MightiePack/Core.lua` (`/mp why`, `BINDING_HEADER_MIGHTIEPACK`, `BINDING_NAME_MIGHTIEPACK_PROOF_INSPECT`, `/mp` help text)
- Modify: `MightiePack/Options.lua` (6th `FEATURES` row `Proof Inspector` + `Open` button + `computeContentHeight()` `6 * T.size.rowPitch`)
- Modify: `MightiePack/Window/HearthTab.lua` (compact `Why?` button on non-gap `plannerRows` only)
- Modify: `MightiePack/Modules/AuctionUpgrades/Panel.lua` (compact `Why?` button under `priceFS` on AH upgrade rows)
- Modify: `MightiePack/Modules/Touchstone/UpgradesTab.lua` (`Why?` button on judged rows + `"Proof Inspector"` button in header; regenerate `tools/touchstone-patches/UpgradesTab.lua.patch`)
- Modify: `MightiePack/Modules/Touchstone/LogTab.lua` (`Why?` button preserving `rawSlot`, passing `source = "log"`; regenerate `tools/touchstone-patches/LogTab.lua.patch`)
- Modify: `README.md`, `CHANGELOG.md`, `docs/touchstone-divergences.md`
- Test: `tests/proof_inspector_entries_spec.lua`

**Interfaces:**
- Consumes: `pkg.ProofInspector.InspectLink`, `InspectHovered`, `Enabled`, `SetEnabled`, `pkg.ProofInspectorPanel.Show`.

- [ ] **Step 1:** Write `tests/proof_inspector_entries_spec.lua` verifying:
  - `/mp why` dispatches `InspectHovered()`.
  - `HearthTab` shows `Why?` on non-gap Planner rows and hides it on `isGap == true` rows.
  - `AuctionUpgrades/Panel` `Why?` button calls `InspectLink` without triggering `OpenInAH`.
  - `UpgradesTab` row `Why?` calls `InspectLink(link, { source = "upgrades", slotOverride = invSlot })`, and header `"Proof Inspector"` button opens the panel; Shift-click still calls `shiftLink`.
  - `LogTab` row `Why?` calls `InspectLink(link, { source = "log", historicalVerdict = ..., slotOverride = rawSlot })`.
  - `Options.lua` includes the 6th feature row (`Proof Inspector`, default ON) and `computeContentHeight()` scales to `6 * T.size.rowPitch`.
  - `Bindings.xml` and `MightiePack.toc` list all new files in valid load order.
- [ ] **Step 2:** Run `lua5.1.exe tests/proof_inspector_entries_spec.lua` to verify FAIL.
- [ ] **Step 3:** Implement all entry points, `Bindings.xml`, TOC, Options, docs, and regenerate `UpgradesTab.lua.patch` + `LogTab.lua.patch` (preserving patch headers).
- [ ] **Step 4:** Verify reverse-patch SHA-256 on ALL 16 vendored Touchstone files against `pin.txt`, run `luac5.1.exe -p` across every `MightiePack/**/*.lua`, and run EVERY test in `tests/*.lua`.
- [ ] **Step 5:** Commit and run whole-branch adversarial final review before pushing PR.
