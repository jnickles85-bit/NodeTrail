# MightiePack AH Upgrade Scanner Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (with `Model="flash"` for implementation and per-task reviews to conserve main-model usage). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a live Auction House BoE/gear upgrade scanner to MightiePack (`Modules/AuctionUpgrades/`) that browses usable Armor & Weapons on WoW Forever's `C_AuctionHouse` API, evaluates items strictly through Touchstone (`ChestAdvisor._judgeQuestReward`, **Upgrades only**), integrates with Gear Radar's weak slots, docks a themed side panel to `AuctionHouseFrame`, and navigates straight to clicked items in the AH UI.

**Architecture:** A two-file pack-owned module (`Modules/AuctionUpgrades/Core.lua` for the scan/throttle/evaluation/click-through engine and `Modules/AuctionUpgrades/Panel.lua` for the docked `Theme.lua` UI) wired cleanly into `MightiePack.toc`, `Core.lua`, and `Options.lua`. Fixed-stat listings (`itemSuffix == 0`) are judged locally with zero extra AH queries; Stage 2 paces `C_AuctionHouse.SendSearchQuery` for exact lowest buyouts and top random-suffix (`itemSuffix ~= 0`) `itemLink` resolution.

**Tech Stack:** Lua 5.1 (WoW Classic Forever `1.60.1` / Interface `16001`), `C_AuctionHouse`, `ChestAdvisor._judgeQuestReward`, `pkg.OffSpec.BuildSpec`, `pkg.GearRadar.Scan`, `pkg.Theme`, standalone Lua specs under `tests/`.

**Spec:** `docs/superpowers/specs/2026-12-24-ah-upgrade-scanner-design.md`

## Global Constraints

- **Target client:** WoW Classic Forever `1.60.1`, `## Interface: 16001`, Lua 5.1 syntax, `.luacheckrc` clean.
- **Zero duplicated verdict math:** Every item evaluation delegates strictly to `ChestAdvisor._judgeQuestReward(link, loc, id, evalSpec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)`.
- **Upgrades only:** Only `verdict == "UPGRADE"` results enter the upgrade list (`TRADE_OFF`, `NOT_UPGRADE`, `BLOCKED`, `UNKNOWN` are excluded).
- **Zero vendored Touchstone edits:** Do not modify any file under `MightiePack/Modules/Touchstone/`. `tools/sync_touchstone.py --verify-shipped` must remain clean.
- **Zero live-hotfix collisions:** Do not modify `Window/GearRadarTab.lua`, `Window/CalmUITab.lua`, `Modules/CalmUI/BuffAlerts.lua`, `Modules/CalmUI/Nameplates.lua`, `Modules/Window/BestSetView.lua`, `Modules/Touchstone/LogTab.lua`, or `Modules/Touchstone/UpgradesTab.lua`.
- **Forever / Midnight safety:** `pcall` + `issecretvalue` on every client API call; fail-closed `pkg.InCombat()`; `HookScript` / `hooksecurefunc` only on Blizzard frames (never `SetScript`); zero runtime work before `ADDON_LOADED`.
- **Theme purity:** All UI colors, fonts, spacing, and widgets come from `pkg.Theme` (`Theme.lua`).
- **SavedVariables safety:** `MightiePackDB.auctionUpgrades` uses `_corrupt` preservation matching `LootRoll`/`QuestRewards`.
- **Spec preview isolation:** Selecting a spec in the AH dropdown never mutates `ChestAdvisorDB`; it clones via `pkg.OffSpec.BuildSpec` (or equivalent local fallback) and appends `"AH Scan (<SpecName>): Upgrade — <reason>"` on row hover tooltips when overridden.
- **Button anchor:** `MightiePackAHButton` anchors `BOTTOMLEFT` to `AuctionHouseFrame` `TOPLEFT` at `(0, 4)`.

## Review Focus

