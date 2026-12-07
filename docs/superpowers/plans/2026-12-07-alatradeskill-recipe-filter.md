# AlaTradeSkill 配方筛选与来源展示 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让炼金面板从 AlaTradeSkill 动态读取全部炼金配方，并提供“仅已学 / 全部配方”筛选、未学配方来源提示和防误采购保护。

**Architecture:** `WowAdapter.lua` 只负责把 AlaTradeSkill 的运行时表规范化成配方目录，并在入口或字段不兼容时返回状态。`Core.lua` 用目录、账号配方快照、库存池和 Auctionator 缓存构造可排序的通用面板模型；`WowEntry.lua` 持有筛选、选中条目和制作数量状态；`Panel.lua` 呈现下拉筛选、可滚动配方行和详情。

**Tech Stack:** WoW Lua、AlaTradeSkill 运行时 `__ala_meta__.prof.DT.DataAgent`、Auctionator `API.v1`、现有 Lua/Fengari 测试。

---

### Task 1: 规范化 AlaTradeSkill 炼金目录

**Files:**
- Modify: `alchemy-advisor-probe/WowAdapter.lua:1-110`
- Modify: `alchemy-advisor-probe/Addon.lua:39-100`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入适配器失败测试**

在 `core_spec.lua` 的 Adapter 测试后新增一个最小的 `DataAgent` 桩：其中 `T_TradeSkill_ID = { [4] = 2259 }`、`T_TradeSkill_RecipeList = { [4] = { 1251743 } }`，并实现 `get_info_by_sid`、`get_cid_by_sid`、`get_reagents_by_sid`、`spell_name_s`、`item_name_s`。验证 `Adapter:read_alatradeskill_recipes()` 返回 `ok`、炼金法术 ID `1251743`、产物 ID 和材料数量；另验证缺少 `__ala_meta__.prof.DT.DataAgent` 时返回 `unavailable`，异常或材料数组长度不一致时返回 `incompatible`。

```lua
local result = Adapter.new({
  get_alatradeskill_private = function() return { DT = { DataAgent = data_agent } } end,
}):read_alatradeskill_recipes()
assert_equal("ok", result.status)
assert_equal(1251743, result.recipes[1].recipe_id)
assert_equal(250946, result.recipes[1].product_item_id)
assert_equal(2, result.recipes[1].materials[1].quantity)
```

- [ ] **Step 2: 运行测试，确认当前缺少方法而失败**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新测试因 `read_alatradeskill_recipes` 为 `nil` 失败；现有测试保持通过。

- [ ] **Step 3: 实现运行时目录读取**

在 `WowAdapter.lua` 增加 `read_alatradeskill_recipes()`：每次调用都执行 `environment.get_alatradeskill_private()`，从其 `DT.DataAgent` 取得数据，不缓存表引用。使用 `T_TradeSkill_ID` 中值为 `2259` 的键定位炼金 `pid`，再遍历 `T_TradeSkill_RecipeList[pid]`。每个法术必须经以下函数转换：

```lua
local info = agent.get_info_by_sid(recipe_id)
local product_item_id = agent.get_cid_by_sid(recipe_id)
local reagent_ids, reagent_counts = agent.get_reagents_by_sid(recipe_id)
```

仅接受正整数产物 ID、等长且非空的材料 ID/数量数组。输出统一记录：

```lua
{
  recipe_id = recipe_id,
  name = agent.spell_name_s(recipe_id),
  product_item_id = product_item_id,
  product_name = agent.item_name_s(product_item_id),
  output_count = agent.get_num_made_by_sid(recipe_id) or 1,
  materials = { { item_id = reagent_ids[i], name = agent.item_name_s(reagent_ids[i]), quantity = reagent_counts[i] } },
  recipe_item_ids = type(info[16]) == "table" and info[16] or {},
  quest_ids = type(info[17]) == "table" and info[17] or {},
  object_ids = type(info[18]) == "table" and info[18] or {},
}
```

