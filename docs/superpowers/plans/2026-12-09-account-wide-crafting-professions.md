# 账号级加工专业引擎 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将账号内加工专业统一为可浏览、可计算库存缺口、且明确加工角色的专业中心。

**Architecture:** 新建注册表与快照服务；每个角色以 GUID 保存每个专业的等级和已学配方。现有库存、利润和 Auctionator 计算保持通用，仅切换所选专业目录和加工角色。

**Tech Stack:** WoW Lua、C_TradeSkillUI、AlaTradeSkill、Syndicator、Auctionator、Fengari。

---

## 文件结构

- `ProfessionRegistry.lua`：加工专业键、显示名、是否次级、AlaTradeSkill 法术标识和技能线名称。
- `ProfessionService.lua`：按 GUID/专业覆盖快照，计算标签状态与加工角色。
- `WowAdapter.lua`：读取指定专业的目录、技能等级、最大等级和已学配方。
- `WowEntry.lua`：打开助手或专业页时刷新当前角色，生成指定专业的面板模型。
- `Core.lua` 与 `Panel.lua`：传递状态并显示动态标签、加工角色提示。
- `core_spec.lua`：所有专业状态与跨角色库存回归。

### Task 1: 建立专业注册表和覆盖式快照

**Files:** Create `alchemy-advisor-probe/ProfessionRegistry.lua`, `alchemy-advisor-probe/ProfessionService.lua`; modify `alchemy-advisor-probe/AlchemyAdvisorProbe.toc`, `alchemy-advisor-probe/tests/core_spec.lua`.

- [ ] 写入失败测试：同一 GUID 的锻造快照第二次保存后，技能等级和配方替换为最新值，旧配方 ID 不存在。
- [ ] 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`；预期因服务不存在而失败。
- [ ] 实现注册表，固定包含 `alchemy`、`blacksmithing`、`enchanting`、`engineering`、`leatherworking`、`tailoring`、`cooking`、`first_aid`；仅后两项 `secondary=true`。毒药、采矿及所有采集技能不注册。
- [ ] 实现 `store_snapshot(db, snapshot)`：以 `db.profession_snapshots[owner_id][profession_key] = snapshot` 覆盖保存；无 GUID 或专业键时返回 `invalid`。
- [ ] 再次运行全量测试；预期通过。
- [ ] 提交：`git add -- alchemy-advisor-probe/ProfessionRegistry.lua alchemy-advisor-probe/ProfessionService.lua alchemy-advisor-probe/AlchemyAdvisorProbe.toc alchemy-advisor-probe/tests/core_spec.lua`，然后 `git commit -m "feat: add account profession snapshots"`。

### Task 2: 实现主专业和次级技能的标签状态

**Files:** Modify `alchemy-advisor-probe/ProfessionService.lua`, `alchemy-advisor-probe/tests/core_spec.lua`.

- [ ] 写入失败测试：当前角色锻造 150/225、其他角色锻造 225/225 时，状态为 `current` 且加工角色仍是当前角色。
- [ ] 运行全量测试；预期因 `resolve_profession_state` 不存在而失败。
- [ ] 实现 `resolve_profession_state(snapshots, current_owner_id, profession_key, secondary)`，返回 `current`、`account` 或 `unavailable`；次级技能只读取当前 GUID，主专业在当前角色未学习时按技能等级、采集时间、GUID 选择其他角色。
- [ ] 追加测试：账号角色代管、账号无人学习、烹饪只读取当前角色、同等级稳定排序。
- [ ] 运行全量测试；预期通过。
- [ ] 提交：`git add -- alchemy-advisor-probe/ProfessionService.lua alchemy-advisor-probe/tests/core_spec.lua`，然后 `git commit -m "feat: resolve account profession ownership"`。

### Task 3: 泛化专业读取与快照

**Files:** Modify `alchemy-advisor-probe/WowAdapter.lua`, `alchemy-advisor-probe/WowEntry.lua`, `alchemy-advisor-probe/tests/core_spec.lua`.

- [ ] 写入失败测试：打开锻造页时，`capture_open_profession_snapshot(registry.blacksmithing)` 保存锻造键、技能等级、最大等级与已学配方；打开非锻造页返回 `not_open` 且不覆盖旧快照。
- [ ] 运行全量测试；预期失败，因为当前适配器只支持炼金。
- [ ] 把 `read_alatradeskill_recipes()` 泛化为接受注册表专业，使用其 AlaTradeSkill 标识选择配方列表，保留原有材料、成品和配方来源校验。
- [ ] 新增 `capture_open_profession_snapshot(profession)`；公开 API 的技能线必须匹配注册表，成功后调用快照服务覆盖保存。保留炼金兼容包装，直到迁移完成。
- [ ] 运行全量测试；预期炼金既有测试和新锻造测试均通过。
- [ ] 提交：`git add -- alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/tests/core_spec.lua`，然后 `git commit -m "feat: read profession-specific recipe snapshots"`。

### Task 4: 动态标签与通用面板模型

**Files:** Modify `alchemy-advisor-probe/Core.lua`, `alchemy-advisor-probe/WowEntry.lua`, `alchemy-advisor-probe/Panel.lua`, `alchemy-advisor-probe/tests/core_spec.lua`.

- [ ] 写入失败测试：当前角色未学锻造、其他角色已学时，模型返回 `profession_state.status="account"`、加工角色名称和技能等级；当前角色已学时返回 `current`。
- [ ] 运行全量测试；预期失败，因为模型未输出专业状态。
- [ ] 让核心模型接受 `profession` 与 `profession_state`；`account` 状态可浏览、计算材料缺口并生成购物清单，但右栏显示加工角色；`unavailable` 返回空配方。
- [ ] 标签渲染规则：`current` 高亮；`account` 中性可点；`unavailable` 灰色不可点；烹饪与急救显示“次级”。
- [ ] 右栏摘要首行显示“加工角色：角色名（技能 X/Y）”；库存仍为已关联账号角色总和。
- [ ] 运行全量测试；预期炼金利润、库存、来源、购物清单及新状态测试全部通过。
- [ ] 提交：`git add -- alchemy-advisor-probe/Core.lua alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/tests/core_spec.lua`，然后 `git commit -m "feat: show account-wide crafting professions"`。

### Task 5: 逐专业接入和最终验证

**Files:** Modify `alchemy-advisor-probe/ProfessionRegistry.lua`, `alchemy-advisor-probe/tests/core_spec.lua`.

- [ ] 先接入锻造，并测试当前角色加工、账号角色代管、跨角色材料/成品库存和 Auctionator 缺口清单；提交 `feat: add blacksmithing crafting support`。
- [ ] 依次接入附魔、工程、制皮、裁缝；每个专业均添加至少一个当前角色测试与一个账号代管测试，分别提交。
- [ ] 接入烹饪和急救；测试只有当前角色已学才可进入配方页，其他角色已学不点亮当前角色标签；提交 `feat: add secondary crafting support`。
- [ ] 运行 `npx fengari alchemy-advisor-probe/tests/core_spec.lua`；预期 0 failed。
- [ ] 运行 `rg -n "profession_snapshots|recipe_snapshots|inventory_snapshots|syndicator_owner_links" alchemy-advisor-probe`；确认所有保存均为 GUID/专业键覆盖，未新增按刷新次数追加的历史数组。