1. **Corrupt or non-table `MightiePackDB.auctionUpgrades`:** Must preserve the old value under `MightiePackDB._corrupt.auctionUpgrades`, print once, and reset defaults instead of crashing or silently discarding. (Tested in Task 1)
2. **Combat lockdown & secret values during scan/UI build:** Starting a scan or opening AH during combat or receiving secret-value returns from `C_AuctionHouse` / `C_Item` must fail closed without Lua errors or tainted protected calls. (Tested in Task 1 & Task 2)
3. **Throttled / timed-out AH queries & stale generation callbacks:** `IsThrottledMessageSystemReady() == false`, `AUCTION_HOUSE_BROWSE_FAILURE`, or closing the AH mid-scan must cleanly wait or cancel without hanging, leaking listeners, or letting an old timer mutate a newer scan. (Tested in Task 2)
4. **Multiple distinct `itemLink`s under one random-suffix `itemKey`:** Stage 2 must group listings by exact `info.itemLink` (capped at 6 distinct links per `itemKey`) so the displayed buyout, hover link, and Touchstone verdict always belong to the exact same roll/listing group. (Tested in Task 1 & Task 2)
5. **Override-spec hover tooltip contradiction & live disable:** Hovering a row when an override spec is active must append `"AH Scan (<SpecName>): Upgrade — <reason>"` after `SetHyperlink`, and toggling the Pack Settings checkbox off must immediately stop any active scan and hide both button and panel without a UI reload. (Tested in Task 3 & Task 4)

---

### Task 1: Core Engine — Settings, Pure Filtering, Spec Cloning, Ranking & Evaluation

**Files:**
- Create: `MightiePack/Modules/AuctionUpgrades/Core.lua`
- Create: `tests/auction_upgrades_spec.lua`

**Interfaces:**
- Consumes: `pkg.GetSettings`, `pkg.Print`, `pkg.InCombat`, `pkg.IsModuleEnabled`, `pkg.IsModuleInert`, `pkg.ReportCaughtError`, `pkg.OffSpec.BuildSpec`, `pkg.GearRadar.Scan`, `_G.ChestAdvisor` (`buildSpec`, `specsFor`, `lookupSpec`, `_readWornLinks`, `readOffHandSpec`, `_judgeQuestReward`), `_G.Verdict.offHandGate`.
- Produces on `pkg.AuctionUpgrades` (`AU`):
  - Settings: `AU.Enabled() -> bool`, `AU.SetEnabled(on)`, `AU.AutoOpen() -> bool`, `AU.SetAutoOpen(on)`, `AU.Scope() -> "all"|"weak"`, `AU.SetScope(scope)`, `AU.IncludeRandom() -> bool`, `AU.SetIncludeRandom(on)`, `AU.GetDock() -> { x, y }`, `AU.SetDock(x, y)`.
  - Pure helpers: `AU.EquipLocToSlots(equipLoc) -> number[]|nil`, `AU.SlotLabelForLoc(equipLoc) -> string`, `AU.IsCombatEquipLoc(equipLoc) -> bool`, `AU.WeakSlotSet(auditReport) -> table<number, true>`, `AU.MatchesScope(equipLoc, scope, weakSet) -> bool`, `AU.ExtractRank(verdict, reason, qrow, candIlvl, wornIlvl) -> { tier, primary, secondary }`, `AU.CompareUpgradeRows(a, b) -> bool`, `AU.FormatGainText(slotLabel, reason, qrow) -> string`, `AU.SelectSuffixBudget(suffixList, wornIlvlBySlot, weakSet, maxPerSlot, maxTotal) -> list`, `AU.AggregateSearchListings(rows, maxLinks) -> list`.
  - Spec & evaluation: `AU.SpecsForPlayer() -> list`, `AU.GetOverrideSpec() -> string|nil`, `AU.SetOverrideSpec(keyOrNil) -> bool`, `AU.ActiveSpecLabel() -> string`, `AU.BuildEvalContext(overrideKey) -> table|nil`, `AU.EvaluateItemLink(link, itemID, equipLoc, ctx) -> table|nil`.

- [ ] **Step 1: Write Task 1 unit tests in `tests/auction_upgrades_spec.lua`**