任何入口缺失返回 `unavailable`；函数调用错误、目录不是数组、单条记录字段非法返回 `incompatible`；有效目录为空返回 `empty`。在 `Addon.register_wow_environment` 注入延迟访问器：

```lua
get_alatradeskill_private = function()
  local meta = wow.__ala_meta__
  return meta and meta.prof
end,
```

- [ ] **Step 4: 运行测试，确认目录读取通过**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新的目录读取与不兼容状态测试通过，且无既有失败。

- [ ] **Step 5: 提交目录适配器**

```bash
git add alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/Addon.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: read AlaTradeSkill recipe catalog"
```

### Task 2: 构建通用配方、已学筛选与市场模型

**Files:**
- Modify: `alchemy-advisor-probe/Core.lua:330-405`
- Modify: `alchemy-advisor-probe/WowAdapter.lua:35-70`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入核心模型失败测试**

增加一个两配方目录：一个法术 ID 在炼金快照中、一个不在。为两项产物和各自材料提供价格和库存池。断言默认 `learned` 筛选只保留已学项，`all` 筛选保留两项，未学项 `learned == false`、`can_search_auction_house == false`，有完整价格项排在价格不完整项之前。

```lua
local model = Core.build_crafting_panel_model({
  catalog = catalog, pool = pool, prices = prices,
  learned_recipe_ids = { [1251743] = true }, filter = "all", craft_count = 1,
})
assert_equal(2, #model.recipes)
assert_equal(false, model.recipes[2].learned)
assert_equal(false, model.recipes[2].can_search_auction_house)
```

- [ ] **Step 2: 运行测试，确认旧的固定修补药水模型不满足新断言**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新测试因 `catalog`、`filter` 或通用材料计算未被处理而失败。

- [ ] **Step 3: 实现纯函数模型**

在 `Core.lua` 增加 `collect_learned_recipe_ids(db, profession_name)`，遍历 `list_recipe_snapshots(db)`，只合并 `profession_name == "炼金术"` 的 `snapshot.recipes[recipe_id]`。增加通用 `build_recipe_material_gap(pool, recipe, craft_count)`，对每项材料计算 `required`、`available`、`missing` 与 `source_count`。

重写 `build_crafting_panel_model(input)` 以接受 `catalog`、`learned_recipe_ids` 和 `filter`。只允许 `filter == "learned"` 或 `filter == "all"`；前者跳过未学记录。将 `Adapter:read_auctionator_prices(item_ids)` 改为接受可选的正整数 ID 数组：未传入时继续读取 `Core.TARGETS`，传入时只查询去重后的 ID，返回格式保持 `{ [item_id] = price_result }`。每个输出项包含：

```lua
{
  recipe_id = source.recipe_id, name = source.name,
  product_item_id = source.product_item_id, product_name = source.product_name,
  learned = learned_recipe_ids[source.recipe_id] == true,
  can_search_auction_house = learned_recipe_ids[source.recipe_id] == true,
  craft_count = craft_count, materials = keyed_materials, material_list = ordered_materials,
  market = { status = "ok" or "incomplete", complete = boolean, sale_price = ..., after_tax = ..., cost = ..., profit = ..., profit_rate = ... },
}
```

售价按 `product_price * output_count * craft_count`，材料成本仍只计算库存缺口，税后售价为 `floor(sale_price * 0.95)`。排序比较器依次比较：`market.complete`、`profit_rate`、`profit`、`name`、`recipe_id`。保留修补药水测试，但改为传入一条目录记录，避免继续依赖 `REPAIR_POTION_MATERIALS` 的固定实现。

- [ ] **Step 4: 运行测试，确认筛选、缺口和排序通过**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新旧面板模型测试均通过；列表不会把未学条目标成可采购。

- [ ] **Step 5: 提交核心模型**

```bash
git add alchemy-advisor-probe/Core.lua alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: filter learned crafting recipes"
```

