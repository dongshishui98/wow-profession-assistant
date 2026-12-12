local Adapter = _G.AlchemyAdvisorProbeAdapter or require("WowAdapter")
local AssetService = _G.AlchemyAdvisorProbeAssetService or require("AssetService")
local AssetPageService = _G.AlchemyAdvisorProbeAssetPageService or require("AssetPageService")
local RecipeSourceService = _G.AlchemyAdvisorProbeRecipeSourceService or require("RecipeSourceService")
local ProfessionRegistry = _G.AlchemyAdvisorProbeProfessionRegistry or require("ProfessionRegistry")
local ProfessionService = _G.AlchemyAdvisorProbeProfessionService or require("ProfessionService")

local Entry = {}
Entry.__index = Entry

function Entry.new(environment)
  local entry = setmetatable({
    adapter = Adapter.new(environment),
    db = environment.db,
    panel = environment.panel,
    print = environment.print,
    panel_craft_count = 1,
    panel_filter = "learned",
    panel_sort_mode = "investment_profit",
    panel_investment_copper = 200000,
    panel_max_crafts = 50,
    panel_selected_recipe_id = nil,
    panel_profession_key = "alchemy",
    panel_page = "crafting",
    asset_auctionator_history = {},
    asset_auctionator_history_requested = {},
  }, Entry)
  entry.adapter:watch_auctionator_full_scan(function(captured_at)
    entry:record_full_scan_market_prices(captured_at)
  end)
  if entry.panel then
    entry.panel.on_search = function(recipe) entry:search_panel_recipe(recipe) end
    entry.panel.on_full_scan_requested = function() entry:request_panel_full_scan() end
    entry.panel.on_craft_count_changed = function(count) entry:set_panel_craft_count(count) end
    entry.panel.on_filter_changed = function(filter) entry:set_panel_filter(filter) end
    entry.panel.on_sort_mode_changed = function(mode) entry:set_panel_sort_mode(mode) end
    entry.panel.on_investment_changed = function(gold) entry:set_panel_investment(gold) end
    entry.panel.on_max_crafts_changed = function(max_crafts) entry:set_panel_max_crafts(max_crafts) end
    entry.panel.on_recipe_selected = function(recipe_id) entry:select_panel_recipe(recipe_id) end
    entry.panel.on_source_location_selected = function(source) entry:open_source_location(source) end
    entry.panel.on_profession_selected = function(key) entry:set_panel_profession(key) end
    entry.panel.on_asset_selected = function() entry:set_panel_page("assets") end
  end
  return entry
end

function Entry:record_full_scan_market_prices(captured_at)
  local db = self.adapter:get_db() or self.db
  if type(db) ~= "table" then return end
  local snapshots = self.adapter:read_account_asset_snapshots()
  AssetService.record_market_scan(db, captured_at, self.adapter:read_auctionator_prices(Entry.asset_item_ids(snapshots)))
end

