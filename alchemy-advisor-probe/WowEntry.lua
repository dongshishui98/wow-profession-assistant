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

_G.AlchemyAdvisorProbeEntry = Entry
return Entry
