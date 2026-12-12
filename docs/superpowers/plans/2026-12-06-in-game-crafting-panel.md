# 游戏内制作决策面板 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 为炼金经营决策助手增加游戏内双栏制作决策面板，并将当前配方的材料缺口通过 Auctionator 公共 API 发送到本插件专属临时购物清单。

**Architecture:** `Core` 在既有库存、材料池与价格数据上构建修补药水视图模型。`WowAdapter` 仅检查拍卖行状态并调用 `MultiSearchAdvanced`。新 `Panel` 模块渲染 WoW Frame；`WowEntry` 连接数据、界面与操作，且不直接交易。

**Tech Stack:** WoW Lua、WoW Frame API、Auctionator API v1、Syndicator API、fengari Lua 测试。

---

### Task 1: 构建修补药水面板视图模型

**Files:**

- Modify: `alchemy-advisor-probe/Core.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试，给定完整价格和材料池时，模型输出炼金术、修补药水、材料缺口和可计算市场数据。**

```lua
local model = Core.build_crafting_panel_model({
  prices = {
    [250946] = { status = "ok", unit_price_copper = 10000 },
    [3819] = { status = "ok", unit_price_copper = 1000 },
    [4625] = { status = "ok", unit_price_copper = 500 },
    [3372] = { status = "ok", unit_price_copper = 10 },
  },
  pool = { status = "ok", items = { [3372] = { quantity = 33 } } },
  craft_count = 1,
})
assert_equal("ok", model.status)
assert_equal("炼金术", model.professions[1].name)
assert_equal("修补药水", model.recipes[1].name)
assert_equal(0, model.recipes[1].materials[3372].missing)
assert_equal(true, model.recipes[1].market.complete)
```

- [ ] **Step 2: 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`，确认因 `Core.build_crafting_panel_model` 缺失而失败。**

- [ ] **Step 3: 在 `Core.lua` 定义 `PANEL_PROFESSIONS` 与最小模型实现。**

模型只放修补药水；调用 `build_repair_potion_material_gap`；每项材料含每次需求、总需求、可用、缺口和贡献来源数。四项价格任一不可用时设 `market.complete=false`，并将利润与利润率设为 `nil`。完整价格时，税后售价为 `floor(sale_price * 0.95)`，成本仅计算缺口材料，利润率为 `profit / cost * 100`；成本为零则不可排序。排序顺序为可排序利润率、税后利润、名称。

- [ ] **Step 4: 写第二条失败测试，确认价格不完整时仍有配方行、但不显示虚假利润。**

```lua
assert_equal(false, model.recipes[1].market.complete)
assert_equal(nil, model.recipes[1].market.profit_rate)
```

- [ ] **Step 5: 实现最小修复，运行 Probe 测试，确认两条新增测试与已有测试均通过。**

- [ ] **Step 6: 提交。**

```powershell
git add alchemy-advisor-probe/Core.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: build crafting panel view model"
```

### Task 2: 接入 Auctionator 临时购物清单

**Files:**

- Modify: `alchemy-advisor-probe/WowAdapter.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试：拍卖行已打开时，缺口材料转换为精确 `MultiSearchAdvanced` 搜索项。**

```lua
local calls = {}
local result = Adapter.new({
  is_auction_house_open = function() return true end,
  auctionator = { API = { v1 = {
    MultiSearchAdvanced = function(caller, terms)
      calls[1], calls[2] = caller, terms
    end,
  } } },
}):open_temporary_shopping_list({ { name = "冬刺草", missing = 2 } })
assert_equal("ok", result.status)
assert_equal("AlchemyAdvisor", calls[1])
assert_equal(2, calls[2][1].quantity)
assert_equal(true, calls[2][1].isExact)
```

- [ ] **Step 2: 运行 Probe 测试，确认 `open_temporary_shopping_list` 缺失而失败。**

- [ ] **Step 3: 在 `WowAdapter.lua` 实现该方法。**

方法只收集 `missing > 0` 的材料，按材料名稳定排序，并以 `pcall(api.MultiSearchAdvanced, "AlchemyAdvisor", terms)` 调用。返回 `auction_house_closed`、`unavailable`、`nothing_to_buy`、`incompatible` 或 `ok`。不得引用 `Auctionator.Shopping.ListManager`、写 `AUCTIONATOR_SHOPPING_LISTS` 或调用购买 API。

- [ ] **Step 4: 写失败测试，分别验证拍卖行关闭、API 缺失、零缺口均不调用 API。**

- [ ] **Step 5: 完成最小实现并运行 Probe 测试。**

- [ ] **Step 6: 提交。**

```powershell
git add alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: open Auctionator temporary shopping list"
```

### Task 3: 新增面板模块与交互命令

**Files:**

- Create: `alchemy-advisor-probe/Panel.lua`
- Modify: `alchemy-advisor-probe/AlchemyAdvisorProbe.toc`
- Modify: `alchemy-advisor-probe/WowEntry.lua`
- Modify: `alchemy-advisor-probe/Addon.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试：`Entry:toggle_crafting_panel()` 用当前数据库、价格与 Syndicator 缓存构建模型，并调用注入的 `panel:toggle(model)`。**

