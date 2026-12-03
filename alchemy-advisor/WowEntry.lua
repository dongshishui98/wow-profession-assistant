local Adapter = _G.AlchemyAdvisorAdapter or require("WowAdapter")

local Entry = {}
Entry.__index = Entry

function Entry.new(platform)
  return setmetatable({
    platform = platform,
    adapter = Adapter.new(platform),
  }, Entry)
end

function Entry:scan()
  return self.adapter:scan()
end

function Entry:on_event(event, item_id)
  if event == "AUCTION_HOUSE_CLOSED" then
    self.adapter:on_auction_house_closed()
    return true
  end
  if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    return self.adapter:on_search_results(item_id, self.platform.get_commodity_rows(item_id))
  end
  if event == "QUERY_TIMEOUT" then
    return self.adapter:on_timeout(item_id)
  end
  return false
end

_G.AlchemyAdvisorEntry = Entry
return Entry
