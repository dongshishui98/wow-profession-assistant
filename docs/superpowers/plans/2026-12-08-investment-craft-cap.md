# 投入净利润制作上限实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 以可输入的最大制作数量限制投入计划，并默认按投入净利润排序。

**Architecture:** `Core.build_investment_plan` 接收正整数上限并用它替代固定的 10,000 次循环限制。`WowEntry` 保存默认 50 的上限并传入模型；`Panel` 在投入金额后增加按回车提交的输入框。

**Tech Stack:** WoW Lua、Fengari。

---

### Task 1: 限制投入计划数量并默认按投入净利排序

**Files:**
- Modify: `alchemy-advisor-probe/Core.lua:464-567`
- Modify: `alchemy-advisor-probe/WowEntry.lua:7-84,115-125`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写出失败测试**

添加核心测试：

```lua
local plan = Core.build_investment_plan(recipe, {}, prices, product_price, 1000000, 50)
assert_equal(50, plan.craft_count)
assert_equal(expected_profit_for_50, plan.net_profit)
```

再以预算只支持 12 次、上限 50 断言 `craft_count == 12`。添加模型排序测试，给两个完整价格配方，其中廉价配方未限制可做 200 次、限制后仅做 50 次；断言投入排序首项是限制后总净利更高的配方。断言 `Entry.new(...).panel_sort_mode == "investment_profit"`、`panel_max_crafts == 50`，且 `set_panel_max_crafts(0)` 不改变原值。

- [ ] **Step 2: 运行测试确认失败**

```powershell
npx fengari alchemy-advisor-probe/tests/core_spec.lua
```

预期：上限参数尚未生效、默认排序仍是利润率，新增断言失败。

- [ ] **Step 3: 最小实现**

更新函数签名：

```lua
function Core.build_investment_plan(recipe, pool_items, prices, product_price, budget_copper, max_crafts)
```

验证 `max_crafts` 是大于 0 的整数；模型默认 `input.max_crafts or 50` 并传入该函数，返回模型时写入 `max_crafts`。将循环条件改为：

```lua
while crafts < max_crafts do
```

在 `Entry.new` 设定：

```lua
panel_sort_mode = "investment_profit",
panel_max_crafts = 50,
```

在模型输入加入 `max_crafts = self.panel_max_crafts`，新增：

```lua
function Entry:set_panel_max_crafts(max_crafts)
  if type(max_crafts) ~= "number" or max_crafts < 1 or max_crafts % 1 ~= 0 then return { status = "invalid_max_crafts" } end
  self.panel_max_crafts = max_crafts
  return self:render_crafting_panel()
end
```

- [ ] **Step 4: 运行测试确认通过**

```powershell
npx fengari alchemy-advisor-probe/tests/core_spec.lua
git diff --check
```

预期：新增计算、排序和状态测试与原有套件均通过。

- [ ] **Step 5: 提交**

```powershell
git add alchemy-advisor-probe/Core.lua alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: cap investment craft plans"
```

### Task 2: 增加最多制作输入框

**Files:**
- Modify: `alchemy-advisor-probe/Panel.lua:165-182,392-405`
- Modify: `alchemy-advisor-probe/WowEntry.lua:20-28`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写出失败测试**

在入口状态测试中提供面板替身，断言构造后存在 `panel.on_max_crafts_changed`；调用 `entry:set_panel_max_crafts(75)` 后断言 `panel_max_crafts == 75` 且重新渲染；断言 `model.max_crafts == 50`。

- [ ] **Step 2: 运行测试确认失败**

```powershell
npx fengari alchemy-advisor-probe/tests/core_spec.lua
```

预期：回调与模型字段尚不存在，新增断言失败。

- [ ] **Step 3: 最小实现**

在 `Panel:ensure_frame` 中，紧接 `investment_unit` 后增加标签“最多制作”和 `InputBoxTemplate` 编辑框，设置 `SetNumeric(true)`、`SetAutoFocus(false)`，并在回车时调用：

```lua
if self.on_max_crafts_changed then self.on_max_crafts_changed(tonumber(box:GetText())) end
box:ClearFocus()
```

将时间戳和配方行整体下移 23 像素，避免控件重叠。在 `Panel:render` 写入：

```lua
frame.max_crafts:SetText(tostring(model.max_crafts or 50))
```

在 `Entry.new` 绑定：

```lua
entry.panel.on_max_crafts_changed = function(max_crafts) entry:set_panel_max_crafts(max_crafts) end
```

- [ ] **Step 4: 运行测试确认通过**

```powershell
npx fengari alchemy-advisor-probe/tests/core_spec.lua
git diff --check
```

预期：全部测试通过且无空白错误。

- [ ] **Step 5: 提交**

```powershell
git add alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: add investment craft cap input"
```

### Task 3: 部署与验收

**Files:**
- Deploy: `alchemy-advisor-probe/Core.lua`
- Deploy: `alchemy-advisor-probe/WowEntry.lua`
- Deploy: `alchemy-advisor-probe/Panel.lua`

- [ ] **Step 1: 最终回归与部署校验**

运行完整 Fengari 测试，确认工作树干净；复制三个 Lua 文件到游戏 AddOns 目录，并用 SHA-256 校验源、目标相同。

- [ ] **Step 2: 游戏内验收**

`/reload` 后确认默认排序为“按投入净利”、默认最多制作为 50；修改投入金额或最多制作并按回车，确认计划制作数不超过输入上限且列表按更新后的投入总净利重排。
