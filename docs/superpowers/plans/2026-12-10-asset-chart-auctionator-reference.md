# 资产页 Auctionator 历史参考图层 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让资产页的默认近 7 天/可切换近 3 个月价格图表清晰呈现本插件完整扫描主历史，并只读叠加可用的 Auctionator 历史参考线。

**Architecture:** `WowAdapter` 将 Auctionator 的异步 DB key 解析和内部历史格式防御性规范化为临时参考点；这些点不进入 SavedVariables。`WowEntry` 将其与保存的 `asset_market_history` 并列交给 `AssetPageService`，后者为每个物品提供 `primary_history` 与 `auctionator_reference_history`。`Panel` 依照可切换范围生成共享价格坐标系，绘制绿实线主图、灰虚线参考图、轴、单点标签和来源明确的悬浮信息。

**Tech Stack:** WoW Lua、Auctionator 运行时只读数据库兼容访问、WoW Frame/Texture API、Fengari、现有 `tests/core_spec.lua`。

---

## 文件结构

- 修改：`alchemy-advisor-probe/WowAdapter.lua` — 只读、异步安全的 Auctionator DB key 和历史点适配器。
- 修改：`alchemy-advisor-probe/WowEntry.lua` — 在资产模型刷新中请求参考历史，并在回调有效时刷新资产页。
- 修改：`alchemy-advisor-probe/AssetPageService.lua` — 保留两种历史来源，绝不用于估值回退或写入保存数据库。
- 修改：`alchemy-advisor-probe/Panel.lua` — 7 天/3 个月范围切换、共享轴、双图层、单点与悬浮展示。
- 修改：`alchemy-advisor-probe/tests/core_spec.lua` — 覆盖适配、模型边界、图表几何、悬浮与降级。

### Task 1: 只读规范化 Auctionator 历史

**Files:**
- Modify: `alchemy-advisor-probe/WowAdapter.lua:291-337`
- Test: `alchemy-advisor-probe/tests/core_spec.lua:961-988`

- [ ] **Step 1: 写入会失败的适配器测试**

  在 `reads Auctionator cached prices through the public v1 API` 后加入两个测试。第一个传入 `auctionator.Utilities.DBKeyFromLink`、`Database:GetPriceHistory` 与 `get_item_link` stub：回调返回 `{"item:3819"}`，历史包含 `{ rawDay = 20000, minSeen = 123, available = 8 }`，期望 `Adapter:read_auctionator_history(3819, callback)` 回调 `status == "ok"`、`points[1].price == 123`、`points[1].source == "auctionator_history_reference"`。第二个不提供任一内部入口，期望同步回调 `{ status = "unavailable", points = {} }`。

  ```lua
  adapter:read_auctionator_history(3819, function(result) received = result end)
  assert_equal("ok", received.status)
  assert_equal(123, received.points[1].price)
  assert_equal("auctionator_history_reference", received.points[1].source)
  ```

- [ ] **Step 2: 验证新测试正确失败**

  Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

  Expected: FAIL，提示 `read_auctionator_history` 为 nil；其他既有测试不应失败。

