local Adapter = _G.AlchemyAdvisorProbeAdapter or require("WowAdapter")

local Entry = {}
Entry.__index = Entry

function Entry.new(environment)
  return setmetatable({
    adapter = Adapter.new(environment),
    db = environment.db,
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

function Entry:report_recipes()
  local result = self.adapter:capture_open_profession_recipes()
  if result.status == "ok" then
    local snapshot = result.snapshot
    self.print(
      "AlchemyAdvisorProbe 配方快照: ok owner=" .. snapshot.owner_key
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
      "AlchemyAdvisorProbe 配方摘要: owner=" .. snapshot.owner_key
        .. " profession=" .. snapshot.profession_name
        .. " recipes=" .. recipe_count
        .. " at=" .. tostring(snapshot.captured_at)
    )
  end
  return snapshots
end

_G.AlchemyAdvisorProbeEntry = Entry
return Entry
