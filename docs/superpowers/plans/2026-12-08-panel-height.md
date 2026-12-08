# Taller Crafting Panel Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Increase the crafting panel height, expand both columns, show four additional recipe rows, and keep the panel above the auction house with a slightly transparent background.

**Architecture:** Keep the panel dimensions, frame strata, and background alpha in one `Panel.layout` table in `Panel.lua`. `ensure_frame` consumes those values for the root frame, both columns, the recipe-row loop, and the root backdrop; this keeps the enlarged window and stacking behavior explicit and unit-testable.

**Tech Stack:** Lua, WoW Frame API, Fengari test runner.

---

### Task 1: Define and verify the taller panel layout

**Files:**

- Modify: `alchemy-advisor-probe/Panel.lua:1-7`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua:1144`

- [ ] **Step 1: Write the failing layout test**

Add directly after the material-scroll placement test:

```lua
test("defines the taller crafting panel layout", function()
  assert_equal(1120, Panel.layout.frame_width)
  assert_equal(708, Panel.layout.frame_height)
  assert_equal(608, Panel.layout.column_height)
  assert_equal(14, Panel.layout.recipe_row_count)
  assert_equal("FULLSCREEN_DIALOG", Panel.layout.frame_strata)
  assert_equal(1, Panel.layout.background_alpha)
end)
```

- [ ] **Step 2: Run the focused test to verify it fails**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: FAIL because `Panel.layout` is nil.

- [ ] **Step 3: Add the layout constants**

Insert below `Panel.__index = Panel` in `alchemy-advisor-probe/Panel.lua`:

```lua
Panel.layout = {
  frame_width = 1120,
  frame_height = 708,
  column_height = 608,
  recipe_row_count = 14,
  frame_strata = "FULLSCREEN_DIALOG",
  background_alpha = 1,
}
```

- [ ] **Step 4: Run the suite to verify the new layout contract passes**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: PASS, including `defines the taller crafting panel layout`.

### Task 2: Apply the layout, stacking, and fully opaque background to the live panel construction

**Files:**

- Modify: `alchemy-advisor-probe/Panel.lua:114-240`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: Replace fixed root and column dimensions and apply the frame strata**

In `Panel:ensure_frame`, change the three fixed-size calls to use the layout table:

```lua
frame:SetSize(Panel.layout.frame_width, Panel.layout.frame_height)
frame:SetFrameStrata(Panel.layout.frame_strata)
left:SetPoint("TOPLEFT", 14, -82); left:SetSize(490, Panel.layout.column_height)
right:SetPoint("TOPLEFT", 518, -82); right:SetSize(588, Panel.layout.column_height)
```

- [ ] **Step 2: Apply the approved fully opaque main background**

Immediately after the existing root `SetBackdrop` call, add:

```lua
frame:SetBackdropColor(1, 1, 1, Panel.layout.background_alpha)
```

Set `Panel.layout.background_alpha` to `1`. Do not change the left or right frames' border backdrops, row highlight alpha, or text alpha.

- [ ] **Step 3: Increase the generated recipe rows through the shared layout value**

Replace the fixed loop with:

```lua
for index = 1, Panel.layout.recipe_row_count do
```

Keep the existing row size and `-78 - (index - 1) * 37` anchor calculation unchanged; rows 11–14 therefore occupy only the newly added space.

- [ ] **Step 4: Run the full regression suite**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: PASS with zero failures.

- [ ] **Step 5: Inspect the final diff for unintended behavior changes**

Run: `git diff --check && git diff -- alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/tests/core_spec.lua`

Expected: no whitespace errors; only the shared layout values, root strata and backdrop alpha calls, the three size calls, the recipe-row loop, and the one layout test change.

- [ ] **Step 6: Commit the implementation**

Run: `git add alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/tests/core_spec.lua` then `git commit -m "feat: expand crafting panel height"`.

### Task 3: Deploy and verify the installed addon copy

**Files:**

- Source: `alchemy-advisor-probe/Panel.lua`
- Deploy: `D:/World of Warcraft/_forever_/Interface/AddOns/AlchemyAdvisorProbe/Panel.lua`

- [ ] **Step 1: Copy the changed panel file to the installed addon**

Run: `Copy-Item -LiteralPath 'alchemy-advisor-probe/Panel.lua' -Destination 'D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\Panel.lua' -Force`

- [ ] **Step 2: Verify source and installed copies are identical**

Run: `Get-FileHash -Algorithm SHA256 'alchemy-advisor-probe/Panel.lua','D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\Panel.lua' | Format-Table Path,Hash -AutoSize`

Expected: both SHA-256 values match.

- [ ] **Step 3: Perform the in-game visual check**

Run `/reload`, open the assistant from its existing entry, and confirm the taller panel shows 14 left-side rows while the right material table has more vertical room and its bottom buttons remain usable. With the auction house open, confirm the assistant remains in front of it and its main background is fully opaque.
