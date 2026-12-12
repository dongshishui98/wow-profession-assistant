# 核心物资资产与行情助手 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在专业加工助手中提供按账号汇总的核心物资资产、在售货值、材料异动榜和三个月价格曲线。

**Architecture:** 资产分类、估值、价格压缩和异动计算放入纯 Lua 服务；WoW 适配器只读取 Auctionator、Syndicator 与游戏公开 API；面板只渲染资产模型和交互。每个角色只保存最新资产快照，行情只保存最近 7 天原始点和最近 3 个月周均点。

**Tech Stack:** WoW Lua、Auctionator、Syndicator、`C_Item`、现有 SavedVariables、Fengari。

---

## 文件结构

- Create: `alchemy-advisor-probe/AssetService.lua` — 核心物资分类、资产估值、历史压缩、异动榜。
- Modify: `alchemy-advisor-probe/AlchemyAdvisorProbe.toc` — 在入口代码前加载资产服务。
- Modify: `alchemy-advisor-probe/WowAdapter.lua` — 读取可交易物品类型、现金、邮件金币和可选在售缓存。
- Modify: `alchemy-advisor-probe/WowEntry.lua` — 在扫描完成与资产页打开时组装资产模型。
- Modify: `alchemy-advisor-probe/Panel.lua` — 资产标签、角色折叠列表、详情和悬浮曲线。
- Modify: `alchemy-advisor-probe/Addon.lua` — 绑定资产页入口和扫描完成后的刷新。
- Modify: `alchemy-advisor-probe/tests/core_spec.lua` — 服务、降级、存储边界和面板模型回归。
- Modify: `22-专业加工助手使用说明.md` — 说明外部插件、缓存口径及资产页限制。

### Task 1: 建立核心物资分类和资产汇总服务

**Files:** Create `alchemy-advisor-probe/AssetService.lua`; modify `alchemy-advisor-probe/AlchemyAdvisorProbe.toc`, `alchemy-advisor-probe/tests/core_spec.lua`.