Cover:
- Corrupt `MightiePackDB.auctionUpgrades = "bad"` preserves `_corrupt.auctionUpgrades == "bad"` and resets `{ enabled = true, autoOpen = true, scope = "all", includeRandom = true, dock = { x = 4, y = 0 } }`.
- `AU.IsCombatEquipLoc` accepts `INVTYPE_HEAD`, `INVTYPE_SHOULDER`, `INVTYPE_2HWEAPON`, `INVTYPE_FINGER`, `INVTYPE_RELIC` and rejects `INVTYPE_BAG`, `INVTYPE_TABARD`, `INVTYPE_BODY`, `INVTYPE_AMMO`, `""`.
- `AU.WeakSlotSet` includes slots with `empty`, `wrong_armor`, `outleveled` flags and excludes `no_enchant`-only or clean slots; `AU.MatchesScope("INVTYPE_FINGER", "weak", { [12] = true }) == true`.
- `AU.ExtractRank` & `AU.CompareUpgradeRows`: model `%` margin (`tier = 2`) outranks weighted delta (`tier = 1`) which outranks ilvl fallback (`tier = 0`); higher `%` wins within tier 2.
- `AU.SelectSuffixBudget`: filters out suffix items >12 ilvl below worn ilvl on non-weak slots, keeps up to `maxPerSlot = 3` per slot, interleaves round-robin across slots, caps at `maxTotal = 25`.
- `AU.AggregateSearchListings`: groups listings by exact `itemLink` (capped at `maxLinks = 6`), tracks lowest positive `buyoutAmount`, lowest positive `bidAmount` / `minBid`, and `qty` per link.
- `AU.BuildEvalContext` with override key clones via `OffSpec.BuildSpec` without mutating `ChestAdvisorDB`; `AU.EvaluateItemLink` returns an upgrade table ONLY for `verdict == "UPGRADE"` (returns `nil` for `"TRADE_OFF"`, `"NOT_UPGRADE"`, `"BLOCKED"`, `"UNKNOWN"` and secret links).

- [ ] **Step 2: Implement Part 1 of `MightiePack/Modules/AuctionUpgrades/Core.lua`**

Implement the exact namespace, safety helpers (`safeIsSecret`, `inCombat`, `itemIDOf`, `equipLocation`, `touchstoneReady`), settings with `_corrupt` discipline, all pure helpers listed in `Interfaces`, spec cloning (`BuildEvalContext`), and `EvaluateItemLink` delegating strictly to `ChestAdvisor._judgeQuestReward`.

- [ ] **Step 3: Validate Lua syntax and commit Task 1**

Run syntax check (Python AST/brace/keyword sanity check or `lua`/`luac` if available) and inspect all assertions against the implementation. Commit:
```bash
git add MightiePack/Modules/AuctionUpgrades/Core.lua tests/auction_upgrades_spec.lua
git commit -m "feat(ah): add AuctionUpgrades core helpers, settings, and Touchstone bridge"
```

---

### Task 2: Live AH Scanner State Machine, Stage 2 Drilldown & Click-Through Navigation

**Files:**
- Modify: `MightiePack/Modules/AuctionUpgrades/Core.lua`
- Modify: `tests/auction_upgrades_spec.lua`

**Interfaces:**
- Consumes: All Task 1 functions on `pkg.AuctionUpgrades`.
- Produces on `pkg.AuctionUpgrades` (`AU`):
  - Scan control & state: `AU.StartScan() -> bool, string|nil`, `AU.StopScan(keepResults)`, `AU.IsScanning() -> bool`, `AU.GetResults() -> list`, `AU.GetStatus() -> { phase, text, found, checked, total, scanning, error }`, `AU.RescoreCached() -> number`.
  - Click-through: `AU.OpenInAH(entry) -> bool`.
  - Event/UI listener & lifecycle: `AU.OnChange(fn)`, `AU.EnableRuntime() -> bool`, `AU.HandleSlash(rest)`, `AU.ProbeLine() -> string`, `pkg.AuctionUpgradesProbeLine`.
  - Constants (exposed for tests): `AU.LEVEL_LOOKBACK = 10`, `AU.MAX_BROWSE_RESULTS = 500`, `AU.BROWSE_TIMEOUT_SEC = 15`, `AU.ITEM_LOAD_TIMEOUT_SEC = 2.5`, `AU.QUERY_PACE_SEC = 0.15`, `AU.SEARCH_TIMEOUT_SEC = 3.0`, `AU.MAX_BUYOUT_CHECKS = 40`, `AU.MAX_SUFFIX_PER_SLOT = 3`, `AU.MAX_SUFFIX_QUERIES = 25`, `AU.MAX_LINKS_PER_KEY = 6`.

