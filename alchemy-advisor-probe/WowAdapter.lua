local Core = _G.AlchemyAdvisorProbeCore or require("Core")
local ProfessionService = _G.AlchemyAdvisorProbeProfessionService or require("ProfessionService")
local ProfessionRegistry = _G.AlchemyAdvisorProbeProfessionRegistry or require("ProfessionRegistry")

local Adapter = {}
Adapter.__index = Adapter

function Adapter.new(environment)
  return setmetatable({
    environment = environment,
    full_scan_state = { status = "unavailable" },
    full_scan_completion_recorded = false,
  }, Adapter)
end

function Adapter:get_db()
  local get_db = self.environment.get_db
  if type(get_db) == "function" then
    local db = get_db()
    if type(db) == "table" then
      return db
    end
  end
  return self.environment.db
end

function Adapter:read_item_icon(item_id)
  if type(item_id) ~= "number" or item_id <= 0 then return nil end
  local c_item = self.environment.c_item
  if type(c_item) == "table" and type(c_item.GetItemIconByID) == "function" then
    local ok, icon = pcall(c_item.GetItemIconByID, item_id)
    if ok and icon then return icon end
  end
  if type(self.environment.get_item_icon) == "function" then
    local ok, icon = pcall(self.environment.get_item_icon, item_id)
    if ok and icon then return icon end
  end
  return nil
end

local function safe_call(target, method, ...)
  if type(target) ~= "table" or type(target[method]) ~= "function" then return nil end
  local ok, value = pcall(target[method], ...)
  return ok and value or nil
end

