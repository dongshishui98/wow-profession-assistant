# Investment Sorting Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 支持利润率、税后利润和投入净利润三种配方排序，并按指定金币预算反算各配方最大制作数量。

**Architecture:** `Core` 为每个配方计算给定预算内的最大可制作数量与投入净利润，并将排序视图作为面板模型的一部分。 `WowEntry` 保存排序和预算状态。 `Panel` 提供紧邻筛选按钮的排序控件、预算输入框与投入模式专用列标题。

**Tech Stack:** WoW Lua、Fengari 单元测试、WoW Frame/FontString。

---

### Task 1: 实现预算制作反算与排序

**Files:**
- Modify: `alchemy-advisor-probe/Core.lua`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试。**

```lua
test("calculates purchasable crafts using linked inventory before budget", function()
  local plan = Core.build_investment_plan({
    output_count = 1,
    materials = { { item_id = 3819, quantity = 2 } },
  }, { [3819] = { quantity = 3 } }, { [3819] = { status = "ok", unit_price_copper = 10000 } },
  { status = "ok", unit_price_copper = 30000 }, 20000)
  assert_equal(2, plan.craft_count)
  assert_equal(10000, plan.purchase_cost)
  assert_equal(50000, plan.net_profit)
end)
```

- [ ] **Step 2: 运行红灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: `Core.build_investment_plan` 未定义。

- [ ] **Step 3: 实现最小反算和排序。**

新增 `Core.build_investment_plan(recipe, pool_items, prices, product_price, budget_copper)`。对从 1 起递增的制作数量计算每种材料的 `max(需求 - 库存, 0) × 单价`，直到下一数量超出预算；返回 `craft_count`、`purchase_cost`、`after_tax_sales`、`net_profit`。在 `build_crafting_panel_model` 接收 `sort_mode` 和 `investment_copper`，给每个完整价格配方附上 `investment`，并按指定模式排序。

- [ ] **Step 4: 运行绿灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 全部通过。

- [ ] **Step 5: 提交。**

Run: `git add alchemy-advisor-probe/Core.lua alchemy-advisor-probe/tests/core_spec.lua && git commit -m "feat: calculate investment recipe plans"`

### Task 2: 保存投入排序状态

**Files:**
- Modify: `alchemy-advisor-probe/WowEntry.lua`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试。**

```lua
test("rebuilds the panel after setting investment sort and budget", function()
  local entry = Entry.new({ panel = { render = function(_, model) rendered = model end }, print = function() end })
  entry:set_panel_investment(20)
  entry:set_panel_sort_mode("investment_profit")
  assert_equal(200000, entry.panel_investment_copper)
  assert_equal("investment_profit", entry.panel_sort_mode)
end)
```

- [ ] **Step 2: 运行红灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 两个状态设置方法未定义。

- [ ] **Step 3: 实现状态与回调。**

`Entry.new` 默认 `panel_sort_mode = "profit_rate"`、`panel_investment_copper = 200000`。传递二者给 `build_crafting_panel_model`。新增 `set_panel_sort_mode` 和 `set_panel_investment(gold)`，后者要求非负整数或小数金币并转换为铜币；绑定 `panel.on_sort_mode_changed` 和 `panel.on_investment_changed`。

- [ ] **Step 4: 运行绿灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 全部通过。

- [ ] **Step 5: 提交。**

Run: `git add alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/tests/core_spec.lua && git commit -m "feat: retain investment sorting state"`

### Task 3: 在左栏渲染控件与投入结果

**Files:**
- Modify: `alchemy-advisor-probe/Panel.lua`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试。**

```lua
test("formats investment mode row values", function()
  local values = Panel.format_recipe_row({ investment = { craft_count = 14, net_profit = 85000 }, market = { profit = 1000 } }, "investment_profit")
  assert_equal("14", values.first)
  assert_equal("8g 50s 0c", values.third)
end)
```

- [ ] **Step 2: 运行红灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: `Panel.format_recipe_row` 未定义。

- [ ] **Step 3: 实现控件和列切换。**

在第一行将筛选按钮移至左侧，排序按钮紧邻其右侧；新增第二行“投入金额”编辑框和“金”标签。排序菜单循环三种排序方式，预算输入失焦或按 Enter 时触发回调。投入净利润模式的列标题为“预算可制 / 税后利润 / 投入净利”，普通模式保留现有三列。新增纯函数格式化行值，金币格式沿用面板图标格式。

- [ ] **Step 4: 运行绿灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 全部通过。

- [ ] **Step 5: 提交。**

Run: `git add alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/tests/core_spec.lua && git commit -m "feat: add investment sorting controls"`

### Task 4: 回归、部署与哈希验证

**Files:**
- Deploy: `D:/World of Warcraft/_forever_/Interface/AddOns/AlchemyAdvisorProbe/Core.lua`
- Deploy: `D:/World of Warcraft/_forever_/Interface/AddOns/AlchemyAdvisorProbe/WowEntry.lua`
- Deploy: `D:/World of Warcraft/_forever_/Interface/AddOns/AlchemyAdvisorProbe/Panel.lua`

- [ ] **Step 1: 运行完整回归。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 零失败。

- [ ] **Step 2: 部署并比较 SHA-256。**

Run: `Copy-Item -LiteralPath <source> -Destination <target> -Force; Get-FileHash <source>; Get-FileHash <target>`

Expected: 三个目标文件与源文件哈希相同。
