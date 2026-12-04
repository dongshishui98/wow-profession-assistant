local Adapter = _G.AlchemyAdvisorProbeAdapter or require("WowAdapter")

local Entry = {}
Entry.__index = Entry

function Entry.new(environment)
  return setmetatable({
    adapter = Adapter.new(environment),
    print = environment.print,
  }, Entry)
end

function Entry:report_sources()
  local result = self.adapter:check_sources()
  self.print("AlchemyAdvisorProbe Auctionator: " .. result.Auctionator.status)
  self.print("AlchemyAdvisorProbe AlaTradeSkill: " .. result.alaTradeSkill.status)
  return result
end

_G.AlchemyAdvisorProbeEntry = Entry
return Entry
