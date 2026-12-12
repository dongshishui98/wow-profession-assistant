# Account Material Table Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 为已 GUID 关联的同账号角色，显示材料的背包、个人银行、邮件在途和小计；拍卖行只采购统一调度后剩余缺口。

**Architecture:** `WowAdapter` 将 Syndicator 邮件附件归一化。 `Core` 仅汇总已关联角色、保留来源可用性并生成材料角色行。 `Panel` 用固定列 FontString 渲染可滚动材料卡片，不依赖空格对齐。

**Tech Stack:** WoW Lua、Syndicator API、Fengari 单元测试、WoW Frame/FontString。

---

### Task 1: 归一化 Syndicator 邮件库存

**Files:**
- Modify: `alchemy-advisor-probe/WowAdapter.lua:211-269`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试。**

```lua
test("reads syndicator mail attachments", function()
  local adapter = Adapter.new({ syndicator = { API = {
    GetAllCharacters = function() return { "角色-PvP" } end,
    GetByCharacterFullName = function() return { bags = {}, bank = {}, bankTabs = {}, mail = {
      { itemID = 3819, itemCount = 2 }, { itemID = 3819, itemCount = 1 },
    } } end,
  } } })
  local result = adapter:read_syndicator_inventory()
  assert_equal(result.status, "ok")
  assert_equal(result.characters["角色-PvP"].mail[3819], 3)
end)
```

- [ ] **Step 2: 运行红灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新断言因 `mail` 未实现而失败。

- [ ] **Step 3: 实现最小归一化。**

`read_syndicator_inventory` 创建 `{ bags = {}, character_bank = {}, mail = {} }`，使用现有严格的 `add_container_items` 校验解析 `{ character.mail }`。无邮件字段应产生空表，不应报不兼容。

- [ ] **Step 4: 运行绿灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 全部通过。

- [ ] **Step 5: 提交。**

Run: `git add alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/tests/core_spec.lua && git commit -m "feat: read syndicator mail inventory"`

### Task 2: 将邮件并入关联角色材料池

**Files:**
- Modify: `alchemy-advisor-probe/Core.lua:235-333`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试。**

```lua
test("pools linked character mail but excludes unlinked cache", function()
  local db = { syndicator_owner_links = { main = {
    owner_label = "主号", syndicator_owner = "主号-PvP",
  } }, inventory_snapshots = {} }
  local preview = Core.build_inventory_reconciliation_preview(db, { status = "ok", characters = {
    ["主号-PvP"] = { bags = {}, character_bank = {}, mail = { [3819] = 2 } },
    ["陌生人-PvP"] = { bags = { [3819] = 99 }, character_bank = {}, mail = {} },
  } })
  local pool = Core.build_account_material_pool(preview)
  assert_equal(pool.items[3819].quantity, 2)
  assert_equal(pool.items[3819].contributions[1].source, "mail")
end)
```

- [ ] **Step 2: 运行红灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 邮件贡献不存在而失败。

- [ ] **Step 3: 最小实现。**

在预览中为每个已关联角色添加 `sources.mail`：缓存存在即 `{ origin = "supplemental_cache", items = normalize_cache_items(cache_character.mail) }`，否则 `{ origin = "missing", items = {} }`。池循环变为 `bags`、`character_bank`、`mail`，并保存 `pool.characters` 的角色标签与来源，供界面读取。绝不把 `unlinked_cache` 纳入池。

- [ ] **Step 4: 运行绿灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 全部通过。

- [ ] **Step 5: 提交。**

Run: `git add alchemy-advisor-probe/Core.lua alchemy-advisor-probe/tests/core_spec.lua && git commit -m "feat: include linked mail in material pool"`

### Task 3: 构建材料的角色明细模型

**Files:**
- Modify: `alchemy-advisor-probe/Core.lua:300-480`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试。**

