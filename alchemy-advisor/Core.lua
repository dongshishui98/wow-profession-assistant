local Core = {}

Core.TARGETS = {
  { id = 3819, name = "冬刺草" },
  { id = 250946, name = "修补药水" },
  { id = 4625, name = "火焰花" },
  { id = 3372, name = "铅瓶" },
}

function Core.ensure_db(db)
  db = type(db) == "table" and db or {}
  db.schema_version = 1
  db.snapshots = type(db.snapshots) == "table" and db.snapshots or {}
  return db
end

function Core.start_scan(db, readiness)
  if db.scan then
    return false, "scan_in_progress"
  end
  if not readiness.api_available then
    return false, "unavailable"
  end
  if not readiness.auction_house_open then
    return false, "auction_house_closed"
  end

  db.scan = { index = 1 }
  return true, Core.TARGETS[db.scan.index]
end

function Core.record_result(db, rows, collected_at)
  local current = db.scan and Core.TARGETS[db.scan.index]
  if not current then
    return nil
  end

  local lowest_price = nil
  local available_quantity = 0
  for _, row in ipairs(rows or {}) do
    if type(row.unit_price_copper) == "number" and row.unit_price_copper > 0
      and type(row.quantity) == "number" and row.quantity > 0 then
      if lowest_price == nil or row.unit_price_copper < lowest_price then
        lowest_price = row.unit_price_copper
      end
      available_quantity = available_quantity + row.quantity
    end
  end

  db.snapshots[current.id] = {
    item_id = current.id,
    item_name = current.name,
    collected_at = collected_at,
    source = "C_AuctionHouse",
    status = lowest_price and "ok" or "empty",
    unit_price_copper = lowest_price,
    available_quantity = lowest_price and available_quantity or nil,
    error_message = nil,
  }

  db.scan.index = db.scan.index + 1
  local next_item = Core.TARGETS[db.scan.index]
  if not next_item then
    db.scan = nil
  end
  return next_item
end

function Core.abort_scan(db, reason, collected_at)
  if not db.scan then
    return
  end

  for index = db.scan.index, #Core.TARGETS do
    local target = Core.TARGETS[index]
    db.snapshots[target.id] = {
      item_id = target.id,
      item_name = target.name,
      collected_at = collected_at,
      source = "C_AuctionHouse",
      status = reason,
      unit_price_copper = nil,
      available_quantity = nil,
      error_message = nil,
    }
  end
  db.scan = nil
end

function Core.timeout_current(db, collected_at)
  local current = db.scan and Core.TARGETS[db.scan.index]
  if not current then
    return nil
  end

  db.snapshots[current.id] = {
    item_id = current.id,
    item_name = current.name,
    collected_at = collected_at,
    source = "C_AuctionHouse",
    status = "timeout",
    unit_price_copper = nil,
    available_quantity = nil,
    error_message = nil,
  }
  db.scan.index = db.scan.index + 1
  local next_item = Core.TARGETS[db.scan.index]
  if not next_item then
    db.scan = nil
  end
  return next_item
end

_G.AlchemyAdvisorCore = Core
return Core
