local Core = _G.AlchemyAdvisorProbeCore or require("Core")

local Adapter = {}
Adapter.__index = Adapter

function Adapter.new(environment)
  return setmetatable({ environment = environment }, Adapter)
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

_G.AlchemyAdvisorProbeAdapter = Adapter
return Adapter
