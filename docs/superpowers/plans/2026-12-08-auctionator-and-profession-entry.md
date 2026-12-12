# 拍卖行与专业入口 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在拍卖行和炼金专业窗口提供统一的助手入口，并在拍卖行开启时安全请求 Auctionator 完整扫描。

**Architecture:** `WowAdapter` 封装可测试的扫描状态检查；`Entry` 把操作映射为既有面板状态；`Addon` 在兼容的 WoW 窗口上附加独立小按钮。价格继续只从 Auctionator 公共价格 API 读取，因此同账号角色共享其已有缓存。

**Tech Stack:** WoW Lua、Auctionator API/兼容性访问、WoW Frame API、fengari 测试。

---

### Task 1: 封装 Auctionator 完整扫描请求

**Files:**
- Modify: `alchemy-advisor-probe/WowAdapter.lua`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入失败测试**

写入以下测试，并另加关闭拍卖行、冷却和缺失扫描帧三种断言。

```lua
local frame = {
  CanInitiate = function() return true end,
  InitiateScan = function(self) self.called = true end,
}
local result = Adapter.new({
  is_auction_house_open = function() return true end,
  get_auctionator_full_scan_frame = function() return frame end,
}):request_auctionator_full_scan()
assert_equal("ok", result.status)
assert_equal(true, frame.called)
```

- [ ] **Step 2: 运行测试确认失败**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: FAIL，因为 `request_auctionator_full_scan` 尚未定义。

- [ ] **Step 3: 最小实现**

在 `WowAdapter.lua` 增加 `Adapter:request_auctionator_full_scan()`：先检查 `is_auction_house_open`，再获取 `get_auctionator_full_scan_frame()` 或 `auctionator.State.FullScanFrameRef`；以 `pcall` 执行 `CanInitiate` 与 `InitiateScan`，仅在允许时调用一次。

- [ ] **Step 4: 运行测试确认通过**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 全部测试通过。

### Task 2: 将扫描请求接入既有助手面板

**Files:**
- Modify: `alchemy-advisor-probe/WowEntry.lua`
- Modify: `alchemy-advisor-probe/Panel.lua`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入失败测试**

```lua
local shown
local entry = Entry.new({ panel = { set_status = function(_, status) shown = status end } })
entry.adapter.request_auctionator_full_scan = function() return { status = "cooldown" } end
local result = entry:request_panel_full_scan()
assert_equal("cooldown", result.status)
assert_equal("cooldown", shown)
```

- [ ] **Step 2: 运行测试确认失败**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: FAIL，因为入口方法不存在。

- [ ] **Step 3: 最小实现**

在 `Entry` 增加 `request_panel_full_scan()`，调用适配器并转发状态给面板。`Panel` 新增一个位于现有“搜索拍卖行”旁的按钮，点击回调 `on_full_scan_requested`；在 `set_status` 增加完整扫描的中文状态。

- [ ] **Step 4: 运行测试确认通过**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 全部测试通过。

### Task 3: 创建拍卖行与炼金专业入口

**Files:**
- Modify: `alchemy-advisor-probe/Addon.lua`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入失败测试**

调用尚未存在的 `Addon.install_entry_points`，并断言拍卖行与炼金窗口各创建一个按钮，两个点击脚本均调用 `entry:toggle_crafting_panel()`；炼金判断为 false 时不创建专业入口。

- [ ] **Step 2: 运行测试确认失败**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: FAIL，因为 `install_entry_points` 尚未定义。

- [ ] **Step 3: 最小实现**

在 `Addon.lua` 增加幂等的 `Addon.install_entry_points(environment, entry)`：使用 `create_frame("Button", nil, parent, "UIPanelButtonTemplate")` 创建小按钮；拍卖行按钮锚定到 `AuctionHouseFrame`，专业按钮仅在检测到炼金技能线时锚定到 `ProfessionsFrame` 或 `TradeSkillFrame`。每个回调只调用 `entry:toggle_crafting_panel()`；不修改 Auctionator 内部标签或数据。

在 `register_wow_environment` 传入 `get_auctionator_full_scan_frame`、`get_auction_house_frame`、`get_profession_frame` 和炼金检测器，并通过 `PLAYER_INTERACTION_MANAGER_FRAME_SHOW`、`TRADE_SKILL_SHOW` 的轻量事件帧重复调用幂等安装函数，以处理延迟加载的 UI。

- [ ] **Step 4: 运行测试确认通过**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 全部测试通过。

### Task 4: 验证、提交与部署

**Files:**
- Modify: `alchemy-advisor-probe/Addon.lua`
- Modify: `alchemy-advisor-probe/WowAdapter.lua`
- Modify: `alchemy-advisor-probe/WowEntry.lua`
- Modify: `alchemy-advisor-probe/Panel.lua`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`
- Create: `docs/superpowers/specs/2026-12-08-auctionator-and-profession-entry-design.md`
- Create: `docs/superpowers/plans/2026-12-08-auctionator-and-profession-entry.md`

- [ ] **Step 1: 运行完整测试**

Run: `npx fengari alchemy-advisor-probe/tests/core_spec.lua`

Expected: 退出码 0，所有测试通过。

- [ ] **Step 2: 检查提交内容**

Run: `git diff --check && git status --short`

Expected: 不含空白错误，只有本任务文件。

- [ ] **Step 3: 提交**

将四个 Lua 文件、测试、设计与计划加入提交，提交信息为 `feat: add auctionator and profession entry points`。

- [ ] **Step 4: 部署**

复制上述四个 Lua 文件与 TOC（若版本有变更）到 `D:\\World of Warcraft\\_forever_\\Interface\\AddOns\\AlchemyAdvisorProbe`，再通过文件哈希确认源和部署副本一致。
