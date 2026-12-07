# Product Location Hints Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在配方简报显示制成品的本角色与其他关联角色库存位置。

**Architecture:** Core 从统一池的贡献记录生成稳定排序的位置提示；Entry 传入当前 GUID；Panel 将提示插在市场简报下方。

**Tech Stack:** WoW Lua、Fengari。

---

### Task 1: 生成制成品位置提示

**Files:** Modify `alchemy-advisor-probe/Core.lua`, `alchemy-advisor-probe/tests/core_spec.lua`.

- [ ] 写失败测试，传入背包、银行、邮件贡献，断言本角色背包排首且状态为 `direct`。
- [ ] 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`，确认函数未定义失败。
- [ ] 新增 `Core.build_product_location_hints(pool, item_id, current_owner_id)`，只读取贡献数量大于零的 bags、character_bank、mail，返回角色名、数量、来源、状态。
- [ ] 重跑测试，确认通过。

### Task 2: 将提示带入右侧简报

**Files:** Modify `alchemy-advisor-probe/WowEntry.lua`, `alchemy-advisor-probe/Panel.lua`, `alchemy-advisor-probe/tests/core_spec.lua`.

- [ ] 写失败测试，确认面板模型的配方包含位置提示。
- [ ] Entry 使用当前 owner ID 调用核心函数，Panel 以颜色与文案渲染提示。
- [ ] 运行完整测试并部署 `Core.lua`、`WowEntry.lua`、`Panel.lua`，比对 SHA-256。
