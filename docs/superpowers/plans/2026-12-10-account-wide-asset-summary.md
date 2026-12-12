# Account-Wide Asset Summary Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the asset top bar aggregate every known character on the account, while current-character data remains authoritative for its own sources.

**Architecture:** `WowAdapter` will merge the current live character, linked Syndicator/Baganator cache characters, and the add-on's persisted GUID inventory snapshots into one source-resolved character list. A resolver chooses one payload per owner and source: current live data first, then linked cache, then saved snapshot. `AssetPageService` and `AssetService` continue to aggregate that normalized list.

**Tech Stack:** WoW Lua, SavedVariables, Syndicator/Baganator cache API, Auctionator cached prices, Fengari tests.

---

### Task 1: Add persisted snapshot fallback to the account asset reader

**Files:**
- Modify: `alchemy-advisor-probe/WowAdapter.lua:521-682`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: Write the failing two-character merge test**

Add a `read_account_asset_snapshots` test using `db.inventory_snapshots` for GUIDs `main` and `alt`. Give main an old bags snapshot plus live bags. Give alt a linked Syndicator bags cache and a saved `character_bank` snapshot. Assert main uses its live bags, alt uses cached bags, and alt falls back to its saved bank.

```lua
assert_equal(2, owner_count(result.characters))
assert_equal(9, item_quantity(result.characters.main.bags, 100))
assert_equal(4, item_quantity(result.characters.alt.bags, 200))
assert_equal(7, item_quantity(result.characters.alt.bank, 300))
```

- [ ] **Step 2: Run the test and verify RED**

Run `npx fengari alchemy-advisor-probe/tests/core_spec.lua`.

Expected: the alternate persisted role is missing, or its bank source is empty.

- [ ] **Step 3: Implement source-resolved saved snapshot fallback**

In `Adapter:read_account_asset_snapshots`, read `self:get_db().inventory_snapshots`, including both multi-source and legacy single-source entries. Normalize only explicit GUID-owned snapshots to `{ item_id, quantity }` lists. Use source precedence: current live source, then linked Syndicator cache, then saved snapshot. Never append two payloads for one owner/source. Use the stored or linked label. Do not fabricate cash, mail cash, or auction listings from saved snapshots.

- [ ] **Step 4: Run the test and verify GREEN**

Run `npx fengari alchemy-advisor-probe/tests/core_spec.lua`.

Expected: all tests pass and the alternate role is represented once with the specified source precedence.

- [ ] **Step 5: Commit Task 1**

```bash
git add alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "fix: merge saved character assets into account view"
```

### Task 2: Prove top-bar account totals include all known characters once

**Files:**
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`
- Verify: `alchemy-advisor-probe/AssetPageService.lua:201-244`
- Verify: `alchemy-advisor-probe/AssetService.lua:284-410`

- [ ] **Step 1: Write the failing account-total integration test**

Create an `Entry` test with current `main` and known `alt`, known Auctionator prices, and a duplicated alt bags item in cache and snapshot. Build the asset model twice, changing only `current_owner_id`.

```lua
assert_equal(300, model_on_main.topbar.total_asset_value)
assert_equal(300, model_on_alt.topbar.total_asset_value)
assert_equal(2, #model_on_main.characters)
assert_equal("main", model_on_main.characters[1].owner_id)
assert_equal("alt", model_on_alt.characters[1].owner_id)
```

Assert the cache quantity is used once rather than added to the saved snapshot quantity.

- [ ] **Step 2: Run the test and verify RED**

Run `npx fengari alchemy-advisor-probe/tests/core_spec.lua`.

Expected: the top bar lacks the alternate character or counts its duplicate source twice before the resolver is complete.

- [ ] **Step 3: Make the minimum normalization adjustment**

If Task 1 supplies a unique normalized role/source list, leave `AssetService` and `AssetPageService` unchanged. If the test exposes a `bank` versus `character_bank` alias mismatch, normalize that alias in `WowAdapter` before the data reaches the summary.

- [ ] **Step 4: Run the test and verify GREEN**

Run `npx fengari alchemy-advisor-probe/tests/core_spec.lua`.

Expected: the top-bar totals match from either login context; both owners appear exactly once and current owner sorts first.

- [ ] **Step 5: Commit Task 2**

```bash
git add alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "test: cover account-wide asset totals"
```

### Task 3: Verify and deploy

**Files:**
- Verify: `alchemy-advisor-probe/AssetService.lua`
- Verify: `alchemy-advisor-probe/AssetPageService.lua`
- Verify: `alchemy-advisor-probe/WowEntry.lua`
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe`

- [ ] **Step 1: Run full verification**

Run `npx fengari alchemy-advisor-probe/tests/core_spec.lua`, `npm test`, `python -m unittest discover -s tools/tests`, and `git diff --check`.

Expected: all test suites pass and diff check has no output.

- [ ] **Step 2: Deploy and hash-verify exact add-on files**

Copy the explicit add-on source files from the worktree to the WoW add-on folder. Compare SHA-256 for every source/destination pair and stop on any mismatch.

- [ ] **Step 3: In-game acceptance**

After `/reload`, open 资产 on two roles. Both must show equal account total; the other role's known bags/bank value must be included while only the current role starts expanded.

- [ ] **Step 4: Document the intentional data limit**

An unlinked role with neither a Syndicator/Baganator cache entry nor a saved GUID inventory snapshot is excluded rather than guessed. Its first observed snapshot enables later account totals.
