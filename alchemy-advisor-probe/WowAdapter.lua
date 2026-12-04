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

  local result = Core.build_recipe_snapshot({
    owner_name = environment.player_name,
    realm = environment.realm,
    profession_name = profession_name,
    skill_line_id = skill_line_id,
    captured_at = environment.now(),
    recipes = recipes,
  })
  Core.store_recipe_snapshot(self:get_db(), result)
  result.recipe_count = #recipes
  return result
end

function Adapter:capture_backpack_inventory()
  local environment = self.environment
  local api = environment.container
  if type(api) ~= "table"
    or type(api.GetContainerNumSlots) ~= "function"
    or type(api.GetContainerItemInfo) ~= "function" then
    return { status = "unavailable" }
  end

  local container_ids = environment.backpack_container_ids or { 0, 1, 2, 3, 4 }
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

  local result = Core.build_inventory_snapshot({
    owner_name = environment.player_name,
    realm = environment.realm,
    source = "bags",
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

_G.AlchemyAdvisorProbeAdapter = Adapter
return Adapter
