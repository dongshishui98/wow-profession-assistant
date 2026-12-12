# 资产页紧凑表格布局 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将资产页改造成可滚动、可分类折叠、可按列排序的 WoW 风格资产表，并在全插件统一低于一金的金额显示。

**Architecture:** `AssetPageService` 保持跨角色分组和 movers 输出；`Panel` 保存会话内折叠/排序状态并渲染固定表头与滚动内容。金额格式集中在 `Panel.lua` 的公共格式函数。

**Tech Stack:** Lua 5.1 WoW UI API、`Panel`、`AssetPageService`、Fengari。

---

### Task 1: 统一金额格式

**Files:**
- Modify: `alchemy-advisor-probe/Panel.lua:18-35`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入失败测试。**

添加测试 `formats sub-gold and zero money values without a leading zero gold`：断言 `Panel.plain_money(5320)` 为 `53s 20c`，`Panel.plain_money(0)` 为 `0g 0s 0c`，`Panel.plain_money(-5320)` 为 `-53s 20c`，并断言 `Panel.money(5320)` 不含 `UI-GoldIcon`、`Panel.money(0)` 含金图标。

- [ ] **Step 2: 运行测试并确认失败。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 公开格式函数不存在，或低于一金仍带 `0g`。

- [ ] **Step 3: 最小实现。**

将局部 `money`、`plain_money` 导出为 `Panel.money`、`Panel.plain_money`，局部别名继续服务旧调用。计算 gold/silver/copper 后，只有 `gold > 0 or value == 0` 时拼接金币；银铜始终显示；图标函数只在金币显示时插入金图标；负值先取绝对值，结果前添加负号。

- [ ] **Step 4: 运行测试并确认通过。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新旧所有 Lua 测试通过。

- [ ] **Step 5: 提交。**

Commit: `feat: compact sub-gold money display`，文件仅为 `Panel.lua` 和 `tests/core_spec.lua`。

### Task 2: 建立资产表状态、排序和趋势映射

**Files:**
- Modify: `alchemy-advisor-probe/Panel.lua:259-284, 696-783`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入失败测试。**

添加测试 `sorts one asset category by the selected column and maps top movers to markers`：两条物品记录分别验证默认货值降序、点击 name 后的名称正序，以及 `gainers={{item_id=2,rank=1}}` 映射为 `▲1`、`losers={{item_id=1,rank=2}}` 映射为 `▼2`。添加测试 `defaults core categories open and other categories closed`，断言 materials/products/consumables 为 true，other 为 false。

- [ ] **Step 2: 运行测试并确认失败。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: `sorted_asset_items`、`asset_trend_markers` 和分类状态方法不存在。

- [ ] **Step 3: 最小实现。**

在 `Panel.new` 初始化 `asset_expanded_groups={}`、`asset_sort_column="value"`、`asset_sort_descending=true`。实现 `asset_group_expanded(owner_id, kind)`、`toggle_asset_group(owner_id, kind)`、`toggle_asset_sort(column)`、`sorted_asset_items(items)`、`asset_trend_markers(movers)`。

`name` 新列默认正序；`quantity`、`price`、`value`、`auctions` 新列默认降序；同列再次点击反转。稳定平局用 item_id。movers 映射只输出 top five 文本和颜色，上涨优先于异常重复下跌。

- [ ] **Step 4: 运行测试并确认通过。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新状态测试和既有资产模型测试通过。

- [ ] **Step 5: 提交。**

Commit: `feat: add asset table state and trend markers`，文件仅为 `Panel.lua` 和 `tests/core_spec.lua`。

### Task 3: 渲染横向摘要、固定表头与滚动表格

**Files:**
- Modify: `alchemy-advisor-probe/Panel.lua:40-65, 530-585, 696-783`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入失败测试。**

添加测试 `builds a compact horizontal asset overview`，对 topbar 输入断言 `Panel.asset_overview_metrics` 输出 6 项且首尾标签为“总资产”“邮箱”。添加测试 `formats an asset table row into aligned columns`，对梦叶草断言名称、`53s 20c` 单价与 `▲1` 趋势值。

- [ ] **Step 2: 运行测试并确认失败。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 摘要和表格行函数不存在。

- [ ] **Step 3: 实现横向摘要和框架。**

用 `asset_overview_metrics` 固定输出总资产、现金、在售、背包、银行、邮箱。`ensure_asset_frames` 创建六组 label/value 与一条次级状态文本；资产页激活时隐藏 filter、sort、investment、max_crafts、price_timestamp、配方行和配方详情容器。

创建固定表头和 `ScrollFrame`/`scroll_child`；设置 `scroll_child:SetClipsChildren(true)`；列宽依序为物品 190、数量 46、最低单价 90、货值 100、挂单 46、趋势 58；滚动偏移限定在 0 到 `max(0, content_height-viewport_height)`。

- [ ] **Step 4: 实现角色、分类和物品行。**

角色行触发 `toggle_asset_owner`，分类行触发 `toggle_asset_group`。仅在展开分类中渲染 `sorted_asset_items(group.items)` 的六列行；materials/products/consumables 默认展开，other 默认折叠；待扫描项作为 other 内默认折叠子分类。删除列表末尾的涨跌榜行，趋势列读取 `asset_trend_markers(model.movers)`。

- [ ] **Step 5: 运行测试并确认通过。**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 摘要、表格行、滚动渲染、既有资产/图表测试全部通过。

- [ ] **Step 6: 提交。**

Commit: `feat: render compact scrollable asset table`，文件仅为 `Panel.lua` 和 `tests/core_spec.lua`。

### Task 4: 全量验证与部署

**Files:**
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\Panel.lua`

- [ ] **Step 1: 运行全量验证。**

Run sequentially: `npm test`; `python -m unittest discover -s tools/tests`; `git diff --check`.

Expected: 两套 Lua 测试与 Python 工具测试均通过，diff 检查无输出。

- [ ] **Step 2: 部署并核对哈希。**

复制工作树中的 `alchemy-advisor-probe/Panel.lua` 到已安装插件目录的同名文件，分别运行 SHA-256 并确认相同。

- [ ] **Step 3: 游戏内验收。**

`/reload` 后打开资产页，检查六项横向摘要、左栏裁剪滚动、默认分类展开状态、两次点击列标题的排序反转、趋势列 `▲N/▼N`、末尾无独立涨跌榜，以及资产/配方页低于一金时不显示 `0g`。