```lua
local shown
local entry = Entry.new({
  db = linked_inventory_db,
  panel = { toggle = function(_, model) shown = model end },
  auctionator = auctionator_with_all_prices,
  syndicator = syndicator_with_linked_inventory,
  print = function() end,
})
entry:toggle_crafting_panel()
assert_equal("ok", shown.status)
assert_equal("修补药水", shown.recipes[1].name)
```

- [ ] **Step 2: 运行 Probe 测试，确认 `toggle_crafting_panel` 缺失而失败。**

- [ ] **Step 3: 创建 `Panel.lua`。**

创建可拖动、可关闭、只创建一次的 Frame。顶部显示十个专业按钮（只有炼金术可用）；左列显示搜索框、仅已学标签、利润率排序标签及配方行；右列显示数量减号/数值/加号、市场摘要、三项材料和搜索按钮。`Panel:render(model)` 将数量变动交给 `on_craft_count_changed(count)`，将搜索交给 `on_search_auction_house(recipe)`，并显示操作状态。所有 WoW 全局 UI 调用只能位于该文件。

- [ ] **Step 4: 在 `.toc` 将 `Panel.lua` 放于 `WowEntry.lua` 前；在 `Addon.register_wow_environment` 创建并注入面板环境。**

- [ ] **Step 5: 在 `WowEntry.lua` 实现 `toggle_crafting_panel()`、`set_panel_craft_count(count)` 和 `search_panel_recipe(recipe)`。**

前两个方法使用既有 `read_auctionator_prices()`、`read_syndicator_inventory()`、库存合并和材料池函数来重建模型。搜索方法调用 `adapter:open_temporary_shopping_list(recipe.material_list)`，再把状态显示在面板。不得调用库存采集函数。

- [ ] **Step 6: 在 `Addon.lua` 路由 `/alchemyadvisorprobe panel`，并将 `panel` 加入帮助文字。**

- [ ] **Step 7: 运行 Probe 测试，处理加载顺序或依赖问题后确认全绿。**

- [ ] **Step 8: 提交。**

```powershell
git add alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/AlchemyAdvisorProbe.toc alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/Addon.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: add in-game crafting panel"
```

### Task 4: 文档、部署与真机验收

**Files:**

- Modify: `alchemy-advisor-probe/README.md`

- [ ] **Step 1: 说明 `/alchemyadvisorprobe panel`、首轮数据范围、数量控制、价格不完整状态，以及临时清单不会影响自定义购物清单。**

- [ ] **Step 2: 运行完整验证。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua; npm test; git diff --check`

Expected: Probe 与原价格采集器零失败；差异检查无内容错误。

- [ ] **Step 3: 部署并对 `Core.lua`、`WowAdapter.lua`、`Panel.lua`、`WowEntry.lua`、`Addon.lua`、`.toc` 比较 SHA-256。**

- [ ] **Step 4: 在游戏中执行 `/reload`、`/alchemyadvisorprobe panel`。**

验收双栏布局、炼金术标签、修补药水详情、数量 1 改为 2 的材料倍增和价格不完整提示。打开拍卖行后点击按钮，确认 Auctionator 购物标签生成/更新 `AlchemyAdvisor (临时)`，并确认手动创建的购物清单仍存在。

- [ ] **Step 5: 自动与真机验证均通过后提交 README。**

```powershell
git add alchemy-advisor-probe/README.md
git commit -m "docs: document crafting panel usage"
```