### Task 3: 接入来源兼容状态与未学采购保护

**Files:**
- Modify: `alchemy-advisor-probe/WowAdapter.lua:110-150`
- Modify: `alchemy-advisor-probe/Core.lua:330-440`
- Modify: `alchemy-advisor-probe/WowEntry.lua:18-64`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入来源和采购保护失败测试**

给目录适配器的桩增加 `T_SkillSource`：对一个 `recipe_item_id` 放入 `item[item_id].V`（商人）、`U`（掉落）和 `W`（世界掉落范围），并提供本地化名称表。断言未学面板模型包含规范化 `acquisition.sources` 和 `acquisition.auction_house_possible`。再调用 `Entry:search_panel_recipe` 传入 `can_search_auction_house = false`，断言返回 `recipe_not_learned` 且不调用 `MultiSearchAdvanced`。

```lua
assert_equal("vendor", recipe.acquisition.sources[1].kind)
assert_equal(true, recipe.acquisition.auction_house_possible)
assert_equal("recipe_not_learned", entry:search_panel_recipe(recipe).status)
```

- [ ] **Step 2: 运行测试，确认来源字段和保护尚不存在**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新测试因 `acquisition` 或 `recipe_not_learned` 缺失而失败。

- [ ] **Step 3: 实现来源规范化与严格回退**

在 `read_alatradeskill_recipes()` 中仅当 `agent.T_SkillSource` 是表且 `agent.T_SkillSource.item` 是表时解析来源；否则记录 `acquisition = { status = "unavailable", sources = {}, auction_house_possible = false }`。对每个 `recipe_item_id`：

- `source.item[item_id].V` 的键生成 `{ kind = "vendor", label = source.l10n.unit[id] or "NPC ID: " .. id }`；
- `U` 和 `O` 的键生成 `{ kind = "drop", label = unit/object 名称或对应 ID }`；
- `W` 生成 `{ kind = "world_drop", label = "掉落等级 " .. low .. "-" .. high }`；
- 法术记录的 `quest_ids` 生成 `{ kind = "quest", label = source.l10n.quest[id] and source.l10n.quest[id][1] or "任务 ID: " .. id }`；
- `agent.item_bindType(recipe_item_id)` 不为 `1` 或 `4` 时设 `auction_house_possible = true`。

无 `T_SkillSource`、没有 recipe item 或没有任何明确条目时，状态为 `unavailable` 或 `no_match`，绝不从未匹配数据推断来源。核心模型只将该 `acquisition` 透传给未学条目。`Entry:search_panel_recipe` 在调用 Adapter 前检查 `recipe.can_search_auction_house == true`，否则设置面板状态并返回 `{ status = "recipe_not_learned" }`。

- [ ] **Step 4: 运行测试，确认来源和保护通过**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 已学配方仍会调用 Auctionator；未学配方不会生成临时购物清单。

- [ ] **Step 5: 提交来源与保护**

```bash
git add alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/Core.lua alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: show recipe acquisition details"
```

### Task 4: 加入筛选按钮、可滚动列表与未学详情

**Files:**
- Modify: `alchemy-advisor-probe/Panel.lua:12-121`
- Modify: `alchemy-advisor-probe/WowEntry.lua:18-64`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入 Entry 状态转换失败测试**

用带 `render` 回调的假面板构造 `Entry`；先调用 `set_panel_filter("all")`，断言第二次渲染包含未学项；然后调用 `select_panel_recipe(unlearned_recipe_id)`，断言当前模型的 `selected_recipe_id` 被更新。无效筛选值应返回 `{ status = "invalid_filter" }`。

```lua
assert_equal("ok", entry:set_panel_filter("all").status)
assert_equal("all", rendered[1].filter)
assert_equal(9999, entry:select_panel_recipe(9999).selected_recipe_id)
```