- [ ] **Step 1: Extend `tests/auction_upgrades_spec.lua` with Task 2 state-machine tests**

Cover:
- Pre-flight failures: in combat, missing `C_AuctionHouse.SendBrowseQuery`, Touchstone disabled, or AH frame hidden each return `false` + clear status text without calling `SendBrowseQuery`.
- Stage 1 browse query shape: `minLevel = max(1, playerLevel - 10)`, `maxLevel = playerLevel`, `UsableOnly` + Uncommon/Rare/Epic filters, Armor + Weapon `itemClassFilters`, `Price` ascending sort; paginates via `RequestMoreBrowseResults` on `AUCTION_HOUSE_BROWSE_RESULTS_ADDED` until `HasFullBrowseResults() == true` (or `500` cap).
- Pre-filter drops `containsOnlyMine == true`, non-combat equipLocs, owned fixed items (`GetItemCount(id, false) > 0`), and non-weak slots when `scope == "weak"`.
- Fixed-stat `UPGRADE` items appear immediately with `priceChecked = false`, then Stage 2 Priority A `SendSearchQuery` updates exact `buyout`, `bid`, `qty`, `priceChecked = true` (handling bid-only listings where `buyout == nil` and `bid > 0`).
- Stage 2 Priority B random-suffix drilldown groups `GetItemSearchResultInfo` by exact `itemLink`, judges each distinct link with Touchstone, keeps the highest-ranked upgrade per `itemKey` with that exact roll's `buyout`/`link`, and ignores `TRADE_OFF` / `NOT_UPGRADE`.
- Throttle wait: when `IsThrottledMessageSystemReady()` returns `false`, pauses until `AUCTION_HOUSE_THROTTLED_SYSTEM_READY` fires before issuing the next query; stale generation callbacks from a cancelled scan are ignored.
- `AU.SetOverrideSpec` while cached results exist re-scores cached fixed & resolved suffix items immediately without firing a new `SendBrowseQuery`.
- `AU.OpenInAH(entry)` stops an active scan (preserving found upgrades), calls `AuctionHouseFrame:SetDisplayMode(Buy)`, sets `SearchBar.SearchBox` text, sends a fresh browse query, matches `itemID` + `itemSuffix` + `itemLevel`, and calls `AuctionHouseFrame:SelectBrowseResult(best)` (with fallback to cached `browseResult` on timeout).
- `AU.SetEnabled(false)` stops any active scan and notifies listeners.

- [ ] **Step 2: Implement Stage 1/2 scanner, click-through, and runtime lifecycle in `MightiePack/Modules/AuctionUpgrades/Core.lua`**

Implement the generation-guarded state machine, `C_AuctionHouse` event listener frame (registered only while scanning/opening), AH show/close lifecycle, `OpenInAH` picker frame, `RescoreCached`, `HandleSlash`, `ProbeLine`, and self-arming `ADDON_LOADED` bootstrap (zero work before `ADDON_LOADED`).

- [ ] **Step 3: Validate syntax and commit Task 2**

Commit:
```bash
git add MightiePack/Modules/AuctionUpgrades/Core.lua tests/auction_upgrades_spec.lua
git commit -m "feat(ah): implement two-stage live AH scanner and click-through navigation"
```

---

### Task 3: Docked AH Side Panel UI (`Modules/AuctionUpgrades/Panel.lua`)

