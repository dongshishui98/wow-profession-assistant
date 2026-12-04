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

_G.AlchemyAdvisorProbeAdapter = Adapter
return Adapter