- [ ] **Step 3: 实现最小只读适配器**

  在 `read_auctionator_prices` 后新增 `Adapter:read_auctionator_history(item_id, callback)`：

  ```lua
  local function valid_positive(value)
    value = tonumber(value)
    return value and value > 0 and value < math.huge and value == value and value or nil
  end

  function Adapter:read_auctionator_history(item_id, callback)
    callback = type(callback) == "function" and callback or function() end
    local auctionator = self.environment.auctionator
    local utilities, database = auctionator and auctionator.Utilities, auctionator and auctionator.Database
    local item_link = type(self.environment.get_item_link) == "function" and self.environment.get_item_link(item_id) or nil
    if not (utilities and type(utilities.DBKeyFromLink) == "function" and database and type(database.GetPriceHistory) == "function" and type(item_link) == "string") then
      callback({ status = "unavailable", points = {} }); return
    end
    local ok = pcall(utilities.DBKeyFromLink, item_link, function(keys)
      local seen, points = {}, {}
      for _, key in ipairs(keys or {}) do
        local worked, rows = pcall(database.GetPriceHistory, database, key)
        if worked then for _, row in ipairs(rows or {}) do
          local day, price = tonumber(row.rawDay), valid_positive(row.minSeen) or valid_positive(row.maxSeen)
          if day and price and not seen[day] then
            seen[day] = true
            points[#points + 1] = { timestamp = day * 24 * 60 * 60, price = price, kind = "auctionator_reference", source = "auctionator_history_reference" }
          end
        end end
      end
      table.sort(points, function(a, b) return a.timestamp < b.timestamp end)
      callback({ status = "ok", points = points })
    end)
    if not ok then callback({ status = "incompatible", points = {} }) end
  end
  ```

  Use the actual project item-link provider already exposed in the adapter environment; if no safe link exists, use the `unavailable` branch. Never enumerate Auctionator's database and never write to it.

- [ ] **Step 4: 验证适配器测试变绿**

  Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

  Expected: PASS，包括新 `ok`、`unavailable` 和现有 Auctionator 缓存报价测试。

- [ ] **Step 5: 提交适配器工作**

  ```powershell
  git add alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/tests/core_spec.lua
  git commit -m "feat: read Auctionator history as reference"
  ```

### Task 2: 在资产模型中隔离参考历史

**Files:**
- Modify: `alchemy-advisor-probe/AssetPageService.lua:38-67, 201-260`
- Modify: `alchemy-advisor-probe/WowEntry.lua:69-84`
- Test: `alchemy-advisor-probe/tests/core_spec.lua:3101-3159`

- [ ] **Step 1: 写入会失败的模型测试**

  构造一个物品：保存主历史为 `{ captured_at = 100, price = 50, source = "auctionator_full_scan" }`，输入参考历史为 `{ timestamp = 90, price = 40, source = "auctionator_history_reference" }`。断言：

  ```lua
  assert_equal(1, #item.history.primary.hover_points)
  assert_equal("auctionator_full_scan", item.history.primary.hover_points[1].source)
  assert_equal(1, #item.history.auctionator_reference.hover_points)
  assert_equal("auctionator_history_reference", item.history.auctionator_reference.hover_points[1].source)
  assert_equal(50, item.last_price)
  ```

  此测试还须断言仅有参考历史、没有当前报价和保存历史的物品仍是 `unvalued`，证明参考层不参与资产估值。

- [ ] **Step 2: 验证模型测试正确失败**

  Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

  Expected: FAIL，`item.history.primary` 不存在且/或参考历史被忽略。

- [ ] **Step 3: 最小化调整模型数据形状**

  将当前 `copy_history` 改为只复制传入点，新增 `copy_reference_history`，仅接受 `timestamp`、`price` 都有效且 `source == "auctionator_history_reference"` 的点。为每个物品构造：

  ```lua
  row.history = {
    primary = copy_history(histories[row.item_id]),
    auctionator_reference = copy_reference_history((input.auctionator_history or {})[row.item_id]),
  }
  ```

  保留 `model.item_history[item_id]` 的主历史供现有涨跌榜逻辑使用；不要给 `AssetService.latest_price` 传入参考历史。

  在 `Entry:build_asset_page_model` 的输入中加入运行时暂存表 `self.asset_auctionator_history`。首次构建模型时，对当前页实际物品逐项请求 `read_auctionator_history`；回调仅替换内存表的该物品，再在资产页仍打开时重建并 `render_asset`。回调过期、失败、物品无点时只保存空状态，且不写 `db`。

- [ ] **Step 4: 验证模型与入口测试变绿**

  Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

  Expected: PASS；保存主历史仍决定 `last_price`，参考历史只在 `history.auctionator_reference` 中出现。

