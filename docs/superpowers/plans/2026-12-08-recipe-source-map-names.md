# 配方来源地点地图名称实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在右栏来源地点显示游戏本地化野外地图名称，同时保持现有正确的导航坐标与降级行为。

**Architecture:** `WowAdapter` 在 Questie AreaID 已转换为 UiMapID 后，通过原生 `C_Map.GetMapInfo` 附加 `map_name`。`Panel` 只优先渲染该名称和坐标；没有名称时保留坐标，导航继续使用 UiMapID。

**Tech Stack:** WoW Lua、`C_Map.GetMapInfo`、QuestieDB、Fengari。

---

### Task 1: 为来源地点附加原生地图名称并在右栏显示

**Files:**
- Modify: `alchemy-advisor-probe/WowAdapter.lua`
- Modify: `alchemy-advisor-probe/Panel.lua`
- Modify: `alchemy-advisor-probe/Addon.lua`
- Modify: `alchemy-advisor-probe/tests/core_spec.lua`

- [ ] **Step 1: 写出失败测试**

在现有 Questie 来源测试的 `c_map` 模拟对象中加入：

```lua
GetMapInfo = function(map_id)
  return map_id == 1941 and { name = "泰达希尔" } or nil
end,
```

并断言：

```lua
assert_equal("泰达希尔", result.external_sources[3].map_name)
assert_equal("掉落：掉落怪（泰达希尔 12.5, 45.6） [QuestieDB]", source_lines[3].text)
```

- [ ] **Step 2: 运行测试确认失败**

运行：

```powershell
npx fengari alchemy-advisor-probe/tests/core_spec.lua
```

预期：地图名称断言失败，因为来源记录尚无 `map_name`。

- [ ] **Step 3: 最小实现**

在 `WowAdapter.lua` 新增安全查询：

```lua
function Adapter:read_map_name(map_id)
  local map = self.environment.c_map
  if type(map) ~= "table" or type(map.GetMapInfo) ~= "function" then return nil end
  local ok, info = pcall(map.GetMapInfo, map_id)
  return ok and type(info) == "table" and type(info.name) == "string" and info.name or nil
end
```

构造 Questie 地点记录时写入 `map_name = self:read_map_name(map_id)`。在 `Panel.lua` 的来源行格式化中优先使用：

```lua
local map_label = source.map_name or tostring(source.map_id or "未知地图")
location = location .. string.format("（%s %.1f, %.1f）", map_label, source.x, source.y)
```

`Addon.lua` 无需新 API 注入：现有 `c_map = wow.C_Map` 已覆盖该调用。

- [ ] **Step 4: 运行测试确认通过**

运行：

```powershell
npx fengari alchemy-advisor-probe/tests/core_spec.lua
git diff --check
```

预期：全部测试通过，且无空白错误。

- [ ] **Step 5: 提交**

```powershell
git add alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/tests/core_spec.lua
git commit -m "feat: show map names for recipe sources"
```

### Task 2: 部署与游戏内验收

**Files:**
- Deploy: `alchemy-advisor-probe/WowAdapter.lua`
- Deploy: `alchemy-advisor-probe/Panel.lua`

- [ ] **Step 1: 最终回归**

运行：

```powershell
npx fengari alchemy-advisor-probe/tests/core_spec.lua
git status --short
```

预期：测试全部通过，工作树无未提交改动。

- [ ] **Step 2: 部署并校验**

将两个 Lua 文件复制到 `D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe`，并用 `Get-FileHash -Algorithm SHA256` 确认源文件和目标文件相同。

- [ ] **Step 3: 游戏内验收**

`/reload` 后选择带来源坐标的未学配方，确认：

1. 右栏地点显示“地图名（坐标）”，例如“泰达希尔（48.2, 21.9）”；
2. 地图名称不可用时只显示坐标且不报错；
3. “导航”和“展开/收起”仍正常。
