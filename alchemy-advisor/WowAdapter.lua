local Core = _G.AlchemyAdvisorCore or require("Core")

local Adapter = {}
Adapter.__index = Adapter

function Adapter.new(environment)
  return setmetatable({ environment = environment }, Adapter)
end

function Adapter:scan()
  local environment = self.environment
  local api = environment.api
  local api_available = type(api) == "table"
    and type(api.MakeItemKey) == "function"
    and type(api.SendSearchQuery) == "function"
  local started, current_or_reason = Core.start_scan(environment.db, {
    api_available = api_available,
    auction_house_open = environment.is_auction_house_open(),
  })
  if not started then
    return false, current_or_reason
  end

  return self:send_query(current_or_reason)
end

function Adapter:send_query(target)
  local environment = self.environment
  local api = environment.api
  local ok, item_key = pcall(api.MakeItemKey, target.id)
  if not ok or not item_key then
    Core.abort_scan(environment.db, "api_error", environment.now())
    return false, "api_error"
  end

  local sent = pcall(api.SendSearchQuery, item_key)
  if not sent then
    Core.abort_scan(environment.db, "api_error", environment.now())
    return false, "api_error"
  end
  return true
end

function Adapter:on_search_results(item_id, rows)
  local scan = self.environment.db.scan
  local current = scan and Core.TARGETS[scan.index]
  if not current or current.id ~= item_id then
    return false
  end

  local next_item = Core.record_result(self.environment.db, rows, self.environment.now())
  if next_item then
    self:send_query(next_item)
  end
  return true
end

function Adapter:on_timeout(item_id)
  local scan = self.environment.db.scan
  local current = scan and Core.TARGETS[scan.index]
  if not current or current.id ~= item_id then
    return false
  end

  local next_item = Core.timeout_current(self.environment.db, self.environment.now())
  if next_item then
    self:send_query(next_item)
  end
  return true
end

function Adapter:on_auction_house_closed()
  Core.abort_scan(self.environment.db, "auction_house_closed", self.environment.now())
end

_G.AlchemyAdvisorAdapter = Adapter
return Adapter