- [ ] 写入失败测试，验证 `classify_item` 将 `Trade Goods`/`Tradeskill` 归为 `materials`，`Consumable` 归为 `consumables`，`Recipe` 归为 `products`，未知类型返回 `other`；验证非可交易物品返回 `ignored`。
- [ ] 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`；预期因 `AssetService` 不存在失败。
- [ ] 实现 `AssetService.classify_item(info)`：接受 `{ item_id, class_name, subclass_name, tradable }`，返回 `materials`、`products`、`consumables`、`other` 或 `ignored`；禁止把任务物品和不可交易装备归入核心资产。
- [ ] 实现 `AssetService.build_summary(input)`，输入角色来源 `{ bags, character_bank, mail, auctions, cash, mail_cash }` 与估值表；输出顶栏金额、按角色/分类聚合项、未估值核心物品、覆盖度和物品来源分布。无价格物品保留数量但不累加货值。
- [ ] 再次运行全量测试；预期通过。
- [ ] 提交：`git add -- alchemy-advisor-probe/AssetService.lua alchemy-advisor-probe/AlchemyAdvisorProbe.toc alchemy-advisor-probe/tests/core_spec.lua`，然后 `git commit -m "feat: add core asset summary service"`。

### Task 2: 实现扫描驱动的行情历史与清理

**Files:** Modify `alchemy-advisor-probe/AssetService.lua`, `alchemy-advisor-probe/tests/core_spec.lua`.

- [ ] 写入失败测试：在同一物品的历史中，7 天内两个扫描点完整保留；8 天前同自然周的两个点压成一个均价；超过 90 天的点删除。
- [ ] 运行全量测试；预期因 `record_market_scan` 不存在失败。
- [ ] 实现 `AssetService.record_market_scan(db, captured_at, prices)`，只接受 `{ item_id = { status = "ok", unit_price_copper = number } }`；将点存入 `db.asset_market_history[item_id]` 并立即调用 `prune_market_history`。
- [ ] 实现 `AssetService.prune_market_history(history, now)`：最近 7 天保留 `kind="scan"`；此前同 ISO 周合并为 `{ kind="weekly_average", started_at, ended_at, unit_price_copper }`；删除 90 天以前的点；对每物品和全局条目使用确定性上限，不保存扫描原始对象。
- [ ] 实现 `AssetService.latest_price(history)` 和 `AssetService.top_movers(histories, now, 5)`；后者只接收材料 ID 集合，使用近 7 天首末有效点，分别返回上涨/下跌至多 5 项。
- [ ] 再次运行全量测试；预期通过。
- [ ] 提交：`git add -- alchemy-advisor-probe/AssetService.lua alchemy-advisor-probe/tests/core_spec.lua`，然后 `git commit -m "feat: retain bounded market history"`。

### Task 3: 读取角色现金、物品类型与可选在售数据

**Files:** Modify `alchemy-advisor-probe/WowAdapter.lua`, `alchemy-advisor-probe/Addon.lua`, `alchemy-advisor-probe/tests/core_spec.lua`.

- [ ] 写入失败测试：公开物品 API 返回类型时生成 `{ class_name, subclass_name, tradable }`；缺少 API 时返回 `unavailable`；随身金币和邮件金币分别被保留而非归零。
- [ ] 运行全量测试；预期因新适配器方法不存在失败。
- [ ] 实现 `Adapter:read_item_classification(item_ids)`，使用可用的 `C_Item.GetItemInfo`/兼容回退 API，并为不可读条目返回明确状态，不阻断其他项目。
- [ ] 实现 `Adapter:capture_current_asset_state()`，输出当前角色背包、角色银行、邮件附件、随身金币与邮件金币的最新状态；复用已有 GUID 与 Syndicator 关联，不创建扫描历史数组。
- [ ] 实现 `Adapter:read_account_auction_listings()`，仅在可探测到 Auctionator/Syndicator 的可读挂单缓存时返回每角色 `{ item_id, quantity, buyout_total }`；否则返回 `{ status="unavailable" }`。禁止将不可用当作零。
- [ ] 在 `Addon.lua` 注入需要的 WoW API 环境函数；保留 API 不存在时的安全降级。
- [ ] 再次运行全量测试；预期通过。
- [ ] 提交：`git add -- alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/Addon.lua alchemy-advisor-probe/tests/core_spec.lua`，然后 `git commit -m "feat: read account asset sources"`。

### Task 4: 构建资产页模型并绑定完整扫描

**Files:** Modify `alchemy-advisor-probe/WowEntry.lua`, `alchemy-advisor-probe/Addon.lua`, `alchemy-advisor-probe/tests/core_spec.lua`.

- [ ] 写入失败测试：完整扫描完成后才调用 `record_market_scan`；打开资产页不会追加新价格点；无当前价格但有历史价的物品使用历史价；完全无价物品出现在未估值组且不影响总额。
- [ ] 运行全量测试；预期失败，因为入口没有资产模型和扫描回调。
- [ ] 在 `Entry.new` 绑定 `panel.on_asset_selected` 与 `panel.on_asset_character_selected`；新增 `Entry:build_asset_model()`，组合账号库存、当前角色资产、物品分类、Auctionator 价格、已有行情历史和挂单读取结果。
- [ ] 扩展 `watch_auctionator_full_scan()` 回调：仅 `ScanComplete` 时重读当前已知核心物资价格、写入受限历史并重建已打开的资产页；`ScanStart`、`ScanProgress`、`ScanFailed` 不写价格点。
- [ ] 模型排序固定为当前角色核心分类优先、其他角色摘要其后、未估值最后；材料异动榜来自 `top_movers`。
- [ ] 再次运行全量测试；预期通过。
- [ ] 提交：`git add -- alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/Addon.lua alchemy-advisor-probe/tests/core_spec.lua`，然后 `git commit -m "feat: build account asset market model"`。

### Task 5: 渲染资产页、悬浮曲线和折叠列表

**Files:** Modify `alchemy-advisor-probe/Panel.lua`, `alchemy-advisor-probe/tests/core_spec.lua`.

- [ ] 写入失败测试：格式化后的资产顶栏含“已估值核心资产、现金、在售、背包、银行、邮箱、覆盖度”；未估值项显示 `—`；曲线 tooltip 格式同时覆盖原始扫描和周平均点。
- [ ] 运行全量测试；预期因格式化函数不存在失败。
- [ ] 为主面板加入“资产”标签；顶部显示只读资产数字；左侧渲染涨幅前 5、跌幅前 5、当前角色分类、其他角色折叠摘要和默认折叠的未估值组。
- [ ] 右侧渲染选中物品的来源分布和三个月折线。将点位数据保存到按钮/区域；鼠标进入点位时使用 `GameTooltip` 显示原始扫描精确时间，或周平均起止时间与单价；缺失期不绘制连接线。
- [ ] 在在售或邮箱金币数据不可用时显示简短状态，而不显示零或阻塞页面。
- [ ] 再次运行全量测试；预期通过。
- [ ] 提交：`git add -- alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/tests/core_spec.lua`，然后 `git commit -m "feat: render asset market assistant"`。

### Task 6: 回归、说明与存储审计

**Files:** Modify `alchemy-advisor-probe/tests/core_spec.lua`, `22-专业加工助手使用说明.md`.

- [ ] 添加回归测试：多角色同物品合并估值、实际挂单一口价、邮件金币、价格缺失降级、异动榜最多各 5 项、90 天过期清理、扫描失败不写行情。
- [ ] 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`；预期 0 failed。
- [ ] 运行 `rg -n "asset_market_history|inventory_snapshots|profession_snapshots|syndicator_owner_links" alchemy-advisor-probe`；确认角色状态为覆盖式快照，行情仅保留有上限的压缩点。
- [ ] 更新 Obsidian 使用说明：用途、完整扫描触发行情记录、估值覆盖度、历史价与未估值含义、Auctionator/Syndicator/AlaTradeSkill/QuestieDB 的用途与“缺失即降级”的边界。
- [ ] 提交：`git add -- alchemy-advisor-probe/tests/core_spec.lua; git commit -m "test: verify asset market retention"`；Obsidian 笔记不纳入插件仓库提交。
