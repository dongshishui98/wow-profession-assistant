# 数据新鲜度提示 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在炼金经营决策助手中以低干扰的完整时间显示拍卖行价格读取时刻和每个角色库存采集时刻。

**Architecture:** `WowEntry` 为每次面板模型构建提供 Auctionator 缓存读取时刻。`Core` 在库存合并、材料分配过程中保留来源快照的 `captured_at`，并计算角色行可显示的最新时间。`Panel` 只负责格式化和渲染，不解释时间来源。

**Tech Stack:** Lua、WoW Frame API、Fengari (`npx fengari alchemy-advisor-probe/tests/core_spec.lua`)。

---

### Task 1: 将价格与库存时间传入面板模型

**Files:**
- Modify: `alchemy-advisor-probe/Core.lua:236-323, 476-552`
- Modify: `alchemy-advisor-probe/WowEntry.lua:27-70`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写出失败测试，要求面板模型保留价格读取时间与角色库存最新时间。**

```lua
assert_equal(1796400020, model.price_read_at)
assert_equal(1796400010, model.recipes[1].material_list[1].allocation.rows[1].captured_at)
```

- [ ] **Step 2: 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`，确认新断言因字段为 `nil` 而失败。**
- [ ] **Step 3: 最小实现：合并来源保留 `captured_at`；材料池按角色的三个来源计算最新时间并带给材料分配行；面板模型返回 `price_read_at`；`WowEntry` 从 `environment.now()` 提供这个时间。**

```lua
local function latest_captured_at(sources)
  local newest
  for _, source in pairs(sources or {}) do
    if type(source.captured_at) == "number" and (not newest or source.captured_at > newest) then newest = source.captured_at end
  end
  return newest
end
```
- [ ] **Step 4: 再运行同一命令，确认全量测试通过。**
- [ ] **Step 5: 提交 `Core.lua`、`WowEntry.lua` 与测试，信息为 `feat: expose panel data timestamps`。**

### Task 2: 以低干扰样式渲染完整时间

**Files:**
- Modify: `alchemy-advisor-probe/Panel.lua:11-31, 124-160, 220-340`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写出失败测试：`Panel.format_timestamp(1796712020)` 返回完整时间，传入 `nil` 返回 `—`。**
- [ ] **Step 2: 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`，确认测试因 `Panel.format_timestamp` 不存在而失败。**
- [ ] **Step 3: 最小实现：使用 `date("%Y-%m-%d %H:%M:%S", value)` 格式化。左侧筛选控件下增加一个深灰小字号 FontString 显示价格时间，配方行整体下移一行。材料表把角色单元格拆为姓名与其下方的时间两行；其他四列保留原横坐标与右对齐。**

```lua
function Panel.format_timestamp(value)
  if type(value) ~= "number" then return "—" end
  return date("%Y-%m-%d %H:%M:%S", value)
end
```
- [ ] **Step 4: 再运行同一命令，确认全量测试通过。**
- [ ] **Step 5: 提交 `Panel.lua` 与测试，信息为 `feat: display panel data timestamps`。**

### Task 3: 部署与游戏内核验

**Files:**
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\Core.lua`
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\WowEntry.lua`
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\Panel.lua`

- [ ] **Step 1: 运行最终命令 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`，确认全部通过。**
- [ ] **Step 2: 复制三个文件到插件目录并以 SHA-256 比较源文件与部署文件。**
- [ ] **Step 3: 在游戏内 `/reload` 后打开助手，确认左侧价格时间在筛选区下方，右侧每名角色的名称下方显示完整库存时间，且数值列保持对齐。**
