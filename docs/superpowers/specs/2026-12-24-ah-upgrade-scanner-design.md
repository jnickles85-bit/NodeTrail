# MightiePack AH Upgrade Scanner — Design Document

**Date:** 2026-12-24  
**Branch:** `feat/ah-upgrade-scanner` (from `origin/main`)  
**Target Client:** WoW Classic Forever (`1.60.1`, `## Interface: 16001`)  
**Status:** Draft (pending user approval)

---

## 1. Intent & Why

Players visiting the Auction House want a fast, one-click way to discover equippable gear upgrades currently listed for sale for their character's class, spec, and level, see the upgrade value and cheapest buyout price at a glance, and click any result to jump straight to its listings in the AH UI.

ForeverMyBis provides a docked AH side panel for this workflow using a ~14 MB static BiS item database. MightiePack already ships a live, character-aware gear evaluation engine (**Touchstone**: `ChestAdvisor` + `Verdict` + Tank/Healer/Caster/Physical authority models) and a slot-health auditor (**Gear Radar**), with zero static equipment databases. By combining WoW Forever's modern `C_AuctionHouse` browse API with Touchstone's live judge, MightiePack can evaluate **real live AH listings** directly against the player's actual character totals, talents, and equipped gear—catching fixed BoEs, random-suffix greens, and Forever-specific items while guaranteeing 100% agreement with Touchstone tooltips and the Upgrades tab.

---

## 2. Goals, Non-Goals & Anti-Goals