- [ ] **Step 2: 运行测试，确认筛选和选择入口尚不存在**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 新测试因 `set_panel_filter` 或 `select_panel_recipe` 为 `nil` 失败。

- [ ] **Step 3: 实现 Entry 与面板回调**

`Entry.new` 增加 `panel_filter = "learned"` 和 `panel_selected_recipe_id`，并连接：

```lua
entry.panel.on_filter_changed = function(filter) entry:set_panel_filter(filter) end
entry.panel.on_recipe_selected = function(recipe_id) entry:select_panel_recipe(recipe_id) end
```

`build_crafting_panel_model()` 读取目录、动态收集所有产物和材料 ID 后调用 `read_auctionator_prices(item_ids)`；将 `filter`、`selected_recipe_id` 和已学 ID 交给 Core。Core 在模型中返回有效 `selected_recipe_id`：原选择仍在列表则保留，否则采用第一项。`set_panel_filter` 与 `select_panel_recipe` 更新状态后调用 `panel:render(model)`。

在 `Panel.lua` 中，将左栏顶部的固定标题改为筛选按钮 `仅已学 ▼`，位置在参考图的列表顶栏；点击弹出两个菜单项，分别调用 `on_filter_changed("learned")` 和 `on_filter_changed("all")`。把单一 `frame.recipe_row` 替换为 `UIPanelScrollFrameTemplate`，在滚动子框中创建固定高度的行按钮池；每次 `render` 按可见索引绑定行文本、色彩和点击回调。已学显示亮色和 `已学`，未学显示暗红色和 `未学`。点击行调用 `on_recipe_selected(recipe_id)`；右侧只读取 `selected_recipe_id` 对应配方。

右侧未学详情追加：

```text
配方获取：
商人购买：<名称>
世界掉落：<范围>
可在拍卖行购买
```

当 `acquisition.status` 非 `ok` 时显示“该版本暂无来源数据”。未学时禁用搜索按钮并把文字改为“尚未学会”；已学时恢复“搜索拍卖行”。

- [ ] **Step 4: 运行测试，确认状态转换通过**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 自动测试验证默认仅已学、切换全部、选择行、未学采购保护和已有数量控制均通过。

- [ ] **Step 5: 提交 UI 状态与渲染**

```bash
git add alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: add crafting recipe filter panel"
```

### Task 5: 更新说明、部署与游戏内验收

**Files:**
- Modify: `alchemy-advisor-probe/README.md`
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\Core.lua`
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\WowAdapter.lua`
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\WowEntry.lua`
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\Panel.lua`

- [ ] **Step 1: 更新使用说明**

在 README 的面板段落记录：默认“仅已学”、`全部配方`由 AlaTradeSkill 数据驱动、未学配方不创建购物清单、来源记录仅显示明确匹配项，以及来源缺失时的提示含义。

- [ ] **Step 2: 完整自动验证**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 所有测试通过，且 `git diff --check` 无空白错误。

- [ ] **Step 3: 部署并核对哈希**

复制本任务修改过的 Lua 文件到游戏插件目录；对每个源文件和部署文件运行 SHA-256，逐对确认相同。不得修改 AlaTradeSkill 文件。

- [ ] **Step 4: 游戏内手动验收**

执行 `/reload` 与 `/alchemyadvisorprobe panel`，确认：

1. 默认按钮显示“仅已学”，只列出账号配方快照内的炼金配方；
2. 切换“全部配方”后出现暗红 `未学` 行，点击后右侧更换详情；
3. 未学行的拍卖行按钮不可用，且来源区块只显示明确匹配记录或“该版本暂无来源数据”；
4. 选回已学行、设置制作数量后，在打开拍卖行的状态下仍能生成并替换 `AlchemyAdvisor` 临时清单；
5. 玩家原有 Auctionator 自定义购物清单保持不变。

- [ ] **Step 5: 提交说明文档**

```bash
git add alchemy-advisor-probe/README.md
git commit -m "docs: explain recipe filter behavior"
```
