# Profession Assistant Entries Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Provide a non-overlapping “专业加工助手” entry in both auction and profession windows for every character.

**Architecture:** Make `create_entry_button` idempotently configure an existing or new button, so repeated window-show events update text and anchors without duplicates. Install the profession entry whenever its frame exists; keep internal add-on identifiers and saved-variable names unchanged.

**Tech Stack:** Lua, WoW Frame API, Fengari test runner.

---

### Task 1: Lock the unified-entry behavior with tests

**Files:**

- Modify: `alchemy-advisor-probe/tests/core_spec.lua:189-240`

- [ ] **Step 1: Replace the existing entry-point tests with failing behavior tests**

Use frame/button stubs that record `size`, `point`, `text`, scripts, and `clear_count`. Verify a call with `is_alchemy_profession_open = function() return false end` creates two buttons, both named `专业加工助手`; the auction button is anchored at `TOPLEFT, 14, -44`; the profession button remains anchored at `TOPRIGHT, -62, -28`; both are `118 x 22`.

Call `Addon.install_entry_points` a second time with the same parent frames. Verify there are still only two buttons and each button has been cleared and re-anchored.

- [ ] **Step 2: Run the suite to verify the old behavior fails**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: FAIL because the current implementation omits the profession entry outside alchemy, uses old names, old size, and the auction `TOPRIGHT` anchor.

### Task 2: Reconfigure the entry factory and visible labels

**Files:**

- Modify: `alchemy-advisor-probe/Addon.lua:14-41`
- Modify: `alchemy-advisor-probe/Panel.lua:135-138`
- Modify: `alchemy-advisor-probe/AlchemyAdvisorProbe.toc:1-4`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: Make entry configuration idempotent**

Use the existing parent key when present; otherwise create and store the button. For every call, invoke `ClearAllPoints` when available, then set `118 x 22`, the supplied point, `专业加工助手`, and the click handler. Keep returning `nil` when the parent or frame factory is unavailable.

- [ ] **Step 2: Install both entries unconditionally when their parent frame exists**

Use these calls in `Addon.install_entry_points`:

```lua
create_entry_button(environment, auction_frame, "AlchemyAdvisorProbeAuctionEntry", "专业加工助手", { "TOPLEFT", auction_frame, "TOPLEFT", 14, -44 }, entry)
create_entry_button(environment, profession_frame, "AlchemyAdvisorProbeProfessionEntry", "专业加工助手", { "TOPRIGHT", profession_frame, "TOPRIGHT", -62, -28 }, entry)
```

Remove the `is_alchemy_profession_open` guard from this installation path.

- [ ] **Step 3: Rename user-visible headings only**

Set the panel title text to `专业加工助手`, and set the `.toc` `## Title` to `专业加工助手`. Do not rename `AlchemyAdvisorProbe`, `AlchemyAdvisorProbeDB`, slash commands, or Auctionator caller strings.

- [ ] **Step 4: Run the full regression suite**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: PASS with zero failures.

- [ ] **Step 5: Inspect the final diff**

Run: `git diff --check && git diff -- alchemy-advisor-probe/Addon.lua alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/AlchemyAdvisorProbe.toc alchemy-advisor-probe/tests/core_spec.lua`

Expected: no whitespace errors; only entry placement/reuse, visible labels, and the corresponding tests change.

- [ ] **Step 6: Commit the implementation**

Run: `git add alchemy-advisor-probe/Addon.lua alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/AlchemyAdvisorProbe.toc alchemy-advisor-probe/tests/core_spec.lua` then `git commit -m "feat: unify profession assistant entries"`.

### Task 3: Deploy and inspect in game

**Files:**

- Source: `alchemy-advisor-probe/Addon.lua`, `alchemy-advisor-probe/Panel.lua`, `alchemy-advisor-probe/AlchemyAdvisorProbe.toc`
- Deploy: `D:/World of Warcraft/_forever_/Interface/AddOns/AlchemyAdvisorProbe/`

- [ ] **Step 1: Copy the three changed files to the installed addon**

Run three explicit `Copy-Item -LiteralPath` commands for `Addon.lua`, `Panel.lua`, and `AlchemyAdvisorProbe.toc`.

- [ ] **Step 2: Verify installed files match source hashes**

Run SHA-256 comparisons for each source/deploy pair and fail if any hash differs.

- [ ] **Step 3: Perform in-game visual checks**

Run `/reload`. Open Auctionator and confirm the left-top “专业加工助手” button is visible and clickable. Open the small character’s profession overview and confirm the right-top “专业加工助手” button is visible even though the character has no alchemy profession.