### Goals
- Dock a native MightiePack-themed side panel next to `AuctionHouseFrame` (plus a quick toggle button above the AH top-left) when the Auction House opens.
- Browse live, usable Armor & Weapons listed on the AH within the player's equippable level band using `C_AuctionHouse.SendBrowseQuery` + pagination.
- Judge listed items strictly through Touchstone's link-generic judge (`ChestAdvisor._judgeQuestReward`), surfacing **Upgrades only** (`verdict == "UPGRADE"`).
- Support both fixed-stat items (`itemSuffix == 0`, judged locally with zero extra AH queries) and random-suffix greens (`itemSuffix ~= 0`, resolved via paced `C_AuctionHouse.SendSearchQuery` to obtain exact `itemLink` + exact buyout).
- Fetch exact lowest buyout (distinguishing bid-only listings) via paced `C_AuctionHouse.SendSearchQuery`.
- Allow switching the evaluation spec in the panel header (`Follow Touchstone` default + any spec from `ChestAdvisor.specsFor`) without mutating saved Touchstone spec settings, re-scoring cached items immediately.
- Integrate with **Gear Radar** via an `All slots` / `Weak slots` scope toggle (filtering to Gear Radar's empty, wrong-armor, or outleveled slots) and an `Open Gear Radar` menu shortcut.
- Clicking any result stops an active scan (keeping found items) and opens that exact item in `AuctionHouseFrame` (`SetDisplayMode(Buy)` -> fresh browse -> `SelectBrowseResult`).
- Provide a live enable/disable toggle in Pack Settings (`Options.lua` -> Features) and `/mp ah` + `/mp status` integration with zero reload required.

### Non-Goals
- Shipping or maintaining a static BiS/BoE item database.
- Showing `TRADE_OFF` / sidegrade / downgrade rows (user explicitly requested **Upgrades only**).
- Automated purchasing, bidding, or posting (clicking only navigates the AH UI; the player buys manually).
- Enchant material / crafting shopping lists.
- Modifying any vendored file under `Modules/Touchstone/`.
- Modifying `Window/GearRadarTab.lua` (avoids touching any of the 7 unmerged Dec 24 live hotfix files in the client's AddOns folder).

### Anti-Goals (Failure Conditions)
- **Verdict drift:** Re-implementing stat weights or armor/weapon checks outside Touchstone, causing the AH panel to disagree with Touchstone tooltips.
- **AH throttle freeze or disconnect:** Firing unthrottled queries without checking `C_AuctionHouse.IsThrottledMessageSystemReady()` or without per-query timeouts.
- **Taint / combat errors:** Calling `SetScript` on Blizzard frames, running unguarded client reads without `pcall` + `issecretvalue`, or doing frame/API work during combat lockdown or before `ADDON_LOADED`.
- **Silent data loss on deployment:** Overwriting the user's 7 newer Dec 24 live client hotfix files when syncing into `_forever_\Interface\AddOns\MightiePack`.

---

## 3. Approaches Considered

| Approach | How It Works | Trade-offs | Decision |
|---|---|---|---|
| **1. Live AH Filtered Browse + Touchstone Scoring** | Query `C_AuctionHouse.SendBrowseQuery` for usable Armor & Weapons (Uncommon/Rare/Epic) in `[max(1, level - 10) .. level]`, paginate browse results, score fixed-stat items locally via Touchstone, then pace `SendSearchQuery` for exact buyouts and top random-suffix `itemLink`s. | Zero static DB to maintain; finds random-suffix greens and Forever-specific items; 100% matches Touchstone tooltips. Slightly more AH browsing work on busy realms (mitigated by level/quality/usable filters, Weak-slots mode, and suffix caps). | **Picked** (user confirmed) |
| **2. Curated Static BoE Catalog + Touchstone Scoring** | Ship a static list of Classic BoE item IDs/names and query them one-by-one like ForeverMyBis, scoring hits via Touchstone. | Fast targeted scans for well-known BoEs, but misses random-suffix greens and Forever custom items, and adds an ongoing data maintenance burden. | Rejected |

---

## 4. Architecture & Constraints

### Guardrails (Forever / Midnight Client Discipline)
Every new file follows the exact conventions of `Modules/OffSpec/Core.lua`, `Modules/LootRoll/Core.lua`, and `Modules/QuestRewards/Core.lua`:
1. **Zero duplicated verdict math:** All item evaluation delegates to `ChestAdvisor._judgeQuestReward(link, loc, id, evalSpec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)`.
2. **Zero vendored Touchstone edits:** `tools/sync_touchstone.py --verify-shipped` must remain clean.
3. **Fail-closed safety:** `pcall` + `issecretvalue` on every WoW API read; `pkg.InCombat()` guard; `HookScript` / `hooksecurefunc` only on Blizzard frames (never `SetScript`); zero runtime work before `ADDON_LOADED`.
4. **Theme purity:** All UI colors, fonts, spacing, and widgets come from `pkg.Theme` (`Theme.lua`), with zero hardcoded RGB/texture literals outside degraded fallbacks.
5. **Lua 5.1 & `.luacheckrc` compliance:** All files must pass `luac -p` / `luacheck` conventions and have deterministic standalone Lua 5.1 unit tests under `tests/`.

### File Layout

| File | Role |
|---|---|
| `MightiePack/Modules/AuctionUpgrades/Core.lua` | Scanner state machine, `C_AuctionHouse` browse/search/throttle engine, Touchstone evaluation & ranking bridge, Gear Radar weak-slot filter, spec-override cloning, AH row click-through navigation, SavedVariables settings, `/mp ah`, `/mp status` probe line. Publishes `pkg.AuctionUpgrades`. |
| `MightiePack/Modules/AuctionUpgrades/Panel.lua` | Docked AH side panel (`MightiePackAHPanel`), top-left toggle button (`MightiePackAHButton`), spec dropdown menu, scope/greens toggles, scrollable pooled upgrade rows, coin formatting, hover tooltips, strata/drag-dock management. |
| `MightiePack/MightiePack.toc` | Registers `Modules/AuctionUpgrades/Core.lua` and `Modules/AuctionUpgrades/Panel.lua` (after `OffSpec`, `GearRadar`, and `Theme` / `Window`). |
| `MightiePack/Core.lua` | Adds `/mp ah` slash subcommand (toggles/opens panel if AH is open, or prints helpful hint) and appends `pkg.AuctionUpgradesProbeLine` to `/mp status`. |
| `MightiePack/Options.lua` | Adds `"AH Upgrade Scanner"` live checkbox under `FEATURES` (backed by `pkg.AuctionUpgrades.Enabled()` / `SetEnabled(on)`, no reload needed). |
| `tests/auction_upgrades_spec.lua` | Standalone Lua 5.1 test suite covering pure helpers, filtering, suffix budgeting, ranking, price extraction, scan state machine, spec switching, corrupt DB repair, and fail-closed guards. |

---

## 5. Detailed Design

### 5.1 SavedVariables Schema (`MightiePackDB.auctionUpgrades`)
Uses the same corrupt-table preservation discipline as `LootRoll` and `QuestRewards` (preserving any non-table value under `MightiePackDB._corrupt.auctionUpgrades` with a one-time notice).

```lua
MightiePackDB.auctionUpgrades = {
  enabled       = true,        -- Master feature toggle (live, no reload)
  autoOpen      = true,        -- Auto-open docked panel on AUCTION_HOUSE_SHOW
  scope         = "all",       -- "all" | "weak" (Gear Radar flagged slots)
  includeRandom = true,        -- Drill into top random-suffix (green) listings
  dock          = { x = 4, y = 0 }, -- Scale-adjusted offset from AuctionHouseFrame TOPRIGHT
}
```
*(Builder call: `autoOpen` defaults to `true`; closing the panel with `[×]` hides it for the current AH visit without disabling the feature, and the toggle button remains visible to reopen it.)*

### 5.2 Spec Selection & Cloning
- Default mode: **`Follow Touchstone`** (`overrideSpecKey == nil`), which evaluates with `ChestAdvisor.buildSpec()` and `ChestAdvisor.readOffHandSpec()`.
- User may pick any spec in `ChestAdvisor.specsFor(playerClass)` from the panel's spec dropdown.
- When an override spec is selected, `Core.lua` builds `evalSpec` and `offHandSpec` using `pkg.OffSpec.BuildSpec(mainSpec, entry)` (with an identical local fallback if `pkg.OffSpec` is unavailable), mirroring `OffSpec/Core.lua:393-402` for `offHandSpec`. It **never** calls `ChestAdvisor.setGearFor()` or mutates `ChestAdvisorDB`.
- Changing the spec dropdown when a scan has cached browse/resolved items immediately re-judges all cached links for the newly selected spec and re-renders the list (no AH re-query needed for already-fetched items).

### 5.3 Two-Stage Live AH Scan Pipeline

#### Prerequisites & Guards
- Fails cleanly with a clear panel status message if:
  - `pkg.InCombat()` is true (`"Cannot scan while in combat."`)
  - `C_AuctionHouse` or `C_AuctionHouse.SendBrowseQuery` is unavailable (`"Auction House search API unavailable."`)
  - Touchstone is disabled/inert or `ChestAdvisor._judgeQuestReward` is unavailable (`"Enable Touchstone to scan for upgrades."`)
  - `AuctionHouseFrame` is not shown (`"Open the Auction House first."`)

#### Stage 1 — Live Filtered Browse (`phase = "browse"`)
- Computes level range: `maxLevel = playerLevel` (clamped `1..60`), `minLevel = math.max(1, maxLevel - 10)` *(builder call: 10-level lookback keeps browse pages lean while covering typical leveling & endgame upgrades; at level 60 this scans level 50–60 gear)*.
- Builds `filters`: includes `Enum.AuctionHouseFilter.UsableOnly`, `UncommonQuality`, `RareQuality`, `EpicQuality` (only adding enum values that exist on the client).
- Builds `itemClassFilters`:
  - `{ { classID = Enum.ItemClass.Armor }, { classID = Enum.ItemClass.Weapon } }` (guards enum lookup; falls back to `{ { classID = 4 }, { classID = 2 } }`).
- Sends `C_AuctionHouse.SendBrowseQuery({ searchString = "", minLevel = minLevel, maxLevel = maxLevel, filters = filters, itemClassFilters = itemClassFilters, sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } } })` once `IsThrottledMessageSystemReady()` is true (otherwise waits for `AUCTION_HOUSE_THROTTLED_SYSTEM_READY`).
- Listens to `AUCTION_HOUSE_BROWSE_RESULTS_UPDATED`, `AUCTION_HOUSE_BROWSE_RESULTS_ADDED`, and `AUCTION_HOUSE_BROWSE_FAILURE`.
- While `not C_AuctionHouse.HasFullBrowseResults()` and total accumulated results `< MAX_BROWSE_RESULTS` (`500`) and within `BROWSE_TIMEOUT_SEC` (`15s`), calls `C_AuctionHouse.RequestMoreBrowseResults()` (gated by throttle readiness + `0.15s` pacing).

#### Local Pre-Filtering & Partitioning
For each unique `browseResult` (deduplicated by `itemID:itemLevel:itemSuffix`):
1. Read `equipLoc` synchronously via `C_Item.GetItemInfoInstant(itemID)`. Skip if empty or non-combat (`INVTYPE_BAG`, `INVTYPE_TABARD`, `INVTYPE_BODY`, `INVTYPE_AMMO`, `INVTYPE_QUIVER`, `INVTYPE_NON_EQUIP_IGNORE`).
2. Skip if `browseResult.containsOnlyMine == true` (don't recommend the player's own auction).
3. If `scope == "weak"`: read flagged slots from `pkg.GearRadar.Scan()` (only slots with `empty`, `wrong_armor`, or `outleveled` flags—excluding `no_enchant`-only slots). Map `equipLoc` to candidate inventory slot IDs (`INVTYPE_FINGER` -> `{11, 12}`, `INVTYPE_TRINKET` -> `{13, 14}`, `INVTYPE_WEAPON` -> `{16, 17}`, `INVTYPE_2HWEAPON`/`INVTYPE_WEAPONMAINHAND` -> `{16}`, `INVTYPE_SHIELD`/`INVTYPE_HOLDABLE`/`INVTYPE_WEAPONOFFHAND` -> `{17}`, `INVTYPE_RANGED`/`INVTYPE_THROWN`/`INVTYPE_RELIC`/`INVTYPE_RANGEDRIGHT` -> `{18}`, etc.) and skip if none of the item's target slots are flagged.
4. Partition remaining browse results:
   - **Fixed-stat (`itemSuffix == 0`):** Skip if already owned in bags/worn (`C_Item.GetItemCount(itemID, false) > 0` — avoids flagging an item already sitting in bags or worn). Add to `fixedPool`.
   - **Random-suffix (`itemSuffix ~= 0`):** Add to `suffixPool` (only if `includeRandom == true`).

#### Local Touchstone Pass (`phase = "load_fixed"`)
- Calls `C_Item.RequestLoadItemDataByID(itemID)` for each item in `fixedPool` whose item info isn't cached yet.
- Uses `GET_ITEM_INFO_RECEIVED` / `ITEM_DATA_LOAD_RESULT` + a `2.5s` cap timer (`ITEM_LOAD_TIMEOUT_SEC`) so uncached items resolve quickly without hanging.
- Evaluates each loaded fixed-stat item via `ChestAdvisor._judgeQuestReward("item:" .. itemID, equipLoc, itemID, evalSpec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)`.
- Keeps **strictly `verdict == "UPGRADE"`** items. Each upgrade immediately enters `scan.upgrades` and renders in the panel (showing browse `minPrice` marked pending exact buyout check, e.g. `~155g 99s` until Stage 2 confirms exact buyout).

#### Stage 2 — Paced `SendSearchQuery` (`phase = "details"`)
Builds a single ordered Stage-2 queue (paced at `0.15s`, gated by `IsThrottledMessageSystemReady()`, `3.0s` timeout per query):
1. **Priority A — Exact buyout check for confirmed fixed-stat upgrades:** Every item in `scan.upgrades` (sorted by rank descending), up to `MAX_BUYOUT_CHECKS` (`40`). On `ITEM_SEARCH_RESULTS_UPDATED`, iterates `1..GetNumItemSearchResults(itemKey)` via `GetItemSearchResultInfo(itemKey, i)` to extract:
   - lowest positive `buyoutAmount` -> `entry.buyout`
   - lowest positive `bidAmount` (or `minBid`) -> `entry.bid`
   - `entry.qty` (total quantity / listings)
   - `entry.link` (prefers `info.itemLink` if present)
   - `entry.priceChecked = true`
2. **Priority B — Random-suffix (`itemSuffix ~= 0`) drilldown (if `includeRandom == true`):**
   - Groups `suffixPool` by normalized slot bucket, filters out items whose `itemKey.itemLevel` is more than `12` below the player's worn item level for that slot (unless that slot is empty or flagged by Gear Radar), sorts each bucket by `itemKey.itemLevel` descending (tie-breaking by `minPrice` ascending), keeps up to `MAX_SUFFIX_PER_SLOT = 3` per slot, and interleaves round-robin across slots up to `MAX_SUFFIX_QUERIES = 25`.
   - For each queued suffix `itemKey`, calls `C_AuctionHouse.SendSearchQuery(itemKey, priceSort, false)`.
   - On `ITEM_SEARCH_RESULTS_UPDATED`, iterates `1..GetNumItemSearchResults(itemKey)` and **groups listings by exact `info.itemLink`** (tracking lowest positive `buyoutAmount`, lowest positive `bidAmount`, and listing `qty` per distinct `itemLink`, capped at 6 distinct links per `itemKey` so outlier listings cannot stall evaluation). Each distinct `itemLink` is cached under `itemKey` and judged via `ChestAdvisor._judgeQuestReward`.
   - If one or more distinct `itemLink`s under that `itemKey` judge as `verdict == "UPGRADE"`, the best-ranked upgrade (tie-breaking by lowest buyout) represents that `itemKey` in `scan.upgrades`, guaranteeing the row's displayed buyout, tooltip link, and Touchstone verdict all belong to the exact same roll/listing group. Inserts live into `scan.upgrades`, re-sorts, and re-renders the panel.

### 5.4 Upgrade Ranking & Display Readout
To sort upgrades best-first without inventing separate math, `Core.lua` extracts a numeric sort key strictly from Touchstone's own return values `(verdict, reason, qrow)`:
1. **Model percentage margin (highest priority tier = 2):** Read `qrow.arbitration` (checking numeric `margin` / `pct` fields if present, else parsing signed percentage `[+-]%d+%.?%d*%%` from `reason`, e.g. `"+12.4%"`).
2. **Weighted delta (tier = 1):** Read `qrow.weighted` when numeric and positive.
3. **Fallback (tier = 0):** Item level delta (`candIlvl - wornIlvl`) as deterministic tiebreaker.

Row subtitle format:
- `<SlotLabel> · <compact Touchstone gain>` — e.g.:
  - `Shoulder · +12.4% (tank)` (when model margin + label/reason is present)
  - `Head · Upgrade (+18.2)` (when weighted delta decided)
  - `Finger · Upgrade` (clean fallback, e.g. filling an empty slot)

### 5.5 Clicking a Row to Open in the AH UI
Mirrors ForeverMyBis's proven Forever `16001` flow (`AH.lua:534-600`) with full `pcall` safety:
1. Stops any in-progress scan (preserving already-found `scan.upgrades`).
2. Resolves display search name (`item.name` from `C_AuctionHouse.GetItemKeyInfo(item.itemKey)` or `C_Item.GetItemInfo(item.link)`).
3. Switches AH to Buy mode: `AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)`.
4. Sets `AuctionHouseFrame.SearchBar.SearchBox:SetText(searchName)` (guarded).
5. Sends a fresh `C_AuctionHouse.SendBrowseQuery({ searchString = searchName, sorts = priceSort, filters = {}, itemClassFilters = {} })` and registers a one-shot picker listener on `AUCTION_HOUSE_BROWSE_RESULTS_UPDATED` (with `0.1s` defer so Blizzard's browse frame populates first, and a `3.0s` fallback timeout).
6. Matches the returned `GetBrowseResults()` by `itemKey.itemID` + exact `itemSuffix` + `itemLevel` (falling back to matching `itemID` or cached `item.browseResult`), and calls `AuctionHouseFrame:SelectBrowseResult(best)`.

### 5.6 Docked Side Panel UI (`Panel.lua`)
Built lazily on first `AUCTION_HOUSE_SHOW` (never before `ADDON_LOADED`, never in combat) using `pkg.Theme`:
- **Toggle Button (`MightiePackAHButton`):** Anchored `BOTTOMLEFT` to `AuctionHouseFrame` `TOPLEFT` `(0, 4)` *(builder call: placed at `(158, 4)` if `ForeverMyBis` button is detected or at `(0, 4)` otherwise so both addons can coexist cleanly while the user compares them!)*. Label: `"MightiePack: Find Upgrades"` (or `"MightiePack: Scanning..."`).
- **Docked Panel (`MightiePackAHPanel`):** `316 × 540` `T.Panel` frame anchored `TOPLEFT` to `AuctionHouseFrame` `TOPRIGHT` at saved `dock` offset `{ x, y }`. Draggable via header; saves scale-adjusted offset on `OnDragStop`. Re-docks on `AuctionHouseFrame` `OnShow`; hides on `AUCTION_HOUSE_CLOSED` / `AuctionHouseFrame` `OnHide`.
- **Strata management:** Follows `AuctionHouseFrame` strata + level (`+40`), steps back when other `UIPanel`s open (`hooksecurefunc("ShowUIPanel", ...)`), rises on click.
- **Controls:**
  - Title `"AH Upgrades"` + Spec dropdown (`[Protection ▾]`) + Close button (`[×]`).
  - Scope bar: `[All slots]` / `[Weak slots]` pill buttons + `[x] Greens` checkbox.
  - Primary action button: `"Search Auction House"` (changes to `"Stop Scan"` while active).
  - Live status line (e.g., `"Found 5 upgrades · checked 24 listings"` or `"Browsing AH..."`).
  - Pooled `T.ScrollList` of upgrade rows (`40px` height): `28×28` icon, quality-colored name, slot + Touchstone gain subtitle, right-aligned coin-formatted price (`C_CurrencyInfo.GetCoinTextureString` / `GetCoinTextureString`, showing `"bid ..."` in muted text when bid-only, or `"~..."` while buyout check is pending).
  - Hover tooltip: `GameTooltip:SetOwner(row, "ANCHOR_RIGHT")`, `GameTooltip:SetHyperlink(item.link)` (which triggers Touchstone's normal tooltip breakdown for the active spec + Off-Spec line), followed by a separator and AH details:
    - When an **override spec** is active in the panel dropdown (`overrideSpecKey ~= nil`), explicitly appends `"AH Scan (<SpecName>): Upgrade — <reason>"` (colored with `T.R("ledgerUpgrade")`) so the hover tooltip clearly explains why the item matched the selected preview spec even when the active Touchstone spec disagrees.
    - `"Cheapest buyout: ..."` (or `"No buyout — bids only"` + `"Lowest bid: ..."`), `"%d listed"`, and `"Click to view in Auction House"`.

---

## 6. Decisions Left to the Builder

- Exact pixel spacing/font sizing inside `Panel.lua` (within `Theme.lua` tokens and 8px grid).
- Internal helper decomposition and caching details inside `Core.lua`.
- Specific unit test fixture shapes in `tests/auction_upgrades_spec.lua`.
- Coexistence offset if another addon's button occupies `AuctionHouseFrame` `TOPLEFT` `(0, 4)` (e.g., checking for `_G.ForeverMyBisAHPanel` / button overlap or placing at `TOPRIGHT` of `AuctionHouseFrame` title bar if preferred).

---

## 7. Verification & Deployment Plan (High Level)

1. Run Python/Lua syntax & static checks and execute `tests/auction_upgrades_spec.lua` (plus `python tools/sync_touchstone.py --verify-shipped`).
2. Commit cleanly on `feat/ah-upgrade-scanner` in `C:\Users\Player\.gemini\antigravity\scratch\NodeTrail`.
3. Sync **only** the new/modified files (`Modules/AuctionUpgrades/*`, `MightiePack.toc`, `Core.lua`, `Options.lua`) into `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\MightiePack`, backing up replaced files first and leaving all 7 newer Dec 24 live hotfix files untouched.
4. Provide a quick in-game verification checklist for the user at the Auction House (`/reload`, open AH, scan, toggle Weak slots / spec, hover tooltip, click row to open in AH).
