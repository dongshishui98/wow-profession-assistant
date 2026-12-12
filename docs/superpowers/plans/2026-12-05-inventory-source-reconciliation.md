# 多角色库存来源合并 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 建立当前角色 GUID 到 Syndicator 角色缓存名的显式关联，并只读输出不重复的多角色库存合并预览。

**Architecture:** `WowAdapter` 读取当前 GUID 和 `Syndicator.API.GetCurrentCharacter()`，只把明确配对保存到本插件数据库。`Core` 依据“GUID 快照优先、缺失来源才用已关联缓存”的规则生成预览，未关联缓存独立列出。`WowEntry` 提供关联与预览命令；利润模型不调用这些函数。

**Tech Stack:** WoW Lua、Syndicator API、本插件账号级 SavedVariables、fengari Lua 测试。

---

### Task 1: 保存显式 GUID—缓存角色关联

**Files:**
- Modify: `alchemy-advisor-probe/Core.lua`
- Modify: `alchemy-advisor-probe/WowAdapter.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试**

```lua
local db = {}
Core.store_syndicator_owner_link(db, {
  owner_id = "Player-6753-042A9A8F",
  owner_label = "呼哧嘿-哈哈",
  syndicator_owner = "呼哧嘿 哈哈-PvP",
  linked_at = 10,
})
assert_equal("呼哧嘿 哈哈-PvP", db.syndicator_owner_links["Player-6753-042A9A8F"].syndicator_owner)
```

- [ ] **Step 2: 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`，确认因关联存储函数缺失而失败。**

- [ ] **Step 3: 在 `Core.lua` 实现仅接受非空 GUID 与非空 Syndicator 角色名的关联存储；无效输入返回 `invalid` 且不修改数据库。**

- [ ] **Step 4: 在 `WowAdapter.lua` 实现 `link_current_syndicator_owner()`：调用 `get_current_owner()`、动态 Syndicator API 的 `GetCurrentCharacter()`，保存 `linked_at=environment.now()`。**

- [ ] **Step 5: 再运行 Probe 测试，确认通过。**

### Task 2: 生成权威优先的库存预览

**Files:**
- Modify: `alchemy-advisor-probe/Core.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试：同一 GUID 的 `bags` 已有快照且 Syndicator 也有缓存时，预览使用快照数量并标记 `authoritative`。**

```lua
assert_equal(2, preview.linked[1].sources.bags.items[3819].quantity)
assert_equal("authoritative", preview.linked[1].sources.bags.origin)
```

- [ ] **Step 2: 运行测试，确认因预览函数缺失而失败。**

- [ ] **Step 3: 写第二个失败测试：快照缺少 `character_bank` 时，预览使用已关联 Syndicator 的银行缓存并标记 `supplemental_cache`。**

- [ ] **Step 4: 最小实现 `Core.build_inventory_reconciliation_preview(db, syndicator_result)`：逐条 GUID 关联处理 `bags`、`character_bank`；不相加；将没有关联的 Syndicator 角色放入 `unlinked_cache`。**

- [ ] **Step 5: 再运行 Probe 测试，确认两个规则通过。**

### Task 3: 增加只读命令与真机验收

**Files:**
- Modify: `alchemy-advisor-probe/WowEntry.lua`
- Modify: `alchemy-advisor-probe/Addon.lua`
- Modify: `alchemy-advisor-probe/README.md`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试：`inventorylink` 输出当前 GUID 与 Syndicator 角色名；`inventorypreview` 输出每角色、每来源的 origin 和四项测试物品数量，且不调用库存采集函数。**
- [ ] **Step 2: 运行测试，确认命令方法缺失而失败。**
- [ ] **Step 3: 实现命令。`inventorylink` 只写本项目的 `syndicator_owner_links`；`inventorypreview` 只读快照和 Syndicator 缓存。**
- [ ] **Step 4: 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua; npm test; git diff --check`。**
- [ ] **Step 5: 部署 Lua 文件并比较 SHA-256。主号、小号各执行一次 `/alchemyadvisorprobe inventorylink`；随后任一角色执行 `/alchemyadvisorprobe inventorypreview`，核对两个角色与 `bags`、`character_bank` 的来源标记及四项物品数量。**
- [ ] **Step 6: 仅在自动测试和真机预览均通过后提交 `feat: reconcile account inventory sources`。**
