# Asset Valuation Data-First Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让所有可交易的账号资产从 Auctionator 缓存或保存的历史价得到正确货值，而不受展示分类限制。

**Architecture:** `AssetService` 统一兼容新旧物品分类字段，但分类不再决定估值资格。`WowEntry` 从资产快照收集所有有效可交易物品 ID，再交给现有 Auctionator 读取器；`AssetPageService` 保持当前价优先、历史价回退、待扫描最后的模型语义。测试覆盖字段兼容、装备/other 估值、历史回退与非交易物品排除。

**Tech Stack:** WoW Lua、Auctionator v1 缓存 API、SavedVariables、Fengari。

---

### Task 1: 修正分类字段兼容与报价候选收集

**Files:**
- Modify: `alchemy-advisor-probe/AssetService.lua`
- Modify: `alchemy-advisor-probe/WowEntry.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入失败回归测试**

在 `core_spec.lua` 增加资产快照，至少含：

```lua
local snapshots = { characters = {
  main = { bags = {
    { item_id = 101, quantity = 2, item_class = "Trade Goods" },
    { item_id = 102, quantity = 1, item_class = "Armor" },
    { item_id = 103, quantity = 1, tradable = false, item_class = "Trade Goods" },
  } },
} }
assert_deep_equal({ 101, 102 }, Entry.asset_item_ids(snapshots))
assert_equal("materials", AssetService.classify_item({ item_class = "Trade Goods" }))
assert_equal("other", AssetService.classify_item({ item_class = "Armor" }))
```

并保留一条 `class_name = "Consumable"` 的旧字段兼容断言。

- [ ] **Step 2: 运行测试确认失败**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新增断言失败，因为 `item_class` 未被分类函数读取，`other` 类装备未进入报价 ID 列表。

- [ ] **Step 3: 实现最小修复**

在 `AssetService.classify_item(info)` 中读取：

```lua
local class_name = info.item_class or info.class_name
local subclass_name = info.item_subclass or info.subclass_name
```

使用 `class_name` / `subclass_name` 执行当前分类规则。`WowEntry.asset_item_ids` 仅过滤无效 ID 或 `tradable == false`；删除材料、制成品、消耗品的资格过滤，确保 `other` 的可交易装备也进入 ID 集合。保留 ID 去重和稳定排序。

- [ ] **Step 4: 运行测试确认通过**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: PASS，且新测试确认 101 与 102 均进入报价列表，103 不进入。

- [ ] **Step 5: 提交**

```powershell
git add alchemy-advisor-probe/AssetService.lua alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "fix: price all tradable account assets"
```

### Task 2: 锁定当前价、历史价和待扫描的资产模型语义

**Files:**
- Modify: `alchemy-advisor-probe/AssetPageService.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入失败回归测试**

建立含三件物品的输入：一件拥有 Auctionator `unit_price_copper`，一件仅有 `asset_market_history` 最新点，一件没有任何报价。断言：

```lua
assert_equal("latest", current.pricing_state)
assert_equal(1250, current.current_value)
assert_equal("historical", historical.pricing_state)
assert_equal("unvalued", missing.pricing_state)
assert_equal(0, missing.current_value)
assert_equal(1250 + historical.current_value, model.summary.topbar.item_value)
```

将 `other` 类物品作为 current 或 historical 案例，证明它仍贡献总资产。

- [ ] **Step 2: 运行测试确认失败**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 在未修复 Task 1 时，`other` 类报价不会抵达模型；Task 1 后若已有语义则该测试直接通过，记录为现有正确行为而不作无关重构。

- [ ] **Step 3: 仅在测试揭露差异时作最小实现**

保证 `AssetPageService.build_asset_page_model` 处理顺序固定：有效 `valuations[item_id].unit_price_copper` 为 `latest`；否则 `AssetService.latest_price(history)` 为 `historical`；否则 `unvalued`。只将已估值项的 `current_value` 累入总资产；未估价项仍保留在待扫描集合。不得因分类为 `other` 排除有效报价。

- [ ] **Step 4: 运行全量回归**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua; npm test; python -m unittest discover -s tools/tests; git diff --check`

Expected: 全部通过，且无空白符错误。

- [ ] **Step 5: 提交**

```powershell
git add alchemy-advisor-probe/AssetPageService.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "test: preserve asset valuation fallbacks"
```

### Task 3: 部署前核验与实际客户端诊断

**Files:**
- Modify: `alchemy-advisor-probe/WowEntry.lua`（仅若需要输出最小诊断状态）
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入失败测试（如需要诊断）**

仅在现有资产页无法区分“没有可报价物品”与“Auctionator 缓存没有报价”时，增加模型级 `price_coverage` 断言，包含 `requested_count`、`quoted_count`、`historical_count` 与 `unvalued_count`，不记录任何额外行情点。

- [ ] **Step 2: 最小实现（如测试需要）**

将覆盖统计放入现有资产模型；只读地反映本次缓存读取和保存历史，绝不触发扫描或写入历史。

- [ ] **Step 3: 运行全量验证**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua; npm test; python -m unittest discover -s tools/tests; git diff --check`

Expected: 全部通过。

- [ ] **Step 4: 部署并校验文件一致性**

将明确列出的插件源文件复制到 `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe`，然后对每个部署文件执行 SHA-256 比对。不得删除目标目录的文件。

- [ ] **Step 5: 游戏内验收清单**

1. 执行 `/reload`。
2. 打开 Auctionator，确认曾完成完整扫描。
3. 打开“专业加工助手 → 资产”。
4. 确认至少一个背包内可交易物品显示最低单价和货值；总资产高于纯现金。
5. 若某物品依然待扫描，确认它在 Auctionator 当前缓存中确实无最低价，而不是被分类过滤。
