# 当前角色配方快照自动刷新实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 当前角色打开炼金专业窗口时，经营决策助手自动刷新其已学配方快照，避免新学配方被暂时显示为未学。

**Architecture:** 在 `WowEntry` 的模型构建入口增加受条件保护的刷新步骤。它先使用现有 `is_alchemy_profession_open` 判断当前窗口，只有返回 `true` 才调用既有 `Adapter:capture_open_profession_recipes`；原有快照存储的成功状态保护继续拒绝空/失败读取。随后从数据库重新汇总已学 ID，供既有核心模型判断。

**Tech Stack:** WoW Lua、`C_TradeSkillUI`、AlaTradeSkill、Fengari。

---

### Task 1: 在构建面板前安全刷新当前炼金快照

**Files:**
- Modify: `alchemy-advisor-probe/WowEntry.lua:37-77`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写出失败测试：打开炼金时刷新当前角色并立即标记新配方为已学**

在 `tests/core_spec.lua` 的面板模型测试后添加一个 `Entry` 测试。测试构造一个只含旧配方 `1251743` 的炼金快照，并提供：

```lua
is_alchemy_profession_open = function() return true end
trade_skill_ui = {
  GetAllRecipeIDs = function() return { 1251743, 17635 } end,
  GetRecipeInfo = function(id)
    return { name = id == 17635 and "泰坦合剂" or "修补药水", learned = true }
  end,
  GetTradeSkillLineForRecipe = function() return 171 end,
  GetProfessionInfoBySkillLineID = function() return { professionName = "炼金术" } end,
}
```

沿用现有 `switches the panel between learned and all AlaTradeSkill recipes` 测试的 `DataAgent` 结构，在 AlaTradeSkill 目录中提供 `1251743` 与 `17635`。调用 `entry:build_crafting_panel_model()` 后断言：

```lua
assert_equal(true, Core.collect_learned_recipe_ids(db, "炼金术")[17635])
assert_equal(true, by_id(model.recipes)[17635].learned)
```

在测试本地定义 `by_id`，以免依赖排序：

```lua
local function by_id(recipes)
  local result = {}
  for _, recipe in ipairs(recipes) do result[recipe.recipe_id] = recipe end
  return result
end
```

- [ ] **Step 2: 运行测试确认失败**

运行：

```powershell
npx fengari alchemy-advisor-probe/tests/core_spec.lua
```

预期：新测试失败，因为 `build_crafting_panel_model` 仍只读取旧快照，`17635` 不在 `learned_recipe_ids` 中。

- [ ] **Step 3: 写出失败测试：窗口不满足条件时不覆盖旧快照**

添加独立测试，保留带 `17635` 的旧炼金快照，并令：

```lua
is_alchemy_profession_open = function() return false end
trade_skill_ui = { GetAllRecipeIDs = function() error("must not capture") end }
```

调用 `entry:build_crafting_panel_model()` 后断言：

```lua
assert_equal(true, Core.collect_learned_recipe_ids(db, "炼金术")[17635])
```

测试应确保非炼金/未打开窗口不会调用专业读取 API，也不会清空旧快照。

- [ ] **Step 4: 最小实现受条件保护的刷新方法**

在 `WowEntry.lua` 的 `Entry:build_crafting_panel_model` 前新增：

```lua
function Entry:refresh_current_alchemy_recipe_snapshot()
  local is_open = self.adapter.environment.is_alchemy_profession_open
  if type(is_open) ~= "function" or is_open() ~= true then
    return { status = "not_open" }
  end
  return self.adapter:capture_open_profession_recipes()
end
```

并在 `Entry:build_crafting_panel_model()` 开头、读取 `core.collect_learned_recipe_ids` 之前调用：

```lua
self:refresh_current_alchemy_recipe_snapshot()
```

不要根据返回状态显示新 UI 文案；失败状态由既有快照保留逻辑自然降级处理。

- [ ] **Step 5: 运行测试确认通过**

运行：

```powershell
npx fengari alchemy-advisor-probe/tests/core_spec.lua
git diff --check
```

预期：新增两项测试和现有套件均通过，且没有空白错误。

- [ ] **Step 6: 提交**

```powershell
git add alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: refresh current alchemy recipes when opening panel"
```

### Task 2: 部署与游戏内验收

**Files:**
- Deploy: `alchemy-advisor-probe/WowEntry.lua`

- [ ] **Step 1: 最终回归**

运行：

```powershell
npx fengari alchemy-advisor-probe/tests/core_spec.lua
git status --short
```

预期：完整测试通过，工作树无未提交改动。

- [ ] **Step 2: 部署并校验**

复制 `WowEntry.lua` 到：

```text
D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\WowEntry.lua
```

使用 `Get-FileHash -Algorithm SHA256` 比较源文件与目标文件，确认一致。

- [ ] **Step 3: 游戏内验收**

1. 在炼金角色打开炼金专业窗口。
2. 确认“泰坦合剂”或一个新学配方存在。
3. 直接打开经营决策助手，不执行 `/alchemyadvisorprobe recipes`。
4. 确认该配方立即按已学样式显示。
5. 关闭专业窗口并再次打开助手，确认原已学状态仍保留、无报错。