local function append_questie_npc_sources(destination, kind, npc_id, npc_api, map_for_area, map_name_for_id)
  if type(npc_id) ~= "number" or npc_id <= 0 then return end
  local name = safe_call(npc_api, "name", npc_id)
  local spawns = safe_call(npc_api, "spawns", npc_id)
  local added = false
  if type(spawns) == "table" then
    for area_id, points in pairs(spawns) do
      local map_id = type(map_for_area) == "function" and map_for_area(area_id) or nil
      if type(area_id) == "number" and type(map_id) == "number" and type(points) == "table" then
        local map_name = type(map_name_for_id) == "function" and map_name_for_id(map_id) or nil
        for _, point in ipairs(points) do
          local x = type(point) == "table" and (point.x or point[1]) or nil
          local y = type(point) == "table" and (point.y or point[2]) or nil
          if type(x) == "number" and type(y) == "number" then
            destination[#destination + 1] = {
              kind = kind, npc_id = npc_id, npc_name = name, area_id = area_id, map_id = map_id, map_name = map_name, x = x, y = y, provenance = "QuestieDB",
            }
            added = true
          end
        end
      end
    end
  end
  if not added then
    destination[#destination + 1] = { kind = kind, npc_id = npc_id, npc_name = name, provenance = "QuestieDB" }
  end
end

function Adapter:questie_ui_map_id(area_id, questie)
  if type(area_id) ~= "number" then return nil end
  if type(self.environment.get_questie_zone_db) == "function" then
    local ok, zone_db = pcall(self.environment.get_questie_zone_db)
    if ok and type(zone_db) == "table" and type(zone_db.GetUiMapIdByAreaId) == "function" then
      local map_ok, map_id = pcall(zone_db.GetUiMapIdByAreaId, zone_db, area_id)
      if map_ok and type(map_id) == "number" then return map_id end
    end
  end
  local support = questie and questie.Support
  local zones = type(support) == "table" and safe_call(support, "Get", "ZoneDB") or nil
  local private = type(zones) == "table" and zones.private
  local overrides = type(private) == "table" and private.areaIdToUiMapIdOverride
  local maps = type(private) == "table" and private.areaIdToUiMapId
  if type(overrides) == "table" and type(overrides[area_id]) == "number" then return overrides[area_id] end
  if type(maps) == "table" and type(maps[area_id]) == "number" then return maps[area_id] end
  return nil
end

function Adapter:read_map_name(map_id)
  local map = self.environment.c_map
  if type(map) ~= "table" or type(map.GetMapInfo) ~= "function" then return nil end
  local ok, info = pcall(map.GetMapInfo, map_id)
  return ok and type(info) == "table" and type(info.name) == "string" and info.name or nil
end

function Adapter:read_recipe_source_providers(formula_item_id)
  if type(formula_item_id) ~= "number" or formula_item_id <= 0 then return { status = "invalid", external_sources = {} } end
  if type(self.environment.get_questie_db) ~= "function" then return { status = "unavailable", external_sources = {} } end
  local ok, questie = pcall(self.environment.get_questie_db)
  local item_api = ok and questie and questie.Item
  local npc_api = ok and questie and questie.Npc
  if type(item_api) ~= "table" or type(npc_api) ~= "table" then return { status = "unavailable", external_sources = {} } end

  local result = { status = "ok", external_sources = {} }
  local vendors = safe_call(item_api, "vendors", formula_item_id)
  if type(vendors) == "table" then
    for _, npc_id in ipairs(vendors) do append_questie_npc_sources(result.external_sources, "vendor", npc_id, npc_api, function(area_id) return self:questie_ui_map_id(area_id, questie) end, function(map_id) return self:read_map_name(map_id) end) end
  end
  local drops = safe_call(item_api, "npcDrops", formula_item_id)
  if type(drops) == "table" then
    for _, npc_id in ipairs(drops) do append_questie_npc_sources(result.external_sources, "drop", npc_id, npc_api, function(area_id) return self:questie_ui_map_id(area_id, questie) end, function(map_id) return self:read_map_name(map_id) end) end
  end
  return result
end

function Adapter:open_map_waypoint(source)
  if type(source) ~= "table" or type(source.map_id) ~= "number" or type(source.x) ~= "number" or type(source.y) ~= "number" then
    return { status = "invalid" }
  end
  local map, point = self.environment.c_map, self.environment.ui_map_point
  if type(map) ~= "table" or type(point) ~= "table" or type(map.SetUserWaypoint) ~= "function"
    or type(map.OpenWorldMap) ~= "function" or type(point.CreateFromCoordinates) ~= "function" then
    return { status = "unavailable" }
  end
  local point_ok, waypoint = pcall(point.CreateFromCoordinates, source.map_id, source.x / 100, source.y / 100)
  if not point_ok or waypoint == nil then return { status = "incompatible" } end
  if type(self.environment.show_world_map) == "function" then pcall(self.environment.show_world_map) end
  local set_ok = pcall(map.SetUserWaypoint, waypoint)
  local open_ok = pcall(map.OpenWorldMap, source.map_id)
  return { status = set_ok and open_ok and "ok" or "incompatible" }
end

function Adapter:watch_auctionator_full_scan(on_complete)
  if type(on_complete) == "function" then self.full_scan_on_complete = on_complete end
  local auctionator = self.environment.auctionator
  local events = auctionator and auctionator.FullScan and auctionator.FullScan.Events
  local bus = auctionator and auctionator.EventBus
  if type(events) ~= "table" or type(bus) ~= "table" or type(bus.Register) ~= "function"
    or events.ScanStart == nil or events.ScanProgress == nil or events.ScanComplete == nil or events.ScanFailed == nil then
    self.full_scan_state = { status = "unavailable" }
    return self.full_scan_state
  end
  if self.full_scan_state.status == "watching" or self.full_scan_state.status == "complete" then return self.full_scan_state end
  local adapter = self
  local receiver = {
    ReceiveEvent = function(_, event)
      if event == events.ScanComplete then
        if adapter.full_scan_completion_recorded then return end
        local now = adapter.environment.now
        local completed_at = type(now) == "function" and now() or nil
        adapter.full_scan_state = { status = "complete", completed_at = completed_at }
        adapter.full_scan_completion_recorded = true
        if type(adapter.full_scan_on_complete) == "function" then
          pcall(adapter.full_scan_on_complete, completed_at)
        end
      elseif event == events.ScanStart or event == events.ScanFailed then
        if event == events.ScanStart then adapter.full_scan_completion_recorded = false end
        adapter.full_scan_state = { status = "watching" }
      end
    end,
  }
  local ok = pcall(bus.Register, bus, receiver, { events.ScanStart, events.ScanProgress, events.ScanComplete, events.ScanFailed })
  if not ok then
    self.full_scan_state = { status = "unavailable" }
    return self.full_scan_state
  end
  self.full_scan_receiver = receiver
  self.full_scan_state = { status = "watching" }
  return self.full_scan_state
end

function Adapter:get_auctionator_full_scan_state()
  return self.full_scan_state or { status = "unavailable" }
end

function Adapter:get_current_owner()
  local environment = self.environment
  local owner = {
    owner_name = environment.player_name,
    realm = environment.realm,
  }
  if type(environment.get_player_identity) == "function" then
    local ok, identity = pcall(environment.get_player_identity)
    if ok and type(identity) == "table" then
      owner.owner_name = identity.full_name or identity.name or owner.owner_name
      owner.realm = identity.realm or owner.realm
      owner.owner_id = identity.guid
    end
  end
  return owner
end

function Adapter:is_addon_loaded(name)
  local c_addons = self.environment.c_addons
  if type(c_addons) == "table" and type(c_addons.IsAddOnLoaded) == "function" then
    return c_addons.IsAddOnLoaded(name) == true
  end
  return type(self.environment.is_addon_loaded) == "function"
    and self.environment.is_addon_loaded(name) == true
end

function Adapter:check_sources()
  return Core.check_sources({
    Auctionator = self:is_addon_loaded("Auctionator"),
    alaTradeSkill = self:is_addon_loaded("alaTradeSkill"),
  })
end

function Adapter:read_alatradeskill_recipes(profession)
  profession = profession or ProfessionRegistry.by_key.alchemy
  if type(profession) ~= "table" or type(profession.ala_spell_id) ~= "number" then
    return { status = "invalid_profession" }
  end
  if type(self.environment.get_alatradeskill_private) ~= "function" then
    return { status = "unavailable" }
  end
  local private_ok, private = pcall(self.environment.get_alatradeskill_private)
  local agent = private and private.DT and private.DT.DataAgent
  if not private_ok or type(agent) ~= "table" then
    return { status = "unavailable" }
  end
  if type(agent.T_TradeSkill_ID) ~= "table" or type(agent.T_TradeSkill_RecipeList) ~= "table"
    or type(agent.get_info_by_sid) ~= "function" or type(agent.get_cid_by_sid) ~= "function"
    or type(agent.get_reagents_by_sid) ~= "function" or type(agent.spell_name_s) ~= "function"
    or type(agent.item_name_s) ~= "function" then
    return { status = "incompatible" }
  end

  local profession_pid
  for pid, spell_id in pairs(agent.T_TradeSkill_ID) do
    if spell_id == profession.ala_spell_id then profession_pid = pid break end
  end
  local recipe_ids = profession_pid and agent.T_TradeSkill_RecipeList[profession_pid]
  if type(recipe_ids) ~= "table" then
    return { status = "incompatible" }
  end

  local recipes = {}
  for _, recipe_id in ipairs(recipe_ids) do
    if type(recipe_id) ~= "number" or recipe_id <= 0 then return { status = "incompatible" } end
    local info_ok, info = pcall(agent.get_info_by_sid, recipe_id)
    local product_ok, product_item_id = pcall(agent.get_cid_by_sid, recipe_id)
    local reagents_ok, reagent_ids, reagent_counts = pcall(agent.get_reagents_by_sid, recipe_id)
    if not info_ok or type(info) ~= "table" or not product_ok or type(product_item_id) ~= "number" or product_item_id <= 0
      or not reagents_ok or type(reagent_ids) ~= "table" or type(reagent_counts) ~= "table"
      or #reagent_ids == 0 or #reagent_ids ~= #reagent_counts then
      return { status = "incompatible" }
    end
    local materials = {}
    for index, item_id in ipairs(reagent_ids) do
      local quantity = reagent_counts[index]
      if type(item_id) ~= "number" or item_id <= 0 or type(quantity) ~= "number" or quantity <= 0 then
        return { status = "incompatible" }
      end
      local name_ok, name = pcall(agent.item_name_s, item_id)
      if not name_ok or type(name) ~= "string" then return { status = "incompatible" } end
      materials[#materials + 1] = { item_id = item_id, name = name, quantity = quantity }
    end
    local recipe_name_ok, recipe_name = pcall(agent.spell_name_s, recipe_id)
    local product_name_ok, product_name = pcall(agent.item_name_s, product_item_id)
    if not recipe_name_ok or type(recipe_name) ~= "string" or not product_name_ok or type(product_name) ~= "string" then
      return { status = "incompatible" }
    end
    local output_count = 1
    if type(agent.get_num_made_by_sid) == "function" then
      local output_ok, value = pcall(agent.get_num_made_by_sid, recipe_id)
      if output_ok and type(value) == "number" and value > 0 then output_count = value end
    end
    recipes[#recipes + 1] = {
      recipe_id = recipe_id,
      name = recipe_name,
      product_item_id = product_item_id,
      product_name = product_name,
      output_count = output_count,
      materials = materials,
      recipe_item_ids = type(info[16]) == "table" and info[16] or {},
      quest_ids = type(info[17]) == "table" and info[17] or {},
      object_ids = type(info[18]) == "table" and info[18] or {},
    }
  end
  if #recipes == 0 then return { status = "empty", recipes = {} } end
  table.sort(recipes, function(left, right) return left.recipe_id < right.recipe_id end)
  return { status = "ok", recipes = recipes }
end

function Adapter:read_auctionator_prices(item_ids)
  local auctionator = self.environment.auctionator
  local api = auctionator and auctionator.API and auctionator.API.v1
  local required = api
    and type(api.GetAuctionPriceByItemID) == "function"
    and type(api.GetAuctionAgeByItemID) == "function"
    and type(api.IsAuctionDataExactByItemID) == "function"
  local results = {}

  local requested = item_ids
  if requested == nil then
    requested = {}
    for _, target in ipairs(Core.TARGETS) do requested[#requested + 1] = target.id end
  end
  local seen = {}
  for _, item_id in ipairs(requested) do
    if type(item_id) == "number" and item_id > 0 and not seen[item_id] then
      seen[item_id] = true
      local target_name
      for _, target in ipairs(Core.TARGETS) do
        if target.id == item_id then target_name = target.name break end
      end
      local result = { item_id = item_id, name = target_name or tostring(item_id) }
    if not required then
      result.status = "unavailable"
    else
      local price_ok, price = pcall(api.GetAuctionPriceByItemID, "AlchemyAdvisorProbe", item_id)
      local age_ok, age = pcall(api.GetAuctionAgeByItemID, "AlchemyAdvisorProbe", item_id)
      local exact_ok, exact = pcall(api.IsAuctionDataExactByItemID, "AlchemyAdvisorProbe", item_id)
      if not price_ok or not age_ok or not exact_ok then
        result.status = "incompatible"
      elseif type(price) ~= "number" or price <= 0 then
        result.status = "missing_data"
      else
        result.status = "ok"
        result.unit_price_copper = price
        result.age_days = age
        result.exact = exact == true
      end
    end
      results[item_id] = result
    end
  end

  return results
end

function Adapter:read_auctionator_history(item_id, callback)
  local completed = false
  local function finish(result)
    if completed then return end
    completed = true
    if type(callback) == "function" then callback(result) end
  end

  local auctionator = self.environment.auctionator
  local utilities = auctionator and auctionator.Utilities
  local database = auctionator and auctionator.Database
  local scan_day_zero = tonumber(auctionator and auctionator.Constants and auctionator.Constants.SCAN_DAY_0) or 1577836800
  local get_item_link = self.environment.get_item_link
  if type(utilities) ~= "table" or type(utilities.DBKeyFromLink) ~= "function"
    or type(database) ~= "table" or type(database.GetPriceHistory) ~= "function"
    or type(get_item_link) ~= "function" then
    finish({ status = "unavailable", points = {} })
    return
  end

  local link_ok, item_link = pcall(get_item_link, item_id)
  if not link_ok then
    finish({ status = "incompatible", points = {} })
    return
  end
  if type(item_link) ~= "string" or item_link == "" then
    finish({ status = "unavailable", points = {} })
    return
  end

  local function finite_positive(value)
    return type(value) == "number" and value > 0 and value < math.huge
  end
  local function valid_raw_day(value)
    return type(value) == "number" and value >= 0 and value < math.huge and value % 1 == 0
  end
  local function read_history(db_keys)
    if type(db_keys) ~= "table" then error("invalid Auctionator database keys") end
    local points_by_day = {}
    for _, db_key in ipairs(db_keys) do
      local history_ok, history = pcall(database.GetPriceHistory, database, db_key)
      if not history_ok or type(history) ~= "table" then error("invalid Auctionator price history") end
      for _, row in ipairs(history) do
        local raw_day = row and row.rawDay
        local price = row and row.minSeen
        if not finite_positive(price) then price = row and row.maxSeen end
        if valid_raw_day(raw_day) and finite_positive(price) and points_by_day[raw_day] == nil then
          points_by_day[raw_day] = {
            timestamp = scan_day_zero + raw_day * 24 * 60 * 60,
            price = price,
            kind = "auctionator_reference",
            source = "auctionator_history_reference",
          }
        end
      end
    end
    local points = {}
    for _, point in pairs(points_by_day) do points[#points + 1] = point end
    table.sort(points, function(left, right) return left.timestamp < right.timestamp end)
    return { status = "ok", points = points }
  end

  local keys_ok = pcall(utilities.DBKeyFromLink, item_link, function(db_keys)
    local history_ok, result = pcall(read_history, db_keys)
    finish(history_ok and result or { status = "incompatible", points = {} })
  end)
  if not keys_ok then finish({ status = "incompatible", points = {} }) end
end

function Adapter:open_temporary_shopping_list(materials, product_name)
  if type(self.environment.is_auction_house_open) ~= "function"
    or self.environment.is_auction_house_open() ~= true then
    return { status = "auction_house_closed" }
  end
  local auctionator = self.environment.auctionator
  local api = auctionator and auctionator.API and auctionator.API.v1
  if type(api) ~= "table" or type(api.MultiSearchAdvanced) ~= "function" then
    return { status = "unavailable" }
  end
  local quantities = {}
  local function add(name, quantity)
    if type(name) ~= "string" or name == "" or type(quantity) ~= "number" or quantity <= 0 then return end
    quantities[name] = (quantities[name] or 0) + quantity
  end
  for _, material in ipairs(materials or {}) do
    add(material.name, material.missing)
  end
  add(product_name, 1)
  local terms = {}
  for name, quantity in pairs(quantities) do
    terms[#terms + 1] = { searchString = name, isExact = true, quantity = quantity }
  end
  if #terms == 0 then return { status = "nothing_to_buy" } end
  table.sort(terms, function(left, right) return left.searchString < right.searchString end)
  local ok = pcall(api.MultiSearchAdvanced, "AlchemyAdvisor", terms)
  return { status = ok and "ok" or "incompatible", term_count = #terms }
end

function Adapter:request_auctionator_full_scan()
  if type(self.environment.is_auction_house_open) ~= "function"
    or self.environment.is_auction_house_open() ~= true then
    return { status = "auction_house_closed" }
  end

  local frame
  if type(self.environment.get_auctionator_full_scan_frame) == "function" then
    local ok, value = pcall(self.environment.get_auctionator_full_scan_frame)
    if ok then frame = value end
  end
  if type(frame) ~= "table" then
    local auctionator = self.environment.auctionator
    frame = auctionator and auctionator.State and auctionator.State.FullScanFrameRef
  end
  if type(frame) ~= "table" or type(frame.InitiateScan) ~= "function" then
    return { status = "unavailable" }
  end

  if type(frame.CanInitiate) == "function" then
    local ready_ok, ready = pcall(frame.CanInitiate, frame)
    if not ready_ok then return { status = "incompatible" } end
    if ready ~= true then return { status = "cooldown" } end
  end

  local scan_ok = pcall(frame.InitiateScan, frame)
  return { status = scan_ok and "ok" or "incompatible" }
end

function Adapter:read_syndicator_inventory()
  local syndicator = self.environment.syndicator
  if type(self.environment.get_syndicator) == "function" then
    local lookup_ok, current_syndicator = pcall(self.environment.get_syndicator)
    if lookup_ok then
      syndicator = current_syndicator
    end
  end
  local api = syndicator and syndicator.API
  if type(api) ~= "table"
    or type(api.GetAllCharacters) ~= "function"
    or type(api.GetByCharacterFullName) ~= "function" then
    return { status = "unavailable" }
  end

  local characters_ok, character_names = pcall(api.GetAllCharacters)
  if not characters_ok or type(character_names) ~= "table" then
    return { status = "incompatible" }
  end

  local function add_container_items(destination, containers)
    if type(containers) ~= "table" then
      return true
    end
    for _, container in pairs(containers) do
      local slots = type(container) == "table" and (container.itemID ~= nil and { container } or container.slots or container)
      if type(slots) == "table" then
        for _, item in pairs(slots) do
          if type(item) == "table" and item.itemID ~= nil then
            if type(item.itemID) ~= "number" or item.itemID <= 0
              or type(item.itemCount) ~= "number" or item.itemCount <= 0 then
              return false
            end
            destination[item.itemID] = (destination[item.itemID] or 0) + item.itemCount
          end
        end
      end
    end
    return true
  end

  local result = { status = "ok", characters = {}, character_count = 0 }
  for _, character_name in ipairs(character_names) do
    if type(character_name) ~= "string" then
      return { status = "incompatible" }
    end
    local character_ok, character = pcall(api.GetByCharacterFullName, character_name)
    if not character_ok or type(character) ~= "table" then
      return { status = "incompatible" }
    end
    local entry = { bags = {}, character_bank = {}, mail = {} }
    if not add_container_items(entry.bags, character.bags)
      or not add_container_items(entry.character_bank, character.bank)
      or not add_container_items(entry.character_bank, character.bankTabs)
      or not add_container_items(entry.mail, character.mail) then
      return { status = "incompatible" }
    end
    result.characters[character_name] = entry
    result.character_count = result.character_count + 1
  end
  if result.character_count == 0 then
    result.status = "empty"
  end
  return result
end

local function valid_nonnegative_number(value)
  return type(value) == "number" and value >= 0 and value < math.huge
end

local function asset_item_metadata(environment, item)
  if type(item) ~= "table" then return nil end
  local item_id = item and (item.itemID or item.item_id)
  local quantity = item and (item.itemCount or item.stackCount or item.quantity)
  if type(item_id) ~= "number" or item_id <= 0 or type(quantity) ~= "number" or quantity <= 0 then return nil end
  local normalized = { item_id = item_id, quantity = quantity }
  local info = type(environment.get_item_info) == "function" and safe_call(environment, "get_item_info", item_id) or nil
  local function copy_text(key, value)
    if type(value) == "string" and value ~= "" then normalized[key] = value end
  end
  copy_text("name", item.name or item.itemName or (type(info) == "table" and info.name))
  copy_text("item_class", item.item_class or item.class_name or (type(info) == "table" and (info.item_class or info.class_name)))
  copy_text("item_subclass", item.item_subclass or item.subclass_name or (type(info) == "table" and (info.item_subclass or info.subclass_name)))
  return normalized
end

local function sort_asset_items(environment, items)
  local totals, metadata = {}, {}
  for _, item in pairs(items or {}) do
    local normalized = asset_item_metadata(environment, item)
    if normalized then
      totals[normalized.item_id] = (totals[normalized.item_id] or 0) + normalized.quantity
      metadata[normalized.item_id] = metadata[normalized.item_id] or normalized
    end
  end
  local result = {}
  for item_id, quantity in pairs(totals) do
    local entry = metadata[item_id]
    entry.quantity = quantity
    result[#result + 1] = entry
  end
  table.sort(result, function(left, right) return left.item_id < right.item_id end)
  return result
end

local function append_asset_container_items(environment, destination, containers)
  if containers == nil then return true end
  if type(containers) ~= "table" then return false end
  for _, container in pairs(containers) do
    if type(container) ~= "table" then return false end
    local slots = container.itemID ~= nil and { container } or container.slots or container
    if type(slots) ~= "table" then return false end
    for _, item in pairs(slots) do
      if type(item) == "table" then
        if next(item) ~= nil then
          local normalized = asset_item_metadata(environment, item)
          if not normalized then return false end
          destination[#destination + 1] = normalized
        end
      elseif item ~= nil then
        return false
      end
    end
  end
  return true
end

function Adapter:read_account_asset_snapshots()
  local environment = self.environment
  local db = self:get_db() or {}
  local now = type(environment.now) == "function" and safe_call(environment, "now") or nil
  local owner = self:get_current_owner()
  local current_key = owner.owner_id or ((owner.owner_name or "未知角色") .. "-" .. (owner.realm or "未知服务器"))
  local current_label = (owner.owner_name or "未知角色") .. "-" .. (owner.realm or "未知服务器")
  local result = {
    status = "partial", captured_at = now, characters = {},
    sources = { syndicator = { availability = "unavailable" }, auctions = { availability = "unavailable", diagnostic = "no_stable_public_listing_api" } },
  }

  local function make_character(key, label, source)
    if result.characters[key] then return result.characters[key] end
    local character = {
      owner_id = key, owner_label = label, bags = {}, bank = {}, mail = {}, auctions = {},
      source = source, last_updated = now,
      availability = { bags = "unavailable", bank = "unavailable", mail = "unavailable", cash = "unavailable", mail_cash = "unavailable", auctions = "unavailable" },
    }
    result.characters[key] = character
    return character
  end

  local links_by_syndicator_owner = {}
  for owner_id, link in pairs(db.syndicator_owner_links or {}) do
    if type(owner_id) == "string" and owner_id:match("^Player%-")
      and type(link) == "table" and type(link.syndicator_owner) == "string" and link.syndicator_owner ~= "" then
      links_by_syndicator_owner[link.syndicator_owner] = {
        owner_id = owner_id,
        owner_label = link.owner_label,
      }
    end
  end

  local current = make_character(current_key, current_label, "wow_api")
  local container = environment.container
  if type(container) == "table" and type(container.GetContainerNumSlots) == "function" and type(container.GetContainerItemInfo) == "function" then
    local raw, compatible = {}, true
    for _, bag_id in ipairs(environment.backpack_container_ids or { 0, 1, 2, 3, 4 }) do
      local slots = safe_call(container, "GetContainerNumSlots", bag_id)
      if type(slots) ~= "number" or slots < 0 then compatible = false break end
      for slot_id = 1, slots do
        local info = safe_call(container, "GetContainerItemInfo", bag_id, slot_id)
        if info ~= nil then
          if asset_item_metadata(environment, info) then raw[#raw + 1] = info else compatible = false end
        end
      end
    end
    if compatible then current.bags, current.availability.bags = sort_asset_items(environment, raw), "available" else current.availability.bags = "incompatible" end
  end

  local bank = environment.bank
  if type(bank) == "table" and type(bank.FetchPurchasedBankTabData) == "function" and environment.character_bank_type ~= nil then
    local tabs = safe_call(bank, "FetchPurchasedBankTabData", environment.character_bank_type)
    local ids = environment.bank_container_ids or {}
    if type(tabs) == "table" and #ids >= #tabs and type(container) == "table" and type(container.GetContainerNumSlots) == "function" and type(container.GetContainerItemInfo) == "function" then
      local raw, compatible = {}, true
      for index = 1, #tabs do
        local slots = safe_call(container, "GetContainerNumSlots", ids[index])
        if type(slots) ~= "number" or slots < 0 then compatible = false break end
        for slot_id = 1, slots do
          local info = safe_call(container, "GetContainerItemInfo", ids[index], slot_id)
          if info ~= nil then
            if asset_item_metadata(environment, info) then raw[#raw + 1] = info else compatible = false end
          end
        end
      end
      if compatible then current.bank, current.availability.bank = sort_asset_items(environment, raw), "available" else current.availability.bank = "incompatible" end
    elseif tabs ~= nil then current.availability.bank = "incompatible" end
  end

  if type(environment.get_money) == "function" then
    local cash = safe_call(environment, "get_money")
    if valid_nonnegative_number(cash) then current.cash_copper, current.availability.cash = cash, "available" else current.availability.cash = "incompatible" end
  end
  if type(environment.get_mail_assets) == "function" then
    local mail = safe_call(environment, "get_mail_assets")
    if type(mail) == "table" and mail.availability == "unavailable" then
      current.availability.mail = "unavailable"
    elseif type(mail) == "table" then
      local raw = {}
      local attachments = mail.items
      if attachments == nil then attachments = mail.attachments end
      if append_asset_container_items(environment, raw, attachments) then
        current.mail, current.availability.mail = sort_asset_items(environment, raw), "available"
        local cash = mail.cash_copper or mail.money
        if valid_nonnegative_number(cash) then current.mail_cash_copper, current.availability.mail_cash = cash, "available" end
      else current.availability.mail = "incompatible" end
    else
      current.availability.mail = "incompatible"
    end
  end

  local syndicator = environment.syndicator
  if type(environment.get_syndicator) == "function" then syndicator = safe_call(environment, "get_syndicator") end
  local api = syndicator and syndicator.API
  if type(api) == "table" and type(api.GetAllCharacters) == "function" and type(api.GetByCharacterFullName) == "function" then
    local names = safe_call(api, "GetAllCharacters")
    if type(names) == "table" then
      result.sources.syndicator.availability = "available"
      for _, name in pairs(names) do
        local cached = type(name) == "string" and safe_call(api, "GetByCharacterFullName", name) or nil
        if type(cached) == "table" then
          local link = links_by_syndicator_owner[name]
          local is_current = name == current_label or name == owner.owner_name or name == current_key
            or (link and link.owner_id == current_key)
          local character = nil
          if is_current then
            character = current
          elseif link then
            character = make_character(link.owner_id, link.owner_label or name, "cached")
          end
          if character then
          local bags, bank_items, mail_items = {}, {}, {}
          local bags_valid = append_asset_container_items(environment, bags, cached.bags)
          local bank_valid = append_asset_container_items(environment, bank_items, cached.bank)
            and append_asset_container_items(environment, bank_items, cached.bankTabs)
          local mail_valid = append_asset_container_items(environment, mail_items, cached.mail)
          if cached.bags ~= nil and (not is_current or character.availability.bags ~= "available") then
            if bags_valid and (not is_current or character.availability.bags ~= "available") then
              character.bags, character.availability.bags = sort_asset_items(environment, bags), "available"
            elseif not bags_valid or type(cached.bags) ~= "table" then
              character.availability.bags = "incompatible"
            end
          end
          if (cached.bank ~= nil or cached.bankTabs ~= nil) and (not is_current or character.availability.bank ~= "available") then
            if bank_valid and (not is_current or character.availability.bank ~= "available") then
              character.bank, character.availability.bank = sort_asset_items(environment, bank_items), "available"
            elseif not bank_valid or (type(cached.bank) ~= "table" and type(cached.bankTabs) ~= "table") then
              character.availability.bank = "incompatible"
            end
          end
          if cached.mail ~= nil and (not is_current or character.availability.mail ~= "available") then
            if mail_valid and (not is_current or character.availability.mail ~= "available") then
              character.mail, character.availability.mail = sort_asset_items(environment, mail_items), "available"
            elseif not mail_valid or type(cached.mail) ~= "table" then
              character.availability.mail = "incompatible"
            end
          end
          if bags_valid and bank_valid and mail_valid then
            local cash = cached.cash_copper or cached.money or cached.cash
            if (not is_current or character.availability.cash ~= "available") and valid_nonnegative_number(cash) then character.cash_copper, character.availability.cash = cash, "available" end
            local mail_cash = cached.mail_cash_copper or cached.mailMoney or cached.mail_money
            if (not is_current or character.availability.mail_cash ~= "available") and valid_nonnegative_number(mail_cash) then character.mail_cash_copper, character.availability.mail_cash = mail_cash, "available" end
          end
          end
        end
      end
    else result.sources.syndicator.availability = "incompatible" end
  end

  local function snapshot_items(snapshot)
    local raw = {}
    if type(snapshot) ~= "table" or type(snapshot.items) ~= "table" then return nil end
    for _, item in pairs(snapshot.items) do
      local normalized = asset_item_metadata(environment, item)
      if not normalized then return nil end
      raw[#raw + 1] = normalized
    end
    return sort_asset_items(environment, raw)
  end

  local function use_saved_source(character, source, snapshot)
    local output_source = source == "character_bank" and "bank" or source
    if output_source ~= "bags" and output_source ~= "bank" and output_source ~= "mail" then return end
    if character.availability[output_source] == "available" then return end
    local items = snapshot_items(snapshot)
    if items then
      character[output_source], character.availability[output_source] = items, "available"
    end
  end

  for owner_id, entry in pairs(db.inventory_snapshots or {}) do
    if type(owner_id) == "string" and owner_id:match("^Player%-") and type(entry) == "table" then
      local label = entry.owner_label
        or (entry.owner_name and entry.realm and (entry.owner_name .. "-" .. entry.realm))
        or entry.owner_name or owner_id
      local character = make_character(owner_id, label, "saved")
      if entry.sources then
        for source, snapshot in pairs(entry.sources) do use_saved_source(character, source, snapshot) end
      elseif entry.source then
        use_saved_source(character, entry.source, entry)
      end
    end
  end

  if type(environment.get_auction_listings) == "function" then
    local listings = safe_call(environment, "get_auction_listings")
    if type(listings) == "table" and listings.availability == "unavailable" then
      result.sources.auctions.diagnostic = listings.diagnostic or result.sources.auctions.diagnostic
    elseif type(listings) == "table" then
      local valid = true
      for _, listing in pairs(listings) do
        local normalized = asset_item_metadata(environment, listing)
        local buyout = type(listing) == "table" and listing.buyout_total or nil
        if not normalized or not valid_nonnegative_number(buyout) then valid = false break end
        normalized.buyout_total = buyout
        current.auctions[#current.auctions + 1] = normalized
      end
      if valid then current.availability.auctions, result.sources.auctions.availability = "available", "available" else current.auctions, current.availability.auctions, result.sources.auctions.availability = {}, "incompatible", "incompatible" end
    else current.availability.auctions, result.sources.auctions.availability = "incompatible", "incompatible" end
  end

  local complete = result.sources.syndicator.availability == "available" and result.sources.auctions.availability == "available"
  if complete then result.status = "ok" end
  return result
end

function Adapter:link_current_syndicator_owner()
  local syndicator = self.environment.syndicator
  if type(self.environment.get_syndicator) == "function" then
    local lookup_ok, current_syndicator = pcall(self.environment.get_syndicator)
    if lookup_ok then
      syndicator = current_syndicator
    end
  end
  local api = syndicator and syndicator.API
  if type(api) ~= "table" or type(api.GetCurrentCharacter) ~= "function" then
    return { status = "unavailable" }
  end
  local name_ok, syndicator_owner = pcall(api.GetCurrentCharacter)
  if not name_ok or type(syndicator_owner) ~= "string" or syndicator_owner == "" then
    return { status = "incompatible" }
  end
  local owner = self:get_current_owner()
  return Core.store_syndicator_owner_link(self:get_db(), {
    owner_id = owner.owner_id,
    owner_label = (owner.owner_name or "未知角色") .. "-" .. (owner.realm or "未知服务器"),
    syndicator_owner = syndicator_owner,
    linked_at = type(self.environment.now) == "function" and self.environment.now() or nil,
  })
end

function Adapter:capture_open_profession_recipes()
  local environment = self.environment
  local api = environment.trade_skill_ui
  local required = api
    and type(api.GetAllRecipeIDs) == "function"
    and type(api.GetRecipeInfo) == "function"
    and type(api.GetTradeSkillLineForRecipe) == "function"
    and type(api.GetProfessionInfoBySkillLineID) == "function"
  if not required then
    return { status = "unavailable" }
  end

  local recipe_ids = api.GetAllRecipeIDs()
  if recipe_ids == nil then
    return { status = "no_profession_open" }
  end

  local recipes = {}
  local skill_line_id
  local profession_name
  for _, recipe_id in ipairs(recipe_ids) do
    local recipe_info = api.GetRecipeInfo(recipe_id)
    if recipe_info and recipe_info.learned == true then
      local recipe_skill_line_id = api.GetTradeSkillLineForRecipe(recipe_id)
      local profession_info = api.GetProfessionInfoBySkillLineID(recipe_skill_line_id)
      skill_line_id = skill_line_id or recipe_skill_line_id
      profession_name = profession_name or (profession_info and profession_info.professionName)
      recipes[#recipes + 1] = {
        recipe_id = recipe_id,
        name = recipe_info.name,
        skill_line_id = recipe_skill_line_id,
      }
    end
  end

  local owner = self:get_current_owner()
  local result = Core.build_recipe_snapshot({
    owner_name = owner.owner_name,
    realm = owner.realm,
    owner_id = owner.owner_id,
    profession_name = profession_name,
    skill_line_id = skill_line_id,
    captured_at = type(environment.now) == "function" and environment.now() or nil,
    recipes = recipes,
  })
  Core.store_recipe_snapshot(self:get_db(), result)
  result.recipe_count = #recipes
  return result
end

local function profession_name_matches(profession, name)
  if type(profession) ~= "table" or type(name) ~= "string" then return false end
  for _, expected_name in ipairs(profession.skill_line_names or {}) do
    if name == expected_name then return true end
  end
  return false
end

function Adapter:capture_open_profession_snapshot(profession)
  if type(profession) ~= "table" or type(profession.key) ~= "string" then
    return { status = "invalid_profession" }
  end

  local api = self.environment.trade_skill_ui
  local required = api
    and type(api.GetAllRecipeIDs) == "function"
    and type(api.GetRecipeInfo) == "function"
    and type(api.GetTradeSkillLineForRecipe) == "function"
    and type(api.GetProfessionInfoBySkillLineID) == "function"
  if not required then return { status = "unavailable" } end

  local recipe_ids = api.GetAllRecipeIDs()
  if type(recipe_ids) ~= "table" then return { status = "no_profession_open" } end

  local profession_info
  local skill_line_id
  for _, recipe_id in ipairs(recipe_ids) do
    local candidate_skill_line_id = api.GetTradeSkillLineForRecipe(recipe_id)
    local candidate_info = candidate_skill_line_id and api.GetProfessionInfoBySkillLineID(candidate_skill_line_id)
    if type(candidate_info) == "table" then
      profession_info = candidate_info
      skill_line_id = candidate_skill_line_id
      break
    end
  end

  if not profession_name_matches(profession, profession_info and profession_info.professionName) then
    return { status = "not_open" }
  end

  local recipes = {}
  for _, recipe_id in ipairs(recipe_ids) do
    local recipe_info = api.GetRecipeInfo(recipe_id)
    if type(recipe_info) == "table" and recipe_info.learned == true then
      recipes[recipe_id] = {
        recipe_id = recipe_id,
        name = recipe_info.name,
        skill_line_id = api.GetTradeSkillLineForRecipe(recipe_id),
      }
    end
  end

  local owner = self:get_current_owner()
  local snapshot = {
    owner_id = owner.owner_id,
    owner_label = (owner.owner_name or "未知角色") .. "-" .. (owner.realm or "未知服务器"),
    profession_key = profession.key,
    profession_name = profession_info.professionName,
    skill_line_id = skill_line_id,
    skill_level = tonumber(profession_info.skillLevel) or 0,
    max_skill_level = tonumber(profession_info.maxSkillLevel) or 0,
    captured_at = type(self.environment.now) == "function" and self.environment.now() or nil,
    recipes = recipes,
  }
  local result = ProfessionService.store_snapshot(self:get_db(), snapshot)
  result.recipe_count = #recipe_ids
  return result
end

function Adapter:capture_container_inventory(source, container_ids)
  local environment = self.environment
  local api = environment.container
  if type(api) ~= "table"
    or type(api.GetContainerNumSlots) ~= "function"
    or type(api.GetContainerItemInfo) ~= "function" then
    return { status = "unavailable" }
  end

  local items = {}
  for _, bag_id in ipairs(container_ids) do
    local size_ok, slot_count = pcall(api.GetContainerNumSlots, bag_id)
    if not size_ok or type(slot_count) ~= "number" or slot_count < 0 then
      return { status = "incompatible" }
    end
    for slot_id = 1, slot_count do
      local info_ok, info = pcall(api.GetContainerItemInfo, bag_id, slot_id)
      if not info_ok then
        return { status = "incompatible" }
      end
      if info ~= nil then
        if type(info.itemID) ~= "number" or info.itemID <= 0
          or type(info.stackCount) ~= "number" or info.stackCount <= 0 then
          return { status = "incompatible" }
        end
        items[#items + 1] = { item_id = info.itemID, quantity = info.stackCount }
      end
    end
  end

  local owner = self:get_current_owner()
  local result = Core.build_inventory_snapshot({
    owner_name = owner.owner_name,
    realm = owner.realm,
    owner_id = owner.owner_id,
    source = source,
    captured_at = type(environment.now) == "function" and environment.now() or nil,
    items = items,
  })
  Core.store_inventory_snapshot(self:get_db(), result)
  local item_kind_count = 0
  for _ in pairs(result.snapshot.items) do
    item_kind_count = item_kind_count + 1
  end
  result.item_kind_count = item_kind_count
  return result
end

function Adapter:capture_backpack_inventory()
  return self:capture_container_inventory("bags", self.environment.backpack_container_ids or { 0, 1, 2, 3, 4 })
end

function Adapter:capture_character_bank_inventory()
  local environment = self.environment
  local bank_api = environment.bank
  if type(bank_api) ~= "table"
    or type(bank_api.FetchPurchasedBankTabData) ~= "function"
    or environment.character_bank_type == nil then
    return { status = "unavailable" }
  end
  local tabs_ok, tabs = pcall(bank_api.FetchPurchasedBankTabData, environment.character_bank_type)
  if not tabs_ok or type(tabs) ~= "table" then
    return { status = "incompatible" }
  end
  local available_ids = environment.bank_container_ids or {}
  if #available_ids < #tabs then
    return { status = "incompatible" }
  end
  local container_ids = {}
  for index = 1, #tabs do
    container_ids[index] = available_ids[index]
  end
  return self:capture_container_inventory("character_bank", container_ids)
end

function Adapter:check_character_bank()
  local environment = self.environment
  local api = environment.bank
  if type(api) ~= "table"
    or type(api.FetchPurchasedBankTabData) ~= "function"
    or environment.character_bank_type == nil then
    return { status = "unavailable" }
  end
  if type(environment.is_personal_bank_open) ~= "function"
    or environment.is_personal_bank_open() ~= true then
    return { status = "bank_not_open" }
  end

  local ok, tabs = pcall(api.FetchPurchasedBankTabData, environment.character_bank_type)
  if not ok or type(tabs) ~= "table" then
    return { status = "incompatible" }
  end
  return { status = "ok", tab_count = #tabs }
end

function Adapter:inspect_character_bank()
  local environment = self.environment
  local interaction_open = false
  if type(environment.is_personal_bank_open) == "function" then
    local interaction_ok, interaction_result = pcall(environment.is_personal_bank_open)
    interaction_open = interaction_ok and interaction_result == true
  end

  local api = environment.bank
  if type(api) ~= "table"
    or type(api.FetchPurchasedBankTabData) ~= "function"
    or environment.character_bank_type == nil then
    return { interaction_open = interaction_open, bank_api_status = "unavailable" }
  end

  local ok, tabs = pcall(api.FetchPurchasedBankTabData, environment.character_bank_type)
  if not ok or type(tabs) ~= "table" then
    return { interaction_open = interaction_open, bank_api_status = "incompatible" }
  end
  return {
    interaction_open = interaction_open,
    bank_api_status = "ok",
    tab_count = #tabs,
  }
end

function Adapter:inspect_character_bank_containers()
  local environment = self.environment
  local bank_api = environment.bank
  local container_api = environment.container
  if type(bank_api) ~= "table"
    or type(bank_api.FetchPurchasedBankTabData) ~= "function"
    or environment.character_bank_type == nil
    or type(container_api) ~= "table"
    or type(container_api.GetContainerNumSlots) ~= "function" then
    return { status = "unavailable" }
  end

  local tabs_ok, tabs = pcall(bank_api.FetchPurchasedBankTabData, environment.character_bank_type)
  if not tabs_ok or type(tabs) ~= "table" then
    return { status = "incompatible" }
  end
  local container_ids = environment.bank_container_ids or {}
  if #container_ids < #tabs then
    return { status = "incompatible" }
  end

  local slot_counts = {}
  for index = 1, #tabs do
    local slots_ok, slot_count = pcall(container_api.GetContainerNumSlots, container_ids[index])
    if not slots_ok or type(slot_count) ~= "number" or slot_count < 0 then
      return { status = "incompatible" }
    end
    slot_counts[index] = slot_count
  end
  return { status = "ok", tab_count = #tabs, slot_counts = slot_counts }
end

function Adapter:inspect_player_identity()
  if type(self.environment.get_player_identity) ~= "function" then
    return { status = "unavailable" }
  end
  local ok, identity = pcall(self.environment.get_player_identity)
  if not ok or type(identity) ~= "table" then
    return { status = "incompatible" }
  end
  return {
    status = "ok",
    name = identity.name,
    full_name = identity.full_name,
    realm = identity.realm,
    guid = identity.guid,
  }
end

_G.AlchemyAdvisorProbeAdapter = Adapter
return Adapter