```lua
test("builds per-character material allocation", function()
  local pool = { status = "ok", characters = { { owner_label = "主号", sources = {
    bags = { origin = "authoritative", items = { [3819] = { quantity = 1 } } },
    character_bank = { origin = "supplemental_cache", items = { [3819] = { quantity = 2 } } },
    mail = { origin = "missing", items = {} },
  } } } }
  local allocation = Core.build_material_allocation(pool, {
    item_id = 3819, name = "冬刺草", required = 4, available = 3, missing = 1,
  })
  assert_equal(allocation.rows[1].bags, 1)
  assert_equal(allocation.rows[1].bank, 2)
  assert_equal(allocation.rows[1].mail, nil)
  assert_equal(allocation.rows[1].subtotal, 3)
end)
```

- [ ] **Step 2: 运行红灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: `Core.build_material_allocation` 未定义。

- [ ] **Step 3: 实现纯函数。**

新增 `Core.build_material_allocation(pool, material)`，每个角色返回 `{ owner_label, bags, bank, mail, subtotal }`。来源为 `missing` 时相应值必须是 `nil`（界面显示 `--`），已扫描但为零则为 `0`。在 `build_crafting_panel_model` 内为每个 `material_list` 条目填入 `entry.allocation`。材料缺口仍使用池总量，所以邮件会自动从 Auctionator 清单中扣除。

- [ ] **Step 4: 运行绿灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 全部通过。

- [ ] **Step 5: 提交。**

Run: `git add alchemy-advisor-probe/Core.lua alchemy-advisor-probe/tests/core_spec.lua && git commit -m "feat: expose account material allocation"`

### Task 4: 渲染可滚动的材料角色表

**Files:**
- Modify: `alchemy-advisor-probe/Panel.lua:1-250`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试。**

```lua
test("formats missing allocation sources as dashes", function()
  local lines = Panel.format_material_allocation({ name = "冬刺草", required = 2, available = 1, missing = 1,
    rows = { { owner_label = "主号", bags = 1, bank = nil, mail = 0, subtotal = 1 } },
  })
  assert_equal(lines.rows[1].bank, "--")
  assert_equal(lines.rows[1].mail, "0")
end)
```

- [ ] **Step 2: 运行红灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: `Panel.format_material_allocation` 未定义。

- [ ] **Step 3: 实现固定列视图。**

实现格式函数；面板调整为 `1120 x 560`，左栏 `490` 宽、右栏 `588` 宽，配方行 `460` 宽，保证三列金额单行。 `money` 使用 `|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:0:0|t`、银、铜图标替代 `g/s/c`。右栏新增 `ScrollFrame`；每张材料卡独立显示标题（需求/可调度/缺口）、表头（角色/背包/银行/邮件/小计）及每个角色的固定列 FontString。渲染前隐藏旧卡片，搜索按钮和状态栏保持右栏底部。

- [ ] **Step 4: 运行绿灯测试。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 全部通过。

- [ ] **Step 5: 提交。**

Run: `git add alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/tests/core_spec.lua && git commit -m "feat: show account material tables in panel"`

### Task 5: 回归、部署、验证

**Files:**
- Deploy: `D:/World of Warcraft/_forever_/Interface/AddOns/AlchemyAdvisorProbe/Core.lua`
- Deploy: `D:/World of Warcraft/_forever_/Interface/AddOns/AlchemyAdvisorProbe/WowAdapter.lua`
- Deploy: `D:/World of Warcraft/_forever_/Interface/AddOns/AlchemyAdvisorProbe/Panel.lua`

- [ ] **Step 1: 运行完整回归。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 零失败。

- [ ] **Step 2: 部署并校验哈希。**

Run: `Copy-Item -LiteralPath <source> -Destination <deployed> -Force; Get-FileHash <source>; Get-FileHash <deployed>`

Expected: 三个目标文件的 SHA-256 各自与源文件一致。

- [ ] **Step 3: 提交残余文档（若有）。**

Run: `git status --short`

若 README 没有变化，不创建空提交。