function Entry.asset_item_ids(snapshots)
  local item_ids, seen = {}, {}
  for _, character in pairs((snapshots or {}).characters or {}) do
    for _, source in ipairs({ "bags", "bank", "character_bank", "mail", "auctions" }) do
      for _, item in pairs(character[source] or {}) do
        local item_id = type(item) == "table" and item.item_id or nil
        if type(item_id) == "number" and item_id > 0 and item.tradable ~= false
          and AssetService.is_valued_kind(AssetService.classify_item(item)) and not seen[item_id] then
          seen[item_id] = true
          item_ids[#item_ids + 1] = item_id
        end
      end
    end
  end
  table.sort(item_ids)
  return item_ids
end

function Entry:build_asset_page_model()
  if self.asset_history_building then return self.asset_history_last_model end
  self.asset_history_building = true
  local db = self.adapter:get_db() or self.db or {}
  local owner = self.adapter:get_current_owner()
  local now = type(self.adapter.environment.now) == "function" and self.adapter.environment.now() or nil
  local snapshots = self.adapter:read_account_asset_snapshots()
  local item_ids = Entry.asset_item_ids(snapshots)
  self:request_asset_auctionator_history(item_ids)
  self.asset_history_refresh_pending = false
  local model = AssetPageService.build_asset_page_model({
    snapshots = snapshots,
    current_owner_id = owner.owner_id,
    valuations = self.adapter:read_auctionator_prices(Entry.asset_item_ids(snapshots)),
    asset_market_history = db.asset_market_history,
    auctionator_history = self.asset_auctionator_history,
    profession_snapshots = db.profession_snapshots,
    now = now,
  })
  for _, character in ipairs(model.characters or {}) do
    for _, group in ipairs(character.groups or {}) do
      for _, item in ipairs(group.items or {}) do
        item.icon = self.adapter:read_item_icon(item.item_id)
      end
    end
  end
  model.page = "assets"
  model.chart_now = now
  self.asset_history_last_model = model
  self.asset_history_building = false
  return model
end

function Entry:render_asset_history_refresh()
  if self.panel_page ~= "assets" then return end
  local model = self:build_asset_page_model()
  if self.panel and type(self.panel.render_asset) == "function" then self.panel:render_asset(model)
  elseif self.panel and type(self.panel.render) == "function" then self.panel:render(model) end
end

function Entry:refresh_asset_history_if_needed()
  if self.asset_history_building or not self.asset_history_refresh_pending then return end
  self.asset_history_refresh_pending = false
  self:render_asset_history_refresh()
end

function Entry:schedule_asset_history_refresh()
  if self.asset_history_building or self.asset_history_refresh_scheduled then return end
  local timer = self.adapter.environment.C_Timer or _G.C_Timer
  if type(timer) == "table" and type(timer.After) == "function" then
    self.asset_history_refresh_scheduled = true
    timer.After(0, function()
      self.asset_history_refresh_scheduled = false
      self:refresh_asset_history_if_needed()
    end)
  else
    self:refresh_asset_history_if_needed()
  end
end

function Entry:request_asset_auctionator_history(item_ids)
  if type(item_ids) == "number" then item_ids = { item_ids } end
  for _, item_id in ipairs(item_ids or {}) do
    if not self.asset_auctionator_history_requested[item_id] then
      self.asset_auctionator_history_requested[item_id] = true
      self.adapter:read_auctionator_history(item_id, function(result)
        self.asset_auctionator_history[item_id] = type(result) == "table" and result.points or {}
        if self.panel_page ~= "assets" then return end
        local relevant = false
        for _, current_item_id in ipairs(Entry.asset_item_ids(self.adapter:read_account_asset_snapshots())) do
          if current_item_id == item_id then relevant = true break end
        end
        if not relevant then return end
        self.asset_history_refresh_pending = true
        self:schedule_asset_history_refresh()
      end)
    end
  end
end

function Entry:set_panel_page(page)
  if page ~= "crafting" and page ~= "assets" then return { status = "invalid_page" } end
  self.panel_page = page
  if page == "assets" then
    local model = self:build_asset_page_model()
    if self.panel and type(self.panel.render_asset) == "function" then self.panel:render_asset(model)
    elseif self.panel and type(self.panel.render) == "function" then self.panel:render(model) end
    return model
  end
  return self:render_crafting_panel()
end

function Entry:build_profession_tabs(current_owner_id)
  local snapshots = (self.adapter:get_db() or {}).profession_snapshots or {}
  local tabs = {}
  for _, profession in ipairs(ProfessionRegistry.list) do
    local state = ProfessionService.resolve_profession_state(
      snapshots, current_owner_id, profession.key, profession.secondary == true
    )
    tabs[#tabs + 1] = {
      key = profession.key, name = profession.name, secondary = profession.secondary == true,
      status = state.status, crafter = state.crafter, enabled = state.status ~= "unavailable",
    }
  end
  tabs[#tabs + 1] = { key = "poison", name = "毒药", status = "unavailable", enabled = false }
  return tabs
end

function Entry:set_panel_profession(key)
  if not ProfessionRegistry.by_key[key] then return { status = "invalid_profession" } end
  self.panel_profession_key = key
  self.panel_page = "crafting"
  self.panel_selected_recipe_id = nil
  return self:render_crafting_panel()
end

function Entry:open_source_location(source)
  return self.adapter:open_map_waypoint(source)
end

function Entry:refresh_current_alchemy_recipe_snapshot()
  local is_open = self.adapter.environment.is_alchemy_profession_open
  if type(is_open) ~= "function" or is_open() ~= true then return { status = "not_open" } end
  local result = self.adapter:capture_open_profession_recipes()
  self.adapter:capture_open_profession_snapshot(ProfessionRegistry.by_key.alchemy)
  return result
end

function Entry:build_crafting_panel_model()
  self.adapter:link_current_syndicator_owner()
  local core = _G.AlchemyAdvisorProbeCore or require("Core")
  local profession = ProfessionRegistry.by_key[self.panel_profession_key] or ProfessionRegistry.by_key.alchemy
  if profession.key == "alchemy" then
    self:refresh_current_alchemy_recipe_snapshot()
  else
    self.adapter:capture_open_profession_snapshot(profession)
  end
  local now = self.adapter.environment.now
  local price_read_at = type(now) == "function" and now() or nil
  local current_inventory = self.adapter:capture_backpack_inventory()
  local preview = core.build_inventory_reconciliation_preview(
    self.adapter:get_db(),
    self.adapter:read_syndicator_inventory(),
    current_inventory
  )
  local pool = core.build_account_material_pool(preview)
  if pool.status ~= "ok" then pool = { status = "ok", items = {} } end
  local catalog = self.adapter:read_alatradeskill_recipes(profession)
  local item_ids, seen = {}, {}
  if catalog.status == "ok" then
    for _, recipe in ipairs(catalog.recipes) do
      for _, item_id in ipairs({ recipe.product_item_id }) do
        if not seen[item_id] then seen[item_id] = true; item_ids[#item_ids + 1] = item_id end
      end
      for _, material in ipairs(recipe.materials) do
        if not seen[material.item_id] then seen[material.item_id] = true; item_ids[#item_ids + 1] = material.item_id end
      end
      for _, formula_item_id in ipairs(recipe.recipe_item_ids or {}) do
        if not seen[formula_item_id] then seen[formula_item_id] = true; item_ids[#item_ids + 1] = formula_item_id end
      end
    end
  end
  local current_owner_id = self.adapter:get_current_owner().owner_id
  local snapshots = (self.adapter:get_db() or {}).profession_snapshots or {}
  local profession_state = ProfessionService.resolve_profession_state(
    snapshots, current_owner_id, profession.key, profession.secondary == true
  )
  local learned_recipe_ids = {}
  if profession_state.crafter then
    for recipe_id in pairs(profession_state.crafter.recipes or {}) do learned_recipe_ids[recipe_id] = true end
  elseif profession.key == "alchemy" then
    learned_recipe_ids = core.collect_learned_recipe_ids(self.adapter:get_db(), "炼金术")
    profession_state = { status = "current", legacy = true }
  end
  local model_input = {
    learned_recipe_ids = learned_recipe_ids,
    filter = self.panel_filter,
    selected_recipe_id = self.panel_selected_recipe_id,
    prices = self.adapter:read_auctionator_prices(item_ids),
    pool = pool,
    craft_count = self.panel_craft_count,
    sort_mode = self.panel_sort_mode,
    investment_copper = self.panel_investment_copper,
    max_crafts = self.panel_max_crafts,
    current_owner_id = current_owner_id,
    price_read_at = price_read_at,
    profession = profession,
    profession_state = profession_state,
    professions = self:build_profession_tabs(current_owner_id),
  }
  if catalog.status == "ok" then model_input.catalog = catalog end
  local model = core.build_crafting_panel_model(model_input)
  if model.status == "ok" then
    for _, recipe in ipairs(model.recipes) do
      recipe.icon = self.adapter:read_item_icon(recipe.product_item_id)
      if not recipe.learned then
        local formula_item_id = type(recipe.recipe_item_ids) == "table" and recipe.recipe_item_ids[1] or nil
        local providers = formula_item_id and self.adapter:read_recipe_source_providers(formula_item_id) or {}
        recipe.recipe_sources = RecipeSourceService.resolve(recipe, providers)
        recipe.recipe_sources.market = RecipeSourceService.resolve_market(
          formula_item_id and model_input.prices[formula_item_id] or nil,
          self.adapter:get_auctionator_full_scan_state()
        )
      end
    end
  end
  return model
end

function Entry:render_crafting_panel()
  local model = self:build_crafting_panel_model()
  model.page = "crafting"
  self.panel_selected_recipe_id = model.selected_recipe_id
  if self.panel and type(self.panel.render) == "function" then self.panel:render(model) end
  return model
end

function Entry:set_panel_filter(filter)
  if filter ~= "learned" and filter ~= "all" then return { status = "invalid_filter" } end
  self.panel_filter = filter
  return self:render_crafting_panel()
end

function Entry:set_panel_sort_mode(mode)
  if mode ~= "profit_rate" and mode ~= "after_tax_profit" and mode ~= "investment_profit" then return { status = "invalid_sort_mode" } end
  self.panel_sort_mode = mode
  return self:render_crafting_panel()
end

function Entry:set_panel_investment(gold)
  if type(gold) ~= "number" or gold < 0 then return { status = "invalid_investment" } end
  self.panel_investment_copper = math.floor(gold * 10000 + .5)
  return self:render_crafting_panel()
end

function Entry:set_panel_max_crafts(max_crafts)
  if type(max_crafts) ~= "number" or max_crafts < 1 or max_crafts % 1 ~= 0 then return { status = "invalid_max_crafts" } end
  self.panel_max_crafts = max_crafts
  return self:render_crafting_panel()
end

function Entry:select_panel_recipe(recipe_id)
  if type(recipe_id) ~= "number" then return { status = "invalid_recipe" } end
  self.panel_selected_recipe_id = recipe_id
  return self:render_crafting_panel()
end

function Entry:toggle_crafting_panel()
  local model = self.panel_page == "assets" and self:build_asset_page_model() or self:build_crafting_panel_model()
  model.page = self.panel_page
  if self.panel and type(self.panel.toggle) == "function" then
    self.panel:toggle(model)
  else
    self.print("AlchemyAdvisorProbe 面板: unavailable")
  end
  return model
end

function Entry:set_panel_craft_count(count)
  if type(count) ~= "number" or count < 1 or count % 1 ~= 0 then
    return { status = "invalid_craft_count" }
  end
  self.panel_craft_count = count
  return self:render_crafting_panel()
end

function Entry:search_panel_recipe(recipe)
  if not recipe or recipe.can_search_auction_house == false then
    local result = { status = "recipe_not_learned" }
    if self.panel and type(self.panel.set_status) == "function" then self.panel:set_status(result.status) end
    return result
  end
  local result = self.adapter:open_temporary_shopping_list(recipe.material_list, recipe.product_name or recipe.name)
  if self.panel and type(self.panel.set_status) == "function" then
    self.panel:set_status(result.status)
  end
  return result
end

function Entry:request_panel_full_scan()
  local result = self.adapter:request_auctionator_full_scan()
  if self.panel and type(self.panel.set_status) == "function" then
    self.panel:set_status(result.status == "ok" and "full_scan_requested" or result.status)
  end
  return result
end

function Entry:report_sources()
  local result = self.adapter:check_sources()
  self.print("AlchemyAdvisorProbe Auctionator: " .. result.Auctionator.status)
  self.print("AlchemyAdvisorProbe AlaTradeSkill: " .. result.alaTradeSkill.status)
  return result
end

function Entry:report_prices()
  local results = self.adapter:read_auctionator_prices()
  for _, target in ipairs((_G.AlchemyAdvisorProbeCore or require("Core")).TARGETS) do
    local result = results[target.id]
    if result.status == "ok" then
      self.print(
        "AlchemyAdvisorProbe " .. result.name
          .. ": ok price=" .. result.unit_price_copper
          .. "c age=" .. tostring(result.age_days)
          .. "d exact=" .. tostring(result.exact)
      )
    else
      self.print("AlchemyAdvisorProbe " .. result.name .. ": " .. result.status)
    end
  end
  return results
end

function Entry:report_recipes()
  local result = self.adapter:capture_open_profession_recipes()
  if result.status == "ok" then
    local snapshot = result.snapshot
    self.print(
      "AlchemyAdvisorProbe 配方快照: ok owner=" .. (snapshot.owner_label or snapshot.owner_key)
        .. " profession=" .. snapshot.profession_name
        .. " recipes=" .. result.recipe_count
    )
  else
    self.print("AlchemyAdvisorProbe 配方快照: " .. result.status)
  end
  return result
end

function Entry:report_recipe_owners()
  local snapshots = (_G.AlchemyAdvisorProbeCore or require("Core")).list_recipe_snapshots(self.adapter:get_db())
  if #snapshots == 0 then
    self.print("AlchemyAdvisorProbe 配方摘要: empty")
    return snapshots
  end

  for _, snapshot in ipairs(snapshots) do
    local recipe_count = 0
    for _ in pairs(snapshot.recipes or {}) do
      recipe_count = recipe_count + 1
    end
    self.print(
      "AlchemyAdvisorProbe 配方摘要: owner=" .. (snapshot.owner_label or snapshot.owner_key)
        .. " profession=" .. snapshot.profession_name
        .. " recipes=" .. recipe_count
        .. " at=" .. tostring(snapshot.captured_at)
    )
  end
  return snapshots
end

function Entry:report_inventory()
  local result = self.adapter:capture_backpack_inventory()
  if result.status == "ok" then
    self.print(
      "AlchemyAdvisorProbe 背包快照: ok owner=" .. (result.snapshot.owner_label or result.snapshot.owner_key)
        .. " itemKinds=" .. result.item_kind_count
    )
    for _, target in ipairs((_G.AlchemyAdvisorProbeCore or require("Core")).TARGETS) do
      local item = result.snapshot.items[target.id]
      self.print("AlchemyAdvisorProbe " .. target.name .. ": " .. tostring(item and item.quantity or 0))
    end
  else
    self.print("AlchemyAdvisorProbe 背包快照: " .. result.status)
  end
  return result
end

function Entry:report_inventory_owners()
  local snapshots = (_G.AlchemyAdvisorProbeCore or require("Core")).list_inventory_snapshots(self.adapter:get_db())
  if #snapshots == 0 then
    self.print("AlchemyAdvisorProbe 库存摘要: empty")
    return snapshots
  end

  for _, snapshot in ipairs(snapshots) do
    local item_kind_count = 0
    for _ in pairs(snapshot.items or {}) do
      item_kind_count = item_kind_count + 1
    end
    self.print(
      "AlchemyAdvisorProbe 库存摘要: owner=" .. (snapshot.owner_label or snapshot.owner_key)
        .. " source=" .. snapshot.source
        .. " itemKinds=" .. item_kind_count
        .. " at=" .. tostring(snapshot.captured_at)
    )
  end
  return snapshots
end

function Entry:report_syndicator_inventory()
  local core = _G.AlchemyAdvisorProbeCore or require("Core")
  local summary = core.summarize_syndicator_inventory(self.adapter:read_syndicator_inventory())
  self.print(
    "AlchemyAdvisorProbe Syndicator缓存: " .. summary.status
      .. " authoritative=" .. tostring(summary.authoritative)
      .. " characters=" .. tostring(summary.character_count)
  )
  if summary.status ~= "ok" then
    return summary
  end

  for _, character in ipairs(summary.characters) do
    for _, source in ipairs({ "bags", "character_bank" }) do
      local items = character.sources[source]
      local item_kind_count = 0
      for _ in pairs(items) do
        item_kind_count = item_kind_count + 1
      end
      self.print(
        "AlchemyAdvisorProbe Syndicator角色: owner=" .. character.owner_label
          .. " source=" .. source
          .. " itemKinds=" .. item_kind_count
      )
      for _, target in ipairs(core.TARGETS) do
        self.print("AlchemyAdvisorProbe " .. target.name .. ": " .. tostring(items[target.id] or 0))
      end
    end
  end
  return summary
end

function Entry:report_inventory_link()
  local result = self.adapter:link_current_syndicator_owner()
  if result.status == "ok" then
    self.print(
      "AlchemyAdvisorProbe 库存关联: ok owner=" .. result.link.owner_label
        .. " syndicator=" .. result.link.syndicator_owner
    )
  else
    self.print("AlchemyAdvisorProbe 库存关联: " .. result.status)
  end
  return result
end

function Entry:report_inventory_reconciliation_preview()
  local core = _G.AlchemyAdvisorProbeCore or require("Core")
  local preview = core.build_inventory_reconciliation_preview(self.adapter:get_db(), self.adapter:read_syndicator_inventory())
  self.print(
    "AlchemyAdvisorProbe 库存预览: " .. preview.status
      .. " linked=" .. tostring(#preview.linked)
      .. " unlinked=" .. tostring(#preview.unlinked_cache)
  )
  if preview.status ~= "ok" then
    return preview
  end
  for _, character in ipairs(preview.linked) do
    for _, source in ipairs({ "bags", "character_bank" }) do
      local resolved = character.sources[source]
      local item_kind_count = 0
      for _ in pairs(resolved.items) do item_kind_count = item_kind_count + 1 end
      self.print(
        "AlchemyAdvisorProbe 合并库存: owner=" .. character.owner_label
          .. " source=" .. source
          .. " origin=" .. resolved.origin
          .. " itemKinds=" .. item_kind_count
      )
      for _, target in ipairs(core.TARGETS) do
        local item = resolved.items[target.id]
        self.print("AlchemyAdvisorProbe " .. target.name .. ": " .. tostring(item and item.quantity or 0))
      end
    end
  end
  return preview
end

function Entry:report_repair_potion_material_gap()
  local core = _G.AlchemyAdvisorProbeCore or require("Core")
  local preview = core.build_inventory_reconciliation_preview(
    self.adapter:get_db(),
    self.adapter:read_syndicator_inventory()
  )
  local pool = core.build_account_material_pool(preview)
  local result = core.build_repair_potion_material_gap(pool, 1)
  if result.status ~= "ok" then
    self.print("AlchemyAdvisorProbe 材料缺口: " .. result.status)
    return result
  end

  local source_keys = {}
  for _, item in pairs(pool.items) do
    for _, contribution in ipairs(item.contributions) do
      source_keys[contribution.owner_id .. "|" .. contribution.source] = true
    end
  end
  local source_count = 0
  for _ in pairs(source_keys) do source_count = source_count + 1 end
  self.print(
    "AlchemyAdvisorProbe 材料缺口: ok recipe=修补药水 crafts=1 sources=" .. tostring(source_count)
  )
  for _, material in ipairs(core.REPAIR_POTION_MATERIALS) do
    local gap = result.materials[material.item_id]
    self.print(
      "AlchemyAdvisorProbe " .. material.name
        .. ": need=" .. tostring(gap.required)
        .. " available=" .. tostring(gap.available)
        .. " missing=" .. tostring(gap.missing)
    )
  end
  return result
end

function Entry:report_bank_status()
  local result = self.adapter:check_character_bank()
  if result.status == "ok" then
    self.print("AlchemyAdvisorProbe 个人银行: ok tabs=" .. result.tab_count)
  else
    self.print("AlchemyAdvisorProbe 个人银行: " .. result.status)
  end
  return result
end

function Entry:report_bank_diagnostics()
  local result = self.adapter:inspect_character_bank()
  self.print(
    "AlchemyAdvisorProbe 银行诊断: interaction=" .. tostring(result.interaction_open)
      .. " api=" .. result.bank_api_status
      .. " tabs=" .. tostring(result.tab_count)
  )
  return result
end

function Entry:report_bank_slots()
  local result = self.adapter:inspect_character_bank_containers()
  if result.status == "ok" then
    self.print(
      "AlchemyAdvisorProbe 银行槽位: ok tabs=" .. result.tab_count
        .. " slots=" .. table.concat(result.slot_counts, ",")
    )
  else
    self.print("AlchemyAdvisorProbe 银行槽位: " .. result.status)
  end
  return result
end

function Entry:report_bank_inventory()
  local result = self.adapter:capture_character_bank_inventory()
  if result.status == "ok" then
    self.print(
      "AlchemyAdvisorProbe 个人银行快照: ok owner=" .. (result.snapshot.owner_label or result.snapshot.owner_key)
        .. " itemKinds=" .. result.item_kind_count
    )
    for _, target in ipairs((_G.AlchemyAdvisorProbeCore or require("Core")).TARGETS) do
      local item = result.snapshot.items[target.id]
      self.print("AlchemyAdvisorProbe " .. target.name .. ": " .. tostring(item and item.quantity or 0))
    end
  else
    self.print("AlchemyAdvisorProbe 个人银行快照: " .. result.status)
  end
  return result
end

function Entry:report_identity()
  local result = self.adapter:inspect_player_identity()
  if result.status == "ok" then
    self.print(
      "AlchemyAdvisorProbe 身份诊断: name=" .. tostring(result.name)
        .. " full=" .. tostring(result.full_name)
        .. " realm=" .. tostring(result.realm)
        .. " guid=" .. tostring(result.guid)
    )
  else
    self.print("AlchemyAdvisorProbe 身份诊断: " .. result.status)
  end
  return result
end

_G.AlchemyAdvisorProbeEntry = Entry
return Entry