**Files:**
- Create: `MightiePack/Modules/AuctionUpgrades/Panel.lua`
- Modify: `tests/auction_upgrades_spec.lua`

**Interfaces:**
- Consumes: `pkg.AuctionUpgrades` (all Task 1 & 2 methods), `pkg.Theme` (`T.NewFrame`, `T.Panel`, `T.Button`, `T.Text`, `T.Checkbox`, `T.Rule`, `T.Dropdown`, `T.ScrollList`, `T.FiligreeCorners`, `T.R`, `T.space`, `T.size`, `T.tex`), `pkg.Window` (`Open`, `SelectNav`), `pkg.InCombat`.
- Produces on `pkg.AuctionUpgradesPanel` (`P`, also attached as `pkg.AuctionUpgrades.Panel`):
  - `P.EnsureUI() -> bool`, `P.Show() -> bool`, `P.Hide()`, `P.Toggle()`, `P.Refresh()`, `P.Dock()`, `P.FormatMoney(copper, pending, bidOnly) -> string`, `P.OnAuctionHouseShow()`, `P.OnAuctionHouseClosed()`, `P.State() -> table`.

- [ ] **Step 1: Extend `tests/auction_upgrades_spec.lua` with Task 3 UI tests**

Cover:
- Zero frames created before `AUCTION_HOUSE_SHOW`; `P.OnAuctionHouseShow()` lazily builds `MightiePackAHButton` (anchored `BOTTOMLEFT` to `AuctionHouseFrame` `TOPLEFT` `(0, 4)`) and `MightiePackAHPanel` (`316 × 540`, anchored `TOPLEFT` to `AuctionHouseFrame` `TOPRIGHT` at saved `dock` offset).
- Respects `AU.Enabled() == false` (hides button and panel, builds nothing) and `AU.AutoOpen() == false` (shows button, keeps panel hidden until clicked).
- Combat guard: `OnAuctionHouseShow` while `InCombatLockdown() == true` defers without creating frames.
- Renders upgrade rows sorted best-first with quality-colored name, slot + gain subtitle, and coin-formatted price (`"~..."` when `priceChecked == false`, `"bid ..."` when buyout is nil and bid > 0).
- Row `OnEnter` calls `GameTooltip:SetHyperlink(item.link)`, appends cheapest buyout / bid / listing count / click hint, AND when `AU.GetOverrideSpec() ~= nil` appends `"AH Scan (<SpecName>): Upgrade — <reason>"`.
- Row `OnClick` calls `AU.OpenInAH(entry)`.
- Spec dropdown lists `[x] Follow Touchstone`, all `AU.SpecsForPlayer()` entries, and `"Open Gear Radar"` (which calls `pkg.Window.Open("touchstone"); pkg.Window.SelectNav("radar")`).
- `P.OnAuctionHouseClosed()` stops any active scan and hides both button and panel; `HookScript` / `hooksecurefunc` only (never `SetScript` on `AuctionHouseFrame`).

- [ ] **Step 2: Implement `MightiePack/Modules/AuctionUpgrades/Panel.lua`**

Build the docked side panel strictly from `pkg.Theme` tokens/primitives, with draggable header saving scale-adjusted dock offsets to `AU.SetDock(x, y)`, strata coordination via `hooksecurefunc("ShowUIPanel", ...)`, scope pill buttons (`All slots` / `Weak slots`), `Greens` checkbox, primary `Search Auction House` / `Stop Scan` button, pooled `T.ScrollList` rows, coin formatting (`C_CurrencyInfo.GetCoinTextureString` -> `GetCoinTextureString` -> `%dg %ds %dc`), and `AU.OnChange` subscription.

- [ ] **Step 3: Validate syntax and commit Task 3**

Commit:
```bash
git add MightiePack/Modules/AuctionUpgrades/Panel.lua tests/auction_upgrades_spec.lua
git commit -m "feat(ah): add MightiePack-themed docked AH upgrades side panel"
```

---

### Task 4: Pack Wiring (`MightiePack.toc`, `Core.lua`, `Options.lua`), Verification & Safe Client Sync

