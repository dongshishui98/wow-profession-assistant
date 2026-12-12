# Transparent Recipe Rows Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the left crafting-panel recipe buttons with transparent, icon-led rows that show tax-adjusted sale price, tax-adjusted profit, and profit rate.

**Architecture:** `WowAdapter.lua` provides a read-only client-item icon lookup. `WowEntry.lua` enriches panel recipes with an icon. `Panel.lua` renders a texture and four text fields per existing row while retaining selection and filtering callbacks.

**Tech Stack:** WoW Lua, `C_Item.GetItemIconByID` / `GetItemIcon`, existing Fengari tests.

---

### Task 1: Add a compatible item-icon reader

**Files:**
- Modify: `alchemy-advisor-probe/WowAdapter.lua`
- Modify: `alchemy-advisor-probe/Addon.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: Write the failing adapter test**

```lua
test("reads item icons through the modern API with a legacy fallback", function()
  local modern = Adapter.new({ c_item = { GetItemIconByID = function(id) return id == 250946 and 123 end } })
  local legacy = Adapter.new({ get_item_icon = function(id) return id == 250946 and 456 end })
  assert_equal(123, modern:read_item_icon(250946))
  assert_equal(456, legacy:read_item_icon(250946))
  assert_equal(nil, Adapter.new({}):read_item_icon(250946))
end)
```

- [ ] **Step 2: Run the suite and verify RED**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: the test fails because `read_item_icon` does not exist.

- [ ] **Step 3: Implement the adapter and injection**

```lua
function Adapter:read_item_icon(item_id)
  if type(item_id) ~= "number" or item_id <= 0 then return nil end
  local c_item = self.environment.c_item
  if type(c_item) == "table" and type(c_item.GetItemIconByID) == "function" then
    local ok, icon = pcall(c_item.GetItemIconByID, item_id)
    if ok and icon then return icon end
  end
  if type(self.environment.get_item_icon) == "function" then
    local ok, icon = pcall(self.environment.get_item_icon, item_id)
    if ok and icon then return icon end
  end
  return nil
end
```

Pass `c_item = wow.C_Item` and `get_item_icon = wow.GetItemIcon` from `Addon.register_wow_environment`.

- [ ] **Step 4: Run the suite and verify GREEN**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: all tests pass.

### Task 2: Enrich rows and render transparent visual states

**Files:**
- Modify: `alchemy-advisor-probe/WowEntry.lua`
- Modify: `alchemy-advisor-probe/Panel.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: Write the failing Entry-model test**

```lua
assert_equal(123, all.recipes[1].icon)
assert_equal(95, all.recipes[1].market.after_tax)
assert_equal(85, all.recipes[1].market.profit)
```

Use an `Entry` environment with a modern `c_item.GetItemIconByID` stub and complete Auctionator prices. The `icon` assertion must fail before Entry supplies the field.

- [ ] **Step 2: Run the suite and verify RED**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: the new `icon` assertion fails.

- [ ] **Step 3: Supply product icons from Entry**

After `build_crafting_panel_model` returns an `ok` model, enrich each `model.recipes` record with `self.adapter:read_item_icon(recipe.product_item_id)`. Do not mutate AlaTradeSkill records or saved variables.

- [ ] **Step 4: Render transparent rows**

For every row create a plain `Button`, a 30×30 `Texture`, and `FontString`s for name, sale, profit and rate. Use transparent selected/hovered backdrops; set the whole row alpha to `0.5` if `recipe.learned == false`, otherwise `1`. Use `Interface\\Icons\\INV_Misc_QuestionMark` when `recipe.icon` is nil. Render market values from `recipe.market.after_tax`, `profit`, and `profit_rate`, otherwise `--`.

- [ ] **Step 5: Run the suite and verify GREEN**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: all tests pass, including the icon regression test.

### Task 3: Document, verify, deploy

**Files:**
- Modify: `alchemy-advisor-probe/README.md`
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\Addon.lua`
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\WowAdapter.lua`
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\WowEntry.lua`
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\Panel.lua`

- [ ] **Step 1: Update README**

Document client-supplied product icons, the three tax-adjusted market columns, `--` for incomplete price data, and reduced opacity for unlearned recipes.

- [ ] **Step 2: Run complete verification**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua; git diff --check`

Expected: all tests pass and no diff-check output.

- [ ] **Step 3: Commit implementation**

Run: `git add alchemy-advisor-probe/Addon.lua alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/README.md alchemy-advisor-probe/tests/core_spec.lua docs/superpowers/plans/2026-12-07-transparent-recipe-rows.md; git commit -m "feat: show transparent recipe rows"`

- [ ] **Step 4: Deploy and verify hashes**

Copy the four Lua files to the addon directory. Compare SHA-256 hashes for each source/destination pair; every pair must match before reporting deployment.
