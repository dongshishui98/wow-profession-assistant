# Syndicator 账号库存补充源 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在不修改第三方数据、不参与经营计算的前提下，诊断并展示 Syndicator 对本账号角色背包和个人银行的离线物品缓存。

**Architecture:** `WowAdapter` 只负责探测并规整 Syndicator 的公开运行时 API 返回；`Core` 将规整结果作为独立、非权威诊断记录处理；`Addon` 通过一个独立命令输出摘要。现有 GUID 快照和库存计算不改动。

**Tech Stack:** WoW Lua、Syndicator API、fengari Lua 测试。

---

### Task 1: 规整第三方缓存数据

**Files:**
- Modify: `alchemy-advisor-probe/WowAdapter.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试**：断言 `read_syndicator_inventory()` 将角色 `bags`、`bank` 与 `bankTabs` 中的 `itemID`、`itemCount` 归并为物品数量。
- [ ] **Step 2: 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`，确认因该方法缺失而失败。**
- [ ] **Step 3: 以最小实现探测 `Syndicator.API.GetAllCharacters`、逐一读取 `GetByCharacterFullName` 并归并槽位。**
- [ ] **Step 4: 再运行同一测试，确认通过。**

### Task 2: 保持第三方结果为非权威诊断

**Files:**
- Modify: `alchemy-advisor-probe/Core.lua`
- Modify: `alchemy-advisor-probe/Addon.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写失败测试**：断言摘要明确标记 `authoritative=false`，并仅显示四项测试物品。
- [ ] **Step 2: 运行测试，确认因摘要方法缺失而失败。**
- [ ] **Step 3: 最小实现摘要和 `syndicatorinventory` 命令，只输出状态、角色数、可用来源和四项测试物品数量。**
- [ ] **Step 4: 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua; npm test; git diff --check`。**

### Task 3: 真机验收与记录

**Files:**
- Modify: `alchemy-advisor-probe/README.md`
- Modify: `docs/superpowers/specs/2026-12-05-syndicator-account-inventory-design.md`

- [ ] **Step 1: 复制更新后的 Probe Lua 文件到游戏 AddOns 目录并比较哈希。**
- [ ] **Step 2: 在游戏中执行 `/alchemyadvisorprobe syndicatorinventory`；预期显示角色数、来源与四项物品，但不写入或合并库存。**
- [ ] **Step 3: 对照一名离线角色的 Baganator 背包与个人银行显示。**
- [ ] **Step 4: 仅在自动测试和真机诊断均通过后提交 `feat: diagnose Syndicator account inventory cache`。**
