# 配方计划制作数量输入 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让配方详情右上角的计划制作数量可直接输入正整数，同时保留减、加按钮。

**Architecture:** 仅修改 `Panel.lua` 的右侧详情控件：以 `EditBox` 替换只读 `FontString`，并沿用既有 `on_craft_count_changed` 回调。入口层已经负责校验、重建模型和渲染，因此不修改 Core、库存或 Auctionator 链路。

**Tech Stack:** WoW Lua UI API、Fengari Lua 测试。

---

### Task 1: 为中间数量输入建立 UI 回归测试

**Files:**
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写入失败测试**

在测试文件中加入能创建 `Panel:ensure_frame()` 所需伪造 UI 控件的测试，调用中间输入框保存的 `OnEnterPressed` 处理器：

```lua
test("submits a positive craft count from the detail input", function()
  local panel, frame = make_recipe_detail_panel()
  local submitted = nil
  panel.on_craft_count_changed = function(value) submitted = value end
  panel:render(make_recipe_model(3))

  frame.craft_count:SetText("27")
  frame.craft_count.scripts.OnEnterPressed(frame.craft_count)

  assert_equal(27, submitted)
  assert_equal(true, frame.craft_count.numeric)
end)
```

并加入非法值测试：

```lua
test("does not submit an invalid craft count from the detail input", function()
  local panel, frame = make_recipe_detail_panel()
  local submitted = nil
  panel.on_craft_count_changed = function(value) submitted = value end
  panel:render(make_recipe_model(3))

  frame.craft_count:SetText("0")
  frame.craft_count.scripts.OnEnterPressed(frame.craft_count)

  assert_equal(nil, submitted)
end)
```

- [ ] **Step 2: 运行测试，确认失败原因是中间控件仍为只读文本**

Run: `npx fengari .\\alchemy-advisor-probe\\tests\\core_spec.lua`

Expected: 新测试失败，提示 `frame.craft_count` 没有 `OnEnterPressed` 处理器或不是数字输入框。

### Task 2: 将中间数量替换为数字输入框

**Files:**
- Modify: `alchemy-advisor-probe/Panel.lua:606-620`
- Test: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 实现最小控件替换**

在 `Panel:ensure_frame()` 中，将：

```lua
local craftCount = right:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
craftCount:SetPoint("TOPRIGHT", -48, -16); craftCount:SetWidth(24); craftCount:SetJustifyH("CENTER")
```

替换为与 `frame.max_crafts` 一致的数字输入框，并提交正整数：

```lua
local craftCount = create("EditBox", nil, right, "InputBoxTemplate")
craftCount:SetSize(36, 20); craftCount:SetPoint("TOPRIGHT", -48, -13)
craftCount:SetAutoFocus(false); craftCount:SetNumeric(true)
craftCount:SetScript("OnEnterPressed", function(box)
  local quantity = tonumber(box:GetText())
  if quantity and quantity >= 1 and quantity % 1 == 0 and self.on_craft_count_changed then
    self.on_craft_count_changed(quantity)
  end
  box:ClearFocus()
end)
```

保持 `frame.craft_count = craftCount`，使既有 `render()` 的 `SetText` 继续同步当前有效数量。

- [ ] **Step 2: 运行完整测试套件，确认通过**

Run: `npx fengari .\\alchemy-advisor-probe\\tests\\core_spec.lua`

Expected: 所有测试通过，新增两个测试均为 PASS。

- [ ] **Step 3: 检查差异空白错误**

Run: `git diff --check`

Expected: 无输出，退出码 0。

- [ ] **Step 4: 提交实现**

```powershell
git add -- alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: allow direct craft quantity input"
```

### Task 3: 部署并验证插件文件

**Files:**
- Deploy: `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\Panel.lua`

- [ ] **Step 1: 复制已验证的面板文件**

```powershell
Copy-Item -LiteralPath 'C:\Users\Administrator\Documents\ChatGPT\魔兽世界\.worktrees\alchemy-advisor-prototype\alchemy-advisor-probe\Panel.lua' -Destination 'D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\Panel.lua' -Force
```

- [ ] **Step 2: 核对部署文件哈希**

```powershell
(Get-FileHash -Algorithm SHA256 -LiteralPath 'C:\Users\Administrator\Documents\ChatGPT\魔兽世界\.worktrees\alchemy-advisor-prototype\alchemy-advisor-probe\Panel.lua').Hash
(Get-FileHash -Algorithm SHA256 -LiteralPath 'D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\Panel.lua').Hash
```

Expected: 两个 SHA256 值完全一致。