**Files:**
- Modify: `MightiePack/MightiePack.toc` (add `Modules/AuctionUpgrades/Core.lua` and `Modules/AuctionUpgrades/Panel.lua`)
- Modify: `MightiePack/Core.lua` (add `/mp ah` slash subcommand, help line, and `pkg.AuctionUpgradesProbeLine` in `/mp status`)
- Modify: `MightiePack/Options.lua` (add `"AH Upgrade Scanner"` live checkbox `boxes.AuctionUpgrades` under `FEATURES` above `offSpecRow`)
- Modify: `tests/auction_upgrades_spec.lua` (add end-to-end TOC load, Pack Settings `boxes.AuctionUpgrades` live toggle, `/mp status`, and `/mp ah` integration checks)

**Interfaces:**
- Consumes: `pkg.AuctionUpgrades` (`Enabled`, `SetEnabled`, `HandleSlash`, `ProbeLine`), `pkg.AuctionUpgradesProbeLine`.
- Produces: `pkg.optionsBoxes.AuctionUpgrades`, `/mp ah` command, `/mp status` probe output.

- [ ] **Step 1: Add integration assertions to `tests/auction_upgrades_spec.lua`**

Assert:
- Full `MightiePack.toc` loads cleanly with both new files present.
- `W.Open("settings")` exposes `pkg.optionsBoxes.AuctionUpgrades` starting checked; unchecking calls `AU.SetEnabled(false)` live and hides panel/button immediately without reload.
- `/mp status` prints `AU.ProbeLine()`.
- `/mp ah` invokes `AU.HandleSlash`.

- [ ] **Step 2: Wire `MightiePack.toc`, `Core.lua`, and `Options.lua`**

- In `MightiePack/MightiePack.toc`: load `Modules/AuctionUpgrades/Core.lua` after `Modules/Sources/Core.lua`, and `Modules/AuctionUpgrades/Panel.lua` after `Window/CalmUITab.lua`.
- In `MightiePack/Core.lua`: add `pkg.AuctionUpgradesProbeLine` block in `/mp status` (matching `HearthProbeLine` / `GearRadarProbeLine`), add `elseif first == "ah" then ...` handler calling `pkg.AuctionUpgrades.HandleSlash(rest)`, and add one usage line (`cmd .. " ah — toggle or scan the Auction House upgrades panel"`).
- In `MightiePack/Options.lua`: add `auctionUpgradesRow`, `auctionUpgradesBox`, `auctionUpgradesOn()` and build the `T.Checkbox` row (`label = "AH upgrade scanner"`) between `questRewardsRow` and `offSpecRow` (updating `offSpecRow`'s top anchor to `auctionUpgradesRow`), exposing `boxes.AuctionUpgrades`.

- [ ] **Step 3: Run verification checks & commit Task 4**

- Run `C:\Users\Player\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe tools/sync_touchstone.py --verify-shipped` and verify exit 0 (zero vendored Touchstone drift).
- Run static Lua verification checks across all created/modified files (`git diff --stat`, verify zero touched vendored files, zero touched Dec 24 live hotfix files, balanced blocks/parens, no unguarded globals).
- Commit:
```bash
git add MightiePack/MightiePack.toc MightiePack/Core.lua MightiePack/Options.lua tests/auction_upgrades_spec.lua
git commit -m "feat(ah): wire AuctionUpgrades into TOC, Pack Settings, and /mp ah"
```

- [ ] **Step 4: Safe selective sync to live WoW AddOns folder (post-final-review)**

Back up replaced files from `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\MightiePack` into `C:\Users\Player\dev\_deploy_backups\MightiePack-pre-ah-<timestamp>\`, then copy ONLY the 5 new/modified addon files (`Modules/AuctionUpgrades/Core.lua`, `Modules/AuctionUpgrades/Panel.lua`, `MightiePack.toc`, `Core.lua`, `Options.lua`), explicitly verifying that all 7 newer Dec 24 live hotfix files remain byte-for-byte untouched.
