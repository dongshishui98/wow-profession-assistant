# 未学配方来源与拍卖行供货状态实施计划

> **实施提示：** 使用 `executing-plans` 按任务逐项完成、验证并提交。

**目标：** 为未学炼金配方在右栏提供来源、可点击地图导航及可靠的图纸拍卖行状态；外部插件只做可选补全。

**架构：** 新增纯 Lua 的 `RecipeSourceService`，由 `WowAdapter` 提供 WoW/外部插件数据，再由 `WowEntry` 注入既有配方面板模型。`Panel` 仅消费已经格式化的来源模型并动态安放材料表。Auctionator 完整扫描状态经事件总线维护，避免无依据地显示无货。

**技术栈：** WoW Lua、Auctionator v1 / EventBus、可选 QuestieDB、现有 Fengari 测试。

---

## 任务 1：建立纯来源模型与基础映射

**文件：**
- 新增：`alchemy-advisor-probe/RecipeSourceService.lua`
- 修改：`alchemy-advisor-probe/AlchemyAdvisorProbe.toc`
- 修改：`alchemy-advisor-probe/tests/core_spec.lua`

1. 在测试中先增加失败用例：
   - 未学配方能得到图纸物品与内置来源标签；
   - 重复来源按种类、NPC/物品、地点去重，同时保留多个资料来源；
   - 已学配方返回空来源；
   - 缺少任一可选提供者时返回可用的空/内置结果且不抛错。
2. 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`，确认新用例先失败。
3. 新建 `RecipeSourceService.lua`：
   - 暴露 `resolve(recipe, providers)`；
   - 使用本插件自有且可审计的最小图纸映射和人工校正表；
   - 规范化 `vendor`、`drop`、`container`、`quest_reward`、`trainer` 记录；
   - 聚合 `provenance`，不把外部资料伪标为内置；
   - 不复制或调用 Bearai 的私有数据、函数或界面。
4. 在 `.toc` 中把新模块放在 `Core.lua` 后、`WowAdapter.lua` 前，保证运行时可见。
5. 重新运行测试，确认全部通过。
6. 提交：`feat: add recipe source service`。

## 任务 2：封装可选 QuestieDB/服务器掉落资料与地图导航

**文件：**
- 修改：`alchemy-advisor-probe/WowAdapter.lua`
- 修改：`alchemy-advisor-probe/Addon.lua`
- 修改：`alchemy-advisor-probe/RecipeSourceService.lua`
- 修改：`alchemy-advisor-probe/tests/core_spec.lua`

1. 先写失败用例：
   - QuestieDB 物品/NPC 提供者被安全读取并带 `QuestieDB` 标签；
   - 访问器不存在、返回异常或数据结构不完整时不抛错；
   - 多个地点完整保留供折叠展示。
2. 在 `WowAdapter` 中新增受 `pcall` 保护的可选提供者读取器；只调用已检测存在的公开/稳定入口。
3. 对 DungeonsForeverProf 采用保守适配：仅在确认公开稳定接口后传入；否则返回空补充数据，不读取其私有 `ns` 表。
4. 在 `Addon.register_wow_environment` 注入原生地图操作回调：`C_Map.SetUserWaypoint`、`UiMapPoint.CreateFromCoordinates`、`C_Map.OpenWorldMap`；它们缺失时降级为不可导航状态。
5. 在 `WowAdapter` 新增 `open_map_waypoint(source)`，对参数和 API 调用进行验证。
6. 运行完整测试；手工在游戏中验证一条带坐标的来源能开地图并设置导航。
7. 提交：`feat: resolve optional recipe source locations`。

## 任务 3：可靠记录 Auctionator 完整扫描完成状态并构造图纸市场状态

**文件：**
- 修改：`alchemy-advisor-probe/WowAdapter.lua`
- 修改：`alchemy-advisor-probe/WowEntry.lua`
- 修改：`alchemy-advisor-probe/RecipeSourceService.lua`
- 修改：`alchemy-advisor-probe/Addon.lua`
- 修改：`alchemy-advisor-probe/tests/core_spec.lua`

1. 先写失败用例：
   - 有有效图纸最低价为 `in_stock`；
   - 无价格且未确认完整扫描为 `needs_scan`；
   - 收到 `ScanComplete` 后无价格为 `out_of_stock_after_scan`；
   - `ScanStart`、`ScanProgress`、`ScanFailed` 都不能产生无货；
   - Auctionator 不存在为 `unavailable`。
2. 在 `WowAdapter` 中订阅/转发 Auctionator 的 `FullScan.Events.ScanStart`、`ScanProgress`、`ScanComplete`、`ScanFailed`。只在 `ScanComplete` 写入本会话成功扫描时间；开始、失败会撤销本轮“已完成”状态。
3. 令 `WowEntry:build_crafting_panel_model()` 将每个未学配方图纸 item ID 纳入报价读取，并把扫描状态与价格传给 `RecipeSourceService`。
4. 让服务输出四态市场记录：`in_stock`、`needs_scan`、`out_of_stock_after_scan`、`unavailable`，附最低价与观察时间。
5. 运行完整测试；在游戏中验证点击完整扫描但未结束时仍为待确认，扫描完成才可显示无货。
6. 提交：`feat: track recipe formula market availability`。

## 任务 4：把未学来源和折叠地点渲染进右栏

**文件：**
- 修改：`alchemy-advisor-probe/WowEntry.lua`
- 修改：`alchemy-advisor-probe/Panel.lua`
- 修改：`alchemy-advisor-probe/tests/core_spec.lua`

1. 先写失败用例：
   - 模型仅向未学配方附加 `recipe_sources`；
   - 详情文本/行模型包含资料来源标签、商人价格与四态拍卖行文字；
   - 来源区高度参与材料区 TOP 锚点计算；
   - `+N处` 展开和收起更新可见地点数，不影响材料数据。
2. 在 `WowEntry` 的模型构造后，为未学配方附加来源模型和图纸图标；已学配方保持现有详情。
3. 在 `Panel` 新增独立来源内容区及可重用行；默认每类只显示首地点，创建 `+N处` 按钮控制局部展开状态。
4. 将地点行绑定到 `on_source_location_selected`，由 `WowEntry` 调用 `WowAdapter:open_map_waypoint`。
5. 使用来源区测得的真实高度计算 `material_scroll` 顶部位置，替换现在只根据 `detail:GetStringHeight()` 的定位；确保无来源时保持现有布局。
6. 运行完整测试；游戏内验证已学配方无来源区、未学配方商人/拍卖行并列、展开地点和材料表不重叠。
7. 提交：`feat: show unlearned recipe acquisition sources`。

## 任务 5：回归、部署与手工验收

**文件：**
- 修改（按需）：上述模块与测试

1. 执行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`。
2. 检查 `git diff --check` 及 `git status --short`，确保没有无关更改。
3. 用 SHA-256 校验把变动的 addon Lua/TOC 文件复制到：
   `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe`。
4. 游戏内 `/reload` 后验收：
   - 无 QuestieDB 等可选插件时，面板正常打开；
   - 未学配方显示可用的来源与其资料来源标签；
   - 资料来源缺失时显示诚实的空状态；
   - 地图导航、地点折叠、四种拍卖行状态均正确；
   - 已学配方、材料库存表、购物清单和完整扫描按钮不回归。
5. 最终提交（若有修正）：`fix: polish recipe source panel`。
