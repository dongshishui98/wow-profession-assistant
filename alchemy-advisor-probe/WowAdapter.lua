local Core = _G.AlchemyAdvisorProbeCore or require("Core")

local Adapter = {}
Adapter.__index = Adapter

function Adapter.new(environment)
  return setmetatable({ environment = environment }, Adapter)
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

function Adapter:read_auctionator_prices()
  local auctionator = self.environment.auctionator
  local api = auctionator and auctionator.API and auctionator.API.v1
  local required = api
    and type(api.GetAuctionPriceByItemID) == "function"
    and type(api.GetAuctionAgeByItemID) == "function"
    and type(api.IsAuctionDataExactByItemID) == "function"
  local results = {}

  for _, target in ipairs(Core.TARGETS) do
    local result = { item_id = target.id, name = target.name }
    if not required then
      result.status = "unavailable"
    else
      local price_ok, price = pcall(api.GetAuctionPriceByItemID, "AlchemyAdvisorProbe", target.id)
      local age_ok, age = pcall(api.GetAuctionAgeByItemID, "AlchemyAdvisorProbe", target.id)
      local exact_ok, exact = pcall(api.IsAuctionDataExactByItemID, "AlchemyAdvisorProbe", target.id)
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
    results[target.id] = result
  end

  return results
end

function Adapter:open_temporary_shopping_list(materials)
  if type(self.environment.is_auction_house_open) ~= "function"
    or self.environment.is_auction_house_open() ~= true then
    return { status = "auction_house_closed" }
  end
  local auctionator = self.environment.auctionator
  local api = auctionator and auctionator.API and auctionator.API.v1
  if type(api) ~= "table" or type(api.MultiSearchAdvanced) ~= "function" then
    return { status = "unavailable" }
  end
  local terms = {}
  for _, material in ipairs(materials or {}) do
    if type(material.name) == "string" and material.name ~= ""
      and type(material.missing) == "number" and material.missing > 0 then
      terms[#terms + 1] = { searchString = material.name, isExact = true, quantity = material.missing }
    end
  end
  if #terms == 0 then return { status = "nothing_to_buy" } end
  table.sort(terms, function(left, right) return left.searchString < right.searchString end)
  local ok = pcall(api.MultiSearchAdvanced, "AlchemyAdvisor", terms)
  return { status = ok and "ok" or "incompatible", term_count = #terms }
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
    for _, container in ipairs(containers) do
      local slots = type(container) == "table" and (container.slots or container)
      if type(slots) == "table" then
        for _, item in ipairs(slots) do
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
    local entry = { bags = {}, character_bank = {} }
    if not add_container_items(entry.bags, character.bags)
      or not add_container_items(entry.character_bank, character.bank)
      or not add_container_items(entry.character_bank, character.bankTabs) then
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
    captured_at = environment.now(),
    recipes = recipes,
  })
  Core.store_recipe_snapshot(self:get_db(), result)
  result.recipe_count = #recipes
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
    captured_at = environment.now(),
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
