# 自动关联角色库存 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 新角色首次打开专业加工助手时自动建立 GUID/Syndicator 关联，并把当前角色实时背包立即计入同账号库存。

**Architecture:** `WowAdapter` 负责与 Syndicator 和游戏 API 交互，`WowEntry` 负责面板构建前的非阻塞关联尝试，`Core` 只将已关联角色的可信来源汇总。库存、配方和关联均按 GUID 覆盖，不增加历史表或缓存副本。

**Tech Stack:** WoW Lua、Syndicator 公共 API、Auctionator 公共 API、Fengari (`npx fengari`) 回归测试。

---

## 文件结构

- 修改：`alchemy-advisor-probe/Core.lua`：将 `realtime` 作为已关联角色的可信库存来源。
- 修改：`alchemy-advisor-probe/WowEntry.lua`：构建面板前自动关联当前角色。
- 修改：`alchemy-advisor-probe/tests/core_spec.lua`：覆盖实时背包、自动关联、重复覆盖和未关联角色排除。

### Task 1: 让实时背包进入已关联账号库存池

**Files:**
- Modify: `alchemy-advisor-probe/Core.lua:330-350`
- Test: `alchemy-advisor-probe/tests/core_spec.lua:1064-1076`

- [ ] **Step 1: 写入失败测试**

在 `pools linked character mail but excludes unlinked cache` 后添加：

```lua
test("pools a linked character realtime backpack while excluding unlinked cache", function()
  local preview = Core.build_inventory_reconciliation_preview({
    syndicator_owner_links = { current = { owner_label = "当前角色", syndicator_owner = "当前角色-PvP" } },
    inventory_snapshots = {},
  }, { status = "ok", characters = {
    ["当前角色-PvP"] = { bags = {}, character_bank = {}, mail = {} },
    ["陌生角色-PvP"] = { bags = { [3819] = 99 }, character_bank = {}, mail = {} },
  } }, {
    status = "ok",
    snapshot = { owner_id = "current", items = { [3819] = { item_id = 3819, quantity = 5 } } },
  })
  local pool = Core.build_account_material_pool(preview)
  assert_equal(5, pool.items[3819].quantity)
  assert_equal("realtime", pool.items[3819].contributions[1].origin)
end)
```

- [ ] **Step 2: 确认该测试失败**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新测试失败，因为库存池现仅接纳 `authoritative` 和 `supplemental_cache`。

- [ ] **Step 3: 最小化修改可信来源判断**

将 `Core.build_account_material_pool` 的来源条件调整为：

```lua
local trusted_origin = resolved and (
  resolved.origin == "realtime"
  or resolved.origin == "authoritative"
  or resolved.origin == "supplemental_cache"
)
if trusted_origin then
  for item_id, item in pairs(resolved.items or {}) do
    local quantity = item.quantity or 0
    local entry = pool.items[item_id] or {
      item_id = item_id,
      quantity = 0,
      contributions = {},
    }
    entry.quantity = entry.quantity + quantity
    entry.contributions[#entry.contributions + 1] = {
      owner_id = character.owner_id,
      owner_label = character.owner_label,
      source = source,
      origin = resolved.origin,
      quantity = quantity,
    }
    pool.items[item_id] = entry
  end
end
```

- [ ] **Step 4: 运行完整测试**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 所有测试通过；实时背包数量为 5，陌生角色的 99 不入池。

- [ ] **Step 5: 提交核心修复**

```powershell
git add -- alchemy-advisor-probe/Core.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "fix: include realtime bags in account inventory"
```

### Task 2: 打开面板时自动关联当前角色

**Files:**
- Modify: `alchemy-advisor-probe/WowEntry.lua:45-57`
- Test: `alchemy-advisor-probe/tests/core_spec.lua:1793-1828`

- [ ] **Step 1: 写入失败测试**

在面板模型测试组添加：

```lua
test("automatically links the current character before building the panel inventory", function()
  local db = {}
  local entry = Entry.new({
    db = db,
    now = function() return 42 end,
    get_player_identity = function()
      return { full_name = "新角色", realm = "PvP", guid = "Player-new" }
    end,
    syndicator = { API = {
      GetCurrentCharacter = function() return "新角色-PvP" end,
      GetAllCharacters = function() return { "新角色-PvP", "未确认角色-PvP" } end,
      GetByCharacterFullName = function(name)
        if name == "新角色-PvP" then return { bags = { { { itemID = 3819, itemCount = 5 } } } } end
        return { bags = { { { itemID = 3819, itemCount = 99 } } } }
      end,
    } },
    container = { GetContainerNumSlots = function() return 0 end, GetContainerItemInfo = function() return nil end },
    backpack_container_ids = { 0 },
    get_alatradeskill_private = function() return nil end,
    print = function() end,
  })
  entry:build_crafting_panel_model()
  assert_equal("新角色-PvP", db.syndicator_owner_links["Player-new"].syndicator_owner)
end)
```

- [ ] **Step 2: 确认该测试失败**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新测试失败，因为 `build_crafting_panel_model` 还没有调用关联方法。

- [ ] **Step 3: 在面板构建入口加入非阻塞关联**

在 `Entry:build_crafting_panel_model()` 的首行、刷新配方前加入：

```lua
self.adapter:link_current_syndicator_owner()
```

不使用该调用的返回值阻塞后续流程；Syndicator、身份或接口不可用时，既有快照、既有关联和面板渲染保持可用。

- [ ] **Step 4: 增加幂等检查并运行测试**

在同一测试中第二次调用 `entry:build_crafting_panel_model()`，并增加：

```lua
local links = 0
for _ in pairs(db.syndicator_owner_links) do links = links + 1 end
assert_equal(1, links)
assert_equal("新角色-PvP", db.syndicator_owner_links["Player-new"].syndicator_owner)
```

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 所有测试通过；当前 GUID 仅有一条关联，未确认角色仍不会进入账户库存。

- [ ] **Step 5: 提交入口修复**

```powershell
git add -- alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: auto-link characters when opening panel"
```

### Task 3: 全量回归与容量复核

**Files:**
- Modify: none
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 运行全量回归**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: `0 failed`，并覆盖自动关联、实时背包汇总和未关联角色排除。

- [ ] **Step 2: 确认保存结构仍为覆盖式**

Run: `rg -n "recipe_snapshots\[|inventory_snapshots\[|syndicator_owner_links\[" alchemy-advisor-probe/Core.lua alchemy-advisor-probe/WowAdapter.lua`

Expected: 三类持久化表均按 GUID 键覆盖；面板构建、价格读取和 Syndicator 读取过程中没有追加历史列表。

- [ ] **Step 3: 完成交付核对**

确认 Git 变更中不含未跟踪的 `.superpowers/`，报告测试结果；若前两个任务均已提交，本任务不创建空提交。

