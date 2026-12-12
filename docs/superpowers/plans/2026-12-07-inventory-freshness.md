# 库存新鲜度 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让当前登录角色的实时背包数量覆盖旧快照，同时继续从已关联角色的 Syndicator 缓存汇总材料。

**Architecture:** 面板构建时先采集当前角色背包；该快照保存到现有数据库。库存合并函数接收当前角色 ID，并在该角色的背包来源存在实时快照时采用它；其他角色继续按已关联的 Syndicator 数据补充。银行与邮件逻辑保持不变。

**Tech Stack:** WoW Lua、Syndicator/Baganator 公共 API、fengari 测试。

---

### Task 1: 为当前角色背包的新鲜度建立回归测试

**Files:**
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入失败测试**

在 `build_inventory_reconciliation_preview` 的现有测试之后，加入一个数据库背包快照为空而 Syndicator 缓存为 `3819=5` 的测试；传入 `current_owner_id = "Player-current"`，断言合并后的背包条目为 5，来源为 `realtime`。

```lua
assert_equal(5, preview.linked[1].sources.bags.items[3819].quantity)
assert_equal("realtime", preview.linked[1].sources.bags.origin)
```

- [ ] **Step 2: 运行测试确认失败**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新测试失败，因为合并函数尚未接收当前角色与实时背包数据。

### Task 2: 当前角色实时扫描并合并

**Files:**
- Modify: `alchemy-advisor-probe/WowEntry.lua:29-67`
- Modify: `alchemy-advisor-probe/Core.lua:235-303`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 最小实现**

在 `Entry:build_crafting_panel_model` 中调用 `capture_backpack_inventory()`，并将结果的快照与当前角色 GUID 传给库存合并。扩展 `Core.build_inventory_reconciliation_preview(db, syndicator_result, current_inventory)`：当已关联角色与 `current_inventory.owner_id` 相同且快照状态为 `ok` 时，使用该背包 items，标记 `origin = "realtime"`；否则保持现有“保存快照、再 Syndicator 补充”的逻辑。

```lua
if current_inventory and current_inventory.status == "ok" and current_inventory.snapshot.owner_id == owner_id then
  character.sources.bags = { origin = "realtime", items = current_inventory.snapshot.items or {} }
elseif snapshot then
  character.sources.bags = { origin = "authoritative", items = snapshot.items or {} }
end
```

- [ ] **Step 2: 运行全部测试确认通过**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 所有测试通过，新增测试验证黑莲花等当前背包物品不再被旧快照遮蔽。

- [ ] **Step 3: 提交变更**

```bash
git add alchemy-advisor-probe/Core.lua alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/tests/core_spec.lua docs/superpowers/specs/2026-12-07-inventory-freshness-design.md docs/superpowers/plans/2026-12-07-inventory-freshness.md
git commit -m "fix: refresh current character inventory"
```
