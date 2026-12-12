# 账号材料池与配方缺口预览 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将已关联角色的已采用库存来源汇总为账号材料池，并只读输出修补药水制作一次的材料需求、可用数量和采购缺口。

**Architecture:** `Core` 在既有库存合并预览的 `linked` 结果上建立按物品 ID 汇总的材料池，明细保留角色、库存来源和权威性标签。另一个 Core 函数使用修补药水固定材料表和材料池计算需求、可用量与缺口。`WowEntry` 只读调用现有 Syndicator 读取与新 Core 函数，`Addon` 路由新命令。

**Tech Stack:** WoW Lua、Syndicator API、本插件账号级 SavedVariables、fengari Lua 测试。

---

### Task 1: 建立仅含已关联来源的账号材料池

**Files:**
- Modify: `alchemy-advisor-probe/Core.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试，声明材料池只累计 `linked` 的实际采用来源。**

```lua
local pool = Core.build_account_material_pool({
  status = "ok",
  linked = {
    {
      owner_id = "Player-main", owner_label = "呼哧嘿-哈哈",
      sources = {
        bags = { origin = "authoritative", items = { [3819] = { item_id = 3819, quantity = 2 } } },
        character_bank = { origin = "supplemental_cache", items = { [3372] = { item_id = 3372, quantity = 33 } } },
      },
    },
  },
  unlinked_cache = {
    { owner_label = "未关联-PvP", sources = { bags = { [3819] = { item_id = 3819, quantity = 99 } } } },
  },
})

