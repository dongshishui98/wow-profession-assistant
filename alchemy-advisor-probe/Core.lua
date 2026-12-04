local Core = {}

local SOURCE_NAMES = {
  Auctionator = "Auctionator",
  alaTradeSkill = "AlaTradeSkill",
}

function Core.check_sources(loaded)
  local result = {}
  for key, name in pairs(SOURCE_NAMES) do
    result[key] = {
      status = loaded[key] and "ok" or "unavailable",
      name = name,
    }
  end
  return result
end

_G.AlchemyAdvisorProbeCore = Core
return Core