- [ ] **Step 5: 提交模型隔离工作**

  ```powershell
  git add alchemy-advisor-probe/AssetPageService.lua alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/tests/core_spec.lua
  git commit -m "feat: expose isolated Auctionator chart history"
  ```

### Task 3: 构造可读的双图层图表几何

**Files:**
- Modify: `alchemy-advisor-probe/Panel.lua:81-132`
- Test: `alchemy-advisor-probe/tests/core_spec.lua:3383-3415`

- [ ] **Step 1: 写入会失败的几何测试**

  覆盖以下独立行为：

  ```lua
  local chart = Panel.asset_chart_geometry({
    primary = { hover_points = { { timestamp = now, price = 100, kind = "scan", source = "auctionator_full_scan" } } },
    auctionator_reference = { hover_points = { { timestamp = now - day, price = 50, kind = "auctionator_reference", source = "auctionator_history_reference" } } },
  }, now, 400, 100, 7)
  assert_equal(now - 7 * day, chart.start_at)
  assert_equal(2, #chart.points)
  assert_equal("primary", chart.points[2].layer)
  assert_equal(true, chart.points[2].y > 0 and chart.points[2].y < 100)
  assert_equal(3, #chart.x_ticks)
  ```

  再断言 `days = 90` 产生 3 个月范围；单个主点返回 `single_point == true`；`Panel.asset_chart_hover` 在同一 x 范围内优先选实际距离更近的点并保留 `source`。

- [ ] **Step 2: 验证几何测试正确失败**

  Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

  Expected: FAIL，因为现有函数只接收扁平点列、固定 90 天且单点 `y == 0`。

- [ ] **Step 3: 实现共享坐标与范围切换状态**

  将 `Panel.asset_chart_days` 改为默认 `7`，增加有效范围集合 `{ 7, 90 }` 与 `Panel:toggle_asset_chart_range()`。将 `asset_chart_geometry` 新签名固定为：

  ```lua
  function Panel.asset_chart_geometry(histories, now, width, height, days)
  ```

  收集两层点为 `{ layer = "primary" | "auctionator_reference", timestamp, price, kind, source }`，共同计算 `max_price`。使用 8% 的上下内边距，例如 `plot_price_max = max_price * 1.08`，确保最高价和单点不贴顶。返回 `x_ticks`（7 天为起点、中点、今天；90 天为每月起点、今天）及 `y_ticks`（0、中间值、最高价）。主层仍按 raw/weekly 的既有间隙规则连接；参考层只连接相邻参考点并标记为虚线。

- [ ] **Step 4: 验证几何测试变绿**

  Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

  Expected: PASS，既有 90 天测试改为显式传入 `90` 后仍验证 raw/weekly 间隙规则。

- [ ] **Step 5: 提交图表模型工作**

  ```powershell
  git add alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/tests/core_spec.lua
  git commit -m "feat: add layered asset chart geometry"
  ```

### Task 4: 渲染轴、图例、单点和悬浮信息

**Files:**
- Modify: `alchemy-advisor-probe/Panel.lua:428-509, 576-597`
- Test: `alchemy-advisor-probe/tests/core_spec.lua:3336-3415`

- [ ] **Step 1: 写入会失败的呈现/交互测试**

  在无 WoW Frame 的测试环境中验证纯函数输出：

  ```lua
  local label = Panel.asset_chart_label(chart)
  assert_equal(true, label:find("近7天", 1, true) ~= nil)
  assert_equal(true, label:find("绿实线：完整扫描", 1, true) ~= nil)
  assert_equal(true, label:find("灰虚线：Auctionator 历史参考", 1, true) ~= nil)
  assert_equal("首次记录", Panel.asset_chart_point_label(single_primary_point))
  assert_equal(true, Panel.asset_chart_hover_text(reference_point):find("Auctionator 历史参考", 1, true) ~= nil)
  ```