assert_equal("ok", pool.status)
assert_equal(2, pool.items[3819].quantity)
assert_equal(33, pool.items[3372].quantity)
assert_equal(1, #pool.items[3372].contributions)
assert_equal("supplemental_cache", pool.items[3372].contributions[1].origin)
assert_equal(nil, pool.items[3819].contributions[2])
```

- [ ] **Step 2: 运行失败测试，确认因 `Core.build_account_material_pool` 缺失而失败。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: `FAIL ... attempt to call a nil value`，测试名为“builds an account material pool from linked inventory only”。

- [ ] **Step 3: 在 `Core.lua` 增加最小实现。**

```lua
function Core.build_account_material_pool(preview)
  local pool = { status = preview and preview.status or "invalid", items = {} }
  if pool.status ~= "ok" then return pool end
  for _, character in ipairs(preview.linked or {}) do
    for _, source in ipairs({ "bags", "character_bank" }) do
      local resolved = character.sources and character.sources[source]
      if resolved and (resolved.origin == "authoritative" or resolved.origin == "supplemental_cache") then
        for item_id, item in pairs(resolved.items or {}) do
          local entry = pool.items[item_id] or { item_id = item_id, quantity = 0, contributions = {} }
          entry.quantity = entry.quantity + (item.quantity or 0)
          entry.contributions[#entry.contributions + 1] = {
            owner_id = character.owner_id, owner_label = character.owner_label,
            source = source, origin = resolved.origin, quantity = item.quantity or 0,
          }
          pool.items[item_id] = entry
        end
      end
    end
  end
  return pool
end
```

- [ ] **Step 4: 运行 Probe 测试，确认新测试与既有 44 项测试均通过。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: `45 passed, 0 failed`。

- [ ] **Step 5: 提交材料池功能。**

```powershell
git add alchemy-advisor-probe/Core.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: build account material pool"
```

### Task 2: 计算修补药水的材料需求与采购缺口

**Files:**
- Modify: `alchemy-advisor-probe/Core.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试，声明每次制作修补药水消耗冬刺草 x2、火焰花 x2、铅瓶 x1，且先扣账号材料池。**

```lua
local result = Core.build_repair_potion_material_gap({
  status = "ok",
  items = {
    [3819] = { quantity = 1 },
    [3372] = { quantity = 33 },
    [250946] = { quantity = 1 },
  },
}, 1)

assert_equal("ok", result.status)
assert_equal(2, result.materials[3819].required)
assert_equal(1, result.materials[3819].available)
assert_equal(1, result.materials[3819].missing)
assert_equal(2, result.materials[4625].missing)
assert_equal(0, result.materials[3372].missing)
```

- [ ] **Step 2: 运行失败测试，确认因 `Core.build_repair_potion_material_gap` 缺失而失败。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: `FAIL ... attempt to call a nil value`，测试名为“calculates repair potion material gaps from the account material pool”。

- [ ] **Step 3: 在 `Core.lua` 定义配方材料表并实现最小缺口计算。**

```lua
Core.REPAIR_POTION_MATERIALS = {
  { item_id = 3819, name = "冬刺草", quantity = 2 },
  { item_id = 4625, name = "火焰花", quantity = 2 },
  { item_id = 3372, name = "铅瓶", quantity = 1 },
}

function Core.build_repair_potion_material_gap(pool, craft_count)
  if not pool or pool.status ~= "ok" or type(craft_count) ~= "number" or craft_count < 1 or craft_count % 1 ~= 0 then
    return { status = "invalid" }
  end
  local result = { status = "ok", craft_count = craft_count, materials = {} }
  for _, material in ipairs(Core.REPAIR_POTION_MATERIALS) do
    local available = ((pool.items or {})[material.item_id] or {}).quantity or 0
    local required = material.quantity * craft_count
    result.materials[material.item_id] = {
      item_id = material.item_id, name = material.name, required = required,
      available = available, missing = math.max(required - available, 0),
    }
  end
  return result
end
```

- [ ] **Step 4: 运行 Probe 测试，确认新测试与全部现有测试通过。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: `46 passed, 0 failed`。

- [ ] **Step 5: 提交材料缺口计算。**

```powershell
git add alchemy-advisor-probe/Core.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: calculate repair potion material gaps"
```

### Task 3: 提供只读游戏内预览命令

**Files:**
- Modify: `alchemy-advisor-probe/WowEntry.lua`
- Modify: `alchemy-advisor-probe/Addon.lua`
- Modify: `alchemy-advisor-probe/README.md`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试，声明预览从现有合并库存建立材料池，并输出三项材料的需求、可用与缺口。**

```lua
entry:report_repair_potion_material_gap()

assert_equal("AlchemyAdvisorProbe 材料缺口: ok recipe=修补药水 crafts=1 sources=2", lines[1])
assert_equal("AlchemyAdvisorProbe 冬刺草: need=2 available=0 missing=2", lines[2])
assert_equal("AlchemyAdvisorProbe 火焰花: need=2 available=0 missing=2", lines[3])
assert_equal("AlchemyAdvisorProbe 铅瓶: need=1 available=33 missing=0", lines[4])
```

- [ ] **Step 2: 运行失败测试，确认因 `report_repair_potion_material_gap` 缺失而失败。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: `FAIL ... attempt to call a nil value`，测试名为“reports repair potion material gaps from reconciled account inventory”。

- [ ] **Step 3: 在 `WowEntry.lua` 实现只读报告方法。**

```lua
function Entry:report_repair_potion_material_gap()
  local core = _G.AlchemyAdvisorProbeCore or require("Core")
  local preview = core.build_inventory_reconciliation_preview(self.adapter:get_db(), self.adapter:read_syndicator_inventory())
  local pool = core.build_account_material_pool(preview)
  local result = core.build_repair_potion_material_gap(pool, 1)
  -- status 非 ok 时只输出状态；ok 时按 Core.REPAIR_POTION_MATERIALS 的稳定顺序输出三行。
  return result
end
```

计算 `sources` 时遍历材料池的所有 `contributions` 并计数；不得调用 `capture_backpack_inventory` 或 `capture_character_bank_inventory`。

- [ ] **Step 4: 在 `Addon.lua` 路由 `materialgap` 命令，并在帮助文字加入该命令。**

```lua
elseif message == "materialgap" then
  entry:report_repair_potion_material_gap()
```

- [ ] **Step 5: 在 `README.md` 增加 `/alchemyadvisorprobe materialgap` 及其只读、固定制作一次、不会影响利润或采购的说明。**

- [ ] **Step 6: 运行完整自动验证。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua; npm test; git diff --check`

Expected: Probe `47 passed, 0 failed`；原采集器 `19 passed, 0 failed`；差异检查无内容错误。

- [ ] **Step 7: 部署并进行真机验证。**

将修改后的 `Core.lua`、`WowEntry.lua`、`Addon.lua` 复制至：

`D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe`

比较三个文件的 SHA-256 后，在已建立两条关联的任一角色执行：

```text
/reload
/alchemyadvisorprobe materialgap
```

验收：铅瓶可用量至少包含主号个人银行的 33 个而缺口为 0；冬刺草与火焰花为 0 时缺口均为 2；小号背包的成品修补药水不影响材料行。

- [ ] **Step 8: 仅在自动测试和真机验收通过后提交。**

```powershell
git add alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/Addon.lua alchemy-advisor-probe/README.md alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: preview repair potion material gaps"
```

