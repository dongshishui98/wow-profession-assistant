local Adapter = _G.AlchemyAdvisorProbeAdapter or require("WowAdapter")

local Entry = {}
Entry.__index = Entry

function Entry.new(environment)
  local entry = setmetatable({
    adapter = Adapter.new(environment),
    db = environment.db,
    panel = environment.panel,
    print = environment.print,
    panel_craft_count = 1,
  }, Entry)
  if entry.panel then
    entry.panel.on_search = function(recipe) entry:search_panel_recipe(recipe) end
    entry.panel.on_craft_count_changed = function(count) entry:set_panel_craft_count(count) end
  end
  return entry
end

function Entry:build_crafting_panel_model()
  local core = _G.AlchemyAdvisorProbeCore or require("Core")
  local preview = core.build_inventory_reconciliation_preview(
    self.adapter:get_db(),
    self.adapter:read_syndicator_inventory()
  )
  local pool = core.build_account_material_pool(preview)
  return core.build_crafting_panel_model({
    prices = self.adapter:read_auctionator_prices(),
    pool = pool,
    craft_count = self.panel_craft_count,
  })
end

function Entry:toggle_crafting_panel()
  local model = self:build_crafting_panel_model()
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
  local model = self:build_crafting_panel_model()
  if self.panel and type(self.panel.render) == "function" then
    self.panel:render(model)
  end
  return model
end

function Entry:search_panel_recipe(recipe)
  if not recipe or recipe.can_search_auction_house == false then
    local result = { status = "recipe_not_learned" }
    if self.panel and type(self.panel.set_status) == "function" then self.panel:set_status(result.status) end
    return result
  end
  local result = self.adapter:open_temporary_shopping_list(recipe and recipe.material_list)
  if self.panel and type(self.panel.set_status) == "function" then
    self.panel:set_status(result.status)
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