- [ ] **Step 2: 验证呈现测试正确失败**

  Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

  Expected: FAIL，新增格式化辅助函数尚不存在。

- [ ] **Step 3: 实现可复用呈现辅助函数和 UI 控件**

  添加 `Panel.asset_chart_label(chart)`、`Panel.asset_chart_point_label(point)`、`Panel.asset_chart_hover_text(point)`，让 `render_asset_hover` 仅设置后者的结果。

  在 chart 框架右上新增 `UIPanelButtonTemplate` 范围按钮，显示 `近7天` 或 `近3月`；点击时切换 7/90，重新调用 `render_asset(self.asset_model)`。绘图区应保留标题、轴与底部 hover 的间距：标题/图例位于顶部，纵轴文字位于左侧，日期位于底部，hover 文本位于图框外的底部区域。

  - 主层：绿色实线；raw 点为青色、weekly 点为金色。
  - 参考层：灰色虚线与灰色小圆点。
  - 主层单点：显示 8px 圆点与 `首次记录` 小标签。
  - 参考层缺失：不渲染灰线，但图例写 `Auctionator 历史参考：无可用记录`。
  - 空图：显示“暂无本插件完整扫描记录”，参考点只能作为参考，不能让空图变成“主图已有数据”。

- [ ] **Step 4: 验证呈现测试和全量 Lua 测试变绿**

  Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

  Expected: PASS，标签、单点、双层来源、7/90 天范围和空/不兼容降级全部通过。

- [ ] **Step 5: 手工 WoW 验证**

  1. 执行 `/reload`，打开“专业加工助手 → 资产”。
  2. 选择今天有一个本插件扫描点的物品：默认近 7 天图中必须看到圆点和“首次记录”。
  3. 点击 `近3月`，确认范围和横轴日期改变，点仍可见。
  4. 鼠标横移到图内，确认信息含精确时间、金额、raw/weekly 和来源。
  5. 选择 Auctionator 已有老历史的物品，确认灰虚线与灰色来源标注出现；卸载或禁用 Auctionator 后确认主图和资产页不报错。

- [ ] **Step 6: 提交渲染工作**

  ```powershell
  git add alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/tests/core_spec.lua
  git commit -m "feat: render readable layered asset charts"
  ```

### Task 5: 最终回归与交付

**Files:**
- Modify: `alchemy-advisor-probe/README.md`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`, `tools/tests/`

- [ ] **Step 1: 更新使用说明**

  在资产页说明中写清：绿线只来自专业加工助手收到的完整扫描成功事件；灰线来自 Auctionator 的现存本地历史、只读、可能因 Auctionator 更新不可用；两者均不是实际成交价格；图表初始显示近 7 天，可切换近 3 个月。

- [ ] **Step 2: 执行全量验证**

  Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

  Expected: all tests pass.

  Run: `npm test`

  Expected: all tests pass.

  Run: `python -m unittest discover -s tools/tests`

  Expected: all tests pass.

  Run: `git diff --check`

  Expected: no output and exit 0.

- [ ] **Step 3: 提交说明与验证结果**

  ```powershell
  git add alchemy-advisor-probe/README.md
  git commit -m "docs: explain layered asset price history"
  ```

## 计划自检

- 规格覆盖：Task 1–2 保证只读引用与 SavedVariables 隔离；Task 3–4 实现 7/90 天、轴、单点、双图层、鼠标悬浮和安全降级；Task 5 提供说明与回归。
- 无占位：每个行为都给出具体输入、函数、命令和预期输出；不包含 TBD/TODO。
- 类型一致：参考点始终为 `{ timestamp, price, kind="auctionator_reference", source="auctionator_history_reference" }`；模型字段始终为 `history.primary` 和 `history.auctionator_reference`；图表函数始终接收 `(histories, now, width, height, days)`。
