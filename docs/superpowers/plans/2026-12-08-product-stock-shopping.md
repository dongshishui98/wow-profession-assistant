# 制成品库存与临时购物清单 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox syntax for tracking.

**Goal:** 在右侧详情的材料库存之后显示制成品库存，并让已学配方的 Auctionator 临时清单包含制成品 1 件与材料缺口。

**Architecture:** Core.lua 生成全角色 product_allocation；Panel.lua 用全宽标题和固定列角色块显示材料与制成品；WowEntry.lua 把制成品名称传给 WowAdapter.lua，适配器按名称合并搜索项。

**Tech Stack:** Lua、WoW Frame API、Auctionator v1 MultiSearchAdvanced、Fengari。

---

### Task 1: 为配方模型提供完整制成品库存表

**Files:**
- Modify: alchemy-advisor-probe/Core.lua:411-443, 537-544
- Test: alchemy-advisor-probe/tests/core_spec.lua:1312-1355

- [ ] **Step 1: 写入失败测试，要求制成品保留每个角色的零库存行**

    test("builds a full product allocation for every account character", function()
      local model = Core.build_crafting_panel_model({
        catalog = { status = "ok", recipes = {
          { recipe_id = 9002, name = "制成品测试", product_name = "制成品测试", product_item_id = 250946,
            output_count = 1, materials = { { item_id = 3819, name = "冬刺草", quantity = 1 } } },
        } },
        learned_recipe_ids = { [9002] = true },
        prices = { [250946] = { status = "ok", unit_price_copper = 100 }, [3819] = { status = "ok", unit_price_copper = 10 } },
        pool = { status = "ok", items = { [250946] = { quantity = 3 } }, characters = {
          { owner_id = "main", owner_label = "主号", sources = { bags = { captured_at = 10, items = { [250946] = 1 } }, character_bank = { items = { [250946] = 2 } }, mail = { items = {} } } },
          { owner_id = "alt", owner_label = "小号", sources = { bags = { captured_at = 20, items = {} }, character_bank = { items = {} }, mail = { items = {} } } },
        } }, craft_count = 1,
      })
      local allocation = model.recipes[1].product_allocation
      assert_equal("制成品测试", allocation.name)
      assert_equal(3, allocation.available)
      assert_equal(2, #allocation.rows)
      assert_equal(1, allocation.rows[1].bags)
      assert_equal(2, allocation.rows[1].bank)
      assert_equal(0, allocation.rows[2].subtotal)
    end)

- [ ] **Step 2: 运行测试确认失败**

Run: npx fengari alchemy-advisor-probe/tests/core_spec.lua

Expected: 新测试因 product_allocation 为 nil 而失败。

- [ ] **Step 3: 添加最小模型实现**

在 Core.build_product_location_hints 前添加：

    function Core.build_product_allocation(pool, item_id, name)
      local pooled = pool and pool.items and pool.items[item_id] or {}
      return Core.build_material_allocation(pool or { characters = {} }, {
        item_id = item_id, name = name or "未知制成品", required = 0,
        available = pooled.quantity or 0, missing = 0,
      })
    end

在 Core.build_crafting_panel_model 的 recipe 表中保留 product_locations，并加入：

    product_allocation = Core.build_product_allocation(input.pool, source.product_item_id, source.product_name or source.name),

- [ ] **Step 4: 运行测试确认通过**

Run: npx fengari alchemy-advisor-probe/tests/core_spec.lua

Expected: 全部通过，含新的制成品分配测试。

- [ ] **Step 5: 提交模型改动**

    git add alchemy-advisor-probe/Core.lua alchemy-advisor-probe/tests/core_spec.lua
    git commit -m "feat: expose product inventory allocation"

### Task 2: 合并制成品与材料缺口的 Auctionator 搜索项

**Files:**
- Modify: alchemy-advisor-probe/WowAdapter.lua:321-342
- Modify: alchemy-advisor-probe/WowEntry.lua:158-172
- Test: alchemy-advisor-probe/tests/core_spec.lua:1395-1438, 1466-1490, 1632-1648

- [ ] **Step 1: 写入失败测试，覆盖固定一件、无缺口和同名合并**

    local result = adapter:open_temporary_shopping_list({
      { name = "火焰花", missing = 2 }, { name = "冬刺草", missing = 1 },
    }, "次级牧师药剂")
    assert_equal(3, result.term_count)
    assert_equal("次级牧师药剂", calls[2][2].searchString)
    assert_equal(1, calls[2][2].quantity)

    local product_only = adapter:open_temporary_shopping_list({ { name = "冬刺草", missing = 0 } }, "次级牧师药剂")
    assert_equal("ok", product_only.status)

    local merged = adapter:open_temporary_shopping_list({ { name = "转化：奥金", missing = 2 } }, "转化：奥金")
    assert_equal(3, calls[2][1].quantity)

修改 sends the selected panel recipe gaps to Auctionator 的配方输入为 name = "修补药水"，并断言清单同时含“冬刺草”和“修补药水”。保留未学配方测试，确保 API 不被调用。

- [ ] **Step 2: 运行测试确认失败**

Run: npx fengari alchemy-advisor-probe/tests/core_spec.lua

Expected: 产品名称未加入搜索项，新增断言失败。

- [ ] **Step 3: 用按名称累积的逻辑替换直接追加条目**

将适配器签名改为 Adapter:open_temporary_shopping_list(materials, product_name)，并使用：

    local quantities = {}
    local function add(name, quantity)
      if type(name) ~= "string" or name == "" or type(quantity) ~= "number" or quantity <= 0 then return end
      quantities[name] = (quantities[name] or 0) + quantity
    end
    for _, material in ipairs(materials or {}) do add(material.name, material.missing) end
    add(product_name, 1)
    local terms = {}
    for name, quantity in pairs(quantities) do
      terms[#terms + 1] = { searchString = name, isExact = true, quantity = quantity }
    end
    table.sort(terms, function(left, right) return left.searchString < right.searchString end)

保留 #terms == 0 时的 nothing_to_buy。将 Entry:search_panel_recipe 改为：

    local result = self.adapter:open_temporary_shopping_list(recipe.material_list, recipe.product_name or recipe.name)

- [ ] **Step 4: 运行测试确认通过并提交**

Run: npx fengari alchemy-advisor-probe/tests/core_spec.lua

Expected: 全部通过；词条按名称排序，同名材料与制成品只有一条。

    git add alchemy-advisor-probe/WowAdapter.lua alchemy-advisor-probe/WowEntry.lua alchemy-advisor-probe/tests/core_spec.lua
    git commit -m "feat: add finished products to auction searches"

### Task 3: 重新排布右侧栏并渲染制成品库存

**Files:**
- Modify: alchemy-advisor-probe/Panel.lua:45-61, 355-483
- Test: alchemy-advisor-probe/tests/core_spec.lua:1356-1394

- [ ] **Step 1: 写入失败测试，锁定材料与制成品的独立格式**

    test("formats product inventory separately from material requirements", function()
      local product = Panel.format_product_allocation({
        name = "次级牧师药剂", available = 3,
        rows = { { owner_label = "主号", bags = 1, bank = 2, mail = 0, subtotal = 3, captured_at = 10 } },
      })
      assert_equal("制成品与库存（直接购入参考）", product.heading)
      assert_equal("次级牧师药剂（可调度 3）", product.title)
      assert_equal("主号", product.rows[1].owner_label)
      local material = Panel.format_material_allocation({ name = "梦叶草", required = 30, available = 5, missing = 25, rows = {} })
      assert_equal("梦叶草（需求 30 / 可调度 5 / 缺口 25）", material.title)
    end)

- [ ] **Step 2: 运行测试确认失败**

Run: npx fengari alchemy-advisor-probe/tests/core_spec.lua

Expected: Panel.format_product_allocation 不存在而失败。

- [ ] **Step 3: 实现紧凑四段式右栏**

删除 product_location_text，增加：

    function Panel.format_product_allocation(allocation)
      allocation = allocation or { name = "未知制成品", available = 0, rows = {} }
      return {
        heading = "制成品与库存（直接购入参考）",
        title = string.format("%s（可调度 %s）", allocation.name or "未知制成品", allocation.available or 0),
        rows = Panel.format_material_allocation(allocation).rows,
      }
    end

将 render_material_allocations(frame, materials) 改为接收 materials, product_allocation。每种材料标题使用独占整行、宽度 520 的 FontString；之后是“角色 / 背包 / 银行 / 邮件 / 小计”表头及固定列 232, 58, 58, 58, 72。每个角色行块高度为 32：角色名在左上、灰色采集时间在左下，四项数值列固定在首行，禁止标题挤入左列。

材料之后，用绿色写入制成品 heading 和 title，再复用同一个列宽与角色行块渲染 product_allocation.rows。在 Panel:render 中让简报只含配方、计划制作和市场四行；已学配方仅追加一行“已学配方”，未学配方才追加“配方获取：”。调用改为：

    self:render_material_allocations(frame, recipe.material_list, recipe.product_allocation)

- [ ] **Step 4: 运行测试确认通过**

Run: npx fengari alchemy-advisor-probe/tests/core_spec.lua

Expected: 全部通过，包含制成品格式化测试。

- [ ] **Step 5: 手动游戏验证并提交**

1. /reload 后打开“专业加工助手”，选择已学配方。
2. 确认简报紧贴“已学配方”；材料标题为完整单行，角色名、时间和四列数字无重叠。
3. 确认最后一种材料后出现绿色制成品库存表。
4. 打开拍卖行点击搜索，确认临时清单包含材料缺口和制成品 1 件；无材料缺口时仍有制成品。
5. 切换未学配方，确认来源仍可折叠/导航，搜索按钮仍显示“尚未学会”。

    git add alchemy-advisor-probe/Panel.lua alchemy-advisor-probe/tests/core_spec.lua
    git commit -m "feat: show product stock below materials"

### Task 4: 完整验证与部署

**Files:**
- Deploy: alchemy-advisor-probe/Core.lua
- Deploy: alchemy-advisor-probe/WowAdapter.lua
- Deploy: alchemy-advisor-probe/WowEntry.lua
- Deploy: alchemy-advisor-probe/Panel.lua

- [ ] **Step 1: 运行完整测试与空白差异检查**

Run: npx fengari alchemy-advisor-probe/tests/core_spec.lua; git diff --check

Expected: 所有测试通过，git diff --check 无输出。

- [ ] **Step 2: 部署四个运行文件并逐个核对 SHA-256**

将上列四个文件从工作树复制至 D:\World of Warcraft\_forever_\Interface\AddOns\AlchemyAdvisorProbe\ 的同名文件，再对源文件和目标文件逐个执行 Get-FileHash -Algorithm SHA256；任一哈希不一致即停止部署报告。

