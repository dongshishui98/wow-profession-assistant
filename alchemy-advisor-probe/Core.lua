local Core = {}

Core.TARGETS = {
  { id = 3819, name = "冬刺草" },
  { id = 4625, name = "火焰花" },
  { id = 3372, name = "铅瓶" },
  { id = 250946, name = "修补药水" },
}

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
